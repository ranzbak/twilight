// kick.cpp - clocks, memory, milestones, watchdogs and commit trace of the Kickstart boot bench (README.md).
#include "Vtb_kick.h"
#include "Vtb_kick__Dpi.h"
#include "verilated.h"
#include <chrono>
#include <cstdarg>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

typedef uint32_t u32;
typedef uint64_t u64;
#ifndef AP080
#define AP080 0
#endif

static VerilatedContext *ctx;
static bool prog = false;                           // +dma=: a test program of sim/agnus_uae instead of a Kickstart, which has none of its milestones
static bool own = false;                            // memtest.s instead of a Kickstart
static u64 cyc = 0;                                 // clk_114 cycles since the clocks started
static double ms(u64 c) { return c / 113437.5; }    // Amiga time
static bool done = false, passed = false;

// ---- plusargs ---------------------------------------------------------------------------------------------------
static std::string arg(const char *name, const char *def) {
	std::string m = ctx->commandArgsPlusMatch((std::string(name) + "=").c_str());
	return m.empty() ? def : m.substr(strlen(name) + 2);
}
static u64 num(const char *name, u64 def) { return strtoull(arg(name, std::to_string(def).c_str()).c_str(), nullptr, 0); }

// ---- memory -----------------------------------------------------------------------------------------------------
static std::vector<uint16_t> sdram(1 << 24);        // 32 MB, the first word of a long word at the lower index
static uint8_t *ddr;                                // 256 MB, allocated as it is touched
static const u32 ROM = 0x780000 / 2, ROM_E0 = 0x700000 / 2;
static bool f_vec = false;
void sd_read(int w, svBitVecVal *l) {
	const uint16_t *p = &sdram[w & 0xFFFFF8];
	for (int i = 0; i < 4; i++) l[i] = p[2 * i] | (u32)p[2 * i + 1] << 16;
	if (f_vec && (w & 0xFFFFF8) == 0x60 / 2) l[3] ^= 0x01000000;      // planted fault: the level 3 autovector, $6C, reads wrong
}
void sd_write(int w, int d, int dqm) {
	uint16_t m = (dqm & 2 ? 0 : 0xFF00) | (dqm & 1 ? 0 : 0x00FF);
	uint16_t &x = sdram[w & 0xFFFFFF];
	x = (x & ~m) | (d & m);
}
void dd_read(int a, svBitVecVal *l) { memcpy(l, ddr + (a & 0x0FFFFFF0), 16); }
void dd_write(int a, const svBitVecVal *l, int be) {
	for (int i = 0; i < 16; i++) if (be >> i & 1) ddr[(a & 0x0FFFFFF0) + i] = ((const uint8_t *)l)[i];
}
// what the CPU would read at a (chip RAM, ROM, Zorro II RAM, the first 128 MB of DDR3 where Kickstart puts it), 0 elsewhere
static u32 peekw(u32 a) {
	if (a < 0xA00000) return sdram[(a < 0x200000 ? a : a | 0x800000) >> 1];
	if (a >= 0xF80000 && a < 0x1000000) return sdram[ROM + ((a & 0x7FFFF) >> 1)];
	if (a >> 27 == 0x48000000 >> 27) return ((uint16_t *)ddr)[(a & 0x7FFFFFF) >> 1];
	return 0;
}
static u32 peek(u32 a) { return peekw(a) << 16 | peekw(a + 2); }
static bool ram(u32 a) { return ((a >= 0x400 && a < 0xA00000) || a >> 27 == 0x48000000 >> 27) && !(a & 1); }

// ---- the commit trace -------------------------------------------------------------------------------------------
struct Rec { u64 cyc; u32 pc; uint16_t sr; uint8_t nw, vec; uint8_t wa[6]; u32 wd[6]; };
static const int RING = 1000;
static Rec ring[RING], cur;
static u64 ninstr = 0;
static u32 reg[18];                                 // D0-D7, A0-A6, USP, ISP, MSP
static uint16_t last_sr = 0x2700;
static FILE *tf = nullptr;                          // +trace: a window of commits
static u64 t_from = ~0ull, t_to = ~0ull, t_len = 0;
static int t_ms = -1;

