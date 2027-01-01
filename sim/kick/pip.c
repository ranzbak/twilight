// The registers of Apollo's overlay windows, which we do not have (X01, plan/complete/done/X01-other-eaga-features.md): $DFF3B0-3C2, $DFF3D0-3E2, $DFF37C, $DFF38C.
// For the chipset they are mirrors of $DFF1xx.  While a P96 screen or a mode is on, it must not see them (run.sh ECOH=1 NATTY=1 ROM=pip, README.md); tb_kick.sv looks at each word of the CPU's too.
//   80 no such screen: window 1's format, $DFF3DC, is BEAMCON0 as before, 60 Hz; the colours too
//   81 a P96 screen: still PAL   82 each register by word, long, byte, at odd addresses, by reads: no colour changes; the other half of a long that has one of them still gets through
//   83 what we do answer next to them   84 a mode without that screen, then that mode off again   85 the Copper, bit 4 of FMODE on   86 off: the mirrors, as on the A1200
//   Without AGA (+chip=8) 80, 81 and 84 only: no colour can be read there
#define COPHONIG
#include "copper.c"
static int lines(void)                          // the last line of a field, set going at line 245
{
	int v, top = 0, low = 0;
	W(0x2a) = 0x8000; W(0x2c) = 245 << 8;
	while (low < 2) { v = L(4) >> 8 & 0x7ff; if (v < 240) low++; else { low = 0; if (v > top) top = v; } }        // (once: line 256 between the two words)
	return top;
}
static void pal(int is) { const int n = lines(); if (is ? n < 311 || n > 312 : n < 261 || n > 262) bad(is ? 312 : 262, n, 0xdff3dc); }
static void inks(void) { bank(0, 0); for (int i = 1; i < 32; i++) W(0x180 + 2 * i) = 0x100 + i; }      // (COLOR00 is the bench's)
static u32 twice(u32 v) { return (v & 0xf00) * 0x1100 | (v & 0xf0) * 0x110 | (v & 15) * 0x11; }
static void still(u32 but) { for (int i = 1; i < 32; i++) if (!(but >> i & 1)) same(twice(0x100 + i), table(i), 0xdff180 + 2 * i); }
static const u16 regs[] = { 0x37c, 0x37e, 0x38c, 0x38e, 0x3b0, 0x3b2, 0x3b4, 0x3b6, 0x3b8, 0x3ba, 0x3bc, 0x3be, 0x3c0, 0x3c2, 0x3d0, 0x3d2, 0x3d4, 0x3d6, 0x3d8, 0x3da, 0x3dc, 0x3de, 0x3e0, 0x3e2 };
enum { N = sizeof regs / 2 };
static const u16 is_long[] = { 0x37c, 0x38c, 0x3b0, 0x3b2, 0x3b8, 0x3ba, 0x3bc, 0x3c0, 0x3d0, 0x3d8, 0x3da, 0x3dc, 0x3e0 };      // (both words in the list)
static void window(u32 r, u32 f) { W(r) = 100; W(r + 2) = 50; W(r + 4) = 420; W(r + 6) = 230; L(r + 8) = SCREEN; W(r + 12) = f; W(r + 14) = 0; W(r + 16) = 0x8f0f; W(r + 18) = 640; }      // as ApolloLib does

