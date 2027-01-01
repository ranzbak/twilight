// amiga_sw/EagaTest without AmigaOS: its test pictures, its use of Apollo's screen registers and its flip on the whole machine (run.sh HONIG=1 COH=1 EAGA=1 ROM=eagatest, eagatest.sh).
// COLOR00 is the display, as in honig.c; $Cnn: kick.cpp writes the next nn whole pictures to files that have the number in $458 (tb_kick.sv catches the pixels where the
// scaler takes them).  +param= bits: 1 registers, formats, the way over a P96 screen and back, the pointer   2 the flips   4 sizes 1 to 10   8 sizes 11 to 21
// 64 the Copper above $DFF1FE: EagaTest's own lists (cop.c), and what it checks; 128 with it: a machine whose Copper has no bit 4 must be refused
// 256, 1024, 2048 pictures in chip RAM (run.sh ECHIP=1); 512 with one of them: of 8 MB (+chip8m=1)
// 16 the flip as RiVA does it, YUV in the driver's raster, of 480 and of 360 lines   32 with it: laid out as EagaTest 0.1 did, for 360 lines: the pictures of 480 are wrong then
#include "../../amiga_sw/EagaTest/pic.h"
#define W(r)  (*(volatile u16 *)(0xdff000 + (r)))
#define L(r)  (*(volatile u32 *)(0xdff000 + (r)))
#define B(a)  (*(volatile u8 *)(a))
#define LOW(a) (*(volatile u32 *)(a))
#define DRV(o) (*(volatile u16 *)(0xb80100 + (o)))
#define PARAM LOW(0xf80008)
enum { RTG = 0x40000000, FAST = 0x48000000 };

static void stage(u32 n) { LOW(0x400) = n; W(0x180) = n; }
static void bad(u32 want, u32 got, u32 at) { LOW(0x408) = want; LOW(0x40c) = got; LOW(0x410) = at; W(0x180) = 0xf00; for (;;) ; }
static void same(u32 want, u32 got, u32 at) { if (want != got) bad(want, got, at); }

static u32 er(int n) { return (B(0xe80000 + 4 * n) & 0xf0) | B(0xe80002 + 4 * n) >> 4; }     // autoconfig, as honig.c
static void config(void)
{
	u32 next = RTG, found = 0;
	for (int n = 0; n < 12; n++) {
		const u32 m = er(4), type = er(0), flags = ~er(2) & 255;
		u32 size = type & 7 ? 0x8000 << (type & 7) : 0x800000, at;
		if (m == 0 || m == 255) break;
		if ((type & 0xc0) == 0xc0) { at = type & 0x20 ? 0x200000 : 0xe90000; B(0xe8004a) = 0; B(0xe80048) = at >> 16; continue; }
		if (flags & 0x20) size = 0x1000000 << (type & 7);
		at = (next + size - 1) & -size; next = at + size;
		*(volatile u16 *)0xe80044 = at >> 16; B(0xe80048) = at >> 16;
		found |= at == RTG && size == 0x1000000 ? 1 : at == FAST && size == 0x8000000 ? 2 : 0;
	}
	same(3, found, 0x480);
}
static void blank(int n) { while (n--) { W(0x9c) = 0x20; while (!(W(0x1e) & 0x20)) ; } }      // the vertical blank interrupt's bit, polled
static void shots(u32 number, int n) { LOW(0x458) = number; LOW(0x464) = n; stage(0xc00 + n); }
static void shot(void) { while (LOW(0x464)) ; }           // kick.cpp counts it down
static void shoot(u32 number) { shots(number, 1); shot(); }

