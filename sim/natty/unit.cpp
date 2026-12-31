// Natty by itself (rtl/natty/natty.v): register writes in, the two sums out, compared pass by pass with a model written from doc/natty.md.
// The model gets nothing out of the unit but what a program can see: the request bits and DMACON2.  From the first request after a start
// it knows when every later sample, request and end must come.
#include "Vnatty.h"
#include "Vnatty___024root.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstdint>
#include <vector>
typedef uint32_t u32;
static Vnatty *d;
static int fails, checks, events;
static long cyc;                                   // clocks since the reset; a pass is 256
static const char *leg = "";
#define FAIL(...) do { if (fails++ < 12) { printf("FAIL %s pass %ld: ", leg, cyc >> 8); printf(__VA_ARGS__); printf("\n"); } } while (0)
static u32 rs = 1;
static u32 rnd(u32 n) { rs ^= rs << 13; rs ^= rs >> 17; rs ^= rs << 5; return rs % n; }

// ---- memory: 1 MB seen at BASE; an answer comes lat_min..lat_max clocks after the request
static const u32 BASE = 0x5AB00000;
static std::vector<uint8_t> mem(1 << 20);
static int lat_min = 20, lat_max = 60, m_wait = -1, m_idx, fetched;
static u32 m_addr;
static void mem_step() {
  d->f_we = 0; d->f_last = 0; d->f_d = rnd(65536);
  if (m_wait > 0) { m_wait--; return; }
  if (m_wait == 0) {
    u32 p = (m_addr & 0xFFFF0) + 2 * m_idx;
    d->f_we = 1; d->f_idx = m_idx; d->f_d = mem[p] << 8 | mem[p + 1]; d->f_last = m_idx == 7;
    if (d->rd_req == 0 || (u32)d->rd_addr << 4 != m_addr) FAIL("the request went away");
    if (m_idx++ == 7) { m_wait = -1; fetched++; }
  } else if (d->rd_req) {
    m_addr = (u32)d->rd_addr << 4; m_idx = 0; m_wait = lat_min + rnd(lat_max - lat_min + 1);
    if ((m_addr ^ BASE) >> 20 & ~1u) FAIL("reads at %08x", m_addr);        // (one line on past the 1 MB)
  }
}

// ---- the Copper: its words go in whatever else happens, 64 clocks after the one before at the earliest.  Words for other units among them
struct Word { int a, v; };
static std::vector<Word> cop;
static size_t cop_at;
static int cop_gap, news;                          // news: the channels 0-3 that natty_paula has heard of
static bool coppers;                               // reg, dma_on and dma_off by the Copper as well
static long started = -10000;                      // the last DMA start
static void cop_step() {
  if (cop_gap) { cop_gap--; return; }
  if (cop_at == cop.size() || (cyc & 255) > 240) return;
  int a = cop[cop_at].a, v = cop[cop_at].v; cop_at++;
  if (!(a & 2)) d->x_hi = v;
  d->x_a = a >> 1 & 127; d->x_d = v; d->x_hit = a >> 8 == 4 ? 2 : a >> 4 == 0x29; d->x_tgl = !d->x_tgl;
  cop_gap = 63 + (rnd(3) ? 0 : rnd(100));
}
static void cop_word(int a, u32 v, bool l = false) { if (l) { cop.push_back({a, (int)(v >> 16)}); a += 2; } cop.push_back({a, (int)(v & 0xFFFF)}); }

// ---- the model
struct Ch {
  u32 ptr, len; int vol, ctrl, per;                // as written
  bool dma, wait, play, newblk, fin; long since;   // wait: started, no sample yet
  u32 adr; uint64_t left; int mode; bool once;     // the block; samples left
  long due; int l, r;
};
static Ch m[16];
static bool fuzzy, elastic;                        // fuzzy: a volume or a stop on its way in this pass.  elastic: late memory, not compared here
static long maxstart = 64;
static void take(Ch &c) {
  c.mode = c.ctrl & 4 ? 2 : c.ctrl & 1; c.once = c.ctrl >> 1 & 1;
  c.adr = c.ptr & (c.mode ? ~3u : ~1u); c.left = 2 * (uint64_t)(c.len ? c.len : 1);
}
static int b(u32 a) { return (int8_t)mem[a & 0xFFFFF]; }
static int w(u32 a) { return b(a) * 256 + mem[(a + 1) & 0xFFFFF]; }
static void sample(Ch &c, long now) {
  if (c.mode == 2) { c.l = w(c.adr); c.r = w(c.adr + 2); c.adr += 4; }
  else if (c.mode) { c.l = c.r = w(c.adr); c.adr += 2; }
  else             { c.l = c.r = b(c.adr) * 256; c.adr += 1; }
  c.due += c.per < 32 ? 32 : c.per;
  if (--c.left == 0) { if (c.once) c.fin = true; else c.newblk = true; }
}
static int c_req, c_end;
static int want_l, want_r; static bool cmp;
static void model(long pass, int req) {            // the end of a pass; req: the channels that asked in it
  int64_t sl = 0, sr = 0;
  for (int i = 0; i < 16; i++) {
    Ch &c = m[i]; bool ev = false, got = req >> i & 1;
    if (c.newblk) { take(c); c.newblk = false; c.wait = false; c.since = -1; }      // since -1: its first sample asks
    if (c.dma && c.wait) {
      if (got) { c.wait = false; c.play = true; c.due = 8 * pass; ev = true; sample(c, pass); c.since = 0; }
      else if (pass - c.since > maxstart) { FAIL("channel %d does not start", i); c.wait = c.dma = false; }
    } else if (c.play && 8 * pass >= c.due && !elastic) {
      if (c.fin) { c.play = c.dma = c.fin = false; ev = true; }
      else { ev = c.since == -1; c.since = 0; sample(c, pass); }
    }
    if (got != ev && !fuzzy && !elastic) FAIL("channel %d: request %d, expected %d", i, got, ev);
    events += got;
    if (c.play) { sl += c.l * (c.vol >> 8); sr += c.r * (c.vol & 255); }
  }
  want_l = sl >> 8; want_r = sr >> 8; cmp = !fuzzy && !elastic;
}
static long to_latch(Ch &c) {                      // passes until its next block is taken
  if (!c.play || c.fin) return 1000000;
  if (c.newblk) return 0;
  return (c.due + (long)(c.left - 1) * (c.per < 32 ? 32 : c.per)) / 8 - (cyc >> 8);
}

