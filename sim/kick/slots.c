// What is left of slot 1 of the SDRAM controller (run.sh ROM=slots EXTRA=slots.sv +slots=<file>; slots_fit.c): screens that the chipset shows,
// each with work for the blitter, the Copper, Paula and the CPU.  A step is 100 + 10 * screen + load:
//   screen 0 blank  1 hires, 4 planes, FMODE 3 and the pointer (Workbench)  2 lores, 8 planes, FMODE 3, 8 sprites of 64 pixels
//          3 hires, the same   4 super hires, the same   5 hires, 4 planes, FMODE 0, 8 sprites of 16
//   load   0 nothing  1 the CPU writes chip RAM  2 copies in it  3 reads the ROM  4 copies at $240000 (SDRAM Fast RAM; with 8 MB chip RAM)
//          5 as 1, with the blitter (A, B, C, D), a register by the Copper every 8 colour clocks, and four channels of Paula
//          6 as 5, the blitter in front of the CPU   7 as 5 without the CPU's writes
// PARAM bit 3: planes, blits and the CPU's chip RAM above 2 MB (+chip8m=1); bits 8-13: without these screens
typedef unsigned char u8; typedef unsigned short u16; typedef unsigned int u32;
#define W(r)  (*(volatile u16 *)(0xdff000 + (r)))
#define L(r)  (*(volatile u32 *)(0xdff000 + (r)))
#define B(a)  (*(volatile u8 *)(a))
#define LOW(a) (*(volatile u32 *)(a))
#define PARAM LOW(0xf80008)
enum { LIST = 0xa0000, SPR = 0x98000 };
static u32 chip;
static void stage(u32 n) { LOW(0x400) = n; W(0x180) = n; }
static void push(void) { __asm__ volatile("nop\n cpusha %%dc\n nop" ::: "memory"); }
static void idle(void) { while (W(2) & 0x4000) ; }
static u32 er(int n) { return (B(0xe80000 + 4 * n) & 0xf0) | B(0xe80002 + 4 * n) >> 4; }
static void config(void)                        // the Zorro II memory to $200000, a card to $E90000, Zorro III from $40000000
{
	for (u32 at = 0x40000000, n = 0; n < 12 && er(4) != 0 && er(4) != 255; n++) {
		const u32 type = er(0);
		if ((type & 0xc0) == 0xc0) { B(0xe8004a) = 0; B(0xe80048) = type & 0x20 ? 0x20 : 0xe9; continue; }
		const u32 size = ~er(2) & 0x20 ? 0x1000000 << (type & 7) : type & 7 ? 0x8000 << (type & 7) : 0x800000;
		at = (at + size - 1) & -size;
		*(volatile u16 *)0xe80044 = at >> 16; B(0xe80048) = at >> 16;
		at += size;
	}
}
static u16 *cl;
static void mv(u32 r, u32 v) { *cl++ = r; *cl++ = v; }
static void ptr(u32 r, u32 v) { mv(r, v >> 16); mv(r + 2, v); }
static void screen(int s, int busy)
{
	static const u16 con0[] = { 0x0201, 0xc201, 0x0211, 0x8211, 0x0251, 0xc201 };
	const int wide = s != 5;
	cl = (u16 *)LIST;
	mv(0x1fc, wide ? 15 : 0); mv(0x100, con0[s]); mv(0x102, 0); mv(0x104, 0); mv(0x106, 0);
	mv(0x8e, 0x2c81); mv(0x90, 0x2cc1); mv(0x92, s == 2 || s == 3 || s == 4 || s == 1 ? 0x38 : 0x3c); mv(0x94, s == 2 ? 0xa0 : s == 1 || s == 3 || s == 4 ? 0xc8 : 0xd4);
	mv(0x108, 0); mv(0x10a, 0);
	for (int p = 0; p < 8; p++) ptr(0xe0 + 4 * p, chip + 0x10000 * p);
	for (int p = 0; p < 8; p++) ptr(0x120 + 4 * p, s == 1 && p ? SPR + 0x1800 : s == 0 ? SPR + 0x1800 : SPR);
	if (busy) for (int y = 0x1a; y < 0x100; y++) { *cl++ = y << 8 | 1; *cl++ = 0xfffe; for (int i = 0; i < 24; i++) mv(0x180 + 2 * (i & 15) + 2, i * y); }
	*cl++ = 0xffff; *cl++ = 0xfffe;
	// 256 lines of sprite: 64 pixels (the words 0 and 4 are POS and CTL) or 16
	volatile u16 *q = (u16 *)SPR;
	for (int i = 0; i < 0x900; i++) q[i] = 0x5a5a;
	q[0] = 0x2c60; q[wide ? 4 : 1] = 0x2c02;
	for (int i = 0; i < 16; i++) q[0xc00 + i] = 0;
	push();
	L(0x80) = LIST; W(0x88) = 0; W(0x96) = 0x83a0;
}
// a loop of its own each: the stack is in chip RAM
static void __attribute__((noinline)) spin(u32 n) { do __asm__ volatile("nop"); while (--n); }
static void __attribute__((noinline)) store(u32 *d, u32 n) { do { d[0] = n; d[1] = n; d[2] = n; d[3] = n; __asm__ volatile("" ::: "memory"); d += 4; } while (--n); }
static u32 __attribute__((noinline)) fetch(const u32 *s, u32 n) { u32 x = 0; do { x += s[0] + s[4] + s[8] + s[12]; s += 16; } while (--n); return x; }
static void __attribute__((noinline)) copy(const u32 *s, u32 *d, u32 n) { do { const u32 a = s[0], b = s[1], c = s[2], e = s[3]; d[0] = a; d[1] = b; d[2] = c; d[3] = e; __asm__ volatile("" ::: "memory"); s += 4; d += 4; } while (--n); }
static u32 vpos(void) { return L(4) >> 8 & 0x1ff; }
void run(void)
{
	stage(0); config();
	__asm__ volatile("movec %0,%%dtt0" :: "d"(0x00ffc020));      // copyback everywhere, as SetPatch has it
	__asm__ volatile("movec %0,%%cacr\n cinva %%bc" :: "d"(0x80008000));
	chip = PARAM & 8 ? 0x400000 : 0x100000;
	static const u8 loads[6] = { 0x1f, 0xff, 0xff, 0xff, 0xff, 0xe3 };
	for (int s = 0; s < 6; s++) for (int l = 0; l < 8; l++) {
		if (!(loads[s] >> l & 1) || (PARAM >> 8 >> s & 1)) continue;
		idle(); W(0x96) = 0x07ff;
		screen(s, l >= 5);
		if (l >= 5) for (int c = 0; c < 4; c++) { L(0xa0 + 16 * c) = 0x60000 + 0x1000 * c; W(0xa4 + 16 * c) = 0x400; W(0xa6 + 16 * c) = 124; W(0xa8 + 16 * c) = 0; }
		if (l >= 5) W(0x96) = 0x824f;
		W(0x96) = l == 6 ? 0x8400 : 0x0400;
		while (vpos() != 0x10) ;
		while (vpos() == 0x10) ;
		stage(100 + 10 * s + l);
		u32 k = 0, from = vpos(), turned = 0;
		for (;;) {
			const u32 v = vpos();
			if (v < from) turned = 1;
			if (turned && v >= 0x10) break;
			from = v;
			if (l >= 5 && !(W(2) & 0x4000)) { L(0x40) = 0x0ffe0000; L(0x44) = 0xffffffff; L(0x50) = chip + 0x80000; L(0x4c) = chip + 0x88000; L(0x48) = chip + 0x90000; L(0x54) = chip + 0x98000; L(0x60) = 0; L(0x64) = 0; W(0x58) = 256 << 6 | 32; }
			switch (l) {
			case 0: case 7: spin(1000); break;
			case 1: case 5: case 6: store((u32 *)(chip + 0xa0000 + (k & 7) * 0x400), 0x40); break;
			case 2: copy((u32 *)(chip + 0xa0000), (u32 *)(chip + 0xa8000), 0x40); break;
			case 3: fetch((u32 *)(0xf80000 + (k & 127) * 0x1000), 0x40); break;
			case 4: copy((u32 *)(0x240000 + (k & 31) * 0x1000), (u32 *)(0x280000 + (k & 31) * 0x1000), 0x100); break;
			}
			k++;
		}
		stage(1);
	}
	idle(); W(0x96) = 0x07ff; stage(0x70);
}
