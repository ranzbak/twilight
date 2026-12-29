// Software model of the Maggie 3D span unit: doc/maggie.md in C.
#include "model.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

uint32_t mag_get(const mag *m, uint32_t a, int n) {
    uint32_t d = 0;
    for (a &= -n, a -= m->base; n--; a++) d = d << 8 | (a < m->bytes ? m->mem[a] : 0);
    return d;
}
void mag_put(mag *m, uint32_t a, uint32_t d, int n) {
    for (a &= -n, a -= m->base; n--; a++) if (a < m->bytes) m->mem[a] = d >> 8 * n;
}

// ---- texture ----

uint32_t mag_mip_offset(int top, int size) {
    uint32_t o = 0;
    for (; top > size; top--) o += 1u << (2 * top - 1);
    return o;
}

int mag_level(uint32_t du, uint32_t dv, int size, int mip) {
    if (!mip) return size;
    uint32_t s = ((int32_t)du < 0 ? -du : du) | ((int32_t)dv < 0 ? -dv : dv);
    int l = 24;                                       // 24 - floor(log2(step))
    while (s >>= 1) l--;
    return l > size ? size : l < 5 ? 5 : l;
}

int mag_texel(const uint8_t b[8], int x, int y, int c8[3]) {
    int c0 = b[0] | b[1] << 8, c1 = b[2] | b[3] << 8, i = b[4 + y] >> 2 * x & 3;
    int w = c0 > c1 ? (int[]){8, 0, 5, 3}[i] : (int[]){8, 0, 4, 4}[i];   // eighths of colour 0
    for (int k = 0; k < 3; k++) {
        int p, q;
        if (k == 1) p = c0 >> 5 & 63, q = c1 >> 5 & 63, p = p << 2 | p >> 4, q = q << 2 | q >> 4;
        else p = c0 >> (k ? 0 : 11) & 31, q = c1 >> (k ? 0 : 11) & 31, p = p << 3 | p >> 2, q = q << 3 | q >> 2;
        c8[k] = p * w + q * (8 - w);
    }
    return c0 > c1 || i != 3;
}

// 8:24 coordinate -> texel index and 1/256ths of the way to the next one
static int coord(uint32_t c, int size, int clamp, int bilinear, int *next, int *frac) {
    int max = (1 << size) - 1, t = (c & 0xffffff) >> (24 - size);
    *frac = bilinear ? (c << size & 0xffffff) >> 16 : 0;
    if (clamp && (int32_t)c < 0) t = 0, *frac = 0;
    else if (clamp && c >> 24) t = max;
    if (clamp && t == max) *frac = 0;
    *next = (t + 1) & max;
    return t;
}

uint32_t mag_shade(const mag *m, uint32_t u, uint32_t v, int size, int light, int *opaque) {
    int x[2], y[2], fu, fv, sum[3] = {0}, top = m->size & 15;
    int bil = m->mode & MAG_BILINEAR, clamp = m->mode & MAG_CLAMP;
    x[0] = coord(u, size, clamp, bil, &x[1], &fu);
    y[0] = coord(v, size, clamp, bil, &y[1], &fv);
    uint32_t lvl = (m->tex & ~15u) + mag_mip_offset(top, size);
    for (int i = 0; i < 4; i++) {
        int tx = x[i & 1], ty = y[i >> 1], c8[3];
        int w = (i & 1 ? fu : 256 - fu) * (i >> 1 ? fv : 256 - fv);
        uint32_t a = lvl + ((ty >> 2 << (size - 2)) + (tx >> 2)) * 8;
        uint8_t blk[8];
        for (int k = 0; k < 8; k++) blk[k] = mag_get(m, a + k, 1);
        int op = mag_texel(blk, tx & 3, ty & 3, c8);
        if (!i) *opaque = op;
        for (int k = 0; k < 3; k++) sum[k] += w * c8[k];
    }
    uint32_t rgb = 0;
    for (int k = 0; k < 3; k++) {
        int c = sum[k] >> 19;
        c = c * (light + 1) >> 8;
        c = c * ((m->col >> (16 - 8 * k) & 255) + 1) >> 8;
        rgb = rgb << 8 | c;
    }
    return rgb;
}

