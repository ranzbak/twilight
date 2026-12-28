// maggie_draw against tools/maggie/model.c: random batches, random waits on every port, memory compared after each batch.
//   tb <batches> <seed> [speed]      speed: no random work but clocks per pixel for some spans, memory without waits
#include "Vtb_top.h"
#include "verilated.h"
#include "../../../tools/maggie/model.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <vector>

static Vtb_top *t;
static mag M;                                   // the model and its memory
static std::vector<uint8_t> hw;                 // the unit's memory
static uint64_t now;
static uint32_t rs;                             // the bench's own dice: the work does not depend on the waits
static uint32_t rnd() { rs ^= rs << 13; rs ^= rs >> 17; rs ^= rs << 5; return rs; }
static std::vector<mag_pixel> px;
static void on_pixel(const mag_pixel *p, void *) { px.push_back(*p); }

struct line { uint32_t w[4]; uint64_t at; };
static std::deque<line> resp[3];
static uint64_t last_resp[3], reads[3], writes[3];
static int p_accept = 2, latency = 40;          // 1 in p_accept clocks takes a request; answers up to latency clocks later
static struct { bool v; uint32_t a; uint16_t wr; uint32_t d[4]; } held[3];

[[noreturn]] static void die(const char *s) { printf("FAIL clock %lu: %s\n", (unsigned long)now, s); exit(1); }

static void clock1() {
    t->req_accept = 0; t->resp_valid = 0;
    for (int c = 0; c < 3; c++) if (!resp[c].empty() && resp[c].front().at <= now && now >= last_resp[c] + 2) {
        uint32_t *r = c == 0 ? &t->rd0[0] : c == 1 ? &t->rd1[0] : &t->rd2[0];
        memcpy(r, resp[c].front().w, 16); resp[c].pop_front();
        t->resp_valid |= 1 << c; last_resp[c] = now;
    } else {
        uint32_t *r = c == 0 ? &t->rd0[0] : c == 1 ? &t->rd1[0] : &t->rd2[0];
        for (int k = 0; k < 4; k++) r[k] = rnd();
    }
    t->eval();
    for (int c = 0; c < 3; c++) {
        bool v = t->req_valid >> c & 1;
        uint16_t wr = c == 0 ? t->wr0 : c == 1 ? t->wr1 : t->wr2;
        uint32_t a = c == 0 ? t->addr0 : c == 1 ? t->addr1 : t->addr2;
        const uint32_t *d = c == 0 ? &t->wd0[0] : c == 1 ? &t->wd1[0] : &t->wd2[0];
        if (held[c].v && (!v || a != held[c].a || wr != held[c].wr || (wr && memcmp(d, held[c].d, 16)))) die("a request changed before it was accepted");
        bool acc = v && (p_accept == 1 || rnd() % p_accept == 0);
        held[c].v = v && !acc; held[c].a = a; held[c].wr = wr; memcpy(held[c].d, d, 16);
        if (!acc) continue;
        t->req_accept |= 1 << c;
        uint32_t o = a - M.base;
        if (a & 15 || o >= M.bytes) die("address outside the test's memory");
        if (wr) {                               // byte p of the line is lane p ^ 1
            if (c == 0) die("texture write");
            writes[c]++;
            for (int p = 0; p < 16; p++) if (wr >> (p ^ 1) & 1) hw[o + p] = d[(p ^ 1) >> 2] >> 8 * ((p ^ 1) & 3);
        } else {
            reads[c]++;
            line l{}; l.at = now + 4 + rnd() % latency;
            for (int p = 0; p < 16; p++) l.w[(p ^ 1) >> 2] |= (uint32_t)hw[o + p] << 8 * ((p ^ 1) & 3);
            resp[c].push_back(l);
        }
    }
    t->eval();
    t->clk = 1; t->eval(); t->clk = 0; t->eval(); now++;
}

static void wait_idle() { for (int n = 0; !t->idle; n++) { if (n > 20000) die("does not become idle"); clock1(); } }

