// A picture for the screen unit (EAGA) and the CPU's data cache (run.sh ECOH=1 ROM=eaga, README.md).  The unit's registers themselves: earegs.c.
// Before a flip note() leaves in chip RAM which picture is drawn; when the registers next change, kick.cpp compares DDR3 with it: all of it there, or nothing
// of it (a store that names no picture must not push).  COLOR00 = $Bxx: compare now.  The steps:
//   10 zeros, an unlisted mode, an address with no mode on: nothing pushed    11 the mode is the flip    12 long after it, stores still go through
//   13 flips by address   14 off: copyback again   15 from a picture in the card to one in Fast RAM   16 the Copper flips
//   17 interrupts come during the push    18 the 3D engine and the blitter at work during flips
//   19 (PARAM bit 1: a core with EXT_MAP) a job, flips, and a picture that nobody shows stays in the cache
//   4n for the clock (the log has the cycle of each): 40 1000 writes of 0 to $DFF1F4, 41 1000 to $DFF1F2, 42 100 times $DFF1C0-1FA cleared, 43 a read after one
//   write of 0 to $DFF1F4 100 times, 44 the same with $DFF1F2 (first of all, so that a core without EXT_SCREEN
//   does them too), 46 a flip with 64 KB of changed lines, 47 the end of it
//   5n for the clock: the CPU works on 8 KB of Fast RAM, 50 alone, 52 with a picture on, 54 and 56 behind a job into Fast RAM, into the card; 58 the spans of all cases
#define run run_honig
#include "honig.c"
#undef run
enum { MODE = 0x0402, SIZE = 0x4000, CARD = RTG + 0x300000, ALL = 1, NONE = 2 };
static u32 serial, seed, first;
static u32 pic(int n) { return FAST + 0x400000 + 0xb4000 * n; }      // (further apart than the mode is long: the core marks what the registers name)
static void pause(int n) { while (n--) (void)W(6); }           // 32 clocks and more each
static void lapse(void) { pause(1500); }                       // more than the 2**17 clocks until stores are copyback again
// (first: what the picture's first long word is more than drawn)
static void note(u32 must, u32 a, u32 bytes) { LOW(0x454) = first; LOW(0x444) = a; LOW(0x448) = bytes / 4; LOW(0x44c) = seed; LOW(0x450) = must; LOW(0x440) = ++serial; pause(100); }
static void draw(u32 a, u32 bytes) { seed = seed * 0x9e3779b1 + 0x1234567; for (u32 i = 0; i < bytes; i += 4) put(a + i, seed + i * 0x10001); }
static void drawn(u32 must, u32 a) { draw(a, SIZE); note(must, a, SIZE); }
static void now(void) { pause(20); W(0x180) = 0xb00; pause(20); }
static void taken(void) { pause(18000); }                        // a picture (20 ms) and a line: the raster has a new size, and eaga_all may fall
static void off(void) { W(0x1f4) = 0; L(0x1ec) = 0; lapse(); }

volatile u32 irqs, irq_a;
__asm__(".globl blitirq\nblitirq: move.w #0x40,0xdff09c\n tst.w 0xdff002\n addq.l #1,irqs\n move.l %a0,-(%sp)\n move.l irq_a,%a0\n addq.l #1,(%a0)\n move.l (%sp)+,%a0\n rte");
extern void blitirq(void);

static void work(u32 a)                         // 8 KB stored, 8 KB read, changed and stored, twice each
{
	for (int k = 0; k < 2; k++) {
		for (u32 i = 0; i < 0x2000; i += 4) put(a + i, i);
		__asm__ volatile("" ::: "memory");
		for (u32 i = 0; i < 0x2000; i += 4) put(a + i, rd(a + i) + k);
	}
}

