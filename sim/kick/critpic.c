// Critic of S08: 16 channels of Natty, 16 bit stereo, beside a picture from chip RAM, the heaviest chipset screen, the blitter in front, a Copper list, sprites and the CPU in chip RAM
// (run.sh ECHIP=1 NATTY=1 NCOH=1 ROM=critpic; ../crit_s08/all.sh).  The bench (+fill) compares every sample that a channel takes; the lines ASK give a line's clocks (LINE) and the
// samples that were late; DRY the pixels for which the picture's FIFO had nothing.  The rings stand still: 4078 frames, twice round the bench's numbers.
//   step $10 + picture * 4 + load * 2 + period:  picture 0 none, 1 640x400x16, 2 640x480x16, 3 1280x1024x8 (more than there is), 4 640x400x16 in Fast RAM
//   load 0 the CPU alone, in chip RAM; 1 super hires, 8 planes, FMODE 15, 8 sprites, Copper, blitter with four channels and BLTPRI.  Period 59 (60 kHz), 32 (110 kHz)
// PARAM: bits 4, 5 where the samples are: 0 chip RAM, 1 DDR3, 2 SDRAM Fast RAM, 3 chip RAM and the CPU reads the ROM; bit 6: only the steps with load 1 and period 32
#define FILL_RUN run_fill
#include "nattyfill.c"
#define PARAM LOW(0xf80008)
enum { CL = 0x20000, SPR = 0x30000, PLANES = 0x100000, BLT = 0x180000, RINGS = 0x40000, WIDE = 4078 };
static u16 *cl;
static void mv(u32 r, u32 v) { *cl++ = r; *cl++ = v; }
static void ptr(u32 r, u32 v) { mv(r, v >> 16); mv(r + 2, v); }
static void heavy(void)                         // as slots.c's screen(4, 1)
{
	cl = (u16 *)CL;
	mv(0x1fc, 15); mv(0x100, 0x0251); mv(0x102, 0); mv(0x104, 0); mv(0x106, 0);
	mv(0x8e, 0x2c81); mv(0x90, 0x2cc1); mv(0x92, 0x38); mv(0x94, 0xc8); mv(0x108, 0); mv(0x10a, 0);
	for (int p = 0; p < 8; p++) { ptr(0xe0 + 4 * p, PLANES + 0x10000 * p); ptr(0x120 + 4 * p, SPR); }
	for (int y = 0x1a; y < 0x100; y++) { *cl++ = y << 8 | 1; *cl++ = 0xfffe; for (int i = 0; i < 24; i++) mv(0x182 + 2 * (i & 7), i * y); }
	*cl++ = 0xffff; *cl++ = 0xfffe;
	for (int i = 0; i < 0x900; i++) ((u16 *)SPR)[i] = 0x5a5a;
	((u16 *)SPR)[0] = 0x2c60; ((u16 *)SPR)[4] = 0x2c02;
	__asm__ volatile("nop\n cpusha %%dc\n nop" ::: "memory");
	L(0x80) = CL; W(0x88) = 0; W(0x96) = 0x87e0;
}
static void blit(void) { if (W(2) & 0x4000) return; L(0x40) = 0x0ffe0000; L(0x44) = 0xffffffff; L(0x50) = BLT; L(0x4c) = BLT + 0x8000; L(0x48) = BLT + 0x10000; L(0x54) = BLT + 0x18000; L(0x60) = 0; L(0x64) = 0; W(0x58) = 256 << 6 | 32; }
static void __attribute__((noinline)) copy(const u32 *s, u32 *d, u32 n) { do { const u32 a = s[0], b = s[1], c = s[2], e = s[3]; d[0] = a; d[1] = b; d[2] = c; d[3] = e; __asm__ volatile("" ::: "memory"); s += 4; d += 4; } while (--n); }
static u32 __attribute__((noinline)) fetch(const u32 *s, u32 n) { u32 x = 0; do { x += s[0] + s[4] + s[8] + s[12]; s += 16; } while (--n); return x; }
static void step(int pic, int load, int per, u32 at, int rom)
{
	static const u16 mode[] = { 0, 0x0402, 0x0502, 0x1201, 0x0402 };
	W(0x96) = 0x03e0;
	if (load) heavy();
	W(0x1e6) = 0; L(0x1ec) = pic == 4 ? FAST + 0x400000 : pic == 3 ? 0x1000 : PLANES; W(0x1f4) = mode[pic];
	W(0x9c) = 0x20; while (!(W(0x1e) & 0x20)) ;
	W(0x9c) = 0x20; while (!(W(0x1e) & 0x20)) { if (load) blit(); }
	for (int c = 0; c < 16; c++) {
		volatile u32 *const r = CHAN(c);
		r[0] = at + 0x4000 * c + 0x30; r[1] = WIDE / 2; r[2] = 0x08080005; *(volatile u16 *)(r + 3) = per ? 32 : 59;
	}
	stage(0x10 + 4 * pic + 2 * load + per);
	W(0x96) = 0x820f; W(0x296) = 0x8fff;
	for (int k = 0, n = 0; n < 2; k++) {        // two pictures, or a few more: a blit with BLTPRI holds the CPU for longer than one
		if (W(0x1e) & 0x20) { W(0x9c) = 0x20; n++; }
		if (load) blit();
		if (rom) fetch((u32 *)(0xf80000 + (k & 127) * 0x1000), 0x40); else copy((u32 *)(0x28000), (u32 *)(0x2c000), 0x40);
	}
	stage(0x40); W(0x96) = 0x000f; W(0x296) = 0x0fff; pause(200);
}
void run(void)
{
	stage(0); config();
	__asm__ volatile("movec %0,%%dtt0" :: "d"(0x00ffc020));
	const int where = PARAM >> 4 & 3;
	const u32 at = where == 1 ? FAST + 0x1000000 : where == 2 ? 0x240000 : RINGS;
	for (int c = 0; c < 16; c++) fill(at + 0x4000 * c + 0x30, WIDE, 0, WIDE);
	__asm__ volatile("nop\n cpusha %%dc\n nop" ::: "memory");
	for (int pic = 0; pic < 5; pic++) for (int load = 0; load < 2; load++) for (int per = 0; per < 2; per++) if (!(PARAM & 64) || (load && per)) step(pic, load, per, at, where == 3);
	stage(0x70);
}