static void batch_regs() {
    wait_idle();
    t->b_tex = M.tex; t->b_top = M.size & 15; t->b_mode = M.mode; t->b_col = M.col & 0xffffff; t->b_new = 1;
    clock1(); t->b_new = 0;
}
static void send(int gap) {                     // the pixels the model has listed
    for (size_t i = 0, idle = 0; i < px.size();) {
        t->px_valid = !gap || rnd() % gap != 0;
        const mag_pixel &p = px[i];
        if (t->px_valid) {
            t->px_first = p.first; t->px_u = p.u; t->px_v = p.v; t->px_size = p.size; t->px_light = p.light;
            t->px_z = p.z; t->px_daddr = p.daddr; t->px_zaddr = p.zaddr;
        } else { t->px_u = rnd(); t->px_zaddr = rnd(); t->px_daddr = rnd(); t->px_first = rnd() & 1; }
        t->eval();
        bool taken = t->px_valid && t->px_ready;
        clock1();
        if (taken) i++, idle = 0; else if (++idle > 20000) die("a pixel is not taken");
    }
    t->px_valid = 0; px.clear();
}
static void compare(int batch) {
    wait_idle();
    if (!memcmp(hw.data(), M.mem, M.bytes)) return;
    int n = 0;
    for (uint32_t i = 0; i < M.bytes; i += 2) if (memcmp(&hw[i], M.mem + i, 2) && n++ < 6)
        printf("  %s %06x: unit %02x%02x, model %02x%02x\n", i < MAG_Z_AREA ? "texture" : i < MAG_D_AREA ? "depth" : "target", i,
               hw[i], hw[i + 1], M.mem[i], M.mem[i + 1]);
    printf("batch %d, mode %03x, size %02x, dstep %d: %d words differ\n", batch, M.mode, M.size, M.dstep, n);
    die("wrong pixels");
}

static void lod_test() {
    for (int i = 0; i < 200000; i++) {
        uint32_t d[2];
        for (uint32_t &x : d) { int k = rnd() % 32; x = 1u << k; if (rnd() & 1) x += rnd() & (x - 1); if (rnd() % 4 == 0) x--; if (rnd() & 1) x = -x; }
        t->lod_du = d[0]; t->lod_dv = d[1]; t->lod_size = 5 + rnd() % 6; t->lod_mip = rnd() % 4 != 0;
        for (int k = 0; k < 2; k++) { t->clk = 1; t->eval(); t->clk = 0; t->eval(); }
        if (t->lod_level != mag_level(d[0], d[1], t->lod_size, t->lod_mip && MIP)) {
            printf("dU %08x dV %08x size %d: level %d, model %d\n", d[0], d[1], t->lod_size, t->lod_level, mag_level(d[0], d[1], t->lod_size, t->lod_mip));
            die("mip level");
        }
    }
}

static void limit_mode() {                      // what this build has
    if (!BILINEAR) M.mode &= ~MAG_BILINEAR;
    if (!BLEND) M.mode &= ~(MAG_ADD | MAG_MUL);
    if (!MIP) M.size &= ~MAG_MIPMAP;
}

static void speed() {
    p_accept = 1; latency = 1;
    static const struct { const char *name; int mode, len; uint32_t du, dv; } c[] = {
        { "point, 16 bit, no depth, 1:1",       MAG_16BIT, 640, 1 << 16, 0 },
        { "point, 16 bit, depth, 1:1",          MAG_16BIT | MAG_ZTEST, 640, 1 << 16, 0 },
        { "point, 32 bit, depth, 1:1",          MAG_ZTEST, 640, 1 << 16, 0 },
        { "bilinear, 16 bit, depth, 1:1",       MAG_16BIT | MAG_ZTEST | MAG_BILINEAR, 640, 1 << 16, 0 },
        { "bilinear, 16 bit, depth, slanted",   MAG_16BIT | MAG_ZTEST | MAG_BILINEAR, 640, 50000, 40000 },
        { "bilinear, add, 16 bit, depth, 1:4",  MAG_16BIT | MAG_ZTEST | MAG_BILINEAR | MAG_ADD, 640, 1 << 14, 1 << 12 },
        { "point, 16 bit, depth, spans of 13",  MAG_16BIT | MAG_ZTEST, 13, 1 << 16, 0 } };
    for (auto &k : c) {
        M.mode = k.mode; M.size = 8; M.dstep = k.mode & MAG_16BIT ? 2 : 4; M.tex = M.base; M.ddu = M.ddv = 0; M.col = 0xffffff;
        limit_mode();
        memset(M.mem + MAG_Z_AREA, 0xff, MAG_D_AREA - MAG_Z_AREA); memcpy(hw.data(), M.mem, M.bytes);
        batch_regs(); wait_idle();
        int total = 0;
        memset(reads, 0, sizeof reads); memset(writes, 0, sizeof writes);
        for (int j = 0; total < 3000; j++) {
            M.du = k.du; M.dv = k.dv; M.u = 1234 + (j << 18); M.v = 0x208000 + (j << 16); M.light = 0xff00; M.dlight = 0; M.z = 0; M.dz = 0;
            M.dst = M.base + MAG_D_AREA + j * 1280 % 0x1f000; M.zdst = M.base + MAG_Z_AREA + j * 1280 % 0xf000;
            mag_write(&M, 0xdff25e, k.len, 2); total += k.len;
        }
        uint64_t s = now; send(0); uint64_t e = now; compare(0);
        printf("%-36s %.2f clocks a pixel, lines: texture %lu, depth %lu + %lu, target %lu + %lu, %d pixels\n", k.name, double(e - s) / total,
               (unsigned long)reads[0], (unsigned long)reads[1], (unsigned long)writes[1], (unsigned long)reads[2], (unsigned long)writes[2], total);
    }
}

