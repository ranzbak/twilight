// maggie_regs + maggie_span against the model (tools/maggie/model.c): every pixel, the batch registers it is drawn with, b_new, status.
//   tb rnd <jobs> <seed>      hostile random register writes
//   tb file <vectors>         the writes of M01's vector file, against the pixels in it
#include "Vtb_top.h"
#include "verilated.h"
#include "../../../tools/maggie/model.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <vector>
struct Wr { uint32_t a, d; int n; };
struct Px { mag_pixel p; uint32_t tex, col; int top, mode; unsigned news; };
static std::deque<Px> want;
static std::vector<Wr> prog;
static mag M;
static unsigned news;                  // jobs so far that must have given b_new
static bool dirty = true;              // a texture register was written: the first job loads everything
static bool dirty_new = true;          // TEXTPT was
static int top_now;                    // the size of the last job
static bool from_file;
static void pixel(const mag_pixel *p, void *) {
    if (!from_file) want.push_back({*p, M.tex, M.col & 0xffffff, M.size & 15, M.mode & 0x1ff, news});
}
static uint32_t rnd() { return mag_rnd(); }

// ---- work ----
static void wr(uint32_t a, int n, uint32_t d) { prog.push_back({a, d, n}); }
static void both(uint32_t a, uint32_t d) {         // a long as one or two writes, in either order
    switch (rnd() % 4) {
        case 0: wr(a, 2, d >> 16); wr(a + 2, 2, d & 0xffff); break;
        case 1: wr(a + 2, 2, d & 0xffff); wr(a, 2, d >> 16); break;
        default: wr(a, 4, d);
    }
}
static uint32_t mip_reg(uint32_t d) { return (d & 0xfff0) | (5 + (d & 15) % 6); }        // only defined sizes
static void make(int jobs) {
    mag r; memset(&r, 0, sizeof r);
    r.base = 0x40000000;
    wr(0xdff25e, 2, 3);                            // the first job after a reset takes the texture registers, written or not
    // every register once in each size, then a job after each
    for (int i = 0; i < 48; i++) {
        uint32_t a = 0xdff250 + (i % 16) * 4, d = rnd();
        if (a == 0xdff25c) continue;
        if (a == 0xdff260) d = mip_reg(d >> 16) << 16 | (d & 0xffff);
        if (i < 16) wr(a, 4, d); else if (i < 32) wr(a, 2, d >> 16); else wr(a + 2, 2, d & 0xffff);
        wr(0xdff25e, 2, 3);
    }
    for (int j = 0; j < jobs; j++) {
        if (rnd() % 6 == 0) {
            mag_rnd_batch(&r, 10);
            if (rnd() % 2) both(0xdff260, (uint32_t)r.size << 16 | r.mode); else { wr(0xdff262, 2, r.mode); wr(0xdff260, 2, r.size); }
            if (rnd() % 2) wr(0xdff266, 2, r.dstep); else wr(0xdff264, 4, r.dstep);
            both(0xdff268, r.ddu); both(0xdff26c, r.ddv); both(0xdff284, r.col); both(0xdff250, r.tex);
        }
        int n = 0, cont = 0;
        switch (rnd() % 4) {
        case 0:                                    // a whole span
            n = mag_rnd_span(&r);
            both(0xdff254, r.dst); both(0xdff258, r.zdst); both(0xdff270, r.u); both(0xdff274, r.v); both(0xdff278, r.du); both(0xdff27c, r.dv);
            both(0xdff280, (uint32_t)r.light << 16 | r.dlight); both(0xdff288, r.z); both(0xdff28c, r.dz);
            break;
        case 1:                                    // as the library goes on: dU, dV, length
            mag_rnd_span(&r); wr(0xdff278, 4, r.du); wr(0xdff27c, 4, r.dv); cont = 0x8000; n = 16;
            break;
        default:                                   // anything, nothing at all included
            for (int i = rnd() % 5; i--;) {
                uint32_t a = 0xdff250 + (rnd() % 16) * 4, d = rnd();
                if (a == 0xdff25c) { wr(a, 2, d & 0xffff); continue; }
                if (a == 0xdff260) d = mip_reg(d >> 16) << 16 | (d & 0xffff);
                if (a == 0xdff278 || a == 0xdff27c) d = (int32_t)d >> rnd() % 32;
                both(a, d);
            }
            cont = rnd() & 0x8000; n = rnd() % 200 ? rnd() % 6 : 2047;
        }
        uint32_t len = cont | (rnd() & 0x7800) | n;
        if (rnd() % 4) wr(0xdff25e, 2, len); else wr(0xdff25c, 4, (rnd() << 16) | len);
    }
}
static int read_file(const char *name) {
    FILE *f = fopen(name, "r"); char s[256]; unsigned a, d, n; if (!f) return 0;
    while (fgets(s, sizeof s, f)) {
        mag_pixel p; unsigned u, v, l, z, za, da, sz, first;
        if (sscanf(s, "W %x %u %x", &a, &n, &d) == 3) wr(a, n, d);
        // the batch registers are not in a P line: M is stepped along and has them
        if (sscanf(s, "P %x %x %x %x %x %x %u %u", &u, &v, &l, &z, &za, &da, &sz, &first) == 8) {
            p.u = u; p.v = v; p.light = l; p.z = z; p.zaddr = za; p.daddr = da; p.size = sz; p.first = first;
            want.push_back({p, 0, 0, -1, 0, 0});
        }
    }
    fclose(f); return 1;
}

