// Work for the whole Honig unit as a text stream (its commands: mg_mem.vh), with the memory tools/honig/model.c expects.
//   gen rnd <batches> <seed>                 random jobs in every mode; resets (odd seeds) or blits beside them (even)
//   gen wild <batches> <seed>                rubbish by CPU and Copper at once, with resets, then random jobs
//   gen scene <triangles> <seed> [file.ppm]  textured triangles, 640x360, registers in the order maggie.library writes them
//   gen direct <rows>                        as a program that drives the registers itself: a zooming picture, 512 x <rows>, 32 bit
//   gen speed <think>                        the speed cases; <think>: clocks the CPU needs for something else in every job
//   gen idle                                 nothing: the CPU's memory speed without the unit
//   gen batch                                many batches of a few short jobs: mode and colour change, or the texture too
#include "../../../tools/honig/model.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static mag M;
static uint8_t *old;
static int pixels, jobs;
#define BASE 0x40400000u

static void line(char c, uint32_t i) {              // byte n of memory is lane n ^ 1
    printf("%c %x ", c, BASE + i);
    for (int k = 15; k >= 0; k--) printf("%02x", M.mem[i + (k ^ 1)]);
    putchar('\n');
}
static void changed(char c) {
    for (uint32_t i = 0; i < M.bytes; i += 16) if (memcmp(M.mem + i, old + i, 16)) line(c, i);
    memcpy(old, M.mem, M.bytes);
}
static void start(uint32_t bytes) {
    M.base = BASE; M.bytes = bytes; M.mem = calloc(1, bytes); old = calloc(1, bytes);
}
static void all(void) { for (uint32_t i = 0; i < M.bytes; i += 16) line('I', i); memcpy(old, M.mem, M.bytes); }
static void wr(uint32_t a, int n, uint32_t d) {
    printf("%c %x %x\n", n == 4 ? 'L' : 'W', a, d);
    if ((a & 0xfe) == 0x5e || ((a & 0xfe) == 0x5c && n == 4)) pixels += d & 0x7ff, jobs++;
    mag_write(&M, a, d, n);
}
static void L(uint32_t a, uint32_t d) { wr(0xdff200 | a, 4, d); }
static void W(uint32_t a, uint32_t d) { wr(0xdff200 | a, 2, d & 0xffff); }
static int one_in(int n) { return mag_rnd() % n == 0; }