static char line3[12], name[12];                // (in Fast RAM: this is a ROM)
static char *dec(char *d, int n) { int on = 0; for (int k = 1000; k; k /= 10) if (n / k || on) { *d++ = '0' + n / k; n %= k; on = 1; } return d; }
static void draw(struct pic *p, int nr, u32 at)
{
	pic_make(p, nr, (u8 *)at, pic_bytes(nr));
	char *d = dec(name, p->w); *d++ = 'X'; *dec(d, p->h) = 0;
	line3[0] = 'N'; line3[1] = 'R'; line3[2] = ' '; *dec(line3 + 3, nr) = 0;
	test_picture(p, name, line3);
}
static void show(int nr, u32 at)
{
	struct pic p;
	stage(nr);
	draw(&p, nr, at);
	saga_show(pic_mode(nr), &p);
	same(pic_mode(nr), BACK_W(0x1f4), 0xdfe1f4); same((u32)p.at, BACK_L(0x1ec), 0xdfe1ec);
	struct rate r = { 0, 0, 0 };                     // the raster is this size's, and one picture a blank
	int b = 0;
	blank(1); shots(nr, 1);
	while (LOW(0x464) || b < 2) { rate_look(&r); if (W(0x1e) & 0x20) { W(0x9c) = 0x20; b++; } }
	if (r.top < size[nr / 10].lines - 3 || r.top >= size[nr / 10].lines) bad(size[nr / 10].lines - 1, r.top, 0xdff204);
	if (r.frames < b - 1 || r.frames > b + 1) bad(b, r.frames, 0xdff204);
}
// a screen as minimig.card sets it up (sim/eaga/show_tb.sv): 320 x 40 in 16 bit, 800 bytes a row, no size of Apollo's.  Clocks a pixel: 2, or 8 for a picture in chip RAM,
// for 2 would be 91 MB/s and the SDRAM gives 57
static void p96_at(u32 at, int clocks)
{
	const u16 set[][2] = { {0x04, clocks - 1}, {0x06, 1}, {0x08, 800}, {0x0a, 320}, {0x0c, 0xfff}, {0x68, 400 * clocks - 1}, {0x6a, 80 * clocks - 1}, {0x6c, 8}, {0x6e, 40}, {0x70, 47}, {0x72, 7}, {0x74, 1}, {0x76, 3} };
	DRV(0x78) = 0;
	for (u32 i = 0; i < sizeof set / sizeof *set; i++) DRV(set[i][0]) = set[i][1];
	DRV(0x00) = at >> 16 & 0xff; DRV(0x02) = at; DRV(0x7a) = 1; DRV(0x78) = 1;
}
static void p96(u32 at) { p96_at(at, 2); }
static void p96_640(int lines, u32 at)           // 640 x 480 or 360 in 16 bit, 1280 bytes a row: minimig.card's SetCrtc with the times of Picasso96Settings, 4 clocks a pixel
{
	const int total = lines == 480 ? 4 * 1096 : 4 * 1512, last = lines == 480 ? 518 - 2 : 376 - 2, sync = lines == 480 ? 12 : 3;
	const u16 set[][2] = { {0x04, 3}, {0x06, 1}, {0x08, 1280}, {0x0a, 640}, {0x0c, 0xfff}, {0x68, total - 1}, {0x6a, total - 4 * 640 - 1}, {0x6c, 4 * 16}, {0x6e, 4 * (16 + 64)},
		{0x70, last}, {0x72, last - lines}, {0x74, sync}, {0x76, sync + 5} };
	DRV(0x78) = 0;
	for (u32 i = 0; i < sizeof set / sizeof *set; i++) DRV(set[i][0]) = set[i][1];
	DRV(0x00) = at >> 16 & 0xff; DRV(0x02) = at; DRV(0x7a) = 1; DRV(0x78) = 1;
}
static void counted(u32 at, u32 salt) { for (int i = 0; i < 800 * 40; i += 4) *(volatile u32 *)(at + i) = i * 0x10001 + salt; }

