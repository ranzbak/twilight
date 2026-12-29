// The waving flag, the tests and the speed measurements on the Maggie registers (doc/maggie.md)
#include "flag.h"
enum { BILINEAR = 1, DEPTH = 2, BIT16 = 4, NOZWRITE = 8, ADD = 0x40, MUL = 0x80, CLAMP = 0x100, MIPMAP = 0x10, CONTINUE = 0x8000 };
#define TEXEL 32768                             // of the 512 x 512 level in 8.24
#define UV(t) ((u32)(t) * TEXEL)

u32 jobs, pixels;
static inline void go(u32 len) { jobs++; pixels += len & 0x7ff; MW(0x5e, len); }

// ---------------------------------------------------------------- the flag
static s32 sn(s32 a)                            // 1024 steps a turn -> 2.14; z (3 - z^2) / 2 is close enough
{
	const s32 q = a & 511, z = (q < 256 ? q : 512 - q) << 6, r = z * (49152 - (z * z >> 14)) >> 15;
	return a & 512 ? -r : r;
}
#define RUN   16                                // pixels between two points of the wave
#define NODES 28
#define WIDE  426                               // pixels: 512 texels, 1.2 a pixel
static s32 wbuf[NODES + 2], light[NODES];
static void wave(s32 ph)                        // height in texels * TEXEL, light 8.8, every 16 pixels
{
	s32 *const w = wbuf + 1;
	for (int i = -1; i <= NODES; i++) {
		const s32 g = i * 676 > 16384 ? 16384 : i * 676, a = sn(i * 9293 >> 10) * g >> 14;
		w[i] = ((a * 44 >> 6) * sn(i * 55 - ph) >> 8) + ((i * 7373 >> 6) * sn(i * 104 - 2 * ph + 163) >> 8);
	}
	for (int i = 0; i < NODES; i++) {
		const s32 l = 52480 - ((w[i + 1] - w[i - 1]) * 5 >> 8);
		light[i] = l < 17920 ? 17920 : l > 65280 ? 65280 : l;
	}
}

static void cloth(const struct pic *p, int X, int Y, int shadow)
{
	const s32 *const w = wbuf + 1;
	const s32 sc = p->sc, by = p->bits >> 3, k = 39322 / sc, run = RUN * sc, sh = 3 + sc, lo = TEXEL / 2, hi = 318 * TEXEL + TEXEL / 2;
	for (s32 y = (Y - 32) * sc; y < (Y + 300) * sc && y < 360 * sc; y++) {
		const s32 v0 = (y - Y * sc) * k;
		const u32 row = p->dst + y * p->bpr + X * sc * by;
		s32 open = 0, from = 0, len = 0;                // a run goes on where the one before ended; the shadow's piece so far
		for (s32 i = 0, x = 0; i < NODES - 1; i++, x += run) {
			const s32 va = v0 - w[i], d = (w[i] - w[i + 1]) >> sh, n = WIDE * sc - x < run ? WIDE * sc - x : run, vb = va + d * (n - 1);
			s32 a = 0, b = n;
			if (va < lo || va > hi || vb < lo || vb > hi) {
				while (a < b && (va + d * a < lo || va + d * a > hi)) a++;
				while (b > a && (va + d * (b - 1) < lo || va + d * (b - 1) > hi)) b--;
			}
			if (shadow) {
				if (len && (a || b == a)) { ML(0x54, row + from * by); go(len); len = 0; }
				if (b > a) { if (!len) from = x + a; len += b - a; }
				if (len && b < n) { ML(0x54, row + from * by); go(len); len = 0; }
				continue;
			}
			if (a == b) { open = 0; continue; }
			const s32 dl = (light[i + 1] - light[i]) >> sh;
			ML(0x7c, d); MW(0x82, dl);
			if (!open || a) { ML(0x54, row + (x + a) * by); ML(0x70, (x + a) * k); ML(0x74, va + d * a); MW(0x80, light[i] + dl * a); go(b - a); }
			else go((b - a) | CONTINUE);
			open = b == n;
		}
		if (len) { ML(0x54, row + from * by); go(len); }
	}
}

void flag_picture(const struct pic *p, u32 tex, u32 phase)
{
	const s32 sc = p->sc, by = p->bits >> 3, m16 = by == 2 ? BIT16 : 0;
	wave(phase);
	ML(0x50, tex); MW(0x60, 9); MW(0x66, by); ML(0x68, 0); ML(0x6c, 0);
	// the sky, the shadow and the pole are one white texel, coloured and lit
	MW(0x62, m16); ML(0x70, UV(300)); ML(0x74, UV(304)); ML(0x78, 0); ML(0x7c, 0);
	ML(0x84, 0x78b8ff); MW(0x82, 8 / sc);
	for (s32 y = 0; y < 360 * sc; y++) { ML(0x54, p->dst + y * p->bpr); MW(0x80, 0x5000 + y * (100 / sc)); go(640 * sc); }
	MW(0x62, m16 | MUL); ML(0x84, 0xffffff); ML(0x80, 0x90000000);
	cloth(p, 136, 62, 1);
	MW(0x62, m16); ML(0x84, 0xe8d8b0); MW(0x80, 0x5000);
	for (s32 y = 24 * sc; y < 360 * sc; y++) {
		ML(0x54, p->dst + y * p->bpr + 96 * sc * by); MW(0x82, 0x1500 / sc); go(8 * sc);
		MW(0x82, -0x1c00 / sc); go(6 * sc | CONTINUE);
	}
	MW(0x62, m16 | BILINEAR); ML(0x84, 0xffffff); ML(0x78, 39322 / sc);
	cloth(p, 110, 42, 0);
}

// ---------------------------------------------------------------- the tests: random jobs, a sum over what they leave in memory
static u32 seed;
static u32 rnd(void) { seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5; return seed; }