static void print_rec(FILE *f, const Rec &r) {
	if (r.vec) fprintf(f, "-------- exception %d, pc %08x", r.vec, r.pc);
	else fprintf(f, "%08x %04x %04x", r.pc, peekw(r.pc), r.sr);
	for (int i = 0; i < r.nw; i++) if (r.wa[i] < 18) fprintf(f, " %c%d=%08x", r.wa[i] < 8 ? 'D' : 'A', r.wa[i] < 8 ? r.wa[i] : r.wa[i] > 15 ? 7 : r.wa[i] - 8, r.wd[i]);
	fprintf(f, " @%llu\n", (unsigned long long)r.cyc);
}
static void push(const Rec &r) {
	ring[ninstr++ % RING] = r;
	if (tf && cyc >= t_from && cyc < t_to) print_rec(tf, r);
}

// ---- milestones -------------------------------------------------------------------------------------------------
enum { M_RESET, M_OVL, M_EXEC, M_ATTN, M_MEM, M_VBL, M_RES, M_DISK, M_DISP, M_N };
static const char *ms_name[M_N] = {"reset vectors read, first instruction", "ROM overlay off", "ExecBase valid", "AttnFlags", "memory list",
	"vertical blank interrupt served", "resident modules up to trackdisk.device", "first disk access", "boot screen on"};
static int next_ms = 0, stop_ms = M_DISK;
static u64 ms_cyc = 0, commit_cyc = 0, w_commit, w_ms, w_total;
static u32 entry = 0, execbase = 0, alert = 0;
static u32 lastcol = 0, cop1 = 0, bplcon0 = 0, intena = 0, intreq = 0;
static int nreset = 0;

static void say(const char *fmt, ...) {
	printf("%10llu %8.2f ms pc %08x  ", (unsigned long long)cyc, ms(cyc), cur.pc);
	va_list a; va_start(a, fmt); vprintf(fmt, a); va_end(a);
	printf("\n"); fflush(stdout);
}
static void dump_ring() {
	std::string n = arg("ring", "ring.txt");
	FILE *f = fopen(n.c_str(), "w");
	if (!f) return;
	for (u64 i = ninstr > RING ? ninstr - RING : 0; i < ninstr; i++) print_rec(f, ring[i % RING]);
	fclose(f);
	printf("the last %d instructions: %s\n", (int)(ninstr > RING ? RING : ninstr), n.c_str());
}
static void fail(const char *fmt, ...) {
	if (done) return;
	done = true;
	char why[300]; va_list a; va_start(a, fmt); vsnprintf(why, sizeof why, fmt, a); va_end(a);
	for (int i = 0; i < 16; i++) printf("%c%d=%08x%c", i < 8 ? 'D' : 'A', i & 7, i < 15 ? reg[i] : reg[last_sr & 0x2000 ? 16 : 15], i % 8 == 7 ? '\n' : ' ');
	printf("SR=%04x INTENA=%04x INTREQ=%04x COLOR00=%03x COP1LC=%06x BPLCON0=%04x ExecBase=%08x\n", last_sr, intena, intreq, lastcol, cop1, bplcon0, execbase);
	dump_ring();
	printf("KICK FAIL: %s; first milestone missing: %d %s; pc %08x, cycle %llu (%.2f ms)\n", why, next_ms + 1, ms_name[next_ms], cur.pc,
	       (unsigned long long)cyc, ms(cyc));
}
static void reach(int m, const char *fmt, ...) {
	if (done || own || prog || m < next_ms) return;
	char t[300]; va_list a; va_start(a, fmt); vsnprintf(t, sizeof t, fmt, a); va_end(a);
	if (m > next_ms) { say("%s (%s) came first", ms_name[m], t); fail("milestone %d before its turn", m + 1); return; }
	say("MILESTONE %d %s: %s", m + 1, ms_name[m], t);
	if (t_ms == m + 1) { t_from = cyc; t_to = cyc + t_len; }
	next_ms++; ms_cyc = cyc;
	if (m == stop_ms) { done = passed = true; }
}

