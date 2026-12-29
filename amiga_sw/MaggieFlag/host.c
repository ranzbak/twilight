// The Amiga program's own drawing code on the PC, with tools/maggie/model.c in the unit's place.
//   host expect <flag.dds>                          expect.h: the right sum of each test
//   host picture <flag.dds> <phase> <16|32> <1|2>   a PPM
//   host stream <flag.dds> <phase|-1> <16|32> <1|2> the register writes for the bench of the unit (sim/maggie/unit/mg_mem.vh); -1: the tests
// As a library it takes the register writes of the 68k code (test.py).
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "flag.h"
#include "../../tools/maggie/model.h"
#define BASE 0x40400000u
#define TEX  0x080000
#define AREA 0x100000
#define DST  0x200000
#define SIZE 0x400000
static mag M;
static int stream;
void hw_init(u8 *mem, u32 base, u32 bytes) { memset(&M, 0, sizeof M); M.mem = mem; M.base = base; M.bytes = bytes; }
void hw_write(u32 a, u32 v, int n) { mag_write(&M, a, v, n); }
void ML(u32 r, u32 v) { if (stream) printf("L %x %x\n", 0xdff200 + r, v); mag_write(&M, 0xdff200 + r, v, 4); }
void MW(u32 r, u32 v) { if (stream) printf("W %x %x\n", 0xdff200 + r, v & 0xffff); mag_write(&M, 0xdff200 + r, v & 0xffff, 2); }
u32 rd(u32 a) { return mag_get(&M, a, 4); }
void put(u32 a, u32 v) { mag_put(&M, a, v, 4); }

static u8 old[SIZE];
static void lines(char c, int all)
{
	for (u32 i = 0; i < SIZE; i += 16) if (all || memcmp(M.mem + i, old + i, 16)) {
		printf("%c %x ", c, BASE + i); for (int k = 15; k >= 0; k--) printf("%02x", M.mem[i + (k ^ 1)]);
		putchar('\n');
	}
	memcpy(old, M.mem, SIZE);
}
int main(int c, char **v)
{
	if (c < 3) return 2;
	hw_init(calloc(1, SIZE), BASE, SIZE);
	FILE *f = fopen(v[2], "rb"); if (!f || fseek(f, 128, SEEK_SET) || fread(M.mem + TEX, 1, TEX2, f) < 100000) return 1;
	tex2_make(BASE + TEX);
	if (!strcmp(v[1], "expect")) {
		printf("// made by host.c: test_sum() after each test, by tools/maggie/model.c\nstatic const u32 expect[CASES] = {");
		for (int i = 0; i < CASES; i++) { test_fill(i, BASE + AREA); test_draw(i, BASE + AREA, BASE + TEX); printf(" 0x%08x%s", test_sum(BASE + AREA), i < CASES - 1 ? "," : " };\n"); }
		return 0;
	}
	if (c < 6) return 2;
	const int ph = atoi(v[3]); struct pic p = { BASE + DST, 0, atoi(v[4]), atoi(v[5]) }; p.bpr = 640 * p.sc * p.bits / 8;
	if (p.bits == 32 && p.sc == 2) return 2;                // 3.7 MB: more than the bench has here
	stream = !strcmp(v[1], "stream");
	if (stream) lines('I', 1);
	if (ph < 0) for (int i = 0; i < CASES; i++) {
		test_fill(i, BASE + AREA); if (stream) lines('I', 0);
		test_draw(i, BASE + AREA, BASE + TEX);
		if (stream) { lines('M', 0); puts("C 0 0"); }
	} else {
		if (stream) printf("N %x 0\nS 0 0\n", 8000 + ph);
		flag_picture(&p, BASE + TEX, ph);
		if (stream) { printf("E %x %x\n", pixels, jobs); lines('M', 0); puts("C 0 0"); }
	}
	fprintf(stderr, "%d jobs, %d pixels\n", jobs, pixels);
	if (!stream) {
		printf("P6 %d %d 255\n", 640 * p.sc, 360 * p.sc);
		for (int i = 0; i < 640 * 360 * p.sc * p.sc; i++) {
			u32 d = mag_get(&M, p.dst + i * (p.bits / 8), p.bits / 8);
			if (p.bits == 16) d = (d & 0xf800) << 8 | (d & 0x7e0) << 5 | (d & 31) << 3;
			putchar(d >> 16 & 255); putchar(d >> 8 & 255); putchar(d & 255);
		}
	}
	return 0;
}