// ---- target ----

// ref_test.sh compares with the library's own function, which draws only what is nearer (-DMAG_LIBRARY_DEPTH); the unit lets equal depth pass
#ifdef MAG_LIBRARY_DEPTH
#define DEPTH_PASSES(z, old) ((z) < (old))
#else
#define DEPTH_PASSES(z, old) ((z) <= (old))
#endif

static void target(mag *m, uint32_t a, uint32_t rgb) {
    int b16 = m->mode & MAG_16BIT;
    uint32_t out = 0;
    if (m->mode & (MAG_ADD | MAG_MUL)) {
        uint32_t d = mag_get(m, a, b16 ? 2 : 4);
        if (b16) d = (d >> 8 & 0xf8) << 16 | (d >> 13) << 16 | (d >> 3 & 0xfc) << 8 | (d >> 9 & 3) << 8 | (d << 3 & 0xf8) | (d >> 2 & 7);
        for (int k = 16; k >= 0; k -= 8) {
            int s = rgb >> k & 255, t = d >> k & 255;
            int c = m->mode & MAG_MUL ? t * (s + 1) >> 8 : s + t > 255 ? 255 : s + t;
            out |= (uint32_t)c << k;
        }
        rgb = out;
    }
    if (b16) mag_put(m, a, (rgb >> 8 & 0xf800) | (rgb >> 5 & 0x07e0) | (rgb >> 3 & 0x001f), 2);
    else     mag_put(m, a, rgb, 4);
}

// ---- a job ----

void mag_job(mag *m) {
    uint32_t du = m->du, dv = m->dv;
    int first = !(m->len & MAG_CONTINUE);
    if (first) {
        m->run.u = m->u; m->run.v = m->v; m->run.z = m->z; m->run.light = m->light;
        m->run.dst = m->dst; m->run.zdst = m->zdst;
        m->run.size = mag_level(du, dv, m->size & 15, m->size & MAG_MIPMAP);
    }
    for (int n = m->len & 0x7ff; n--; first = 0) {
        mag_pixel p = { m->run.u, m->run.v, m->run.zdst, m->run.dst, (uint16_t)(m->run.z >> 16),
                        (uint8_t)(m->run.light >> 8), (uint8_t)m->run.size, (uint8_t)first };
        if (m->pixel) m->pixel(&p, m->arg);
        int draw;
        uint32_t rgb = mag_shade(m, p.u, p.v, p.size, p.light, &draw);
        if (draw && (m->mode & MAG_ZTEST)) {
            draw = DEPTH_PASSES(p.z, mag_get(m, p.zaddr, 2));
            if (draw && !(m->mode & MAG_NOZWRITE)) mag_put(m, p.zaddr, p.z, 2);
        }
        if (draw) target(m, p.daddr, rgb);
        m->run.u += du; du += m->ddu;
        m->run.v += dv; dv += m->ddv;
        m->run.z += m->dz;
        m->run.light += m->dlight;
        m->run.zdst += 2;
        m->run.dst += (int16_t)m->dstep;
    }
}

void mag_write(mag *m, uint32_t a, uint32_t d, int n) {
    if (n == 4) { mag_write(m, a, d >> 16, 2); mag_write(m, a + 2, d, 2); return; }
    uint32_t *l = 0; uint16_t *w = 0; d &= 0xffff;
    switch (a & 0xfc) {
        case 0x50: l = &m->tex; break;   case 0x54: l = &m->dst; break;
        case 0x58: l = &m->zdst; break;  case 0x68: l = &m->ddu; break;
        case 0x6c: l = &m->ddv; break;   case 0x70: l = &m->u; break;
        case 0x74: l = &m->v; break;     case 0x78: l = &m->du; break;
        case 0x7c: l = &m->dv; break;    case 0x84: l = &m->col; break;
        case 0x88: l = &m->z; break;     case 0x8c: l = &m->dz; break;
    }
    switch (a & 0xfe) {
        case 0x5e: w = &m->len; break;   case 0x60: w = &m->size; break;
        case 0x62: w = &m->mode; break;  case 0x66: w = &m->dstep; break;
        case 0x80: w = &m->light; break; case 0x82: w = &m->dlight; break;
    }
    if (l) *l = a & 2 ? (*l & 0xffff0000) | d : (*l & 0xffff) | d << 16;
    if (w) *w = d;
    if (w == &m->len) mag_job(m);
}