// ---- the Copper's part, as amiga.c's: everything that a program can check, and four pictures for look.py
enum { CLIST = 0x80000, CNONE = 0x90000, CTONE = 0x90010 };
static void clist(void) { cop_begin((u16 *)CLIST, 0, 0, 40, CNONE); }
static void crun(void) { cop_end(); __asm__ volatile("nop\n cpusha %%dc\n nop" ::: "memory"); L(0x80) = CLIST; W(0x96) = 0x8280; blank(2); }
static u32 colour(int n) { while ((L(4) >> 8 & 0x7ff) < 150 || (L(4) >> 8 & 0x7ff) > 240) ; return table_get(n); }
static void engine(void) { for (int n = 0; W(2) & 0x4000 || W(0x264) & 1; n++) if (n > 1000000) bad(0, 1, 0xdff264); }
static void coppers(u32 mem)
{
	struct pic p;
	const u32 mine = mem + 640 * 360 * 2, tex = mine + SQUARE * 128;
	stage(0x50);
	for (int i = 0; i < 16; i += 4) LOW(CNONE + i) = 0;
	tone_make((u8 *)CTONE);
	W(0x96) = 0x8200; W(0x29c) = 0xfff;
	const u32 was = colour(PROBE), dma = W(2) & 0x7ff, ints = W(0x1c);
	clist(); if (PARAM & 128) ((volatile u16 *)CLIST)[1] = 0; cop_probe(); crun();
	if (PARAM & 128) { same(was, colour(PROBE), PROBE); same(dma | 0x80, W(2) & 0x7ff, 0xdff002); same(ints, W(0x1c), 0xdff01c); same(0, W(0x202), 0xdff202); return; }
	same(PROBE_RGB, colour(PROBE), PROBE);
	clist(); cop_table(); crun();
	for (int n = 240; n < 256; n++) same(cop_shade(n), colour(n), n);
	stage(0x51);
	for (int ch = 15; ch > 3; ch -= 11) {
		const int bit = 1 << (ch - 4);
		clist(); cop_bars(); cop_tone(ch, CTONE, 1); crun(); same(bit, W(0x202), 0xdff202); same(bit, W(0x21e), 0xdff21e);
		clist(); cop_bars(); cop_tone(ch, 0, 0); crun(); same(0, W(0x202), 0xdff202); W(0x29c) = bit; blank(1); same(0, W(0x21e), 0xdff21e);
	}
	stage(0x52);
	pic_make(&p, 111, (u8 *)mem, COP_ROOM); saga_palette(); cop_rainbow_picture(&p); saga_show(0x0b01, &p);
	clist(); cop_bars(); crun(); blank(10); shoot(5000000);
	stage(0x53);
	clist(); crun();
	pic_make(&p, 112, (u8 *)mem, COP_ROOM); cop_picture(&p, "COPPER AND 3D ENGINE", "RIGHT: TWO EQUAL SQUARES", "LEFT: CPU. OTHER: COPPER");
	for (int i = 0; i < SQUARE * 128; i += 4) LOW(mine + i) = 0;
	box(&p, LEFT_X, SQUARE_Y, SQUARE, SQUARE, 0); box(&p, RIGHT_X, SQUARE_Y, SQUARE, SQUARE, 0);
	tex_make((u8 *)tex);
	__asm__ volatile("nop\n cpusha %%dc\n nop" ::: "memory");
	const u32 left = mem + SQUARE_Y * p.bpr + 2 * LEFT_X, right = mem + SQUARE_Y * p.bpr + 2 * RIGHT_X;
	square_draw(tex, mine, 128, 0); square_draw(tex, left, p.bpr, 0); engine();
	saga_show(0x0b02, &p);
	if (square_same(mine, 128, right, p.bpr)) bad(0, 1, right);          // not drawn yet
	clist(); square_draw(tex, right, p.bpr, 1); crun(); engine();
	__asm__ volatile("nop\n cpusha %%dc\n nop" ::: "memory");
	if (!square_same(mine, 128, right, p.bpr)) bad(1, 0, right);
	if (!square_same(mine, 128, left, p.bpr)) bad(1, 0, left);
	shoot(5000001);
	for (int new = 0; new < 2; new++) {
		stage(0x54 + new);
		clist(); crun();
		box(&p, 0, 0, p.w, p.h, 0x202020); cop_boxes(&p, new ? 32 : 16);
		pointer_hide(); if (!new) pointer_image();
		clist(); if (new) cop_new_pointer(); else cop_pointer(); cop_place(POINT_X, POINT_Y); crun();
		same((POINT_X + 16) << 16 | (POINT_Y + 8), BACK_L(0x1d0), 0xdfe1d0); blank(1);
		shoot(5000002 + new);
	}
	clist(); crun(); pointer_hide();
	W(0x96) = 0x0080;
}

