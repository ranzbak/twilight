// The Copper with bit 4 of FMODE (plan/complete/S09-design.md) in the whole machine (run.sh ECOH=1 NATTY=1 ROM=copper, README.md): the wires from Agnus to the RTG palette, and
// the chipset's buses beside the blitter and the CPU, which tb_kick.sv watches in every cycle of every run.
//   1n $DFF388: 256 colours by the Copper, 11 with the CPU writing every other one at the same time; a picture of one number (0 is no picture for the bench) must have the colour in every pixel
//   2n registers below $200 by moves of 16 and 32 bits: 20 INTENA and INTREQ, 21 the screen unit's address, 22 the Copper's own pointer and a jump, 23 behind a SKIP
//   3n every address from $200 to $7FC but $388, $38A, Honig's $250 to $28E (cophonig.c) and Natty's $290 to $29E (copnatty.c), the blitter at work and the CPU reading and writing registers and chip RAM: none of the registers that can be read changes, nor a colour (the pointers take theirs, and are not shown)
//   38 Apollo's new pointer by the Copper, its colours, image and place, the CPU writing the driver's image and colours at the same time; 39 the old one's colours, 3a the new one half transparent by words
//   50 $DFF380, the chipset's own colours: 256 by the Copper, by one long and by two words, whatever BPLCON2 and 3 say, 51 by the CPU, bit 4 off and on, 52 every other one by each of them at the same time,
//   53 the mirrors of the colour registers next to it are what they were, and $DFF380 is read as COLOR00
//   60 a machine without AGA (+chip=8, +chip=0): bit 4 does nothing, and $DFF380 is COLOR00, which the bench sees
//   40 bit 4 off: the same words go to $1FF and below, as on the A1200, 41 with bits 13 to 5 as well
#define COPPER
#include "earegs.c"
enum { LIST = 0xa0000, LIST2 = 0xb0000, COPER = 0x10, ON = 0x13 };
static u16 *cl;
static void at(u32 a) { cl = (u16 *)a; }
static void w16(u32 r, u32 v) { *cl++ = r; *cl++ = v; }
static void w32(u32 r, u32 v) { *cl++ = r | 0x8000; *cl++ = v >> 16; *cl++ = v; }
static void done(void) { w16(0x9c, 0x8000 | COPER); *cl++ = 0xffff; *cl++ = 0xfffe; }
static u32 turns;
static void go(void) { turns = 0; push(); W(0x9c) = COPER; L(0x80) = LIST; W(0x88) = 0; W(0x96) = 0x8280; }
static int busy(void) { if (W(0x1e) & COPER) return 0; if (++turns > 100000) bad(COPER, 0, 0xdff01e); return 1; }      // a Copper that never comes to the end of its list
static void finish(void) { while (busy()) ; W(0x96) = 0x0080; W(0x9c) = COPER; }
static u32 shade(u32 seed, u32 i) { return (seed + i * 0x9e3779b1) >> 7 & 0xffffff; }
static void colour(u32 n, u32 rgb) { picture(SCREEN, n * 0x01010101); LOW(0x45c) = rgb; see(n * 0x01010101); }
static void seen(int colour, int x, int y) { look(0x55555555, colour, y, 2 * x + 1, 2000, 1500); }      // the pointer: 2 clocks a pixel, and the palette's
static void bank(int n, int loct) { W(0x106) = n << 13 | loct << 9; }
static u32 table(int n)                         // an entry of Denise's table, by RDRAM
{
	bank(n >> 5, 0); W(0x104) = 0x0100; const u32 h = W(0x180 + 2 * (n & 31)); bank(n >> 5, 1); const u32 l = W(0x180 + 2 * (n & 31)); W(0x104) = 0; bank(0, 0);
	return (h & 0xf00) << 12 | (h & 0xf0) << 8 | (h & 15) << 4 | (l & 0xf00) << 8 | (l & 0xf0) << 4 | (l & 15);
}
static void ink(int n, u32 v) { bank(n >> 5, 0); W(0x180 + 2 * (n & 31)) = v; bank(0, 0); }      // both nibbles
#define SNAP 11
static void snap(u32 *s)
{
	s[0] = W(0x02) & 0x7ff; s[1] = W(0x10); s[2] = W(0x1c); s[3] = W(0x1e) & ~0x7f8; s[4] = W(0x202); s[5] = L(0x21c); s[6] = LOW(0xdfe1ec); s[7] = *(volatile u16 *)0xdfe1f4;
	s[8] = W(0x264); s[9] = table(8); s[10] = W(0x7c);
}

