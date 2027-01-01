// The critic's part of S09 step 4: Natty, Honig, the pointers and both colour tables in one list, one word straight behind the other, in any order between the units (run.sh COH=1 ECOH=1 NATTY=1 ROM=copall).
//   1n every unit has what the list says: the sample plays (natty.sh's rule), the job's picture is the CPU's, the colours and the new pointer are there; the CPU writes at the units' other registers meanwhile
//   3n (PARAM bit 5) rubbish by both at every door of the three, the shared ones too; behind it everything works  5n the RESET instruction with it at work
#define COPHCRIT
#include "cophonig.c"
enum { FRAMES = 40, PNEW = 512, PCOL = 64 };
static u32 tag;
static void sample(u32 a) { tag++; for (u32 i = 0; i < FRAMES; i++) { const int v = tag * 256 + i; ((volatile u16 *)a)[2 * i] = 2 * v; ((volatile u16 *)a)[2 * i + 1] = -4 * v; } }
static int plays(int ch) { return ch < 4 ? W(2) >> ch & 1 : W(0x202) >> (ch - 4) & 1; }
static void run_list(void) { turns = 0; W(0x9c) = COPER; L(0x80) = LIST; W(0x88) = 0; W(0x96) = 0x8280; }
static void lng(u32 r, u32 v) { if (rnd() & 1) w32(r, v); else { w16(r, v >> 16); w16(r + 2, v); } }

static int natty_word(int i, int ch, u32 a)     // the words of a channel and its start, 0: no more
{
	const u32 r = 0x400 + 16 * ch;
	switch (i) { case 0: lng(r, a); return 1; case 1: lng(r + 4, FRAMES / 2); return 1; case 2: lng(r + 8, 0x80400007); return 1; case 3: w16(r + 12, 64); return 1;
	case 4: if (ch < 4) w16(0x96, 0x8200 | 1 << ch); else w16(0x296, 0x8000 | 1 << (ch - 4)); return 1; }
	return 0;
}
static int honig_word(int i, u32 n, u32 dst, u32 len)
{
	const u32 tex = FAST + TEX;
	switch (i) {
	case 0: lng(0x250, tex); break; case 1: lng(0x254, dst); break; case 2: lng(0x258, RTG + 0x800000); break; case 3: w16(0x260, 9); break; case 4: w16(0x262, 0); break; case 5: w16(0x266, 4); break;
	case 6: lng(0x268, n * 3); break; case 7: lng(0x26c, 0); break; case 8: lng(0x270, n * 0x12345); break; case 9: lng(0x274, n * 0x31234); break; case 10: lng(0x278, 0x8000 + n * 0x111); break;
	case 11: lng(0x27c, n * 0x222); break; case 12: lng(0x280, (0xffff - n * 0x500) << 16 | 0x10); break; case 13: lng(0x284, 0xffffff - n * 0x030201); break; case 14: lng(0x288, n); break;
	case 15: lng(0x28c, n); break; case 16: w16(0x25e, len); break; default: return 0; }
	return 1;
}
static int pointer_word(int i)
{
	if (i == 0) w16(0x390, 0); else if (i <= PNEW) lng(0x394, np_long(i - 1, 1)); else if (i <= PNEW + 2 * PCOL) { const int c = (i - PNEW - 1) >> 1; if ((i - PNEW) & 1) w16(0x3a8, 0x20 + c); else lng(0x3aa, c == 0x22 ? 0x12c0ef : 0x555555); }
	else return 0;
	return 1;
}
static void everything(int k)
{
	static const u8 chan[6] = {15, 0, 4, 3, 9, 1};
	static const u32 mem[3] = {0x5fff0, FAST + 0x25fff0, RTG + 0x25fff0};
	const int ch = chan[k % 6];
	stage(0x10 + k);
	sample(mem[k % 3]); clear(RTG + A, 0x1000); clear(RTG + B2, 0x1000);
	listed = 0; job(7 + k, FAST + TEX, 9, RTG + A, 900); idle();
	at(LIST); w32(0x1d0, (9 + 16) << 16 | (11 + 8));
	int n[5] = {0, 0, 0, 0, 0}, left = 5;       // Natty, Honig, pointers, $388, $380
	while (left) {
		left = 0;
		for (int u = 0; u < 5; u++) if (!(rnd() & 1)) left++;
		else {
			int more;
			if (u == 0) more = natty_word(n[0], ch, mem[k % 3]); else if (u == 1) more = honig_word(n[1], 7 + k, RTG + B2, 900); else if (u == 2) more = pointer_word(n[2]);
			else if (u == 3) { more = n[3] < 256; if (more) { if (n[3] != 0x55) lng(0x388, (u32)n[3] << 24 | shade(20 + k, n[3])); } }
			else { more = n[4] < 256; if (more) lng(0x380, (u32)n[4] << 24 | shade(40 + k, n[4])); }
			n[u] += more; left += more;
		}
	}
	w16(0x394, np_long(PNEW / 1 - 512, 1) >> 16); done(); flush();
	if (k & 1) while (L(4) >> 8 & 0x1ff) ;
	run_list();
	for (u32 i = 0; busy(); i++) {              // the CPU, at registers that the list does not write
		drv(0x300 + (i & 127) * 2, i); drv(0x188 + (i % 6) * 2, i); W(0x800 + (i & 31) * 2) = i; W(0x3a2 + (i % 3) * 2) = i; L(0x4e0) = i; W(0x4ec) = i; L(0x388) = 0x55000000 | shade(2, 0x55); W(0x29a) = 0x40 << i % 6;
	}
	finish(); idle();
	at(LIST); w32(0x1d0, (9 + 16) << 16 | (11 + 8)); w16(0x390, 0); w16(0x394, np_long(0, 1) >> 16); done(); flush(); run_list(); finish();
	for (int t = 0; plays(ch); t++) if (t > 20000) bad(0, 1 << ch, 0xdff202);
	if (equal(RTG + A, RTG + B2, 3600) < 500) bad(500, 0, RTG + A);
	for (int i = 0; i < 256; i += 5) entry(i, shade(40 + k, i));
	LOW(0x45c) = shade(2, 0x55); seen(0x12c0ef, 9 + 3, 11 + 2);
	W(0x1d0) = 16383; colour(0x33, shade(20 + k, 0x33)); picture(SCREEN, 0x55555555); LOW(0x45c) = shade(2, 0x55);
	W(0x9c) = 0x780; W(0x29c) = 0xfff;
}
static void junk(int by_copper)                 // any door of the three units and of the tables; no address of a target and no job that goes on without an end
{
	const u32 t = rnd(), v0 = rnd(); u32 r, v = v0;
	switch (t % 6) {
	case 0: r = 0x250 + (v >> 16 & 0x3e); if ((r >= 0x254 && r < 0x25e) || v & 0x4000000) { r = 0x25e; v &= 0x07ff; } if (r == 0x264) r = 0x266; if (r == 0x266) v &= 15; break;
	case 1: r = 0x400 + (v >> 16 & 0xfe); break;
	case 2: r = 0x290 + (v >> 16 & 0xe); if (r == 0x29a) v &= 0x7fff; break;
	case 3: r = 0x380 + (v >> 16 & 0xe); break;
	default: r = 0x390 + (v >> 16) % 24 * 2; if (r > 0x3ac && !by_copper) r = 0x3ac; if (!by_copper && ((r > 0x396 && r < 0x3a2) || r == 0x3a0)) r = 0x394; }
	if (by_copper) { if ((t >> 8 & 3) || (r & 0x3f0) == 0x250 || (r & 0x3f0) == 0x260 || r == 0x298) w16(r, v); else w32(r, r == 0x298 ? 0 : v & 0xffff7fff); } else W(r) = v;
}
static void quiet(void) { W(0x29a) = 0x7fff; W(0x29c) = 0x7fff; W(0x296) = 0x0fff; W(0x96) = 0x000f; W(0x9c) = 0x7fff; W(0x9a) = 0x7fff; }
static void noise(void) { at(LIST); for (int i = 0; i < 12000; i++) junk(1); done(); flush(); }