// ---- rnd ----
static void batch_regs(const mag *r) {
    W(0x62, r->mode); W(0x66, r->dstep); L(0x68, r->ddu); L(0x6c, r->ddv); L(0x84, r->col); L(0x50, r->tex);
    if (one_in(2)) W(0x60, r->size); else L(0x60, (uint32_t)r->size << 16 | r->mode);
}
static void span_regs(const mag *r) {
    L(0x54, r->dst); L(0x58, r->zdst); L(0x70, r->u); L(0x74, r->v); L(0x80, (uint32_t)r->light << 16 | r->dlight);
    L(0x88, r->z); L(0x8c, r->dz); L(0x78, r->du); L(0x7c, r->dv);
}
static void rnd(int batches) {
    int bad = 0, resets = mag_seed & 1;              // odd seeds: resets; even ones: blits (a reset stops the blitter too)
    start(MAG_MEM_BYTES); mag_rnd_mem(&M); all(); if (!resets) puts("Z 0 0");
    for (int b = 0; b < batches; b++) {
        mag r = M;
        mag_rnd_batch(&r, 10);
        int near = one_in(2), outside = one_in(12), reuse = b && one_in(6), high = 0, all_regs = M.tex >= BASE + MAG_Z_AREA || !b;
        if (reuse) {                                 // the picture just drawn is the texture: no wait in between
            uint32_t o = M.dst - (BASE + MAG_D_AREA);
            if (one_in(4) || o > 0x1f800) o = mag_rnd() % 0x8000;                           // somewhere in it, or just the last span
            r.tex = BASE + MAG_D_AREA + (o & ~15u); r.size = o < 0x8000 ? (r.size & 16) | (5 + mag_rnd() % 3) : 5; high = o < 0xc000 ? 0x10000 : 0;
        } else if (one_in(3) || outside) {           // the CPU looks at the picture and changes a texture
            changed('M'); printf("C 0 %x\n", bad);
            for (int i = 0; i < 200; i++) mag_put(&M, BASE + mag_rnd() % MAG_Z_AREA, mag_rnd(), 1);
            memset(M.mem + MAG_Z_AREA, one_in(2) ? 0xff : 0x80, MAG_D_AREA - MAG_Z_AREA);
            changed('I'); all_regs = 1;
        }
        if (resets && one_in(10)) {                     // a reset while pixels are under way; they go where nobody looks
            static uint8_t none[16]; mag s = M; M.mem = none; M.bytes = 0;
            puts("D 0 0"); batch_regs(&r);
            for (int j = 1 + mag_rnd() % 4; j--;) {
                int n = mag_rnd_span(&r); mag q = r;
                q.dst = 0x40600000 + (q.dst & 0xffff); q.zdst = 0x40610000 + (q.zdst & 0xffff); q.dz = 0;
                span_regs(&q); W(0x5e, n);
            }
            printf("T %x 0\nR 0 0\n", mag_rnd() % 200);
            uint8_t *mem = s.mem; M.mem = mem; M.bytes = s.bytes; bad = 0; all_regs = 1;
        }
        if (one_in(4) && !all_regs && !reuse) {              // only some of the batch's registers: the texture is the same, its cache may stay
            r.tex = M.tex; r.size = M.size; W(0x62, r.mode); W(0x66, r.dstep); L(0x84, r.col); L(0x68, r.ddu); L(0x6c, r.ddv);
            if (one_in(2)) L(0x60, (uint32_t)r.size << 16 | r.mode);
        } else batch_regs(&r);
        for (int j = 1 + mag_rnd() % 20; j--;) {
            int n = mag_rnd_span(&r), go;
            if (reuse) { r.dst = BASE + MAG_D_AREA + 0x80 + high + (r.dst & 0x7ffc); }
            else if (near) { r.dst = BASE + MAG_D_AREA + 0x100 + (r.dst & 0x3c); r.zdst = BASE + MAG_Z_AREA + 0x100 + (r.zdst & 0x3e); }
            if (outside && one_in(3)) {              // chip RAM, or the gap above the RTG card
                // a copy asks for its line only if a pixel of it is drawn: 2 = the bench does not look
                if (one_in(2)) { r.dst &= 0x1fffff; if (r.mode & (MAG_ADD | MAG_MUL)) bad = 1; else if (!bad) bad = 2; }
                else { r.zdst = 0x41000000 | (r.zdst & 0xffff); if (r.mode & MAG_ZTEST) bad = 1; }
            }
            if (one_in(3)) { r.v &= 0x07ffffff; r.dv = 0; }
            span_regs(&r);
            for (int c = 0; n > 0; n -= go, c = MAG_CONTINUE) {
                go = n < 16 || one_in(4) ? n : 16;
                if (c) { L(0x78, r.du); L(0x7c, r.dv); }
                if (one_in(4)) L(0x5c, c | go); else W(0x5e, c | go);
                r.du += (int32_t)mag_rnd() >> 14; r.dv += (int32_t)mag_rnd() >> 14;
            }
        }
        if (one_in(16)) { changed('M'); printf("C 0 %x\n", bad); W(0x64, 0); bad = 0; }
    }
    changed('M'); printf("C 0 %x\n", bad);
}

// ---- wild: words without a rule, to any address; then the unit must get idle, and a job with fresh registers must be right ----
static void wild(int batches) {
    puts("G 1 0");
    for (int i = 0; i < 40 * batches; i++) {
        uint32_t r = mag_rnd(), a = 0xdff250 + (mag_rnd() & 0x3e), d = mag_rnd();
        if (r % 9 < 4) { a = 0xdff25e; d = (d & 0xf800) | (r & 0x700 ? 1 + (d & 63) : 0x7ff); }
        else if (r % 9 == 4) { a = 0xdff250 + 4 * (d % 3); d = 0x40400000 | (d >> 8); }
        if (a & 2 || r & 0x800) printf("W %x %x\n", a, d & 0xffff); else printf("L %x %x\n", a, d);
        if (r % 13 == 0) printf("T %x 0\n", mag_rnd() % 3000);
        if (r % 211 == 0) puts("R 0 0");
    }
    puts("G 0 0\nW dff264 0");
    rnd(batches);
}

