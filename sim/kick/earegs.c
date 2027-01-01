// EAGA's registers and its pictures in the whole machine (run.sh ECOH=1 ROM=earegs, README.md): what only the wiring in minimig_virtual_top.v can get wrong.
// Every picture is one long word over and over.  see() lets kick.cpp look for a while at each line that the scan-out reads from the DDR3 (all of them must hold
// that word) and at the pointer: its colour, its first row and its first clock in a row.
//   10 the driver's screen, its format at $DFE1F4   2n a program's picture in DDR3 board n   30 $DFF204, both words of one line
//   40 the driver's pointer   41 Apollo's old pointer, 42 moved, 43 hidden   44 the driver's is not shown in Apollo's sizes, 45 the old one is
//   46 Apollo's new pointer, written as ApolloLib does, over the driver's screen, 47 half transparent through $DFD000 and at the driver's place, 48 the driver's again
//   49 the new one in Apollo's size, 4a hidden
//   50 reads at $DFF1xx write nothing   60 the RESET instruction with a mode on, 61 over the driver's screen, 62 a card that is not configured
//   7n mode and driver's screen on, then Ctrl-Amiga-Amiga, the OSD's reset, the same with the chip bus halted, the board's reset (kick.cpp)
#define run run_honig
#include "honig.c"
#undef run
enum { SCREEN = RTG + 0x300000, OTHER = RTG + 0x310000, NOTHING = 0, NONE = -1, MAGIC = 0x45414741 };
static u32 board[4];
static void pause(int n) { while (n--) (void)W(6); }           // 32 clocks and more each
static void drv(u32 r, u32 v) { *(volatile u16 *)(0xb80000 + r) = v; }
static void picture(u32 a, u32 v) { for (int i = 0; i < 8192; i += 4) put(a + i, v); }      // (the FIFO reads 16 rows on)
static void fill(void) { picture(SCREEN, 0xca4d0001); picture(OTHER, 0xca4d0002); for (int n = 0; n < 4; n++) picture(board[n] + 0x10000, 0xb0a4d000 + n); }

// a picture of 64 x 32 pixels at 4 clocks each, 16 bit (1), 15 bit (2) or 32 bit (4: the row is as many bytes, half as wide)
static void raster(int ht, int ha, int vt, int va) { drv(0x168, ht); drv(0x16a, ha); drv(0x16c, 2); drv(0x16e, 4); drv(0x170, vt); drv(0x172, va); drv(0x174, 1); drv(0x176, 3); }
static void screen(u32 a, int mode)
{
	drv(0x178, 0); drv(0x104, 3); drv(0x106, mode); drv(0x108, 128); drv(0x10a, 64); drv(0x10c, 0xfff); drv(0x10e, 0); drv(0x110, 0);
	raster(399, 143, 39, 7); drv(0x100, a >> 16 & 255); drv(0x102, a); drv(0x17a, 1); drv(0x178, 1);
}
static void look(u32 v, int colour, int row, int clock, int settle, int n)
{
	LOW(0x458) = v; LOW(0x460) = colour; LOW(0x464) = row; LOW(0x468) = clock;
	pause(settle); W(0x180) = 0xc01; pause(n); W(0x180) = 0xc00; pause(20);
}
static void see(u32 v) { look(v, NONE, 0, 0, 2000, 1500); }                        // (the driver's raster is 16000 clocks)
static void see_pointer(u32 v, int colour, int x, int y) { look(v, colour, y, 4 * x, 2000, 1500); }
static void see_size1(u32 v, int colour, int x, int y)                             // 320 x 200: 10208 clocks a row, 22 of them before the picture
{
	pause(1000); while (L(0x204) >> 8 > 4) ;        // from the raster's start on, or the pointer's rows have gone by
	look(v, colour, y, 16 * x, 100, 8000);
}
static void old_place(int x, int y) { W(0x1d0) = x + 16; W(0x1d2) = y + 8; }
static void old_pointer(int colour) { for (int i = 0; i < 16; i++) L(0x800 + 4 * i) = 0xffff0000; W(0x3a2) = colour; W(0x3a4) = 0; W(0x3a6) = 0; }
// ApolloShowPointer: 256 colours, then the image in one go: rows 2 to 9 of colour 0x42 from column 3 on, the rest transparent; or straight to where older cores had it
static u32 np_long(int i, int solid)
{
	const int row = i >> 4, col = (i & 15) * 2;
	const u16 p = 0x4200 | (solid ? 0xff : 0), l = row < 2 || row > 9 || col < 3 || col > 12 ? 0x00ff : p, r = row < 2 || row > 9 || col + 1 < 3 || col > 12 ? 0x00ff : p;
	return (u32)l << 16 | r;
}
static void new_pointer(u32 colour, int solid, int window)
{
	for (int i = 0; i < 256; i++) { W(0x3a8) = i; L(0x3aa) = i == 0x42 ? colour : 0x555555; }
	W(0x390) = 0;
	for (int i = 0; i < 512; i++) if (window) ((volatile u32 *)0xdfd000)[i] = np_long(i, solid); else L(0x394) = np_long(i, solid);
}
enum { HALF = 1 << 24 };
static void reads(u32 a, u32 want) { same(want, a & 2 ? *(volatile u16 *)a : a == 0xdfe1f4 ? *(volatile u16 *)a : LOW(a), a); }
static void program(void) { W(0x1e6) = -640; L(0x1ec) = board[0] + 0x10000; W(0x1f4) = 0x0102; }           // every row the same