// ---- the clock.  hook: every pass, after the model, with the requests seen
static void (*hook)(int req);
static bool writing_soft;
static std::vector<int> trace_l;                   // elastic: every pass's left sum
static int dbg_req;
static void edge() { d->clk = 0; d->eval(); news |= d->c_new; d->clk = 1; d->eval(); cyc++; }
static void tick() {
  int c = cyc & 255; mem_step(); cop_step();
  if (writing_soft) fuzzy = true;
  if (c == 6 && (cyc >> 8) > 0) {
    int l = (int)(d->left << 12) >> 12, r = (int)(d->right << 12) >> 12;
    if (cmp) { checks++; if (l != want_l || r != want_r) FAIL("sound %d %d, expected %d %d", l, r, want_l, want_r); }
    if (elastic) trace_l.push_back(l);
  }
  if (c == 254 && !d->we) {
    // (the program's own accesses keep clear of the last clocks, see wr)
    int sa = d->a; d->a = 0x21E >> 1; d->eval(); int rq = d->q;
    d->a = 0x202 >> 1; d->eval(); int dm = d->q; d->a = sa;
    int all = rq << 4 | c_req; c_req = 0;
    model(cyc >> 8, all);
    int want = 0; for (int i = 4; i < 16; i++) want |= m[i].dma << (i - 4);
    if (!fuzzy && !elastic && dm != want) FAIL("DMACON2 reads %04x, expected %04x", dm, want);
    fuzzy = false; dbg_req = all;
    if (rq) { d->we = 1; d->lng = 0; d->a = 0x29C >> 1; d->d = rq; }              // seen: cleared
  }
  edge();
  d->we = 0; c_req |= d->c_req; c_end |= d->c_end;
  if ((cyc & 255) == 0 && hook) hook(dbg_req);
}
static void passes(long n) { for (long e = (cyc >> 8) + n; (cyc >> 8) < e; ) tick(); }
static void wr(int a, u32 v, bool l = false) {
  while (d->busy || (cyc & 255) > 248) tick();
  d->a = a >> 1; d->d = l ? v : (v & 0xFFFF) | rnd(65536) << 16; d->lng = l; d->we = 1; tick();
}
static void settle() { while (d->busy) tick(); }
static void cop_out() { while (cop_at < cop.size() || cop_gap) tick(); cop.clear(); cop_at = 0; }      // every word is out, and the last for 64 clocks
static bool by_cop() { return coppers && rnd(2); }
// one register of a channel, by a long or by words
static void reg(int i, int off, u32 v) {
  bool l = off < 8;
  writing_soft = off == 8;
  if (by_cop()) {
    while (cyc - started < 512) tick();            // (doc/natty.md: 16 colour clocks after a start)
    if (!rnd(4)) cop_word(rnd(2) ? 0x250 + 2 * rnd(32) : 0x380 + 2 * rnd(8), rnd(65536));
    cop_word(0x400 + 16 * i + off, v, l);
    if (l && rnd(4)) { bool c = coppers; coppers = false; do { int j = rnd(16); if (j != i) reg(j, 8, rnd(65536)); } while ((cop_at < cop.size() || cop_gap > 50) && rnd(50)); coppers = c; }      // the CPU meanwhile
    cop_out();
  } else if (l && rnd(4)) wr(0x400 + 16 * i + off, v, true);
  else if (l) { wr(0x400 + 16 * i + off, v >> 16); wr(0x402 + 16 * i + off, v); }
  else wr(0x400 + 16 * i + off, v);
  settle(); writing_soft = false;
  Ch &c = m[i];
  if (off == 0) c.ptr = v; else if (off == 4) c.len = v; else if (off == 8) c.vol = v & 0xFFFF;
  else if (off == 10) c.ctrl = v & 0xFFFF; else if (off == 12) c.per = v & 0xFFFF;
}
static void setup(int i, u32 ptr, u32 len, int vol, int ctrl, int per) {
  reg(i, 0, ptr); reg(i, 4, len); reg(i, 8, vol); reg(i, 10, ctrl); reg(i, 12, per);
}
static void dma_wr(int v) {
  if (!by_cop()) { wr(0x296, v); return; }
  cop_word(0x296, v); while (cop_at < cop.size()) tick();
  tick(); tick(); tick();                          // (not more: the same pass)
}
static void dma_on(int bits) {
  for (int i = 0; i < 16; i++) if (m[i].fin) bits &= ~(1 << i);      // (it may be over in this very pass)
  if (bits >> 4) dma_wr(0x8000 | bits >> 4);
  if (bits & 15) { d->c_set = bits & 15; tick(); d->c_set = 0; }
  for (int i = 0; i < 16; i++) if (bits >> i & 1 && !m[i].dma) {
    Ch &c = m[i]; take(c); c.dma = c.wait = true; c.play = c.newblk = c.fin = false; c.since = cyc >> 8;
  }
  started = cyc;
}
static void dma_off(int bits) {
  while ((cyc & 255) > 248) tick();
  fuzzy = true;
  if (bits >> 4) dma_wr(bits >> 4);
  if (bits & 15) { d->c_clr = bits & 15; tick(); d->c_clr = 0; }
  fuzzy = true;
  for (int i = 0; i < 16; i++) if (bits >> i & 1) m[i].dma = m[i].play = m[i].wait = m[i].newblk = m[i].fin = false;
}
static void reset() {
  d->reset_n = 0; d->we = 0; d->c_set = d->c_clr = 0; m_wait = -1; d->f_we = d->f_last = 0; d->inten = 1;
  for (int i = 0; i < 5; i++) edge();
  d->reset_n = 1; cyc = 0; started = -10000; coppers = false; cop.clear(); cop_at = cop_gap = 0; cmp = false; fuzzy = elastic = false; c_req = c_end = 0; hook = 0;
  for (Ch &c : m) { c.dma = c.wait = c.play = c.newblk = c.fin = false; }
}
static void start(const char *n, int lo = 20, int hi = 60) { leg = n; reset(); lat_min = lo; lat_max = hi; maxstart = 64; }