// ---- textures for the scene and the speed cases: 2^s DXT1 with all levels ----
#define TEXTURES 4
#define Z_AT 0x100000
#define D_AT 0x200000
static uint32_t tex_at(int n) { return BASE + 0x20000 * n; }
static void make_texture(uint32_t at, int s, int kind) {
    for (int l = s; l >= 5; l--) for (int y = 0; y < 1 << l; y += 4) for (int x = 0; x < 1 << l; x += 4) {
        uint32_t a = at + mag_mip_offset(s, l) + ((y >> 2 << (l - 2)) + (x >> 2)) * 8;
        double fx = x * 6.2832 / (1 << l), fy = y * 6.2832 / (1 << l);
        int r = 16 + 15 * sin(fx * 2 + kind), g = 32 + 31 * cos(fy * 3), b = 16 + 15 * sin(fx + fy * (1 + kind));
        int hi = (r | 1) << 11 | g << 5 | b, lo = (r / 3) << 11 | (g / 2) << 5 | (b / 2);
        int hole = kind == 3 && ((x >> (l - 3)) + (y >> (l - 3))) % 4 == 0;     // see-through squares
        int c0 = hole ? lo : hi, c1 = hole ? hi : lo;
        uint32_t idx = hole ? 0xffffffff : 0x1b2d4e93 * (x * 7 + y * 13 + 1);
        mag_put(&M, a, c0 & 255, 1); mag_put(&M, a + 1, c0 >> 8, 1); mag_put(&M, a + 2, c1 & 255, 1); mag_put(&M, a + 3, c1 >> 8, 1);
        mag_put(&M, a + 4, idx, 4);
    }
}
static void world(void) {
    start(0x200000 + 640 * 360 * 4);
    for (int i = 0; i < TEXTURES; i++) make_texture(tex_at(i), 8, i);
    memset(M.mem + Z_AT, 0xff, 640 * 360 * 2);
    for (int i = 0; i < 640 * 360 * 4; i += 2) mag_put(&M, BASE + D_AT + i, 0x2104 + i / 1280, 2);
}