// resident modules: RomTags of the ROM, by the address of their init code
struct Res { std::string name; int pri; };
static std::vector<int> res_at(0x40000, -1);        // by ROM word
static std::vector<Res> res;
static std::string cstr(u32 a) { std::string s; for (int i = 0; i < 60; i++) { int c = peekw(a & ~1u) >> (a & 1 ? 0 : 8) & 0xFF; if (c < 32) break; s += (char)c; a++; } return s; }
static void find_residents() {
	for (u32 a = 0xF80000; a < 0xFFFFE0; a += 2) if (peekw(a) == 0x4AFC && peek(a + 2) == a) {
		u32 flags = peekw(a + 10) >> 8, init = peek(a + 22), pri = (int8_t)(peekw(a + 12) & 0xFF);
		if (flags & 0x80) init = peek(init + 12);       // RTF_AUTOINIT: {size, vectors, structure, init code}
		std::string n = cstr(peek(a + 14));
		if (init >= 0xF80000 && init < 0x1000000) { res_at[(init & 0x7FFFF) >> 1] = res.size(); res.push_back({n, (int)pri}); }
		else printf("resident %s (priority %d): no init code\n", n.c_str(), (int)pri);
	}
}

// ---- from the taps ----------------------------------------------------------------------------------------------
static u32 vbl_handler = 0;
static bool in_vbl = false;
static u64 nexc[256];

static void instr(u32 pc) {                           // an instruction completed
	commit_cyc = cyc;
	if (own) return;
	if (pc == entry && nreset++ == 0) reach(M_RESET, "SP %08x, PC %08x", peek(0xF80000), pc);
	else if (pc == entry) fail("the ROM started again");
	if (alert && pc == alert) { fail("exec's Alert(%08x)", reg[7]); return; }
	if (pc >= 0xF80000 && pc < 0x1000000) {
		int r = res_at[(pc & 0x7FFFF) >> 1];
		if (r >= 0) {
			say("resident %s (priority %d)", res[r].name.c_str(), res[r].pri);
			res_at[(pc & 0x7FFFF) >> 1] = -1;
			if (res[r].name == "trackdisk.device") reach(M_RES, "initialised from here on: the disk drivers");
		}
	}
	if (vbl_handler && pc == vbl_handler && (intreq & intena & 0x20)) in_vbl = true;
}
void kick_commit(svBit v, svBit last, int pc, svBit v2, int pc2, int sr, int we, int wa, const svBitVecVal *wd) {
	if (done) return;
	last_sr = sr;
	if (v) { cur.pc = pc; cur.sr = sr; cur.vec = 0; }
	for (int i = 0; i < 3; i++) if (we >> i & 1) {
		int r = wa >> (8 * i) & 0xFF;
		if (r < 18) reg[r] = wd[i];
		if (v2 && i == 2) break;                          // the second instruction's own
		if (cur.nw < 6) { cur.wa[cur.nw] = r; cur.wd[cur.nw++] = wd[i]; }
	}
	if (v && last) {
		cur.cyc = cyc; push(cur); cur.nw = 0; instr(pc);
		if (v2) {
			cur.pc = pc2;
			if (we & 4) { cur.wa[0] = wa >> 16 & 0xFF; cur.wd[0] = wd[2]; cur.nw = 1; }
			push(cur); cur.nw = 0; instr(pc2);
		}
	}
}
void kick_exc(int vec, int pc) {
	if (done) return;
	Rec r = {}; r.cyc = cyc; r.vec = vec & 0xFF; r.pc = pc; push(r);
	cur.nw = 0;
	if (nexc[vec & 0xFF]++ < 3 && (vec < 24 || vec > 31)) say("exception %d, stacks pc %08x", vec, pc);
	if (vec == 27) vbl_handler = peek(0x6C);            // (VBR 0: Kickstart 3.1 leaves it there)
}
static int own_phase = 0;
static bool own_halted = false;
void kick_halt(svBit h) { if (h && own_phase == 0x17) { own_halted = true; say("the CPU has halted, as it should"); } else if (h) fail(AP080 ? "the processor halted (a double bus fault, or something the AP68080 does not have yet) at or after pc" : "the processor halted (double bus fault)"); }