const char *const case_name[CASES] = { "copy, 32 bit", "copy, 16 bit", "bilinear, 32 bit", "bilinear, 16 bit", "depth", "add", "multiply", "small levels", "see-through, clamp" };
static const struct { u16 mode, size; u32 tex; } cases[CASES] = {
	{ 0, 9, 0 }, { BIT16, 9, 0 }, { BILINEAR, 9, 0 }, { BILINEAR | BIT16, 9, 0 }, { DEPTH | BILINEAR | BIT16, 9, 0 }, { ADD | BIT16, 9, 0 }, { MUL, 9, 0 },
	{ BILINEAR, MIPMAP | 9, 0 }, { CLAMP | DEPTH | NOZWRITE, 5, TEX2 } };

void tex2_make(u32 tex) { seed = 0x080; for (int i = 0; i < 512; i += 4) put(tex + TEX2 + i, rnd()); }
void test_fill(int n, u32 area) { seed = n + 1; for (int i = 0; i < TEST_BYTES; i += 4) put(area + i, rnd() & (i < 0x4000 ? 0xffffffff : 0xe000e000)); }   // coarse depths: many are equal
u32 test_sum(u32 area) { u32 s = 0; for (int i = 0; i < TEST_BYTES; i += 4) s = (s << 5 | s >> 27) + rd(area + i); return s; }
void test_draw(int n, u32 area, u32 tex)
{
	const u32 by = cases[n].mode & BIT16 ? 2 : 4;
	seed = 100 + n;
	ML(0x50, tex + cases[n].tex); MW(0x60, cases[n].size); MW(0x62, cases[n].mode); MW(0x66, by); ML(0x68, 0); ML(0x6c, 0); ML(0x84, 0xffc080);
	for (int j = 0; j < 100; j++) {                 // one after another: rnd() has an order
		const u32 y = rnd() & 63, x = rnd() % 60, len = 1 + rnd() % (64 - x);
		ML(0x54, area + y * 256 + x * by);
		ML(0x58, area + 0x4000 + y * 128 + x * 2);
		const u32 slow = cases[n].size & MIPMAP ? j & 1 ? 10 : 13 : 15;                 // beyond the smallest level, too
		if (cases[n].mode & CLAMP) { ML(0x70, (rnd() & 0x1ffffff) - 0x800000); ML(0x74, (rnd() & 0x1ffffff) - 0x800000); }     // half of them inside
		else { ML(0x70, rnd()); ML(0x74, rnd()); }
		ML(0x78, (s32)rnd() >> slow); ML(0x7c, (s32)rnd() >> slow);
		MW(0x80, 0x4000 + (rnd() & 0x7fff)); MW(0x82, (rnd() & 255) - 128);
		ML(0x88, rnd() & (j & 1 ? 0xffffffff : 0xe0000000)); ML(0x8c, j & 1 ? (s32)rnd() >> 12 : 0);
		if (len > 8) { go(len / 2); ML(0x78, (s32)rnd() >> slow); MW(0x82, (rnd() & 255) - 128); go((len - len / 2) | CONTINUE); }
		else go(len);
	}
}

// ---------------------------------------------------------------- how fast
const char *const fill_name[FILLS] = { "copy", "bilinear", "bilinear, depth", "multiply", "add", "bilinear, multiply" };
void fill_draw(int n, const struct pic *p, u32 tex, u32 depth)
{
	static const u16 mode[FILLS] = { 0, BILINEAR, BILINEAR | DEPTH, MUL, ADD, BILINEAR | MUL };
	const s32 by = p->bits >> 3;
	ML(0x50, tex); MW(0x60, 9); MW(0x62, mode[n] | (by == 2 ? BIT16 : 0)); MW(0x66, by); ML(0x68, 0); ML(0x6c, 0);
	ML(0x84, 0xffffff); ML(0x70, 0); ML(0x78, TEXEL); ML(0x7c, TEXEL / 4); ML(0x80, 0xff000000); ML(0x88, 0); ML(0x8c, 0);
	for (s32 y = 0; y < 256; y++) { ML(0x54, p->dst + y * p->bpr); ML(0x58, depth + (y & 15) * 1024); ML(0x74, y * TEXEL); go(512); }
}
void job_setup(const struct pic *p, u32 tex)
{
	ML(0x50, tex); MW(0x60, 9); MW(0x62, p->bits == 16 ? BIT16 : 0); MW(0x66, p->bits >> 3);
	ML(0x84, 0xffffff); ML(0x70, 0); ML(0x74, 0); ML(0x78, TEXEL); ML(0x7c, 0); ML(0x80, 0xff000000); ML(0x54, p->dst); MW(0x5e, 1);
}
void job_regs(int n) { do ML(0x78, n); while (--n); }
void job_one(int n, u32 dst) { do { ML(0x54, dst + (n & 255) * 4); MW(0x5e, 1); } while (--n); }
void job_run(int n, u32 dst)
{
	do {
		if (!(n & 31)) { ML(0x54, dst); ML(0x7c, n); MW(0x82, 0); MW(0x5e, 16); }
		else { ML(0x7c, n); MW(0x82, 0); MW(0x5e, 16 | CONTINUE); }
	} while (--n);
}
void job_store(int n, u32 dst)                  // job_run with four stores into fast RAM before each start, as cloth() has them
{
	static volatile u32 s[4] __attribute__((unused));
	do {
		s[0] = n; s[1] = n; s[2] = n; s[3] = n;
		if (!(n & 31)) { ML(0x54, dst); ML(0x7c, n); MW(0x82, 0); MW(0x5e, 16); }
		else { ML(0x7c, n); MW(0x82, 0); MW(0x5e, 16 | CONTINUE); }
	} while (--n);
}