int main(int argc, char **argv) {
    if (argc < 3) return 2;
    Verilated::randReset(2);                       // registers without a reset start as anything
    Verilated::randSeed(argc > 3 ? atoi(argv[3]) : 1);
    from_file = !strcmp(argv[1], "file");
    if (argc > 3) mag_seed = strtoul(argv[3], 0, 0);
    static uint8_t mem[16];                        // the model's drawing goes nowhere
    M.mem = mem; M.base = 0x90000000; M.bytes = 16; M.pixel = pixel;
    if (from_file) { if (!read_file(argv[2]) || want.empty()) { puts("FAIL: no vectors"); return 1; } }
    else make(atoi(argv[2]));
    size_t file_left = from_file ? want.size() : 0;

    Vtb_top t; uint64_t clk = 0, pixels = 0, late = 0, held = 0, conts = 0, t0 = 0, hold[3] = {0, 0, 0};
    unsigned seen = 0, bad = 0;
    uint32_t bt[4] = {0, 0, 0, 0}; bool have = false;
    int cpu = 0, gap = 0, rdy = 0, low = 0; bool prev_busy = false, prev_we = false, was_busy = false; int start = -1, kind = 0;
    size_t pc = 0;
    auto fail = [&](const char *s) { printf("FAIL clock %llu, write %zu, pixel %llu: %s\n", (unsigned long long)clk, pc, (unsigned long long)pixels, s); bad++; };
    t.clk = 0; t.reset_n = 0; t.reg_we = 0; t.px_ready = 0; t.px_idle = t.idle = 0; t.bad_addr = 0;
    for (int i = 0; i < 4; i++) { t.clk = 1; t.eval(); t.clk = 0; t.eval(); }
    t.reset_n = 1;
    // a reset in the middle of a job leaves nothing behind but the registers
    mag_write(&M, 0xdff260, 5, 2);
    for (int n = 12; n <= 40; n += 28) {           // while it is loaded, while it runs
        for (int i = 0; i < n; i++) {
            t.reg_we = i == 0 || i == 2; t.reg_a = (i ? 0x5e : 0x60) >> 1 & 31; t.reg_d = i ? 1000 : 5; t.reg_long = 0;
            t.px_ready = 1; t.px_idle = t.idle = 1; t.eval(); t.clk = 1; t.eval(); t.clk = 0; t.eval();
        }
        t.reg_we = 0; t.reset_n = 0;
        for (int i = 0; i < 3; i++) { t.clk = 1; t.eval(); t.clk = 0; t.eval(); }
        t.reset_n = 1; t.eval();
        if (t.px_valid || t.reg_busy) fail("not stopped by a reset");
    }
    unsigned empty_for = 0; bool err = false; int late_write = 0; bool px_quiet = false, unwritten = false;
    while (!bad && empty_for < 100) {
        if (++clk % 4096 == 1) { cpu = rnd() % 4; rdy = rnd() % 4; }
        if (low == 0) late_write = rnd() % 20;
        // the pipeline behind: px_idle and idle low from the clock after a pixel until some time after the last
        t.px_idle = low <= late_write; t.idle = low == 0;
        t.px_ready = rdy == 0 || (rdy == 1 ? rnd() % 2 : rdy == 2 ? rnd() % 4 == 0 : rnd() % 32 > 0);
        t.bad_addr = err;
        t.reg_we = 0; t.reg_a = rnd(); t.reg_d = rnd(); t.reg_long = rnd() & 1;
        t.eval();
        // the CPU.  0, 3: at once; 1: decides a clock before the strobe; 2: slowly
        bool may = cpu == 1 ? !prev_busy : !t.reg_busy;
        if (gap) gap--;
        else if (pc < prog.size() && may) {
            const Wr &w = prog[pc++];
            if (t.reg_busy) late++;
            t.reg_we = 1; t.reg_a = w.a >> 1 & 31; t.reg_long = w.n == 4;
            t.reg_d = w.n == 4 ? w.d : (rnd() << 16 | w.d);
            for (int h = 0; h < w.n; h += 2) switch (w.a + h & 0xfe) { case 0x50: case 0x52: dirty_new = true; [[fallthrough]]; case 0x60: case 0x62: case 0x84: case 0x86: dirty = true; }
            if ((w.a & 0xfe) == 0x5e || ((w.a & 0xfe) == 0x5c && w.n == 4)) { start = dirty ? 2 : w.d >> 15 & 1; news += dirty_new || top_now != (M.size & 15); top_now = M.size & 15; dirty = dirty_new = false; conts += w.d >> 15 & 1; }
            mag_write(&M, w.a, w.d, w.n);
            gap = cpu == 2 ? rnd() % 40 : cpu == 3 ? rnd() % 3 : 0;
        }
        was_busy = prev_busy; prev_busy = t.reg_busy; was_busy |= prev_busy;
        t.eval();
        // status and identity: the read address is the CPU's too
        if (!t.reg_we) {
            static const struct { int a; } rd[3] = {{0x64}, {0xea}, {0xfc}};
            int i = rnd() % 3; t.reg_a = rd[i].a >> 1 & 31; t.eval();
            int exp = i == 0 ? err * 2 + t.busy : i == 1 ? 12847 : 0x0510;
            if (t.reg_q != exp) fail("status or identity");
        }
        if (!t.busy && (low || t.px_valid || prev_we || (!from_file && !want.empty() && !t.reg_we))) fail("busy is low");
        if (t.px_valid && !t.busy) fail("busy is low with a pixel");
        // b_*: only while idle
        uint32_t b[4] = {t.b_tex, t.b_top, t.b_mode, t.b_col};
        if (have && memcmp(b, bt, sizeof b) && !px_quiet) fail("a batch register changed while a pixel was in the pipeline");
        if (have && memcmp(b, bt, sizeof b)) unwritten = true;
        if (t.idle) unwritten = false;
        if (t.px_valid && unwritten && t.b_mode & 2) fail("a depth-tested batch does not wait for the writes of the last one");
        memcpy(bt, b, sizeof b); have = true;
        px_quiet = t.px_idle && !t.px_valid;
        if (t.b_new) { seen++; if (!t.idle) fail("b_new while not idle"); }
        if (t.px_valid && t.px_ready) {
            if (want.empty()) { fail("a pixel too many"); break; }
            const Px &e = want.front(); const mag_pixel &p = e.p;
            if (t.px_u != p.u || t.px_v != p.v || t.px_light != p.light || t.px_z != p.z || t.px_zaddr != p.zaddr || t.px_daddr != p.daddr ||
                t.px_size != p.size || t.px_first != p.first) {
                printf("got  u %08x v %08x l %02x z %04x za %08x da %08x size %d first %d\nwant u %08x v %08x l %02x z %04x za %08x da %08x size %d first %d\n",
                    t.px_u, t.px_v, t.px_light, t.px_z, t.px_zaddr, t.px_daddr, t.px_size, t.px_first,
                    p.u, p.v, p.light, p.z, p.zaddr, p.daddr, p.size, p.first);
                fail("pixel");
            }
            if (e.top >= 0 && (t.b_tex != e.tex || t.b_top != e.top || t.b_mode != e.mode || t.b_col != e.col)) fail("batch registers");
            if (e.top >= 0 && seen != e.news) fail("b_new missing or too many");
            want.pop_front(); pixels++;
        }
        // from the strobe that starts a job in an idle unit to the next strobe allowed: only the loading holds the CPU
        if (t0 && !t.reg_busy) {
            if (clk - t0 > hold[kind]) hold[kind] = clk - t0;
            t0 = 0;
        }
        if (start >= 0) { t0 = t.px_valid || low || was_busy ? 0 : clk; kind = start; start = -1; }
        if (t.reg_busy && t.px_valid) held++;
        // an error now and then, until the clear
        bool take = t.px_valid && t.px_ready, nw = t.b_new, clr = t.bad_clr;
        prev_we = t.reg_we;
        t.clk = 1; t.eval(); t.clk = 0; t.eval();
        if (take || nw) low = 1 + rnd() % (nw ? 300 : 30); else if (low) low--;
        static uint64_t clrs; if (clr) { clrs++; err = false; } else if (rnd() % 64 == 0) err = true;
        static uint64_t ec; if (prev_we && !t.reg_long && t.reg_a == 0x12) ec++;
        if (pc == prog.size() && !prev_we && !t.busy) { if (!empty_for++ && ec != clrs) fail("bad_clr"); } else empty_for = 0;
        if (clk > 400000000ull) fail("hangs");
    }
    if (!bad && !want.empty()) fail("pixels are missing");
    if (!bad && seen != news) fail("b_new count");
    if (!bad && from_file && pixels != file_left) fail("file not finished");
    if (bad) return 1;
    printf("ok: %zu writes, %llu pixels, %llu clocks; %u batches, %llu continued jobs, %llu writes strobed in a clock with reg_busy, "
           "%llu clocks held behind a running job; clocks from the start of a job in an idle unit to the next write: "
           "%llu, continued %llu, new texture %llu\n", prog.size(), (unsigned long long)pixels,
           (unsigned long long)clk, news, (unsigned long long)conts, (unsigned long long)late, (unsigned long long)held,
           (unsigned long long)hold[0], (unsigned long long)hold[1], (unsigned long long)hold[2]);
    return 0;
}
