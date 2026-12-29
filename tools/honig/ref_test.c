// The model against the span function of Apollo's maggie.library 0.5.3 (its source is not in this repository): ref_test.sh.
// Both draw the same random spans in the same memory; every target pixel, depth value and end value must be equal.
#include "maggie_softspan.c"      // the library's: SoftPixels()
#include "maggie_dxt1.c"          // the library's: DeCompressDXT1(), which makes the texels SoftPixels() reads
#include "model.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static mag M;
static MaggieBase *lib;
static uint8_t *rgba;                           // the texture chain as the library unpacks it
static uint32_t rgba_tex; static int rgba_size;

static void unpack(void) {                      // only when the texture changes
    int top = M.size & 15;
    if (rgba_tex != M.tex || rgba_size != top) {
        uint8_t *d = rgba;
        const uint8_t *t = M.mem + (M.tex - M.base);   // the levels follow each other, largest first
        for (int s = top; s >= 5; s--) {
            // the library reads a block as big-endian words; this machine is little endian
            static uint8_t be[1 << 19];
            for (int i = 0; i < 1 << (2 * s - 1); i++) be[i] = t[i & 4 ? i ^ 3 : i ^ 1];
            DeCompressDXT1(d, be, 1 << s, 1 << s, lib);
            lib->soft.mip[top - s] = d;
            d += 4u << (2 * s);
            t += 1 << (2 * s - 1);
        }
        rgba_tex = M.tex; rgba_size = top;
    }
    lib->soft.texSize = top;
    lib->soft.clamp = !!(M.mode & MAG_CLAMP);
    lib->soft.lightRGBA = M.col;
    lib->soft.mipMax = M.size & MAG_MIPMAP ? top - 5 : 0;
}

int main(int argc, char **argv) {
    long spans = argc > 1 ? atol(argv[1]) : 200000, pixels = 0, bad = 0;
    long mode_n[16] = {0}, level_n[11] = {0};
    if (argc > 2) mag_seed = strtoul(argv[2], 0, 0);
    M.base = 0x40000000; M.bytes = MAG_MEM_BYTES;
    M.mem = malloc(M.bytes); rgba = malloc(6 << 20); lib = calloc(1, sizeof *lib);
    mag_rnd_mem(&M);
    static uint32_t dst[2048 + 1]; static uint16_t zb[2048 + 1];
    for (long s = 0; s < spans && bad < 10; s++) {
        if (s % 64 == 0) {
            mag_rnd_batch(&M, 10);
            M.mode &= ~(MAG_BILINEAR | MAG_ADD | MAG_MUL);          // what the library's function does not have
            M.ddu = M.ddv = 0;
            unpack();
        }
        int n = mag_rnd_span(&M), row = -1, b16 = !!(M.mode & MAG_16BIT), bpp = b16 ? 2 : 4;
        int z = !(M.mode & MAG_ZTEST) ? 0 : M.mode & MAG_NOZWRITE ? 2 : 1;
        for (int i = 0; i <= n; i++) {                              // the span's memory in this machine's byte order
            zb[i] = mag_get(&M, M.zdst + 2 * i, 2);
            if (b16) ((uint16_t *)dst)[i] = mag_get(&M, M.dst + 2 * i, 2); else dst[i] = mag_get(&M, M.dst + 4 * i, 4);
        }
        SoftRun r = { (UBYTE *)dst, zb, M.u, M.v, 0, 0, M.z, M.dz, M.light, M.dlight };
        uint32_t d0 = M.dst, z0 = M.zdst; int go, left = n;
        for (int cont = 0; left; left -= go, cont = MAG_CONTINUE) {  // one run, or runs of 16 with new steps
            go = (s & 1) && left > 16 ? 16 : left;
            r.du = M.du; r.dv = M.dv;
            SoftPixels(&r, go, lib, &row, !b16, z, 0);
            mag_write(&M, 0xdff25e, cont | go, 2);
            level_n[M.run.size]++;
            M.du += (int32_t)mag_rnd() >> 12; M.dv += (int32_t)mag_rnd() >> 12;
        }
        for (int i = 0; i <= n; i++) {
            uint32_t want = b16 ? ((uint16_t *)dst)[i] : dst[i], got = mag_get(&M, d0 + bpp * i, bpp);
            uint32_t zgot = mag_get(&M, z0 + 2 * i, 2);
            if (want != got || zb[i] != zgot) {
                printf("span %ld pixel %d mode %03x size %02x: target %x, library %x; depth %x, library %x\n",
                       s, i, M.mode, M.size, got, want, zgot, zb[i]);
                if (++bad >= 10) break;
            }
        }
        if (r.u != M.run.u || r.v != M.run.v || (z && r.z != M.run.z) || r.light != M.run.light) bad++, printf("span %ld: end values\n", s);
        pixels += n; mode_n[z << 2 | b16 << 1 | lib->soft.clamp]++;
    }
    printf("%ld spans, %ld pixels, %ld different\nspans by depth(0 off, 1 on, 2 no write) x 16 bit x clamp:", spans, pixels, bad);
    for (int i = 0; i < 12; i++) printf(" %ld", mode_n[i]);
    printf("\nruns by size of the level used, 32 to 1024:");
    for (int i = 5; i < 11; i++) printf(" %ld", level_n[i]);
    puts("");
    return bad != 0;
}