// ---- pictures in chip RAM (EAGA_CHIP, S08), in the middle of other things
enum { PIC8 = 0x1e1006, PIC16 = 0xa0000, PICV = 0x120000, ROWS = 128 };       // 320x256x8, not on a line; 640x400x16; 640x480x8 and others
static void to_chip(u32 to, u32 from, u32 bytes) { for (u32 i = 0; i < bytes; i += 4) LOW(to + i) = LOW(from + i); }
static void chip_pic(int nr, u32 at, u32 mem) { struct pic p; draw(&p, nr, mem); to_chip(at, mem, pic_bytes(nr)); }
static void next(int nr, u32 at, u32 number)     // written in the middle of the picture that is on: the very next one is it
{
	struct pic p;
	stage(0x600 | nr);
	pic_make(&p, nr, (u8 *)at, pic_bytes(nr));
	while (saga_line() > 100) ;
	while (saga_line() < 200) ;
	saga_show(pic_mode(nr), &p); shoot(number + 1000 * (number < 7000000 ? ++LOW(0x474) : 0));      // (each has a file of its own)
}
static void chips(u32 mem, u32 card)
{
	static const struct saga none = { 0, 0, 0, 0 };
	const u32 up = PARAM & 512 ? 0x400000 : 0, top = up ? 0x800000 : 0x200000;      // (8 MB: the big ones above 2 MB)
	struct pic p;
	struct saga was;
	if (LOW(0x470) >> 8 != 0x533038) LOW(0x474) = 0;
	saga_palette();
	stage(0x60); chip_pic(31, PIC8, mem);
	pic_make(&p, 31, (u8 *)PIC8, pic_bytes(31)); saga_show(0x0301, &p); blank(12);
	if (PARAM & 256) {
		next(31, PIC8, 31);
		const int n = LOW(0x470) == 0x53303801 ? 4 : LOW(0x470) == 0x53303804 ? 0 : 1;   // a reset in the middle of such a picture: the keyboard's, the board's
		if (n) { while (saga_line() > 100) ; while (saga_line() < 150) ; LOW(0x470) = 0x53303800 + n; W(0x180) = 0xa00 + n; for (;;) ; }
		stage(0x61); chip_pic(51, PICV + up, mem); next(51, PICV + up, 51);
		stage(0x62); chip_pic(42, PIC16 + up, mem); next(42, PIC16 + up, 42);
		// the chipset with a display, a list and the blitter beside it
		stage(0x63);
		LOW(CNONE) = LOW(CNONE + 4) = LOW(CNONE + 8) = LOW(CNONE + 12) = 0;
		cop_begin((u16 *)CLIST, PIC16, PICV, 40, CNONE); cop_bars(); cop_end(); __asm__ volatile("nop\n cpusha %%dc\n nop" ::: "memory"); L(0x80) = CLIST; W(0x96) = 0x83c0; blank(2);
		L(0x40) = 0x0e000000; L(0x50) = L(0x4c) = L(0x48) = PIC16; L(0x60) = L(0x64) = 0; W(0x58) = 0;          // reads, 1024 rows of 64 words
		next(42, PIC16 + up, 42);
		if (!(W(2) & 0x4000)) bad(0x4000, W(2), 0xdff002);          // (it was there all the time)
		W(0x96) = 0x03c0;
	}
	if (PARAM & 1024) {
		// other formats and steps; Fast RAM between two of them
		stage(0x64); chip_pic(34, PICV + up, mem); next(34, PICV + up, 34);
		draw(&p, 11, mem); next(11, mem, 11); next(34, PICV + up, 34);
		stage(0x65); draw(&p, 38, mem); to_chip(PICV + up, mem, pic_bytes(38)); next(38, PICV + up, 38);
		// over the end: the rows before it are right, behind it is what the SDRAM has there.  8 MB: and over the joins of its banks
		stage(0x66); draw(&p, 31, mem);
		if (up) for (u32 at = 0x1f6000; at < 0x600000; at += 0x200000) { to_chip(at, mem, pic_bytes(31)); next(31, at, 31); }
		to_chip(top - ROWS * 320, mem, ROWS * 320); next(31, top - ROWS * 320, 7000000 + 1000 * ROWS + 31); next(31, PIC8, 31);
		// a program's own address in the driver's raster, and the driver's again
		stage(0x67); saga_put(&none); blank(12); counted(card, 0); p96_at(card, 8); blank(3); shoot(3000000);
		saga_get(&was); counted(PICV, 0x5a5a5a5a); L(0x1ec) = PICV; blank(3); shoot(3000002); saga_put(&was); blank(3); shoot(3000003);
		DRV(0x78) = 0; blank(3);
	}
	if (PARAM & 2048) {                              // more than the SDRAM can give: not right, and the next one is
		stage(0x68); chip_pic(181, PIC16 + up, mem); next(181, PIC16 + up, 6000181); next(31, PIC8, 31); next(181, PIC16 + up, 6000181); draw(&p, 11, mem); next(11, mem, 11);
	}
}