// ---- from the chipset -------------------------------------------------------------------------------------------
static int nframe = 0, ndisp = 0, f_bpl = 0, f_cop = 0;
void kick_ovl(svBit o) { say("ROM overlay %s", o ? "on" : "off"); if (!o) reach(M_OVL, "CIA-A PRA bit 0 low"); }
void kick_int(int ena, int req) {
	if (in_vbl && (intreq & 0x20) && !(req & 0x20)) {
		in_vbl = false;
		reach(M_VBL, "level 3 handler %08x, request acknowledged", vbl_handler);
	}
	if ((ena & 0x4000) && !(intena & 0x4000) && next_ms <= M_VBL && (ena & 0x20) && !(intena & 0x20)) say("interrupts enabled, INTENA %04x", ena);
	intena = ena; intreq = req;
}
static int prb_q = 0xFF; static bool motor0 = false;
void kick_prb(int p) {
	int fell = prb_q & ~p;
	if (fell & 0x08) motor0 = !(p & 0x80);              // the drive takes /MTR as its select falls
	static int nprb = 0;
	if ((fell & 0x88) && nprb++ < 4) say("CIA-B PRB %02x: DF0 %s, motor %s", p, p & 8 ? "off" : "selected", p & 0x80 ? "off" : "on");
	if ((fell & 1) && !(p & 8)) {
		static int nstep = 0;
		if (nstep++ < 4) say("DF0: head step %s, motor %s", p & 2 ? "out" : "in", motor0 ? "on" : "off");
		// without a disk trackdisk.device steps with the motor off, to find track 0 and look for a disk change
		reach(M_DISK, "DF0 selected, head step, motor %s", motor0 ? "on" : "off");
	}
	prb_q = p;
}
static int nide = 0;
static int nhi = 0, nhi32 = 0;
void kick_hi(int a, int wr) { if (wr == 2) nhi32++; else if (nhi++ < 8 && !own) say("the CPU %s chip RAM above 2 MB, %06x", wr ? "writes" : "reads", a); }
void kick_ide(int a) { if (nide++ == 0) reach(M_DISK, "read of Gayle's IDE task file, %06x", a); }
// memtest.s: COLOR00 is its display, and asks for resets
static int own_reset = 0, own_seen = 0, own_flushes = 0; static u64 own_at = 0;
static std::vector<int> spi;                         // SPI frames to send
static int own_end = 0; static u64 own_end_at = 0;   // the verdict: read what the program left a little later, the controller may still hold it
static bool scr_look();
static void see_start(), see();
// eagatest.c: whole pictures of the screen unit as files, shot_<number>_<i>.ppm in +shots=<folder>
static u32 pix_n = 0, pix_bad = 0, pix_got = 0; static bool pix_on = false;      // +pix=1, copper.c: every pixel between $C01 and $C00 has the colour of the note
static std::vector<uint8_t> pic_now; static int pic_w = 0, pic_n = 0, shots = 0, shot_i = 0; static bool pic_skip = true;
static bool ptr_colour(u32 rgb)                    // ... or the pointer's, half transparent: the mean of the two
{
	const u32 p = peek(0x460), b = peek(0x45C);
	return p >> 24 == 1 ? rgb == ((p & b & 0xffffff) + ((p ^ b) >> 1 & 0x7f7f7f)) : rgb == p;
}
void kick_pix(int rgb, svBit row) {
	if (row && !pic_w) pic_w = pic_n;                    // the first row's end
	pic_n++;
	if (pix_on) { pix_n++; if ((u32)rgb != peek(0x45C) && !ptr_colour(rgb) && !pix_bad++) pix_got = rgb; }
	if (shots) { pic_now.push_back(rgb >> 16); pic_now.push_back(rgb >> 8); pic_now.push_back(rgb); }
}
int kick_chip(int a) { return peekw(a); }
void kick_picture() {                                        // a new one begins
	if (shots && !pic_skip && pic_n) {
		const std::string f = arg("shots", ".") + "/shot_" + std::to_string(peek(0x458)) + "_" + std::to_string(shot_i++) + ".ppm";
		FILE *o = fopen(f.c_str(), "wb");
		if (!o) { fail("cannot write %s", f.c_str()); return; }
		const int w = pic_w ? pic_w : pic_n;
		fprintf(o, "P6\n%d %d\n255\n", w, pic_n / w); fwrite(pic_now.data(), 1, pic_now.size(), o); fclose(o);
		say("%s: %d x %d, %d pixels left over", f.c_str(), w, pic_n / w, pic_n % w);
		sdram[0x466 / 2] = --shots;                          // the program waits for it
	}
	pic_skip = false; pic_now.clear(); pic_n = pic_w = 0;
}
void kick_screen(int cur, svBit on) { if (own) say("screen: %s, size %d", on ? "the screen unit's" : "the chipset's", cur); }
static void own_color(int d) {
	if ((d == 0x0F0 || d == 0xF00) && !own_end) { own_end = d; own_end_at = cyc + 3000; }
	else if (d >> 8 == 0xA) { own_reset = d & 0xFF; own_at = cyc + 500 + rand() % 3000; }
	else if (d == 0xB00) scr_look();
	else if (d >> 8 == 0xC && !arg("shots", "").empty()) { shots = d & 0xFF; shot_i = 0; pic_skip = true; }      // eagatest.c; earegs.c has two of these colours for itself
	else if (d == 0xC01) { see_start(); pix_on = num("pix", 0); pix_n = pix_bad = 0; }
	else if (d == 0xC00) {
		see();
		if (pix_on) { say("%d pixels, %d not %06x", pix_n, pix_bad, peek(0x45C)); if (pix_n < 1000 || pix_bad) fail("test %02x: a colour, %06x and not %06x", peek(0x400), pix_got, peek(0x45C)); }
		pix_on = false;
	}
	else if (!own_end) { say("test %02x", d); if (d > 0x10) { if (d != own_phase) own_seen += d < 0x19; own_phase = d; } }
}
// eaga.c: the picture in the note must be in DDR3 (1), or next to nothing of it (2; a store or two may have gone past the cache), 256 clocks after the last change of the screen's registers
static int scr_done = 0; static u64 scr_at = 0;
static bool scr_look() {
	const u32 a = peek(0x444), n = peek(0x448), seed = peek(0x44C), must = peek(0x450), first = peek(0x454);
	if (peek(0x440) == (u32)scr_done) return true;       // no new note
	scr_done++;
	u32 old = 0;
	for (u32 i = 0; i < n; i++) {
		const u32 want = seed + 4 * i * 0x10001 + (i ? 0 : first), got = peek(a + 4 * i);
		old += got != want && !(i == 0 && (must & 0x100) && got == want + 1);
	}
	say("picture %d at %08x: %d of %d long words are not in DDR3", scr_done, a, old, n);
	if ((must & 3) == 1 ? old != 0 : old < n - n / 8) { fail("test %02x, picture %d: %s", peek(0x400), scr_done, (must & 3) == 1 ? "not in DDR3 as drawn" : "pushed for nothing"); return false; }
	return true;
}
void kick_scr() { scr_at = cyc + (peek(0x450) & 0x200 ? 60000 : 256); }       // (0x200: 0.53 ms, less than from the start of the blank to where EAGA takes the address)
// earegs.c: between COLOR00 = $C01 and $C00 every line of a picture must hold the note's long word (0: no picture), the pointer be of its colour and where it says
static u32 vid_n, vid_bad, vid_at, vid_got, ptr_n, ptr_rgb, ptr_row, ptr_clk; static bool ptr_two;
static void see_start() { vid_n = vid_bad = ptr_n = 0; ptr_two = false; ptr_row = ptr_clk = ~0u; }
void kick_vid(int a) {
	const u32 *l = (const u32 *)(ddr + (a & 0x0FFFFFF0)), w = peek(0x458);
	vid_n++;
	for (int i = 0; i < 4; i++) if ((l[i] << 16 | l[i] >> 16) != w && !vid_bad++) { vid_at = a; vid_got = l[i] << 16 | l[i] >> 16; }
}
void kick_ptr(int row, int clock, int rgb) {
	if (ptr_n++ && (u32)rgb != ptr_rgb) ptr_two = true;
	ptr_rgb = rgb;
	if ((u32)row < ptr_row) ptr_row = row;
	if ((u32)clock < ptr_clk) ptr_clk = clock;
}
static void see() {
	const u32 w = peek(0x458), c = peek(0x460), row = peek(0x464), clk = peek(0x468) + 1;
	say("picture %08x: %d lines read; pointer: %d clocks, %06x, row %d, clock %d", w, vid_n, ptr_n, ptr_n ? ptr_rgb : 0, (int)ptr_row, (int)ptr_clk);
	if (vid_bad) fail("test %02x: %d long words of %d lines are not %08x, the first %08x at %08x of the DDR3", peek(0x400), vid_bad, vid_n, w, vid_got, vid_at);
	else if (!vid_n != !w) fail("test %02x: %s", peek(0x400), w ? "no picture" : "a picture that nobody asked for");
	else if (c == ~0u ? ptr_n != 0 : !ptr_n || ptr_two || ptr_rgb != c || ptr_row != row || ptr_clk != clk) fail("test %02x: the pointer", peek(0x400));
}
static int own_fmode = 0;
static void own_verdict(int d) {
	static const char *mode[] = {"caches off", "write-through", "copyback", "data not cached"};
	if (d == 0x0F0 && num("fmode", 0) && own_fmode != (int)num("fmode", 0)) { fail("FMODE holds %04x", own_fmode); return; }
	if (d == 0x0F0 && nhi32 < num("minhi", 0)) { fail("%d long words written above 2 MB in one cycle, not %d", nhi32, (int)num("minhi", 0)); return; }
	if (d == 0x0F0) {
		const bool resets = (num("param", 7) & 4) && arg("shots", "").empty();       // (eagatest.c's param is another)
		char t[600]; int l = 0; const u32 n = peek(0x428), want = num("boards", 0);
		for (u32 i = 0; i < n && i < 12; i++) l += snprintf(t + l, sizeof t - l, " %08x+%x", peek(0x480 + 16 * i), peek(0x484 + 16 * i));
		say("%d memories:%s", n, t);
		if (nhi32) say("%d long words written above 2 MB in one cycle", nhi32);
		if (want && n != want) { fail("%d memories, not %d", n, want); return; }
		if (resets && own_seen != 8) { fail("%d resets, not 8", own_seen); return; }
		if (AP080 && resets && !own_halted) { fail("the CPU did not halt before reset 17"); return; }
	if (AP080 && resets && own_flushes != 6) { fail("%d resets waited for the dirty lines, not 6", own_flushes); return; }
		if (num("pictures", 0) != (u64)scr_done) { fail("%d pictures looked at", scr_done); return; }
		done = passed = true;
	}
	else fail("test %02x, %s, at %08x: expected %08x, read %08x", peek(0x400), mode[peek(0x404) & 3], peek(0x410), peek(0x408), peek(0x40C));
}
void kick_flush(int n, svBit acked, svBit hurry) {
	say("the CPU's reset waited %d clocks (%.3f ms)%s%s", n, ms(n), acked ? "" : ", NO ANSWER", hurry ? ", chip bus cycles ended by force" : "");
	own_flushes++;
	if (own && !acked && !num("noack", 0)) fail("the core did not answer rst_req");
}
void kick_reg(int r, int d) {
	if (r == 0x1FC) { own_fmode = d; return; }
	if (own) { if (r == 0x180 && !done) own_color(d); return; }
	if (r == 0x180 && (u32)d != lastcol) { lastcol = d; if (next_ms <= M_EXEC && !prog) say("COLOR00 = %03x", d); }
	if (r == 0x080) cop1 = (cop1 & 0xFFFF) | d << 16;
	if (r == 0x082) cop1 = (cop1 & 0xFF0000) | (d & 0xFFFE);
	if (r == 0x100) bplcon0 = d;
}
void kick_frame(int bpl, int cop, int dmacon) {
	nframe++; f_bpl = bpl; f_cop = cop;
	if (bpl > 1000 && cop > 10 && (dmacon & 0x380) == 0x380) {
		if (ndisp++ == 1) reach(M_DISP, "copper list %06x (%d copper, %d bitplane DMA cycles a frame), BPLCON0 %04x", cop1, cop, bpl, bplcon0);
	} else ndisp = 0;
}