static void setup(void)
{
	volatile u32 *t = (u32 *)0x480;
	config();
	board[0] = board[1] = board[2] = board[3] = 0;
	for (u32 i = 0; i < LOW(0x428); i++) for (int n = 0; n < 4; n++) if (!board[n] && t[4 * i] >= FAST && t[4 * i + 1] == 0x8000000u >> n) board[n] = t[4 * i];
	// (the SDRAM board is as large as the fourth, behind it)
	for (int n = 0; n < 4; n++) if (!board[n]) bad(n, 0, 0x480);
	W(0x1fc) = 3;
}

#ifndef COPPER                                  // copper.c has its own
void run(void)
{
	u32 phase = LOW(0x470) == MAGIC ? LOW(0x474) : 0;
	stage(0x70 + phase);
	if (phase) {                                    // after one of the bench's resets, with a picture on before it
		setup(); look(NOTHING, NONE, 0, 0, 9000, 1500); same(0, *(volatile u16 *)0xdfe1f4, 0xdfe1f4);
	} else {
		setup(); fill();

		stage(0x10);
		screen(SCREEN, 1); see(0xca4d0001); reads(0xdfe1f4, 2); reads(0xdfe1ec, SCREEN);
		screen(SCREEN, 4); see(0xca4d0001); reads(0xdfe1f4, 5);
		screen(SCREEN, 2); reads(0xdfe1f4, 3);
		screen(SCREEN, 1);

		for (int n = 0; n < 4; n++) { stage(0x20 + n); L(0x1ec) = board[n] + 0x10000; see(0xb0a4d000 + n); }
		L(0x1ec) = OTHER; see(0xca4d0002);
		W(0x1f4) = 0; see(0xca4d0001);

		stage(0x30);                                // 1024 lines of 16 clocks, nothing shown
		drv(0x178, 0); raster(15, 7, 1023, 1000);
		u32 was = L(0x204) >> 8, top = 0;
		for (int i = 0; i < 60000; i++) {
			for (int k = i % 7; k; k--) __asm__ volatile("nop");      // (or the reads keep in step with the lines of 16 clocks)
			const u32 v = L(0x204), n = v >> 8;
			if (v & 0xfff000ff) bad(0, v, 0xdff204);
			if (((n - was) & 1023) > 200) bad(was, n, 0xdff204);
			was = n; if (n > top) top = n;
		}
		if (top < 1000) bad(1023, top, 0xdff204);

		stage(0x40);
		for (int i = 0; i < 128; i++) drv(0x300 + 2 * i, i & 2 ? 0 : 0xffff);
		drv(0x188, 255); drv(0x18a, 0); drv(0x180, 5); drv(0x182, 7); drv(0x186, 0); drv(0x184, 1);
		screen(SCREEN, 1); see_pointer(0xca4d0001, 0xff0000, 5, 7);
		stage(0x41); old_pointer(0x0f0); old_place(9, 11); see_pointer(0xca4d0001, 0x00ff00, 9, 11);
		stage(0x42); old_place(12, 4); see_pointer(0xca4d0001, 0x00ff00, 12, 4);
		stage(0x43); W(0x1d0) = 16383; W(0x1d2) = 16383; see(0xca4d0001);
		stage(0x46); old_place(9, 11); new_pointer(0x12c0ef, 1, 0); see_pointer(0xca4d0001, 0x12c0ef, 9 + 3, 11 + 2);
		stage(0x47); drv(0x180, 15); drv(0x182, 5); new_pointer(0xfe0481, 0, 1); see_pointer(0xca4d0001, HALF | 0xfe0481, 15 + 3, 5 + 2);
		stage(0x48); for (int i = 0; i < 128; i++) drv(0x300 + 2 * i, i & 2 ? 0 : 0xffff);
		drv(0x188, 255); drv(0x18a, 0); see_pointer(0xca4d0001, 0xff0000, 15, 5);
		stage(0x44); drv(0x180, 5); drv(0x188, 255); drv(0x18a, 0);
		program(); see_size1(0xb0a4d000, NONE, 0, 0);
		stage(0x45); old_pointer(0x00f); old_place(20, 3); see_size1(0xb0a4d000, 0x0000ff, 20, 3);
		stage(0x49); new_pointer(0x3355aa, 1, 0); old_place(20, 3); see_size1(0xb0a4d000, 0x3355aa, 20 + 3, 3 + 2);
		stage(0x4a); W(0x1d0) = 16383; see_size1(0xb0a4d000, NONE, 0, 0); old_place(20, 3);

		stage(0x50);
		(void)W(0x1f4); (void)L(0x1ec); (void)W(0x1e6); (void)L(0x1d0);
		reads(0xdfe1f4, 0x0102); reads(0xdfe1ec, board[0] + 0x10000); reads(0xdfe1d2, 11);
		W(0x1d0) = 16383; see_size1(0xb0a4d000, NONE, 0, 0);

		stage(0x60);
		for (int n = 0; n < 3; n++) {
			if (n == 0) drv(0x178, 0); else screen(SCREEN, 1);
			if (n < 2) { program(); pause(100); }
			stage(0x60 + n);
			__asm__ volatile("nop\n reset\n move.w #2000,%%d0\n1: dbra %%d0,1b\n move.b #3,0xbfe201\n move.b #2,0xbfe001\n nop" ::: "d0", "cc");
			W(0x9a) = 0x7fff; W(0x9c) = 0x7fff; W(0x96) = 0x7fff;
			if (n == 2) { L(0x1ec) = OTHER; see(0xca4d0001); }                      // the driver's own needs no autoconfig
			setup();
			// (the picture under way is shown to its end, 20 ms at most)
			// (the P96 screen has its own pointer back, with the colour and place written last, though the program had hidden its own)
			look(n == 0 ? NOTHING : n == 1 ? 0xca4d0001 : 0xca4d0002, n == 1 ? 0x0000ff : NONE, 5, 4 * 5, n < 2 ? 24000 : 9000, 1500);
			drv(0x184, n == 0);
			W(0x1f4) = 0;
		}
	}
	if (phase == 4) return;
	stage(0x70);
	screen(SCREEN, 1); program(); look(0xb0a4d000, NONE, 0, 0, 24000, 1500);       // (in step with the chipset a new size waits for its blank)
	LOW(0x474) = phase + 1; LOW(0x470) = MAGIC;
	W(0x180) = 0xa01 + phase;
	for (;;) ;
}
#endif