// ---- the critic's (+param=4096, with 512 of 8 MB; bits 13 to 15: only part 1 to 7, 10 10 6 6 6 6 4 pictures): what S08's own legs leave out.  4096 alone: every format at odd places, the CPU's stores without a flip, a storm of modes, the CPU's RESET
static void __attribute__((noinline)) cpu_reset(void)            // called with the stack in chip RAM
{
	__asm__ volatile("nop\n reset\n move.w #2000,%%d0\n1: dbra %%d0,1b\n move.b #3,0xbfe201\n move.b #2,0xbfe001\n nop" ::: "d0", "cc");
	config(); W(0x1dc) = 0x20;
}
static void crits(u32 mem, u32 card)
{
	const u32 up = PARAM & 512 ? 0x400000 : 0, at = PICV + up;
	const int part = PARAM >> 13 & 7;
	static const struct { u16 nr; u16 off; } f[] = { {31, 1}, {31, 15}, {41, 7}, {42, 2}, {42, 14}, {33, 6}, {34, 1}, {34, 15}, {35, 2}, {35, 14}, {36, 4}, {36, 12}, {37, 10}, {38, 6}, {162, 8}, {96, 0}, {85, 6}, {151, 3}, {141, 13} };
	struct pic p;
	u32 r = 0x1234567;
	LOW(0x474) = 0;
	saga_palette();
	draw(&p, 11, mem); saga_show(0x0101, &p); blank(12);
	for (u32 i = 0; i < sizeof f / sizeof *f; i++) { if (part && part != (i < 10 ? 1 : 2)) continue; stage(0x80 + i); chip_pic(f[i].nr, at + f[i].off, mem); next(f[i].nr, at + f[i].off, f[i].nr); }
	if (!part || part == 2) {
	stage(0xa0);                                    // no flip, no push: the stores, and nothing on the bus behind them
	for (u32 i = 0; i < pic_bytes(42); i += 4) LOW(at + i) = 0x12345678;
	draw(&p, 42, mem); pic_make(&p, 42, (u8 *)at, pic_bytes(42)); saga_show(0x0402, &p); blank(3);
	while (saga_line() < 300) ;
	LOW(0x458) = 42 + 1000 * ++LOW(0x474);
	to_chip(at, mem, pic_bytes(42));
	for (volatile int i = 0; i < 1; i++) ;
	blank(1); shoot(LOW(0x458));
	}
	for (int k = 0; k < 8; k++) {                   // a storm: any mode, any address, at any time
		static const u16 m[] = { 0, 0x0301, 0x0402, 0x0501, 0x0b02, 0x0d01, 0x1201, 0x0305, 0x0006, 0x0404 };
		static const u32 a[] = { 0, PICV + 0x1234, 0x1ff800, 0x7ff001, FAST + 0x400000, FAST + 0x433333, 0x200000, 0xc00000, RTG + 0x300000, 0x9000000 };
		if (part && part != 3 + k / 2) { r += 77; continue; }
		stage(0xb0 + k);
		for (int i = 0; i < 150; i++) {
			r = r * 0x9e3779b1 + 0x1234567;
			if (r >> 30 == 0) W(0x1f4) = m[(r >> 8 & 0xff) % 10]; else if (r >> 30 == 1) L(0x1ec) = a[(r >> 8 & 0xff) % 10]; else if (r >> 30 == 2) { W(0x1e6) = r >> 8; } else { W(0x1f4) = m[(r >> 8 & 0xff) % 10]; L(0x1ec) = a[(r >> 16 & 0xff) % 10]; }
			for (u32 n = k & 1 ? r >> 4 & 0x3ff : r >> 4 & 0xf; n; n--) (void)W(6);
		}
		const int nr = k & 2 ? 31 : 42;
		chip_pic(nr, at, mem); pic_make(&p, nr, (u8 *)at, pic_bytes(nr)); saga_show(pic_mode(nr), &p); blank(12);
		next(nr, at, nr); draw(&p, 11, mem); next(11, mem, 11); next(nr, at, nr);
	}
	for (int k = 0; k < 4; k++) {                   // the CPU's RESET instruction in the middle of such a picture
		if (part && part != 7) break;
		stage(0xc0 + k);
		while (saga_line() > 100) ;
		while (saga_line() < 120 + 31 * k) ;
		__asm__ volatile("move.l %%sp,%%a2\n lea 0x4000,%%sp\n jsr (%0)\n move.l %%a2,%%sp" :: "a"(cpu_reset) : "d0", "d1", "a0", "a1", "a2", "cc", "memory");
		blank(3); saga_palette(); pic_make(&p, 42, (u8 *)at, pic_bytes(42)); chip_pic(42, at, mem); saga_show(0x0402, &p); blank(12); next(42, at, 42);
	}
}