static void entry(int i, u32 v) { same(v, table(i), 0x380 + (i << 16)); }
static void other_bank(void) { W(0x106) = 7 << 13 | 1 << 9; W(0x104) = 0x0100; }        // $DFF380 looks at neither
static void ecs(void)
{
	stage(0x60);
	W(0x1fc) = ON; W(0x98) = 2; W(0x9a) = 0x7fff; at(LIST); w16(0x769a, 0x8020); w16(0x069a, 0x8004); done(); go(); finish(); same(0x0024, W(0x1c), 0xdff01c);
	W(0x380) = 0x0f0; pause(50); bad(0x0f0, 0, 0x380);                          // PASS, seen in COLOR00; what comes behind it does not count
}

#ifndef COPHONIG                                // cophonig.c has its own
void run(void)
{
	u32 was[SNAP], is[SNAP];
	setup();
	if ((W(0x7c) & 0xff) != 0xf8) ecs();
	W(0x96) = 0x8240; W(0x1fc) = ON; W(0x98) = 2;
	screen(SCREEN, 1); drv(0x104, 0x8003);                                  // 8 bit

	stage(0x10);
	at(LIST); for (int i = 0; i < 256; i++) w32(0x388, (u32)i << 24 | shade(1, i)); done(); go(); finish();
	for (int i = 51; i < 256; i += 51) colour(i, shade(1, i));
	stage(0x11);
	at(LIST); for (int i = 0; i < 256; i += 2) { w16(0x388, i << 8 | shade(2, i) >> 16); w16(0x38a, shade(2, i)); } done(); go();
	do for (int i = 1; i < 256; i += 2) L(0x388) = (u32)i << 24 | shade(2, i); while (busy());
	finish();
	for (int i = 3; i < 256; i += 42) { colour(i, shade(2, i)); colour(i - 1, shade(2, i - 1)); }

	stage(0x20);
	at(LIST); w32(0x9a, 0x80048004); done(); go(); finish();
	same(0x0004, W(0x1c), 0xdff01c); same(4, W(0x1e) & 4, 0xdff01e);
	at(LIST); w16(0x9a, 0x0004); w16(0x9c, 4); done(); go(); finish();
	same(0, W(0x1c), 0xdff01c); same(0, W(0x1e) & 4, 0xdff01e);
	stage(0x21);
	at(LIST); w32(0x1ec, OTHER); done(); go(); finish(); reads(0xdfe1ec, OTHER);
	at(LIST); w16(0x1ec, SCREEN >> 16); w16(0x1ee, SCREEN); done(); go(); finish(); reads(0xdfe1ec, SCREEN);
	stage(0x22);
	at(LIST2); w16(0x9a, 0x8004); done(); at(LIST); w32(0x84, LIST2); w16(0x8a, 0); w16(0x9a, 0x8008); done(); go(); finish(); same(0x0004, W(0x1c), 0xdff01c);
	stage(0x23);
	at(LIST); *cl++ = 0x0001; *cl++ = 0x0001; w32(0x9a, 0x0004800c); w32(0x9a, 0x80200020); done(); go(); finish(); same(0x0024, W(0x1c), 0xdff01c); same(0, W(0x1e) & 0xc, 0xdff01e);

	W(0x29a) = 0x8800; W(0x9e) = 0x8100; ink(8, 0x5a5);
	for (int n = 0; n < 4; n++) {
		stage(0x30 + n);
		salt += n; at(LIST);
		for (u32 r = 0x200; r < 0x7fe; r += 2) if (r != 0x388 && r != 0x38a && (r < 0x24e || r > 0x29e)) { if ((r >> 1 ^ n) & 1) w32(r, r * 0x9e3779b1 + salt); else w16(r, r * 0x9e37 + salt); }
		done(); snap(was); blit_prepare(); go(); if (n < 3) blit_go();
		for (u32 i = 0; busy(); i++) {
			same(0x0024, W(0x1c), 0xdff01c);
			W(0x182) = i; LOW(LIST2 + (i & 1023) * 4) = i; same(i, LOW(LIST2 + (i & 1023) * 4), LIST2);
			if (n == 1) (void)LOW(BSRC + (i * 28 & 8188)); else if (n == 2) W(0x182) = L(0x4);
		}
		finish(); if (n < 3) blit_check();
		snap(is); for (int i = 0; i < SNAP; i++) same(was[i], is[i], i);
	}
	colour(0x55, shade(2, 0x55)); colour(0xaa, shade(2, 0xaa));

	stage(0x38);
	picture(SCREEN, 0x55555555); LOW(0x45c) = shade(2, 0x55); drv(0x184, 0);
	at(LIST); w32(0x1d0, (9 + 16) << 16 | (11 + 8)); for (int i = 0; i < 256; i++) { w16(0x3a8, i); w32(0x3aa, i == 0x42 ? 0x12c0ef : 0x555555); }
	w16(0x390, 0); for (int i = 0; i < 512; i++) w32(0x394, np_long(i, 1)); done(); go();
	for (int i = 0; busy(); i++) { drv(0x300 + (i & 127) * 2, i); drv(0x188 + (i % 6) * 2, i); W(0x800 + (i & 31) * 2) = i; }
	finish(); at(LIST); w32(0x1d0, (9 + 16) << 16 | (11 + 8)); w16(0x394, np_long(0, 1) >> 16); done(); go(); finish();      // (the CPU's image and registers may have been the last)
	seen(0x12c0ef, 9 + 3, 11 + 2);
	stage(0x39);
	for (int i = 0; i < 16; i++) L(0x800 + 4 * i) = 0xffff0000;
	at(LIST); w32(0x3a4, 0); w16(0x3a2, 0x0f0); w16(0x1d0, 20 + 16); done(); go(); finish(); seen(0x00ff00, 20, 11);
	stage(0x3a);
	at(LIST); w16(0x3a8, 0x42); w16(0x3aa, 0xfe); w16(0x3ac, 0x0481); w16(0x390, 0); for (int i = 0; i < 512; i++) { w16(0x394, np_long(i, 0) >> 16); w16(0x396, np_long(i, 0)); }
	done(); go(); finish(); seen(HALF | 0xfe0481, 20 + 3, 11 + 2);
	at(LIST); w16(0x1d0, 16383); done(); go(); finish(); see(0x55555555);

	stage(0x50);
	at(LIST); for (int i = 0; i < 256; i++) w32(0x380, (u32)i << 24 | shade(3, i)); done(); other_bank(); go(); finish();
	for (int i = 0; i < 256; i++) entry(i, shade(3, i));
	at(LIST); for (int i = 0; i < 256; i += 3) { w16(0x380, i << 8 | shade(4, i) >> 16); w16(0x382, shade(4, i)); } done(); other_bank(); go(); finish();
	for (int i = 0; i < 256; i++) entry(i, shade(i % 3 ? 3 : 4, i));
	for (int n = 0; n < 2; n++) {
		stage(0x51); W(0x1fc) = n ? ON : 3; other_bank();
		for (int i = 0; i < 256; i++) L(0x380) = (u32)i << 24 | shade(5 + n, i);
		for (int i = 0; i < 256; i++) entry(i, shade(5 + n, i));
	}
	stage(0x52);
	at(LIST); for (int i = 0; i < 256; i += 2) { w16(0x380, i << 8 | shade(7, i) >> 16); w16(0x382, shade(7, i)); } done(); other_bank(); go();
	do for (int i = 1; i < 256; i += 2) L(0x380) = (u32)i << 24 | shade(7, i); while (busy());
	finish();
	for (int i = 0; i < 256; i++) entry(i, shade(7, i));
	stage(0x53);
	W(0x182) = 0x777; W(0x580) = 0x153; entry(0, 0x115533); *(volatile u16 *)0xdf1380 = 0x253; entry(0, 0x225533); *(volatile u16 *)0xdff780 = 0x353; entry(0, 0x335533);
	L(0x384) = 0x01230456; entry(2, 0x112233); entry(3, 0x445566); entry(1, 0x777777);
	L(0x380) = 0x00123456; entry(0, 0x123456); entry(1, 0x777777); W(0x104) = 0x0100; same(0x135, W(0x380), 0x380); same(0x777, W(0x382), 0x382); W(0x104) = 0;
	L(0x37e) = 0x00000078; L(0x382) = 0x9abc0789; entry(0, 0x789abc); entry(1, 0x777777); entry(2, 0x778899);      // across the two ends

	stage(0x40);
	W(0x1fc) = 3; W(0x9a) = 0x7fff; at(LIST); w16(0x390, 0x123); w16(0x8392, 0x456); w16(0x8588, 0x789); w16(0x769a, 0x8020); done(); go(); finish();
	same(0x112233, table(8), 8); same(0x445566, table(9), 9); same(0x778899, table(4), 4); same(0x0020, W(0x1c), 0xdff01c);
	stage(0x41);
	W(0x1fc) = 0xffff; at(LIST); w16(0x390, 0x321); w16(0x8392, 0x654); done(); go(); finish(); W(0x1fc) = 3;
	same(0x332211, table(8), 8); same(0x665544, table(9), 9);
	colour(0x55, shade(2, 0x55));
	W(0x9a) = 0x7fff; W(0x29a) = 0x0fff;
}
#endif