// ---- random work ----

uint32_t mag_seed = 1;
uint32_t mag_rnd(void) {                       // xorshift32
    mag_seed ^= mag_seed << 13; mag_seed ^= mag_seed >> 17; mag_seed ^= mag_seed << 5;
    return mag_seed;
}
static int chance(int n) { return mag_rnd() % n == 0; }

void mag_rnd_mem(mag *m) {
    for (uint32_t i = 0; i < m->bytes; i += 4) mag_put(m, m->base + i, mag_rnd(), 4);
    // blocks with equal colours, and with colours one apart
    for (uint32_t i = 0; i < MAG_Z_AREA; i += 8) if (chance(8)) {
        int c = mag_get(m, m->base + i, 1) + chance(2);
        mag_put(m, m->base + i + 2, c, 1);
        mag_put(m, m->base + i + 3, mag_get(m, m->base + i + 1, 1), 1);
    }
}

void mag_rnd_batch(mag *m, int maxsize) {
    int size = 5 + mag_rnd() % (maxsize - 4);
    uint32_t room = MAG_Z_AREA - mag_mip_offset(size, 5) - 512;
    m->tex = m->base + MAG_TEX_AREA + (mag_rnd() % room & (chance(2) ? ~255u : ~31u));
    m->size = size | (chance(2) ? 0 : MAG_MIPMAP);
    m->mode = mag_rnd() & (MAG_BILINEAR | MAG_ZTEST | MAG_16BIT | MAG_NOZWRITE | MAG_CLAMP);
    if (!chance(3)) m->mode &= ~MAG_NOZWRITE;
    switch (mag_rnd() % 4) { case 0: m->mode |= MAG_ADD; break; case 1: m->mode |= MAG_MUL; }
    m->dstep = m->mode & MAG_16BIT ? 2 : 4;
    m->ddu = chance(4) ? (int32_t)mag_rnd() >> 12 : 0;
    m->ddv = chance(4) ? (int32_t)mag_rnd() >> 12 : 0;
    m->col = chance(3) ? 0xffffff : mag_rnd();
}

static uint32_t step(void) {                   // every power of two equally likely, exact ones too
    int k = mag_rnd() % 24;
    uint32_t s = chance(4) ? 1u << k : (1u << k) + (mag_rnd() & ((1u << k) - 1));
    if (chance(12)) s = 0;
    return chance(2) ? -s : s;
}

int mag_rnd_span(mag *m) {
    int n = chance(3) ? 1 + mag_rnd() % 100 : 1 + mag_rnd() % 24;
    m->du = step(); m->dv = step();
    m->u = mag_rnd(); m->v = mag_rnd();
    if (m->mode & MAG_CLAMP) {                 // near an edge of the texture
        m->u = (int32_t)m->u >> 6; m->v = (int32_t)m->v >> 6;
        if (chance(2)) m->u += 1 << 24;
        if (chance(2)) m->v += 1 << 24;
    }
    m->light = mag_rnd(); m->dlight = (int16_t)mag_rnd() >> (mag_rnd() % 12);
    m->z = mag_rnd(); m->dz = (int32_t)mag_rnd() >> (4 + mag_rnd() % 16);
    m->dst  = m->base + MAG_D_AREA + 0x80 + (mag_rnd() % 0x1f000 & -(int)(m->mode & MAG_16BIT ? 2 : 4));
    m->zdst = m->base + MAG_Z_AREA + 0x80 + (mag_rnd() % 0xf000 & ~1u);
    return n;
}