// ---- 1: a buffer and the next, written anew at every request (ApolloRadio, rtsigh, The Arniex)
static int ring_ch, ring_n; static u32 ring_buf[2];
static void ring_fill(int k) { for (int i = 0; i < 256; i++) mem[(ring_buf[k] & 0xFFFFF) + i] = rnd(256); }
static int ring_todo;
static void ring_hook(int req) { if (req >> ring_ch & 1) ring_todo++; }
static void t_ring(const char *n, int ch, int lat) {
  start(n, lat, lat); ring_ch = ch; ring_n = 0; ring_todo = 0; ring_buf[0] = BASE + 0x1230; ring_buf[1] = BASE + 0x2344; maxstart = lat / 100 + 10;
  ring_fill(0); setup(ch, ring_buf[0], 32, 0x8080, 5, 80); hook = ring_hook;
  dma_on(1 << ch);
  while (ring_n < 12 && !fails) {
    tick();
    if (ring_todo) { ring_todo--; ring_n++; int k = ring_n & 1; ring_fill(k); reg(ch, 0, ring_buf[k]); reg(ch, 4, 32); }
  }
  if (ring_n < 12) FAIL("only %d blocks", ring_n);
}
// the same block for ever, longer than its memory takes: every sample once and in order, each at least as long as it should be
static void t_late(int lat) {
  start("late", lat, lat); elastic = true; trace_l.clear(); maxstart = 1000000;
  for (int i = 0; i < 128; i++) { mem[0x3000 + 2 * i] = 1 + i; mem[0x3001 + 2 * i] = 7 * i; }
  setup(9, BASE + 0x3000, 64, 0xFFFF, 1, 100); dma_on(1 << 9);
  passes(8000);
  std::vector<std::pair<int, int>> v;
  for (int x : trace_l) if (v.empty() || v.back().first != x) v.push_back({x, 1}); else v.back().second++;
  if (v.size() < 200) FAIL("only %zu samples", v.size());
  for (size_t i = 1; i + 1 < v.size(); i++) {
    int k = (i - 1) & 127, e = (int16_t)((1 + k) * 256 + (7 * k & 255)) * 255 >> 8; checks++;
    if (v[i].first != e) { FAIL("late: sample %zu is %d, expected %d", i, v[i].first, e); break; }
    if (v[i].second < 12) { FAIL("late: sample %zu for %d passes", i, v[i].second); break; }
  }
}
// ---- 3: all channels, anything
static void random_ch(int i, bool fast) {
  int per = fast ? 59 + rnd(40) : rnd(8) ? 59 + rnd(600) : rnd(3) ? 32 + rnd(3000) : rnd(40);
  if ((lat_max > 60 || coppers) && per < 59) per = 59;      // (below the documented minimum a sample may be late behind a start, with slow memory and with fast: seen up to PER 37, with the Copper and without)
  int len = rnd(6) ? 1 + rnd(200) : rnd(4);
  setup(i, BASE + rnd(0xF0000), len, rnd(65536), rnd(8) | rnd(2) * rnd(65536) << 3, per);
}
static void t_random(const char *n, u32 seed, int lo, int hi, long len) {
  start(n, lo, hi); rs = seed * 2654435761u | 1; maxstart = 200; coppers = seed > 7;
  for (int i = 0; i < 16; i++) random_ch(i, false);
  for (long e = (cyc >> 8) + len; (cyc >> 8) < e && !fails; ) {
    int i = rnd(16); Ch &c = m[i];
    if (!c.dma) { settle(); if (rnd(2)) random_ch(i, false); dma_on(1 << i | rnd(65536) & rnd(65536) & rnd(65536)); if (rnd(2)) reg(i, 0, BASE + rnd(0xF0000)); }
    else if (rnd(6) == 0) dma_off(1 << i | rnd(65536) & rnd(65536) & rnd(65536));
    else if (rnd(3) == 0) reg(i, 8, rnd(65536));
    else if (to_latch(c) > 12 && !c.wait) switch (rnd(4)) {
      case 0: reg(i, 0, BASE + rnd(0xF0000)); break;
      case 1: reg(i, 4, 1 + rnd(200)); break;
      case 2: reg(i, 10, rnd(8)); break;
      default: if (c.per > 128 && c.due / 8 - (cyc >> 8) > 8) reg(i, 12, 128 + rnd(500));
    }
    passes(rnd(30));
  }
}
// ---- 4: the ends of the rules
static void t_ends() {
  int modes[] = {0, 1, 2, 3, 4, 5, 6, 7, 0xFFF8, 0xFFF5};
  for (int ct : modes) for (int len = 0; len < 6; len++) {
    start("ends", 20, 200);
    int i = rnd(16), p = BASE + 0x5000 + rnd(32);
    setup(i, p, len, 0xFF40, ct, len & 1 ? 32 : 61); dma_on(1 << i); passes(100);
    if (ct & 2 && (m[i].dma || (i < 4 && !(c_end >> i & 1)))) FAIL("mode %d has not ended", ct);
    dma_off(1 << i); passes(3);
  }
  // DMA on, and the next block written at once; then once more while it is on, which is nothing
  start("at once"); setup(12, BASE + 0x100, 1, 0x8080, 0, 70); dma_on(1 << 12);
  reg(12, 0, BASE + 0x9000); reg(12, 4, 50); passes(60); wr(0x296, 0x8100); passes(500);
  // stopped and started within a pass: the new block from its start, silence between
  for (int k = 0; k < 40; k++) {
    start("restart"); setup(7, BASE + 0x777, 900, 0x8080, 5, 65); dma_on(1 << 7); passes(100);
    reg(7, 0, BASE + 0x4000); for (int j = rnd(256); j--; ) tick();
    dma_off(1 << 7); dma_on(1 << 7); passes(100);
  }
}
// the loudest there is: no overflow in the sums; 16 channels at 60 kHz, started together, all looping together
static void t_full(int lo, int hi) {
  start("full", lo, hi);
  for (int i = 0; i < 0x4000; i++) mem[0x10000 + i] = i & 1 ? (i & 256 ? 0xFF : 0) : (i & 256 ? 0x7F : 0x80);
  for (int i = 0; i < 16; i++) setup(i, BASE + 0x10000 + 64 * i, 96, 0xFFFF, 5, 59);
  dma_on(0xFFFF); passes(6000);
}
// a length and a period that need all their bits: 65,537 pairs, and 32,769 clocks and more
static void t_wide() {
  start("long"); setup(4, BASE + 0x1000, 0x10001, 0x8040, 0, 32); dma_on(1 << 4); passes(532000);
  if (events != 2) FAIL("%d requests, not 2", events);
  for (int per : {65535, 40000, 32769, 32767}) { start("slow"); setup(6, BASE + 0x2000, 2, 0x8040, 1, per); dma_on(1 << 6); passes(50000); }
}
// a channel set up by the Copper while the CPU starts another one again and again.
// Then the first high word of a long that never gets its low one, and the start
static void t_cop() {
  for (int k = 0; k < 200 && !fails; k++) {
    int i = k & 15, j = (i + 1 + rnd(15)) & 15; u32 p = BASE + rnd(0xF0000);
    start("copper", 0, k & 16 ? 8 : 60);
    setup(j, BASE + 0x100, 500, 0x4040, 1, 60); setup(i, BASE + rnd(0xF0000), 9, 0x1111, 4, 90); dma_on(1 << j); passes(10);
    int len = 1 + rnd(60), vol = rnd(65536), ct = rnd(8), per = 59 + rnd(100), a = 0x400 + 16 * i;
    cop_word(a, p, true); cop_word(a + 4, len, true); cop_word(a + 8, vol); cop_word(a + 10, ct); cop_word(a + 12, per);
    if (k & 32) cop_word(rnd(2) ? a : a + 4, rnd(65536));
    news = 0;
    while (cop_at < cop.size()) { if (j > 3) wr(0x296, 0x8000 | 1 << (j - 4)); else { d->c_set = 1 << j; tick(); d->c_set = 0; } for (int n = rnd(120); n--; ) tick(); }
    cop_out();
    if (news != (i < 4 ? 1 << i : 0)) FAIL("channel %d is written, and Paula hears of %x", i, news);
    Ch &c = m[i]; c.ptr = p; c.len = len; c.vol = vol; c.ctrl = ct; c.per = per;
    coppers = true; dma_on(1 << i); passes(300);
  }
}
// ---- 5: DMACON2, INTENA2, INTREQ2 and the interrupt
static int rd(int a) { d->a = a >> 1; d->eval(); return d->q; }
static void t_regs() {
  start("regs"); elastic = true;                   // (the requests here are the program's, not the channels')
  int en = 0, rq = 0; long last = 0;
  for (int k = 0; k < 400; k++) {
    if ((cyc & 255) > 200) passes(1);              // tick() reads and clears the requests at the end of a pass
    if (cyc >> 8 != last) { rq = 0; last = cyc >> 8; }
    int v = rnd(65536), on = v >> 15 & 1, x = v & 0xFFF;
    if (rnd(2)) { wr(0x29A, v); en = on ? en | x : en & ~x; } else { wr(0x29C, v); rq = on ? rq | x : rq & ~x; }
    d->inten = rnd(4) != 0; tick(); tick(); checks++;
    if (rd(0x21C) != en) FAIL("INTENA2 %04x, expected %04x", d->q, en);
    if (rd(0x21E) != rq) FAIL("INTREQ2 %04x, expected %04x", d->q, rq);
    if (d->irq != (d->inten && en & rq)) FAIL("the interrupt line is %d", d->irq);
  }
  // the same by the CPU and the Copper in every order, the same clock too: the CPU's goes first then
  for (int k = 0; k < 2000; k++) {
    passes(1); d->a = 0x21E >> 1; d->eval(); rq = d->q; d->a = 0x21C >> 1; d->eval(); en = d->q;
    int v[2] = {(int)rnd(65536), (int)rnd(65536)}, r[2] = {(int)rnd(2), (int)rnd(2)}, at = rnd(8); cop.clear(); cop_at = cop_gap = 0;
    cop_word(r[1] ? 0x29A : 0x29C, v[1]);
    for (int t = 0; t < 12; t++) { if (t == at) { d->we = 1; d->lng = 0; d->a = (r[0] ? 0x29A : 0x29C) >> 1; d->d = v[0]; } tick(); }
    for (int n = 0; n < 2; n++) {
      int w = at <= 1 ? n : !n, x = v[w] & 0xFFF, on = v[w] >> 15 & 1;         // (the Copper's word is taken in the second clock after its toggle)
      if (r[w]) en = on ? en | x : en & ~x; else rq = on ? rq | x : rq & ~x;
    }
    checks++;
    if (rd(0x21C) != en) FAIL("INTENA2 %04x, expected %04x, the CPU in clock %d", d->q, en, at);
    if (rd(0x21E) != rq) FAIL("INTREQ2 %04x, expected %04x, the CPU in clock %d", d->q, rq, at);
  }
  d->inten = 1; elastic = false; reset();
  // a request sets its bit with INTENA2 off, and the line is on with it
  leg = "irq"; setup(15, BASE, 40, 0x8080, 1, 100); wr(0x29A, 0x8800); dma_on(1 << 15);
  bool seen = false; for (int i = 0; i < 2000; i++) { tick(); seen |= d->irq; }
  if (!seen) FAIL("no interrupt from channel 15");
}
// ---- the critic's (S09 step 2) leg 13: how long a word of the Copper's waits at the worst, with every channel at work and lines without a pause; where PTR may be
// written behind a start, by distance and by phase; a reset with a word on its way
// Before every second word the CPU writes to a voice and starts it anew: the CPU's next write would wait, the Copper's must not
static void t_wait() {
  int worst = 0;
  for (int lat : {0, 1, 3, 7, 20}) {
    start("wait", lat, lat); elastic = true; for (int i = 0; i < 16; i++) setup(i, BASE + 0x1000 * i + 14, 400, 0x4040, 5, 32);
    dma_on(0xFFFF);
    for (int k = 0; k < 20000 && !fails; k++) {
      if (k & 1) { int j = rnd(4); wr(0x40C + 16 * j, 32); settle(); d->c_clr = 1 << j; tick(); d->c_clr = 0; d->c_set = 1 << j; tick(); d->c_set = 0; }
      cop.clear(); cop_at = cop_gap = 0; int i = rnd(16); cop_word(0x408 + 16 * i, k & 0xFFFF);
      while (cop_at < cop.size()) tick();
      int n = 0; do { tick(); n++; } while ((d->rootp->natty__DOT__x_due || d->rootp->natty__DOT__x_seen != d->x_tgl) && n < 1000);
      if (n > worst) worst = n;
      if ((d->rootp->natty__DOT__ram_h__DOT__mem[i * 32 + 2]) != (k & 0xFFFF)) FAIL("a word of the Copper's is not in the RAM");
      for (int g = rnd(40); g--; ) tick();
      checks++;
    }
  }
  printf("a word of the Copper's waits %d clocks at most\n", worst); if (worst > 60) FAIL("the next one is 64 clocks away");
  for (int dist : {128, 192, 224, 256, 264, 272, 512}) {
    int bad = 0;
    for (int ch : {0, 3, 4, 15}) for (int ph = 0; ph < 256; ph += 3) {
      start("behind", 5, 5); elastic = true; setup(ch, BASE + 0x100, 50, 0x4040, 5, 100); passes(3); for (int n = 0; n < ph; n++) edge();
      if (ch < 4) { d->c_set = 1 << ch; tick(); d->c_set = 0; } else { cop.clear(); cop_at = cop_gap = 0; cop_word(0x296, 0x8000 | 1 << (ch - 4)); tick(); }
      int seen = 0; auto look = [&] { if (!seen && d->rd_req) seen = (u32)d->rd_addr << 4 == BASE + 0x100 ? 1 : 2; };
      for (int n = 1; n < dist - 64; n++) { tick(); look(); }
      cop.clear(); cop_at = cop_gap = 0; cop_word(0x400 + 16 * ch, BASE + 0x8000, true);
      for (int n = 0; n < 1500; n++) { tick(); look(); }
      bad += seen != 1; checks++;
    }
    printf("PTR's low word %3d clocks behind a start: the start takes the new one in %d of 344 phases\n", dist, bad); if (dist == 512 && bad) FAIL("16 colour clocks are too few");
  }
  for (int at = 0; at < 40; at++) for (int r : {0x296, 0x29A, 0x29C, 0x408}) {
    start("reset"); elastic = true; setup(5, BASE, 9, 0x1234, 5, 100); passes(2);
    cop.clear(); cop_at = cop_gap = 0; cop_word(r + (r == 0x408 ? 0x50 : 0), 0x8FFF);
    for (int n = 0; n < at; n++) edge();
    cop_step(); for (int n = 0; n < at % 5; n++) edge();
    d->reset_n = 0; for (int n = 0; n < 30; n++) edge(); d->reset_n = 1; for (int n = 0; n < 300; n++) edge(); checks++;
    d->a = 0x202 >> 1; d->eval(); int x = d->q; d->a = 0x21C >> 1; d->eval(); x |= d->q; d->a = 0x21E >> 1; d->eval(); x |= d->q;
    if (x) FAIL("a word of the Copper's is written behind the reset: %x at $%x", x, r);
  }
}
// ---- leg 14: a Copper list that starts a channel again and again keeps no write of the CPU's out, to that channel or another.
// way 0, 1: voice 0 by DMACON, only on, and off and on; 2, 3: the same for channel 4 by $DFF296
static void t_hold() {
  int worst = 0;
  for (int way = 0; way < 4; way++) for (int gap : {128, 256, 300, 384, 512, 640}) for (int ch : {0, 1, 4, 12}) for (int ph = 0; ph < 256 && !fails; ph += 5) {
    if (way == 3 && gap < 256) continue;           // (two words need 256)
    start("starts"); elastic = true; setup(0, BASE + 0x100, 50, 0, 1, 200); setup(4, BASE + 0x100, 50, 0, 1, 200); passes(3); for (int n = rnd(256); n--; ) edge();
    int at = 20 * gap + ph, n = -1; cop.clear(); cop_at = cop_gap = 0;
    for (int k = 0; k < at + 4000 && n < 0; k++) {
      bool on = k % gap == 0, off = (way & 1) && k % gap == gap / 2;
      if (way < 2) { d->c_set = on; d->c_clr = off; } else if (on || off) cop_word(0x296, on ? 0x8001 : 1);
      if (k == at) { while (cyc % 256 > 248) edge(); d->a = (0x40C + 16 * ch) >> 1; d->d = 200; d->lng = 0; d->we = 1; }
      tick(); if (k >= at && !d->busy) n = k - at;
    }
    d->c_set = d->c_clr = 0; checks++;
    if (n < 0) FAIL("way %d, a start every %d clocks keeps a write to channel %d out", way, gap, ch); else if (n > worst) worst = n;
  }
  printf("a write waits %d clocks at most\n", worst); if (worst > 300) FAIL("longer than a pass and the engine's turn");
}
// ---- a write is taken by the start that comes behind it, whatever has started just before
static void t_starts() {
  for (int k = 0; k < 600 && !fails; k += 7) {
    start("before a start"); elastic = true; setup(0, BASE + 0x100, 50, 0, 1, 200); setup(1, BASE + 0x4000, 50, 0, 1, 200); passes(3); for (int n = k; n--; ) edge();
    d->c_set = 1; tick(); d->c_set = 0; for (int n = rnd(30); n--; ) tick();
    wr(0x410, BASE + 0x8000, true); for (int n = 64; n--; ) tick();
    d->c_set = 2; tick(); d->c_set = 0; bool now = false;
    for (int n = 0; n < 1500; n++) { tick(); if (d->rd_req) { u32 a = (u32)d->rd_addr << 4 & ~31u; now |= a == BASE + 0x8000; if (a == BASE + 0x4000) FAIL("a start takes the PTR from before the last write"); } }
    checks++; if (!now) FAIL("the new PTR is not read");
  }
}
#define RAM(ch, w) ((u32)d->rootp->natty__DOT__ram_h__DOT__mem[(ch) * 32 + (w)] << 16 | d->rootp->natty__DOT__ram_l__DOT__mem[(ch) * 32 + (w)])
static void go(int bits) { d->c_set = bits & 15; if (bits >> 4) { d->a = 0x296 >> 1; d->d = 0x8000 | bits >> 4; d->lng = 0; d->we = 1; } }
static void strobe(int a, u32 v) { d->a = a >> 1; d->d = v; d->lng = 1; d->we = 1; }
static void clk() { mem_step(); edge(); d->we = 0; d->c_set = d->c_clr = 0; }
static u32 lines;                              // the channels' lines asked for: bit 0 an old block's, 1 the new one's; of the channel at work
static u32 OLDP(int ch) { return BASE + 0x1000 * ch + 0x100; }
static u32 NEWP(int ch) { return BASE + 0x80000 + 0x1000 * ch; }
static void quiet(bool load, int ch) {         // load: all the others play at once, from memory without a pause
  start("nhold", 0, 0); elastic = true;
  for (int i = 0; i < 16; i++) setup(i, OLDP(i), 40, 0, 5, i == ch ? 100 : 32);
  if (load) { d->a = 0; go(0xFFFF & ~(1 << ch)); clk(); }
}
// the critic's, legs 21 to 26: how long a write waits; the start takes the old PTR, whatever the distance; the next block straight behind a start; around a one-shot's end; a reset; how short off may be
static void t_hang() {
  int worst = 0, wg = 0; long n = 0;
  for (int load = 0; load < 2; load++) for (int bits : {1, 15}) for (int ch : {0, 1, 12})
  for (int gap : {32, 48, 64, 96, 128, 160, 192, 224, 256, 272, 288, 320, 384, 512, 640}) for (int off : {gap / 2, 16, gap > 48 ? gap - 32 : gap - 16})      // (off for 16 clocks every 256, always in the channel's own turn, would keep it out: leg 26; a Copper needs 128)
   for (int ph = 0; ph < 256; ph += load ? 5 : 3) {
    if (!load || ph == 0) quiet(load, ch); else for (int k = 0; k < 37; k++) clk();
    int at = 3 * 256 + ph, w = -1;
    for (int k = 0; k < at + 20000 && w < 0; k++) {
      if (k % gap == 0) d->c_set = bits; if (k % gap == off) d->c_clr = bits;
      if (k == at) strobe(0x400 + 16 * ch, NEWP(ch) + ph);
      clk(); if (k > at && (d->eval(), !d->busy)) w = k - at;
    }
    n++; checks++;
    if (w < 0) FAIL("load %d, voices %x, every %d clocks, off after %d, phase %d: the write to channel %d waits for ever", load, bits, gap, off, ph, ch);
    else { if (w > worst) { worst = w; wg = gap; } if (RAM(ch, 0) != NEWP(ch) + ph) FAIL("the write is lost: %08x", RAM(ch, 0)); }
  }
  printf("A: %ld cases, a write waits %d clocks at most (at spacing %d)\n", n, worst, wg);
}
// a start and k clocks later the next PTR (k < 0: the write first).  Which one does the start take?
static int takes(int bits, int ch, int k, int ph, bool load) {
  quiet(load, ch); for (int i = 0; i < 600 + ph; i++) clk();
  int r = 0; bool wrote = false, strt = false; int n0 = k < 0 ? k : 0;
  for (int n = n0; n < 1200; n++) {
    if (n == 0) { go(bits); strt = true; }
    if (n == k) { strobe(0x400 + 16 * ch, NEWP(ch)); if (k == 0) d->c_set = bits & 15; wrote = true; }
    clk();
    u32 p = RAM(ch, 4) & ~0xFFu;                       // CUR: what the start took
    if (strt && !r && d->rootp->natty__DOT__run >> ch & 1 && n > 0 && (cyc & 15) == 12 && (cyc >> 4 & 15) == ch) r = p == (OLDP(ch) & ~0xFFu) ? 1 : p == (NEWP(ch) & ~0xFFu) ? 2 : 3;
  }
  if (!wrote || d->busy) return 4;
  if (RAM(ch, 0) != NEWP(ch)) return 5;
  return r;
}
static void t_order() {
  for (int load = 0; load < 2; load++) for (int k = -45; k <= 40; k++) {
    int c[6] = {0};
    for (int bits : {1, 0xF, 0x10, 0xFFF0}) for (int ch : {0, 3, 4, 15}) if (bits >> ch & 1) for (int ph = 0; ph < 256; ph += load ? 3 : 1) {
      if (ch > 3 && k <= 1) continue;                  // ($296 is the CPU's own strobe: one thing at a time, busy low before)
      if (load && (bits & (bits - 1))) continue;
      c[takes(bits, ch, k, ph, load)]++; checks++;
    }
    if (c[0] | c[3] | c[4] | c[5] || (k >= 0 && c[2]) || (k < 0 && c[1])) printf("B: load %d, the write %3d clocks after the start: old %d, new %d, nothing %d, else %d, stuck %d, lost %d\n", load, k, c[1], c[2], c[0], c[3], c[4], c[5]);
    if (c[0] | c[3] | c[4] | c[5] || (k >= 0 && c[2])) fails++;
  }
}
// the next block written straight behind the start, against the model: PTR, LEN and CTRL, sound and requests
static void t_next() {
  for (int bits : {1, 8, 0xF, 0x10, 0x8000, 0xFFF0, 0xFFFF}) for (int ch = 0; ch < 16 && fails < 5; ch++) if (bits >> ch & 1) for (int ph = 0; ph < 256; ph += 7) {
    start("next", 5, 40); for (int i = 0; i < 16; i++) if (bits >> i & 1) setup(i, OLDP(i), 3, 0x4040, 5, 64);
    passes(2); for (int n = 0; n < ph; n++) tick();
    dma_on(bits); reg(ch, 0, NEWP(ch)); reg(ch, 4, 5); reg(ch, 10, 1); passes(120);
  }
  // off and on within a pass, by one clock to 40, then the block behind
  for (int gap = 1; gap < 40; gap += 3) for (int ph = 0; ph < 256; ph += 9) for (int ch : {0, 3, 9}) {
    start("again", 5, 40); setup(ch, OLDP(ch), 50, 0x4040, 5, 64); dma_on(1 << ch); passes(30); reg(ch, 0, OLDP(ch) + 0x400); for (int n = 0; n < ph; n++) tick();
    dma_off(1 << ch); for (int n = 1; n < gap; n++) tick(); dma_on(1 << ch); reg(ch, 0, NEWP(ch)); reg(ch, 4, 5); passes(150);
  }
}
// a one-shot that is over, and a start and a write around its end: no write stays, whatever became of the start
static void t_shot() {
  int worst = 0;
  for (int ch : {0, 5}) for (int off = -300; off < 300; off++) for (int lead : {2, 9}) {
    start("shot", 5, 5); elastic = true; setup(ch, OLDP(ch), 1, 0, 7, 64); go(1 << ch); clk();
    long e = 0; static long end[2]; int i = ch > 3;
    if (!end[i]) { for (int n = 0; n < 20000 && !end[i]; n++) { clk(); if (n > 600 && !(d->rootp->natty__DOT__dma >> ch & 1)) end[i] = cyc; } if (!end[i]) { FAIL("no end"); return; } start("shot", 5, 5); elastic = true; setup(ch, OLDP(ch), 1, 0, 7, 64); go(1 << ch); clk(); }
    while (cyc < end[i] + off) clk();
    go(1 << ch); for (int n = 0; n < lead; n++) clk();
    if (d->busy) { FAIL("busy"); continue; }
    strobe(0x400 + 16 * ch, NEWP(ch)); clk(); d->eval(); while (d->busy && e < 5000) { clk(); d->eval(); e++; }
    checks++; if (e >= 5000) FAIL("a start %d clocks from the end of channel %d: the write stays", off, ch); else if (e > worst) worst = e;
    if (RAM(ch, 0) != NEWP(ch)) FAIL("lost");
  }
  printf("D: around a one-shot's end a write waits %d clocks at most\n", worst);
}
static void t_rst() {
  for (int at = 1; at < 300; at++) for (int len : {1, 2, 30}) {
    quiet(false, 2); for (int n = 0; n < (at * 7) % 256; n++) clk();
    go(4); clk(); strobe(0x420, NEWP(2)); clk(); for (int n = 1; n < at; n++) clk();
    d->eval(); bool in = !d->busy || d->rootp->natty__DOT__p_go; d->reset_n = 0; for (int n = 0; n < len; n++) { m_wait = -1; edge(); } d->reset_n = 1; m_wait = -1; d->eval(); checks++;
    if (d->busy) FAIL("busy behind a reset");
    for (int n = 0; n < 40; n++) clk();
    if (!in && RAM(2, 0) != OLDP(2)) FAIL("the write waiting at the reset is done after all, %d", at);
    strobe(0x420, NEWP(2) + 0x40); int e = 0; do { clk(); d->eval(); } while (d->busy && ++e < 1000);
    if (e > 60 || RAM(2, 0) != NEWP(2) + 0x40) FAIL("the first write behind a reset: %d clocks", e);
  }
}
static void t_width() {
  int tot = 0;
  for (int load = 0; load < 2; load++) for (int wid = 1; wid <= 128; wid += wid < 48 ? 1 : 8) for (int per : {256, 512}) {
    int bad = 0, worst = 0;
    for (int ch : {1, 3}) for (int on = 0; on < 256; on += 3) {
      quiet(load, ch); int at = 3 * 256 + 40, w = -1;
      for (int k = 0; k < at + 6000 && w < 0; k++) {
        if ((k + on) % per == 0) d->c_set = 1 << ch; if ((k + on + wid) % per == 0) d->c_clr = 1 << ch;
        if (k == at) strobe(0x400 + 16 * ch, NEWP(ch));
        clk(); if (k > at && (d->eval(), !d->busy)) w = k - at;
      }
      bad += w < 0; if (w > worst) worst = w; checks++;
    }
    tot += bad; if (bad || wid == 128) printf("load %d, period %d, off for %3d clocks: waits for ever in %d of 172, else %d at most\n", load, per, wid, bad, worst);
  }
}
int main(int argc, char **argv) {
  Verilated::commandArgs(argc, argv);
  int seed = argc > 1 ? atoi(argv[1]) : 0;
  d = new Vnatty; for (auto &x : mem) x = rnd(256);
  if (seed == 7) t_wide(); else if (seed == 8) t_cop(); else if (seed == 13) t_wait(); else if (seed == 14) t_hold();
  else if (seed == 21) t_hang(); else if (seed == 22) t_order(); else if (seed == 23) t_next(); else if (seed == 24) t_shot(); else if (seed == 25) t_rst(); else if (seed == 26) t_width();
  else if (seed) t_random("random", seed, seed & 1 ? 20 : 40, seed & 1 ? 60 : 100, 60000);
  else {
    t_ring("ring0", 5, 0); t_ring("ring30", 5, 30); t_ring("ring2000", 5, 2000); t_ring("ring ch0", 0, 30); t_ring("ring ch15", 15, 30);
    t_late(20000); t_ends(); t_full(20, 60); t_regs(); t_starts();
  }
  printf("%d checks, %d requests, %d lines read\n%s\n", checks, events, fetched, fails || !checks ? "TB: FAIL" : "TB: PASS");
  return fails != 0;
}