// ---- scene: triangles with perspective, runs of 16 pixels; the setup's order as in plan/honig/STUDY.md ----
struct vtx { double x, y, z, u, v, w, l; };
static void scene(int n, const char *ppm) {
    world(); all(); puts("S 0 0");
    static const int modes[] = { MAG_ZTEST, MAG_ZTEST | MAG_BILINEAR, MAG_ZTEST | MAG_BILINEAR | MAG_CLAMP, MAG_ZTEST | MAG_NOZWRITE | MAG_ADD,
                                 MAG_ZTEST | MAG_BILINEAR, MAG_MUL, MAG_ZTEST, MAG_BILINEAR | MAG_ADD };
    int per = (n + 7) / 8;
    for (int t = 0; t < n; t++) {
        if (t % per == 0) {                                          // a batch
            int b = t / per;
            W(0x62, modes[b % 8] | MAG_16BIT); W(0x66, 2); L(0x68, 0); L(0x6c, 0);
            L(0x84, b & 1 ? 0xffffff : 0xffe0c0); L(0x50, tex_at(b % TEXTURES)); W(0x60, 8 | (b % 3 ? MAG_MIPMAP : 0));
        }
        struct vtx p[3];
        double cx = mag_rnd() % 700 - 30., cy = mag_rnd() % 400 - 20., sz = one_in(16) ? 120 : 24;
        double z = 2000 + mag_rnd() % 60000, u0 = mag_rnd() % 256 / 256., v0 = mag_rnd() % 256 / 256., m = (1 + mag_rnd() % 4) / 256. / 1.7;
        for (int i = 0; i < 3; i++) {
            double dx = (mag_rnd() % 1000 / 500. - 1) * sz, dy = (mag_rnd() % 1000 / 500. - 1) * sz;
            p[i] = (struct vtx){ cx + dx, cy + dy, z + mag_rnd() % 2000, u0 + dx * m, v0 + dy * m, 1 / (1 + mag_rnd() % 100 / 300.), 60 + mag_rnd() % 196 };
            p[i].u *= p[i].w; p[i].v *= p[i].w;
        }
        for (int i = 0; i < 2; i++) for (int j = 0; j < 2 - i; j++) if (p[j].y > p[j + 1].y) { struct vtx s = p[j]; p[j] = p[j + 1]; p[j + 1] = s; }
        double det = (p[1].x - p[0].x) * (p[2].y - p[0].y) - (p[2].x - p[0].x) * (p[1].y - p[0].y);
        if (fabs(det) < 4) continue;
        // gradients: f = f0 + (x - x0) * gx + (y - y0) * gy for z, u/w, v/w, 1/w, light
        double g[5][3];
        for (int k = 0; k < 5; k++) {
            #define F(i) (k == 0 ? p[i].z : k == 1 ? p[i].u : k == 2 ? p[i].v : k == 3 ? p[i].w : p[i].l)
            double a = F(1) - F(0), b = F(2) - F(0);
            g[k][0] = F(0);
            g[k][1] = (a * (p[2].y - p[0].y) - b * (p[1].y - p[0].y)) / det;
            g[k][2] = (b * (p[1].x - p[0].x) - a * (p[2].x - p[0].x)) / det;
        }
        #define AT(k, X, Y) (g[k][0] + ((X) - p[0].x) * g[k][1] + ((Y) - p[0].y) * g[k][2])
        #define FIX(q) ((uint32_t)(int64_t)floor((q) * 16777216.))
        W(0x82, (int)(g[4][1] * 256)); L(0x8c, (int32_t)(g[0][1] * 65536));
        for (int y = fmax(0, ceil(p[0].y)); y < p[2].y && y < 360; y++) {
            double xa = p[0].x + (p[2].x - p[0].x) * (y - p[0].y) / (p[2].y - p[0].y);
            double xb = y < p[1].y ? p[0].x + (p[1].x - p[0].x) * (y - p[0].y) / (p[1].y - p[0].y)
                                   : p[1].x + (p[2].x - p[1].x) * (y - p[1].y) / (p[2].y - p[1].y);
            int x = ceil(fmax(0, fmin(xa, xb))), e = ceil(fmin(640, fmax(xa, xb))), first = 1;
            if (e <= x) continue;
            double w = AT(3, x, y), u = AT(1, x, y) / w, v = AT(2, x, y) / w;
            L(0x54, BASE + D_AT + (y * 640 + x) * 2);
            if (M.mode & MAG_ZTEST) { L(0x58, BASE + Z_AT + (y * 640 + x) * 2); L(0x88, (uint32_t)(fmax(0, fmin(65535, AT(0, x, y))) * 65536)); }
            L(0x70, FIX(u)); L(0x74, FIX(v)); W(0x80, (int)(fmax(0, fmin(255, AT(4, x, y))) * 256));
            for (; x < e; x += 16, first = 0) {
                int len = e - x < 16 ? e - x : 16;
                double w1 = AT(3, x + len, y), u1 = AT(1, x + len, y) / w1, v1 = AT(2, x + len, y) / w1;
                L(0x78, FIX((u1 - u) / len)); L(0x7c, FIX((v1 - v) / len));
                W(0x5e, len | (first ? 0 : MAG_CONTINUE));
                u = u1; v = v1;
            }
        }
    }
    printf("E %x %x\n", pixels, jobs);
    changed('M'); puts("C 0 0");
    fprintf(stderr, "%d triangles, %d jobs, %d pixels\n", n, jobs, pixels);
    if (ppm) {
        FILE *f = fopen(ppm, "wb"); fprintf(f, "P6 640 360 255\n");
        for (int i = 0; i < 640 * 360; i++) {
            uint32_t c = mag_get(&M, BASE + D_AT + 2 * i, 2);
            fputc(c >> 8 & 0xf8, f); fputc(c >> 3 & 0xfc, f); fputc(c << 3 & 0xf8, f);
        }
        fclose(f);
    }
}

// ---- direct: everything once a picture, then for each row only target address and V, while the row before is still drawn ----
static void direct(int rows) {
    static const struct { int size; uint32_t step; int wait; } pic[] = { { 9, 0x100, 1 }, { 9, 0x7a00, 1 }, { 8, 0xc300, 1 }, { 7, 0x18000, 0 }, { 6, 0x60000, 1 } };
    world(); make_texture(BASE + 0x80000 + 128, 9, 2); memset(M.mem + Z_AT, 0, 640 * 360 * 2); all();
    for (int i = 0; i < 5; i++) {
        printf("N %x 0\nS 0 0\n", 8000 + i); pixels = jobs = 0;
        L(0x50, BASE + 0x80000 + 128 + mag_mip_offset(9, pic[i].size)); W(0x60, pic[i].size);
        L(0x70, 0); L(0x78, pic[i].step); L(0x7c, 0); W(0x80, 0x8000); L(0x84, 0x00ffffff);
        W(0x62, MAG_BILINEAR | MAG_ZTEST); W(0x66, 4); L(0x58, BASE + Z_AT); L(0x88, 0); L(0x8c, 0);
        for (int y = 0; y < rows; y++) {
            L(0x54, BASE + D_AT + y * 2560); L(0x74, y * pic[i].step);
            if (pic[i].wait) puts("D 0 0");                  // it waits for not busy; one picture without
            W(0x5e, 512);
        }
        printf("E %x %x\n", pixels, jobs);
        changed('M'); puts("C 0 0");
    }
}