// the configuration bytes the firmware sends (fw/ctrl/osd.h), then the release of the CPU
int kick_cfg(int i) {
	static const int fast = num("fast", 0), turbo = num("turbo", 0), ide = num("ide", 1);
	static const int slow = num("slow", 0), mem = 0x2400 | num("chipmem", 3) | slow << 2 | fast << 4, mem8 = 0x1000002 | mem << 8;    // mem8: with 8 MB of chip RAM
	const int f[] = {0x0400 | (int)num("chip", 0x18), 0x1403 | turbo << 2, num("chip8m", 0) == 1 ? mem8 : mem, 0x4400, 0x5400 | ide, 0x0800};
	if (own && i >= 6) {
		if (spi.size() == 2 && num("chip8m", 0) == 2) { static bool sent; if (!sent) { sent = true; say("with 8 MB of chip RAM from this reset on"); return mem8; } }
		if (spi.empty()) return -2;
		const int x = spi.front(); spi.erase(spi.begin());
		return x;
	}
	return i < 6 ? f[i] : -1;
}

// ---- exec's structures, looked at now and then ------------------------------------------------------------------
static void look() {
	if (next_ms == M_EXEC) {
		u32 b = peek(4);
		if (!ram(b) || peek(b + 0x26) != ~b) return;
		uint16_t s = 0;
		for (u32 a = b + 0x22; a <= b + 0x52; a += 2) s += peekw(a);
		if (s != 0xFFFF) return;
		execbase = b;
		reach(M_EXEC, "%08x, checksum good, version %d.%d", b, peekw(b + 0x14), peekw(b + 0x22));
	}
	if (next_ms == M_ATTN) {
		u32 f = peekw(execbase + 0x128);
		const u32 want = AP080 ? num("attn", 0x4F) : 0x4F;  // 68010, 020, 030, 040, the 040's FPU
		if (!f) return;
		if ((f & 0xFF) == want || (f & want) == want) reach(M_ATTN, "%04x", f);
	}
	if (next_ms == M_MEM) {
		u32 n = peek(execbase + 0x142);
		if (!ram(n) || !peek(n)) return;
		char t[200]; int l = 0;
		for (int i = 0; ram(n) && peek(n) && i < 4; i++, n = peek(n))
			l += snprintf(t + l, sizeof t - l, "%s%08x-%08x attributes %04x", i ? ", " : "", peek(n + 20), peek(n + 24), peekw(n + 14));
		reach(M_MEM, "%s", t);
	}
	if (execbase && !alert && next_ms > M_EXEC && peekw(execbase - 108) == 0x4EF9) alert = peek(execbase - 106);
}