#ifndef EAGA_RUN                                // (nattyco.c uses the functions above)
#define EAGA_RUN run
#endif
void EAGA_RUN(void)
{
	stage(0); config();
	__asm__ volatile("movec %0,%%dtt0" :: "d"(0x00ffc020));      // copyback everywhere, as SetPatch has it (honig_start.S leaves write-through)
	W(0x96) = 0x8240;                               // the blitter's DMA
	W(0x1fc) = 3;
	{ const u32 *f = flag_dds + 32; volatile u32 *t = (u32 *)(FAST + TEX); while (f < flag_end) *t++ = *f++; }
	tex2_make(FAST + TEX);
	W(0x1f4) = 0; L(0x1ec) = 0;

	// what a store costs that is asked for its value
	stage(0x40); for (int i = 0; i < 1000; i++) W(0x1f4) = 0;
	stage(0x41); for (int i = 0; i < 1000; i++) W(0x1f2) = 0;
	stage(0x42); for (int k = 0; k < 100; k++) for (volatile u16 *r = (u16 *)0xdff1c0; r < (u16 *)0xdff1fc; ) *r++ = 0;
	stage(0x43); for (int i = 0; i < 100; i++) { W(0x1f4) = 0; (void)W(6); }
	stage(0x44); for (int i = 0; i < 100; i++) { W(0x1f2) = 0; (void)W(6); }

	stage(0x10);
	drawn(NONE, pic(0)); W(0x1f4) = 0;    pause(20);
	note(NONE, pic(0), SIZE); L(0x1ec) = 0;          pause(20);
	note(NONE, pic(0), SIZE); L(0x1ec) = pic(0);     pause(20);    // no mode on
	note(NONE, pic(0), SIZE); W(0x1f4) = 0xffff;     pause(20);
	note(NONE, pic(0), SIZE); for (int r = 0x1e4; r < 0x1fc; r += 2) W(r) = 0;
	pause(20);
	off();

	stage(0x11);
	L(0x1ec) = pic(0); drawn(ALL, pic(0)); W(0x1f4) = MODE; pause(20);

	stage(0x12);
	lapse(); drawn(ALL, pic(0)); now();
	lapse(); draw(pic(0), SIZE); draw(pic(1), SIZE); note(ALL, pic(1), SIZE); now();

	stage(0x13);
	for (int i = 0; i < 6; i++) { drawn(ALL, pic(i & 1)); L(0x1ec) = pic(i & 1); pause(20); lapse(); }

	stage(0x14);
	off(); drawn(NONE, pic(2)); now();

	stage(0x15);
	W(0x1f4) = MODE; L(0x1ec) = CARD; lapse();
	drawn(NONE, pic(2)); now();                     // the card is written through, Fast RAM is not
	note(NONE, pic(2), SIZE); L(0x1ec) = CARD + 0x20000; pause(20);                  // a flip in the card
	note(ALL, pic(2), SIZE); L(0x1ec) = pic(2); pause(20);
	L(0x1ec) = CARD; lapse();
	drawn(ALL, pic(3)); W(0x1ec) = pic(3) >> 16; W(0x1ee) = pic(3); pause(20);       // in two halves

	stage(0x16);
	for (int i = 0; i < 4; i++) {
		volatile u16 *c = (u16 *)0x60000; const u32 p = pic(4 + (i & 1));
		lapse(); drawn(i == 0 && (*(const u32 *)0xf80008 & 2) ? ALL | 0x200 : ALL, p);   // the CPU has named pic(3) a long time ago, and will name nothing.  (0x200: with EXT_MAP the first push begins with the Copper's store)
		u32 y;
		while ((y = L(4) >> 8 & 0x1ff) > 200) ;
		y += 3;
		*c++ = y << 8 | 1; *c++ = 0xfffe;
		*c++ = 0x1ec; *c++ = p >> 16; *c++ = 0x1ee; *c++ = p; *c++ = 0xffff; *c++ = 0xfffe;
		L(0x80) = 0x60000; W(0x96) = 0x8280; W(0x88) = 0;
		pause(2500); W(0x96) = 0x0080;              // eight lines
	}

	stage(0x17);
	LOW(0x6c) = (u32)blitirq; W(0x9a) = 0xc040;
	__asm__ volatile("move.w #0x2000,%%sr" ::: "cc");
	for (int i = 0; i < 12; i++) {
		off(); W(0x1f4) = MODE; lapse();             // (a mode alone names no picture for long)
		draw(pic(6), SIZE); irq_a = pic(6); irqs = 0;
		note(ALL, pic(6), SIZE); LOW(0x450) = ALL | 0x100; pause(50);       // the first long word counts the interrupts: at the flip it may be one more
		blit_pointers(); W(0x58) = (1 + i * 40) << 6 | 1;
		L(0x1ec) = pic(6); pause(400);
		idle(); same(1, irqs, (u32)&irqs);
		first = 1; note(ALL, pic(6), SIZE); now(); first = 0;
	}
	__asm__ volatile("move.w #0x2700,%%sr" ::: "cc");
	W(0x9a) = 0x40;

	stage(0x18);
	for (int n = 0; n < CASES; n++) {
		off(); blit_prepare(); test_fill(n, FAST + AREA);
		W(0x1f4) = MODE; drawn(ALL, pic(n & 1)); blit_go();
		if (n & 1) { L(0x1ec) = pic(n & 1); test_draw(n, FAST + AREA, FAST + TEX); }
		else       { test_draw(n, FAST + AREA, FAST + TEX); L(0x1ec) = pic(n & 1); }
		drawn(ALL, pic(~n & 1)); L(0x1ec) = pic(~n & 1);
		idle(); same(expect[n], test_sum(FAST + AREA), FAST + AREA);
		blit_check();
	}

	if (*(const u32 *)0xf80008 & 2) {               // a core with EXT_MAP: what neither unit uses stays in the cache
		stage(0x19);
		off(); test_fill(0, FAST + AREA);
		drawn(NONE, pic(4)); test_draw(0, FAST + AREA, FAST + TEX); now();
		drawn(NONE, pic(6)); now(); idle(); same(expect[0], test_sum(FAST + AREA), FAST + AREA);
		test_draw(0, FAST + AREA, FAST + TEX); idle();                 // (again: the marks go 1.2 ms after a job)
		drawn(ALL, FAST + AREA); now();
		lapse(); W(0x1f4) = MODE; L(0x1ec) = pic(0); taken();
		for (int i = 0; i < 6; i++) {
			drawn(ALL, pic(~i & 1)); L(0x1ec) = pic(~i & 1); pause(20);
			drawn(NONE, pic(4)); L(0x1ec) = pic(i & 1); W(0x1f4) = MODE; pause(20);
		}
		lapse(); drawn(NONE, pic(4)); now();
		drawn(ALL, pic(1)); now();
	}

	off();
	W(0x1f4) = MODE; lapse();
	draw(pic(0), 0x10000); note(ALL, pic(0), 0x10000);
	stage(0x46); L(0x1ec) = pic(0); (void)W(6);
	stage(0x47); pause(20);
	L(0x1ec) = CARD; lapse();
	stage(0x48); W(0x1f4) = MODE; (void)W(6);       // the same mode again, nothing to push
	stage(0x49); pause(20);

	// the CPU draws in Fast RAM that no unit uses
	off(); (void)rd(FAST + TEX);
	stage(0x50); work(pic(4));                      // no unit at work
	stage(0x51); pause(20);
	W(0x1f4) = MODE; L(0x1ec) = pic(0); if (*(const u32 *)0xf80008 & 2) taken(); else pause(200); L(0x1ec) = pic(1); pause(200);         // (with EXT_MAP everything goes through until the CPU flips)
	stage(0x52); work(pic(4));                      // a picture in Fast RAM is on
	stage(0x53); pause(20);
	off(); test_draw(0, FAST + AREA, FAST + TEX); idle();
	stage(0x54); work(pic(4));                      // behind a job into Fast RAM (within the 2**17 clocks)
	stage(0x55); pause(20);
	lapse(); test_draw(0, RTG + AREA, FAST + TEX); idle();
	stage(0x56); work(pic(4));                      // ... into the card
	stage(0x57); pause(20);
	lapse();
	stage(0x58); for (int n = 0; n < CASES; n++) test_draw(n, RTG + AREA, FAST + TEX);     // spans that the CPU works out
	idle();
	stage(0x70);
}