void run(void)
{
	stage(0); setup();
	__asm__ volatile("movec %0,%%dtt0" :: "d"(0x00ffc020));
	W(0x96) = 0x8240; W(0x1fc) = ON; W(0x98) = 2; W(0x9a) = 0x7fff;
	{ const u32 *f = flag_dds + 32; volatile u32 *t = (u32 *)(FAST + TEX); while (f < flag_end) *t++ = *f++; } flush();
	screen(SCREEN, 1); drv(0x104, 0x8003); drv(0x184, 0); picture(SCREEN, 0x55555555);
	L(0x388) = 0x55000000 | shade(2, 0x55);
	if (*(const u32 *)0xf80008 & 0x20) {
		for (int k = 0; k < 4; k++) {
			stage(0x30 + k); salt = k + 77;
			listed = 0; job(k, FAST + TEX, 9, RTG + 0x400000, 5); idle();
			noise(); run_list(); do junk(0); while (busy()); finish(); quiet();
			for (int n = 0; W(2) & 0x4000; n++) if (n > 100000) bad(0, 0x4000, 0xdff002);
			W(0x1fc) = ON; everything(k);
		}
		for (int n = 0; n < 4; n++) {
			stage(0x50 + n);
			listed = 0; job(n, FAST + TEX, 9, RTG + 0x400000, 5); noise(); run_list(); pause(300 + 37 * n);
			__asm__ volatile("nop\n reset\n move.w #2000,%%d0\n1: dbra %%d0,1b\n move.b #3,0xbfe201\n move.b #2,0xbfe001\n nop" ::: "d0", "cc");
			W(0x9a) = 0x7fff; W(0x9c) = 0x7fff; W(0x96) = 0x7fff; idle(); setup();
			W(0x96) = 0x8240; W(0x1fc) = ON; W(0x98) = 2; screen(SCREEN, 1); drv(0x104, 0x8003); drv(0x184, 0); picture(SCREEN, 0x55555555); L(0x388) = 0x55000000 | shade(2, 0x55);
			{ const u32 *f = flag_dds + 32; volatile u32 *t = (u32 *)(FAST + TEX); while (f < flag_end) *t++ = *f++; } flush();
			everything(8 + n);
		}
	} else for (int k = 0; k < 12; k++) everything(k);
	W(0x1fc) = 3;
}