void run(void)
{
	setup();
	const int aga = (W(0x7c) & 0xff) == 0xf8;
	W(0x96) = 0x8200; W(0x9a) = 0x7fff; W(0x1dc) = 0x0020;

	stage(0x80); pal(1);
	W(0x3dc) = 0x0102; pal(0); W(0x1dc) = 0x0020; pal(1);
	if (aga) { inks(); W(0x3b2) = 0x456; L(0x38c) = 0x07890abc; same(twice(0x456), table(25), 0xdff3b2); same(twice(0x789), table(6), 0xdff38c); same(twice(0xabc), table(7), 0xdff38e); still(0x020000c0); }

	stage(0x81); screen(SCREEN, 1); pause(20);
	window(0x3d0, 0x0102); pal(1);
	*(volatile u16 *)0xdf03dc = 0x0102; pal(0); W(0x1dc) = 0x0020; pal(1);      // another copy of the page is the chipset's, fenced nowhere
	if (aga) {
		stage(0x82); inks();
		window(0x3b0, 0x0102); still(0);
		for (int i = 0; i < 256; i++) { L(0x38c) = (u32)i << 24 | shade(1, i); L(0x37c) = (u32)i << 24 | shade(2, i); }
		still(0);
		for (int i = 0; i < N; i++) { W(regs[i]) = 0xfd5; (void)W(regs[i]); B(0xdff000 + regs[i]) = 0xd; B(0xdff001 + regs[i]) = 0xd; }
		for (int i = 0; i < (int)(sizeof is_long / 2); i++) { const u32 r = is_long[i]; L(r) = 0x0fd50fd5; (void)L(r); W(r + 1) = 0xfd5; }
		still(0);
		for (int r = 0x3b1; r < 0x3bd; r++) { L(r) = 0x0fd50fd5; L(r + 0x20) = 0x0fd50fd5; } still(0);
		L(0x3ae) = 0x06540fd5; same(twice(0x654), table(23), 0xdff3ae); still(1 << 23);                              // across the ends: $3AE is COLOR23
		W(0x3af) = 0x0333; same(twice(0x303), table(23), 0xdff3af); still(1 << 23);
		L(0x3ce) = 0x00000102; L(0x3e2) = 0x01020000; L(0x3c2) = 0x01020000;
		L(0x380) = 0x00123456; L(0x37e) = 0x0102009a; W(0x382) = 0xbcde; entry(0, 0x9abcde);              // $380 is the chipset's table
		still(1 << 23); pal(1);

		stage(0x83);
		same(12847, W(0x3ea), 0xdff3ea); same(0x0510, W(0x3fc), 0xdff3fc);
		for (int i = 0; i < 256; i++) L(0x388) = (u32)i << 24 | shade(3, i);
		drv(0x104, 0x8003); colour(0x55, shade(3, 0x55));
		old_place(9, 11); new_pointer(0x12c0ef, 1, 0); seen(0x12c0ef, 9 + 3, 11 + 2); W(0x1d0) = 16383;
		inks(); W(0x384) = 0x321; same(twice(0x321), table(2), 0xdff384); W(0x1b0) = 0x654; same(twice(0x654), table(24), 0xdff1b0); still(1 << 2 | 1 << 24);
		W(0x1dc) = 0; pal(0); W(0x1dc) = 0x0020; pal(1);                                                          // the register itself is not fenced
	}
	stage(0x84);
	drv(0x178, 0); program(); pause(20); W(0x3dc) = 0x0102; pal(1);
	W(0x1f4) = 0; pause(20); W(0x3dc) = 0x0102; pal(0); W(0x1dc) = 0x0020;
	if (!aga) return;

	for (int n = 0; n < 2; n++) {
		stage(0x85); if (n) screen(SCREEN, 1);
		inks(); W(0x1fc) = ON; W(0x98) = 2; at(LIST);
		for (int i = 0; i < N; i++) { w16(regs[i], 0x102); w32(regs[i], 0x01020102); if (regs[i] != 0x37c && regs[i] != 0x38c) w32(regs[i] - 2, 0x01020102); }      // ($37A and $38A: one is nothing, the other a colour of the screen's)
		done(); go(); finish(); still(0); pal(1);
	}
	stage(0x86);                                    // the P96 screen is still on
	W(0x1fc) = 3; at(LIST); w16(0x3b0, 0x456); w16(0x3dc, 0x0102); done(); go(); finish(); same(twice(0x456), table(24), 0xdff1b0); pal(0);
	W(0x1dc) = 0x0020; pal(1); drv(0x178, 0);
}