int main(int argc, char **argv) {
    int batches = argc > 1 ? atoi(argv[1]) : 200;
    mag_seed = argc > 2 ? strtoul(argv[2], 0, 0) : 1;
    rs = mag_seed * 7919 + 1;
    t = new Vtb_top;
    M.base = 0x40000000; M.bytes = MAG_MEM_BYTES; M.mem = (uint8_t *)malloc(M.bytes); M.pixel = on_pixel;
    mag_rnd_mem(&M); hw.assign(M.mem, M.mem + M.bytes);
    t->reset_n = 0; for (int i = 0; i < 4; i++) clock1();
    t->reset_n = 1; for (int i = 0; i < 4; i++) clock1();
    if (argc > 3) { speed(); return 0; }
    lod_test();
    uint64_t pixels = 0; int by[4] = {0};
    for (int b = 0; b < batches; b++) {
        static const int pa[] = { 1, 2, 5, 12 }, la[] = { 1, 20, 60, 200 };
        p_accept = pa[rnd() % 4]; latency = la[rnd() % 4];
        mag_rnd_batch(&M, 10); limit_mode();
        by[M.mode >> 6 & 3]++;
        wait_idle();
        if (mag_rnd() % 4 == 0) {               // the CPU has changed the texture and the depth buffer meanwhile
            for (int i = 0; i < 2000; i++) mag_put(&M, M.tex + mag_rnd() % 0x4000 % (MAG_Z_AREA - (M.tex - M.base)), mag_rnd(), 1);
            memset(M.mem + MAG_Z_AREA, mag_rnd() % 2 ? 0xff : 0x80, MAG_D_AREA - MAG_Z_AREA);
            memcpy(hw.data(), M.mem, M.bytes);
        }
        batch_regs();
        // all spans in a small piece of memory in every second batch: the same lines again and again
        bool near = mag_rnd() & 1; uint32_t span = near ? 0x3f : 0xffff; int gap = rnd() % 3 ? 0 : 2 + rnd() % 8;
        for (int j = 1 + mag_rnd() % 40; j--;) {
            int n = mag_rnd_span(&M), go;
            if (near) { M.dst = M.base + MAG_D_AREA + 0x100 + ((M.dst - M.base - MAG_D_AREA) & span); M.zdst = M.base + MAG_Z_AREA + 0x100 + ((M.zdst - M.base) & span); }
            if (mag_rnd() % 3 == 0) M.v &= 0x07ffffff, M.dv = 0;
            if (mag_rnd() % 4 == 0) M.z = mag_get(&M, M.zdst + 2 * (mag_rnd() % n), 2) << 16, M.dz = 0;     // equal depth
            for (int cont = 0; n > 0; n -= go, cont = MAG_CONTINUE) {
                go = n < 16 || mag_rnd() % 4 == 0 ? n : 16;
                pixels += go;
                mag_write(&M, 0xdff25e, cont | go, 2);
                M.du += (int32_t)mag_rnd() >> 14; M.dv += (int32_t)mag_rnd() >> 14;
                if (mag_rnd() % 8 == 0) {       // the CPU is late
                    send(gap);
                    for (int i = rnd() % 60; i--;) clock1();
                }
            }
            if (mag_rnd() % 16 == 0) {          // the CPU looks at the picture, and clears the depth buffer
                send(gap); compare(b);
                if (mag_rnd() & 1) { memset(M.mem + MAG_Z_AREA, 0xc0, MAG_D_AREA - MAG_Z_AREA); memcpy(hw.data(), M.mem, M.bytes); }
            }
        }
        send(gap); compare(b);
        if (mag_rnd() % 32 == 0) {              // a reset between two batches
            t->reset_n = 0; clock1(); clock1(); t->reset_n = 1; clock1(); clock1();
        }
    }
    printf("ok: %d batches (copy %d, add %d, multiply %d), %lu pixels, %lu clocks; lines read %lu %lu %lu, written %lu %lu\n", batches,
           by[0], by[1], by[2] + by[3], (unsigned long)pixels, (unsigned long)now, (unsigned long)reads[0], (unsigned long)reads[1],
           (unsigned long)reads[2], (unsigned long)writes[1], (unsigned long)writes[2]);
    return 0;
}