int main(int argc, char **argv) {
	ctx = new VerilatedContext;
	ctx->commandArgs(argc, argv);
	const char *thr = getenv("KICK_THREADS");
	if (thr) ctx->threads(atoi(thr));
	ddr = (uint8_t *)calloc(1, 256 << 20);
	std::string rom = arg("rom", "");
	FILE *f = fopen(rom.c_str(), "rb");
	std::vector<uint8_t> b(0x80001);
	size_t n = f ? fread(b.data(), 1, b.size(), f) : 0;
	if (n != 0x80000) { printf("KICK FAIL: +rom=%s: not a 512 KB ROM image\n", rom.c_str()); return 2; }
	fclose(f);
	for (u32 i = 0; i < 0x40000; i++) sdram[ROM + i] = sdram[ROM_E0 + i] = b[2 * i] << 8 | b[2 * i + 1];
	entry = peek(0xF80004);
	find_residents();
	w_commit = num("w_commit", 60) * 113437; w_ms = num("w_ms", 1500) * 113437; w_total = num("w_total", 12000) * 113437;
	stop_ms = num("stop", M_DISK + 1) - 1;
	std::string tn = arg("trace", "");
	if (!tn.empty() && !(tf = fopen(tn.c_str(), "w"))) { perror(tn.c_str()); return 2; }
	t_from = num("from", 0); t_to = num("to", ~0ull); t_ms = num("fromms", 0); t_len = num("len", 1000000);
	if (t_ms) t_from = t_to = ~0ull;
	// planted faults, each from a milestone on
	std::string fault = arg("fault", "");
	const int f_at = num("fault_at", 0);
	if (fault == "rom") { u32 w = num("fault_word", 0x20000); sdram[ROM + w] ^= 0x0100; printf("planted fault: ROM word %05x\n", w); }

	own = num("own", 0) != 0; prog = !arg("dma", "").empty();
	srand(num("seed", 1));
	if (prog) {                                           // loader.s copies its program to $70000; 80 ms less when it is there
		const u32 n = (peek(0xF80FFC) + 1) / 2;
		for (u32 i = 0; i < n; i++) sdram[0x38000 + i] = sdram[ROM + 0x800 + i];
		sdram[ROM + 0x7FE] = sdram[ROM + 0x7FF] = 0;
	}
	if (own) { sdram[ROM + 4] = 0; sdram[ROM + 5] = num("param", 7); }     // PARAM of memtest.s

	Vtb_kick *t = new Vtb_kick(ctx);
	t->own = own; t->r_kbd = t->r_hard = 0;
	auto t0 = std::chrono::steady_clock::now(), tl = t0;
	u64 cl = 0; const u64 maxcyc = num("cycles", ~0ull), beat = num("beat", 60);
	t->locked = 0; t->f_dtack = 0; t->f_vbl = 0;
	while (!done && !ctx->gotFinish()) {
		t->clk_114 = 1;
		if (AP080 || !(cyc & 1)) t->clk_cpu = 1; else t->clk_cpu = 0;
		if ((cyc & 3) == 0) t->clk_28 = 1; else if ((cyc & 3) == 2) t->clk_28 = 0;
		t->eval();
		t->clk_114 = 0;
		if (AP080) t->clk_cpu = 0;
		t->eval();
		cyc++;
		if (scr_at && cyc >= scr_at) { scr_at = 0; scr_look(); }
		if (own_end && cyc >= own_end_at) own_verdict(own_end);
		if (own_reset && cyc >= own_at) {
			const u64 n = cyc - own_at;
			static const char *what[] = {"", "Ctrl-Amiga-Amiga", "OSD reset", "the firmware halts the chip bus and holds the CPU, then resets", "hard reset"};
			if (n == 0) say("%s", what[own_reset]);
			if (own_reset == 1) { t->r_kbd = n < 200; if (n > 200) own_reset = 0; }
			else if (own_reset == 4) { t->r_hard = n < 2000; if (n > 2000) own_reset = 0; }
			else { spi = own_reset == 2 ? std::vector<int>{0x0801, 0x0800} : std::vector<int>(40, 0x0806); if (own_reset == 3) { spi.push_back(0x0803); spi.push_back(0x0800); } own_reset = 0; }
		}
		if (cyc == 64) t->locked = 1;
		if ((cyc & 1023) == 0) {
			if (!own) look();
			if (next_ms >= f_at) { t->f_dtack = fault == "dtack"; t->f_vbl = fault == "vbl"; f_vec = fault == "vec"; }
			if ((next_ms > 0 || own) && cyc - commit_cyc > w_commit) fail("no instruction completed for %.0f ms", ms(cyc - commit_cyc));
			if (!own && !prog && cyc - ms_cyc > w_ms) fail("no milestone for %.0f ms", ms(cyc - ms_cyc));
			if (cyc > w_total) fail("time limit");
			if (cyc >= maxcyc) { dump_ring(); printf("stopped at +cycles\n"); break; }
			auto now = std::chrono::steady_clock::now();
			double s = std::chrono::duration<double>(now - tl).count();
			if (s >= beat) {
				say("... %.0f kHz, %llu instructions, %d frames, the last with %d copper and %d bitplane DMA cycles", (cyc - cl) / s / 1000,
				    (unsigned long long)ninstr, nframe, f_cop, f_bpl);
				tl = now; cl = cyc;
			}
		}
	}
	double s = std::chrono::duration<double>(std::chrono::steady_clock::now() - t0).count();
	t->final();                                   // (the counts of the final blocks)
	if (!passed && !done) printf("KICK FAIL: the simulation stopped at %.2f ms\n", ms(cyc));
	if (passed && own) printf("KICK PASS: memtest\n");
	else if (passed) printf("KICK PASS: every milestone, the last one %s\n", ms_name[stop_ms]);
	if (tf) fclose(tf);
	if (ctx->commandArgsPlusMatch("ring=")[0] && passed) dump_ring();
	printf("%llu clk_114 cycles (%.1f ms of Amiga time), %llu instructions, %.0f s, %.0f kHz\n", (unsigned long long)cyc, ms(cyc),
	       (unsigned long long)ninstr, s, cyc / s / 1000);
	fflush(stdout);
	return passed ? 0 : 1;
}