void run(void)
{
	stage(0); config();
	__asm__ volatile("movec %0,%%dtt0\n lea 0x48100000,%%sp\n jmp tests" :: "d"(0x00ffc020));      // copyback, as SetPatch has it; the stack from chip to Fast RAM
}
__attribute__((used)) void tests(void)
{
	static const struct saga none = { 0, 0, 0, 0 };
	const u32 mem = FAST + 0x400000, card = RTG + 0x300000;
	struct pic p, q;
	struct saga was;

	blank(10);                                       // the raster jumps into step after the chipset's first eight pictures: not in a test
	if (PARAM & 1) {
		static const u8 nr[] = { 112, 111, 113, 114, 115, 116, 117, 118 };
		u32 reg = 0, want = 0, got = 0;
		stage(1);
		if (!saga_there()) bad(1, 0, 0xdfe1e6);
		if (!saga_registers(&reg, &want, &got)) bad(want, got, 0xdfe000 + reg);
		saga_get(&was); same(0, was.mode, 0xdfe1f4);
		saga_palette();
		for (u32 i = 0; i < sizeof nr; i++) show(nr[i], mem);
		stage(2); saga_put(&was); blank(3);              // the chipset's again
		// over a P96 screen: a program's own size, and back; its picture in the driver's raster, and back
		counted(card, 0);
		stage(3); p96(card); blank(3); shoot(3000000);
		saga_get(&was); same(2, was.mode, 0xdfe1f4); same(card, was.at, 0xdfe1ec);
		stage(4); show(32, mem);
		stage(5); saga_put(&was); blank(3); shoot(3000001);
		same(2, BACK_W(0x1f4), 0xdfe1f4); same(card, BACK_L(0x1ec), 0xdfe1ec);
		counted(mem, 0x5a5a5a5a);
		stage(6); L(0x1ec) = mem; blank(3); shoot(3000002);     // as RiVA and the samples that open a screen
		stage(7); saga_put(&was); blank(3); shoot(3000003);
		stage(8); DRV(0x78) = 0; blank(3);
		// the old pointer over a size of Apollo's
		stage(9); draw(&p, 112, mem); saga_show(0x0b02, &p);
		pointer_image(); pointer_at(20, 10); blank(3); shoot(4000000);
		pointer_at(604, 324); blank(3); shoot(4000001);
		pointer_hide(); blank(3); shoot(4000002);
		stage(10); saga_put(&none); blank(3);
	}
	if (PARAM & 2) for (int c = 0; c < 2; c++) {             // in Fast RAM, through the cache; in the card
		const u32 at = c ? card : mem;
		const int from = c ? 160 : 1;                   // (the card's bar begins at the right side)
		stage(0x20 + c);
		pic_make(&p, 112, (u8 *)at, 0x80000); pic_make(&q, 112, (u8 *)at + 0x80000, 0x80000);
		flip_start(&p, "FAST RAM"); flip_start(&q, "FAST RAM");
		saga_show(0x0b02, &p); blank(12);               // (the raster follows after eight pictures)
		for (int n = from; n < from + 12; n++) {
			const struct pic *b = n & 1 ? &q : &p;
			flip_draw(b, n); blank(1); L(0x1ec) = (u32)b->at;          // draw, wait for the blank, flip: this blank's picture is n
			if (n == from + 2) { shots(1112000 + n + 1, 8); }     // caught from the next one on: n + 1, n + 2 ...
		}
		blank(3); saga_put(&none); blank(3);
	}
	if (PARAM & 16) for (int m = 0; m < 4; m++) {            // 480 lines, 360; from Fast RAM and from the card
		const int lines = m & 2 ? 360 : 480, rows = PARAM & 32 ? 360 : lines, one = 1280 * rows;
		const u32 at = m & 1 ? card : mem;
		const int from = m & 1 ? 160 : 0;               // (the card's pictures have other numbers)
		struct rate r = { 0, 0, 0 };
		stage(0x40 + m);
		for (int i = 0; i < 3 * 1280 * 480; i += 4) *(volatile u32 *)(at + i) = 0x5a5a5a5a;        // what was there before
		if (!pic_rows(&p, 116, (u8 *)at, one, rows) || !pic_rows(&q, 116, (u8 *)at + one, one, rows)) bad(1, 0, at);
		flip_start(&p, "FAST RAM"); flip_start(&q, "FAST RAM");
		p96_640(lines, RTG + 0x200000); saga_show(0x0006, &p); blank(3);
		while (!rate_look(&r)) ;
		r.top = 0;
		for (int n = from; n < from + 7; n++) {
			const struct pic *b = n & 1 ? &q : &p;
			flip_draw(b, n); L(0x1ec) = (u32)b->at;                    // draw, write, wait for the new picture: it is n
			while (!rate_look(&r)) ;
			if (n == from + 2) shots(2000000 + 1000 * lines + n + 1, 3);
		}
		if (r.top < lines || r.top >= lines + 128) bad(lines, r.top, 0xdff204);
		shot(); saga_put(&none); DRV(0x78) = 0; blank(3);
	}
	if (PARAM & (256 | 1024 | 2048)) chips(mem, card);
	if (PARAM & 4096) crits(mem, card);
	if (PARAM & 64) coppers(mem);
	if (PARAM & 4) for (int s = 1; s <= 10; s++) show(10 * s + 2, mem);
	if (PARAM & 8) for (int s = 11; s <= SIZES; s++) show(10 * s + 2, mem);
	stage(0x0f0);
	for (;;) ;
}