// ---- speed: polygons with sides that lean a little; the texture 1:1 and turned by 14 degrees ----
static uint32_t depth = 60000;                       // nearer from case to case
static void polygon(int x0, int y0, int w, int h, int run, int think) {
    int bpp = M.mode & MAG_16BIT ? 2 : 4, z = M.mode & MAG_ZTEST;
    L(0x78, 0x10000); L(0x7c, 0x4000);
    for (int y = 0; y < h; y++) {
        int x = x0 + (y >> 2);
        if (think) printf("T %x 0\n", think);
        L(0x54, BASE + D_AT + ((y0 + y) * 640 + x) * bpp);
        if (z) { L(0x58, BASE + Z_AT + ((y0 + y) * 640 + x) * 2); L(0x88, depth << 16); }
        L(0x70, (x << 16) - (y << 14) + y0 * 0x30000); L(0x74, (y << 16) + (x << 14)); W(0x80, 0xc000 + y);
        for (int n = w, c = 0; n > 0; n -= run, c = MAG_CONTINUE) {
            if (c) { L(0x78, 0x10000 + n); L(0x7c, 0x4000 + n); }
            W(0x5e, (n < run ? n : run) | c);
        }
    }
}
static void speed(int think) {
    world(); all();
    static const struct { int w, run, h, polys; } shape[] = { { 620, 640, 12, 1 }, { 620, 16, 12, 1 }, { 8, 640, 24, 30 }, { 3, 640, 24, 40 } };
    static const int blend[] = { 0, MAG_MUL, MAG_ADD };
    for (int s = 0; s < 4; s++) for (int z = 0; z < 2; z++) for (int f = 0; f < 2; f++) for (int b = 0; b < 3; b++) {
        W(0x62, blend[b] | f * MAG_BILINEAR | z * MAG_ZTEST | MAG_16BIT); W(0x66, 2); L(0x68, 0); L(0x6c, 0); L(0x84, 0xffffff);
        L(0x50, tex_at(b)); W(0x60, 8);
        L(0x8c, 0);
        printf("N %x 0\nS 0 0\n", s * 1000 + z * 100 + f * 10 + b);
        pixels = jobs = 0; depth -= 100;
        for (int p = 0; p < shape[s].polys; p++) polygon(p * 20 % 600, 16 + (p / 30 * 40 + s * 80 + b * 24) % 300, shape[s].w, shape[s].h, shape[s].run, think);
        printf("E %x %x\n", pixels, jobs);
    }
    changed('M'); puts("C 0 0");
}
// polygons of 8 rows of 8 pixels, twice each: times the inverse of a mask, then a colour added.  0: mode and colour are written, 1: the texture too
static void batch(void) {
    world(); all();
    for (int k = 0; k < 2; k++) {
        L(0x50, tex_at(0)); W(0x60, 8); W(0x66, 2); L(0x68, 0); L(0x6c, 0);
        printf("N %x 0\nS 0 0\n", 9000 + k);
        pixels = jobs = 0;
        for (int p = 0; p < 200; p++) {
            W(0x62, (p & 1 ? MAG_ADD : MAG_MUL) | MAG_16BIT); L(0x84, p & 1 ? 0x804020 + p : 0xffffff);
            if (k) L(0x50, tex_at(p & 1));
            polygon(p / 2 * 20 % 600, 16 + p / 60 * 20 + k * 160, 8, 8, 640, 0);
        }
        printf("E %x %x\n", pixels, jobs);
    }
    changed('M'); puts("C 0 0");
}

int main(int argc, char **argv) {
    int n = argc > 2 ? atoi(argv[2]) : 0;
    if (argc > 3) mag_seed = strtoul(argv[3], 0, 0);
    if (argc < 2) return 2;
    if (!strcmp(argv[1], "rnd")) rnd(n);
    else if (!strcmp(argv[1], "wild")) wild(n);
    else if (!strcmp(argv[1], "scene")) scene(n, argc > 4 ? argv[4] : 0);
    else if (!strcmp(argv[1], "direct")) direct(n);
    else if (!strcmp(argv[1], "speed")) speed(n);
    else if (!strcmp(argv[1], "batch")) batch();
    else if (!strcmp(argv[1], "idle")) { world(); all(); W(0x5e, 0); puts("T 80000 0\nC 0 0"); }
    else return 2;
    return 0;
}