#ifdef MODEL_MAIN
// model <batches> [seed]: a vector file on stdout.  Lines:
//   I <addr> <32 hex digits>    memory before the first job (lines that are not zero)
//   W <addr> <bytes> <data>     a register write; writing $DFF25E starts a job
//   P <u> <v> <light> <z> <zaddr> <daddr> <size> <first>    a pixel of that job, in order
//   M <addr> <32 hex digits>    after the batch: the lines of memory that it changed
static void print_pixel(const mag_pixel *p, void *arg) {
    (void)arg;
    printf("P %08x %08x %02x %04x %08x %08x %d %d\n", p->u, p->v, p->light, p->z, p->zaddr, p->daddr, p->size, p->first);
}
static mag M;
static void wr(uint32_t a, int n, uint32_t d) { printf("W %06x %d %0*x\n", a, n, 2 * n, d); mag_write(&M, a, d, n); }
static void lines(char tag, const uint8_t *old) {
    for (uint32_t i = 0; i < M.bytes; i += 16) if (memcmp(M.mem + i, old + i, 16)) {
        printf("%c %08x ", tag, M.base + i);
        for (int k = 0; k < 16; k++) printf("%02x", M.mem[i + k]);
        putchar('\n');
    }
}
int main(int argc, char **argv) {
    int batches = argc > 1 ? atoi(argv[1]) : 40;
    if (argc > 2) mag_seed = strtoul(argv[2], 0, 0);
    M.base = 0x40000000; M.bytes = MAG_MEM_BYTES;
    M.mem = calloc(1, M.bytes); uint8_t *old = calloc(1, M.bytes);
    mag_rnd_mem(&M);
    memset(M.mem + 0x3000, 0, MAG_Z_AREA - 0x3000);          // keep the file small: textures in the first 12 KB
    memset(M.mem + MAG_Z_AREA + 0x800, 0, MAG_D_AREA - MAG_Z_AREA - 0x800);
    memset(M.mem + MAG_D_AREA + 0x800, 0, M.bytes - MAG_D_AREA - 0x800);
    lines('I', old);
    M.pixel = print_pixel;
    while (batches--) {
        memcpy(old, M.mem, M.bytes);
        mag r = M;
        mag_rnd_batch(&r, 7);
        wr(0xdff262, 2, r.mode); wr(0xdff266, 2, r.dstep); wr(0xdff268, 4, r.ddu); wr(0xdff26c, 4, r.ddv);
        wr(0xdff284, 4, r.col); wr(0xdff250, 4, r.base + (r.tex & 0x3e0)); wr(0xdff260, 2, r.size);
        for (int j = 1 + mag_rnd() % 6; j--;) {
            int n = mag_rnd_span(&r), go = 0;
            wr(0xdff254, 4, M.base + MAG_D_AREA + (r.dst & 0x3fc)); wr(0xdff258, 4, M.base + MAG_Z_AREA + (r.zdst & 0x3fe));
            wr(0xdff270, 4, r.u); wr(0xdff274, 4, r.v);
            if (chance(2)) wr(0xdff280, 4, (uint32_t)r.light << 16 | r.dlight);
            else { wr(0xdff282, 2, r.dlight); wr(0xdff280, 2, r.light); }
            wr(0xdff288, 4, r.z); wr(0xdff28c, 4, r.dz);
            for (int cont = 0; n > 0; n -= go, cont = MAG_CONTINUE) {      // runs of 16, as the library's
                go = n < 16 ? n : 16;
                wr(0xdff278, 4, r.du); wr(0xdff27c, 4, r.dv);
                if (chance(4)) wr(0xdff25c, 4, cont | go); else wr(0xdff25e, 2, cont | go);
                r.du += (int32_t)mag_rnd() >> 14; r.dv += (int32_t)mag_rnd() >> 14;
            }
        }
        lines('M', old);
    }
    return 0;
}
#endif
