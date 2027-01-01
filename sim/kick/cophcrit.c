// The critic's part of S09 step 3: Honig by the Copper where programs and resets are rude (run.sh COH=1 ECOH=1 NATTY=1 [CMAP=1] ROM=cophcrit, README.md).  Some steps only say what happens, by their number.
//   10 a list that keeps the engine busy: does a program that waits for the blitter's bit in $DFF002 (WaitBlit()) ever go on?  11 yes, 12 not within some 3 pictures; 13 the Copper is off, and it does
//   2n the same stores, their time in the log: 20 no picture; 21 one in Fast RAM that the CPU has named; 22, 23 after one word of the Copper's for Honig, 24 after the CPU's next flip, 27, 28 after a word again; 25 no picture, 26 after a word
//   3n rubbish by the Copper for 64 of its lists, with interrupts from it, 31 with a picture that the CPU flips, 32 the CPU writes rubbish as well: no store of the CPU's to Fast RAM is lost, and the next job is right
//   4n mixes that doc/honig.md calls unsafe, the even number: nothing went wrong.  40/41 the target by the Copper, 1.5 ms later the start by the CPU, 42/43 the step, 44/45 a job of the CPU's that continues the Copper's,
//      46/47 a job of the CPU's behind one of the Copper's: are the lines that it drew dropped?
//      48/49 a texture that the CPU writes, without a flush, between two jobs of a list that are 11 ms apart, 4c/4d the second of them by its start word alone; 4a the CPU's job straight behind the Copper's: coherent as ever
//      4b what is lost in 41 is lost, but no other memory is written for it
//   5n the RESET instruction with such a list at work, 60 to 63 the four resets of kick.cpp
#define COPHCRIT
#include "cophonig.c"
enum { WORK = 0x700000, WBYTES = 0x6000, IBUF = 0x740000 };
static volatile u32 nirq;
__attribute__((interrupt_handler)) static void irq3(void) { W(0x9c) = COPER; const u32 n = ++nirq; for (u32 i = 0; i < 32; i++) put(FAST + IBUF + i * 64, n + i); }
static void run_list(void) { W(0x9c) = COPER; L(0x80) = LIST; W(0x88) = 0; W(0x96) = 0x8280; }      // again and again, a picture each
static void stop_list(void) { W(0x96) = 0x0080; pause(20); W(0x9c) = COPER; }
static void stores(void) { for (u32 p = 0; p < 16; p++) for (u32 i = 0; i < 8192; i += 4) put(FAST + WORK + i, i + p); __asm__ volatile("nop"); }
static void one_word(void) { at(LIST); w16(0x284, 0x00ff); done(); start_list(); finish(); idle(); lapse(); lapse(); }
static void texture(void) { const u32 *f = flag_dds + 32; volatile u32 *t = (u32 *)(FAST + TEX); while (f < flag_end) *t++ = *f++; flush(); }
static void fresh(int k)                        // a job by the Copper and one by the CPU
{
	W(0x1fc) = ON; clear(RTG + A, 0x1000); clear(RTG + B2, 0x1000); flush();
	at(LIST); listed = 1; words = k & 1; job(7 + k, FAST + TEX, 9, RTG + B2, 900); wait_line(20); done(); start_list(); finish(); idle();
	listed = 0; job(7 + k, FAST + TEX, 9, RTG + A, 900); idle();
	if (equal(RTG + A, RTG + B2, 3600) < 500) bad(500, 0, RTG + A);
}
static void junk(int by_copper)                 // no address of a target, and no job that goes on without an end
{
	u32 r = 0x50 + (rnd() & 0x3e), v = rnd();
	if ((r >= 0x54 && r < 0x5e) || v & 0x40000) { r = 0x5e; v &= 0x07ff; }
	if (r == 0x64) r = 0x66;
	if (r == 0x66) v &= 15;
	if (by_copper) w16(0x200 + r, v); else MW(r, v);
}
static void noise(void) { at(LIST); for (int i = 0; i < 6000; i++) { junk(1); if (!(i & 31)) w16(0x9c, 0x8000 | COPER); } done(); }
static u32 val(u32 i, u32 p) { return i * 0x9e3779b1 + p; }
static u32 lost(u32 o, u32 k) { u32 n = 0; flush(); for (u32 i = 0; i < 0x2000; i += 4) n += rd(o + i) != k + i * 0x9e3779b1; return n; }

void run(void)
{
	const u32 phase = LOW(0x470) == MAGIC ? LOW(0x474) : 0;
	stage(0); setup();
	__asm__ volatile("movec %0,%%dtt0" :: "d"(0x00ffc020));
	W(0x96) = 0x8240; W(0x1fc) = ON; W(0x9a) = 0x7fff;
	texture();
	if (phase) { fresh(phase); goto resets; }

	if (*(const u32 *)0xf80008 & 0x20) goto mixes;      // PARAM bit 5: from 40 on
	stage(0x10);
	listed = 0; job(1, FAST + TEX, 9, RTG + A, 1); idle();
	at(LIST); for (int i = 0; i < 17800; i++) w16(0x25e, 2047);
	done(); run_list(); pause(2000);
	{ u32 n = 0; while (n < 100000 && W(2) & 0x4000) n++; stage(n < 100000 ? 0x11 : 0x12); }
	stop_list(); idle(); stage(0x13);

	flush(); lapse(); lapse(); stage(0x20); stores();
	stage(0x02); W(0x1f4) = 0x0402; L(0x1ec) = FAST + 0x600000; pause(18000); L(0x1ec) = FAST + 0x600000; lapse(); lapse(); stage(0x21); stores();
	stage(0x02); one_word(); stage(0x22); stores(); stage(0x02); pause(40000); stage(0x23); stores();
	stage(0x02); L(0x1ec) = FAST + 0x600000; lapse(); lapse(); stage(0x24); stores();
	stage(0x02); one_word(); stage(0x27); stores(); stage(0x02); pause(40000); stage(0x28); stores();      // (24 is quick, as every block that the picture has is known; these are not, until the next flip)
	stage(0x02); W(0x1f4) = 0; L(0x1ec) = 0; lapse(); lapse(); stage(0x25); stores();
	stage(0x02); one_word(); stage(0x26); stores(); stage(0x02);

	LOW(0x6c) = (u32)irq3;
	for (int k = 0; k < 3; k++) {
		stage(0x30 + k);
		salt = k + 5; nirq = 0;
		listed = 0; job(k, FAST + TEX, 9, RTG + 0x400000, 5); idle();
		if (k == 1) { W(0x1f4) = 0x0402; L(0x1ec) = FAST + 0x600000; }
		for (u32 i = 0; i < WBYTES; i += 4) put(FAST + WORK + i, val(i, 0));
		noise(); W(0x9c) = 0x7fff; W(0x9a) = 0xc000 | COPER; run_list();
		__asm__ volatile("move.w #0x2000,%%sr" ::: "cc");
		for (u32 p = 1; p < 17; p++) {
			for (u32 n = 0, i = 0; n < WBYTES / 4; n++, i = (i + 76) % WBYTES) {           // 76 / 4 and WBYTES / 4 have no divisor in common
				same(val(i, p - 1), rd(FAST + WORK + i), FAST + WORK + i);
				const u32 v = val(i, p);
				if (n & 1) put(FAST + WORK + i, v);
				else { *(volatile u8 *)(FAST + WORK + i) = v >> 24; *(volatile u16 *)(FAST + WORK + i + 2) = v; *(volatile u8 *)(FAST + WORK + i + 1) = v >> 16; }
				if (k == 1 && !(n & 511)) L(0x1ec) = FAST + 0x600000 + (n & 512 ? 0x20000 : 0);
				if (k == 2 && !(n & 63)) junk(0);
			}
		}
		__asm__ volatile("move.w #0x2700,%%sr" ::: "cc");
		W(0x9a) = 0x7fff; stop_list(); idle();
		if (nirq < 100) bad(100, nirq, 0x6c);
		for (u32 i = 0; i < 32; i++) same(nirq + i, rd(FAST + IBUF + i * 64), FAST + IBUF + i * 64);
		flush(); for (u32 i = 0; i < WBYTES; i += 4) same(val(i, 16), rd(FAST + WORK + i), FAST + WORK + i);
		W(0x1f4) = 0; L(0x1ec) = 0;
		stage(0x38 + k); fresh(k);
	}

mixes:
	for (int m = 0; m < 4; m++) {
		stage(0x03);
		const u32 t = FAST + A + m * 0x40000, o = t + NEXT + (m == 1 ? 0x18000 : 0);
		clear(o, 0x2000); flush(); lapse(); lapse();
		listed = 0; job(m, FAST + TEX, 9, m == 1 ? t : RTG + A, 1); idle();
		at(LIST); listed = 1; words = 0;
		if (m == 0) reg(0x54, t); else if (m == 1) half(0x66, 0x44); else if (m == 2) job(m, FAST + TEX, 9, t, 16); else for (int i = 0; i < 12; i++) half(0x5e, 2047);
		done();
		if (m < 3) {
			start_list(); finish(); idle(); lapse(); lapse();
			for (u32 i = 0; i < 0x2000; i += 4) put(o + i, i);
			if (m == 1) ML(0x54, t);
			MW(0x5e, m == 2 ? 0x87ff : 2047);
			for (u32 i = 0; i < 0x2000; i += 4) put(o + i, m + i * 0x9e3779b1);
			idle(); stage(0x40 + 2 * m + (lost(o, m) != 0));
		} else {
			for (u32 i = 0; i < 0x800; i += 4) put(t + i, 0x55555555);
			flush(); for (u32 i = 0; i < 0x800; i += 4) same(0x55555555, rd(t + i), t + i);
			start_list(); finish(); listed = 0; job(m, FAST + TEX, 9, t, 512); idle();
			u32 n = 0; for (u32 i = 0; i < 0x800; i += 4) n += rd(t + i) == 0x55555555;
			stage(0x46 + (n != 0));
		}
	}

	{                                               // a job in line 20 and one in line 200, 11 ms later: the texture written in between, no flush
		const u32 old = FAST + OLD + 0x3e00;
		stage(0x03); clear(RTG + A, 0x1000); clear(RTG + B2, 0x1000);
		for (u32 i = 0; i < 512; i += 4) put(old + i, 0x11111111);
		flush(); lapse(); lapse();
		at(LIST); listed = 1; words = 0; wait_line(20); job(1, FAST + TEX, 9, SCREEN, 1); wait_line(200); job(1, old, 5, RTG + B2, 1000); done();
		start_list(); while ((L(4) >> 8 & 0x1ff) < 150) ;
		for (u32 i = 0; i < 512; i += 4) put(old + i, rnd());
		finish(); idle(); listed = 0; job(1, old, 5, RTG + A, 1000); idle(); flush();
		u32 n = 0; for (u32 i = 0; i < 4000; i += 4) n += rd(RTG + A + i) != rd(RTG + B2 + i);
		stage(0x48 + (n != 0));
	}

	{                                               // the same, but the second job is one word, the start: 48/49 has the job's other words before it, and with the first of them the cache begins to write out
		const u32 old = FAST + OLD + 0x7e00;                    // (the last sets: these lines are written out last)
		stage(0x03); clear(RTG + A, 0x2000); clear(RTG + B2, 0x2000);
		for (u32 i = 0; i < 512; i += 4) put(old + i, 0x11111111);
		flush(); lapse(); lapse();
		at(LIST); listed = 1; words = 0; wait_line(20); job(1, old, 5, RTG + B2, 1000); wait_line(200); half(0x5e, 1000); done();
		start_list(); while ((L(4) >> 8 & 0x1ff) < 150) ;
		for (u32 i = 0; i < 512; i += 4) put(old + i, rnd());
		finish(); idle(); listed = 0; job(1, old, 5, RTG + A, 1000); idle(); MW(0x5e, 1000); idle(); flush();
		u32 n = 0; for (u32 i = 4000; i < 8000; i += 4) n += rd(RTG + A + i) != rd(RTG + B2 + i);
		stage(0x4c + (n != 0)); if (n) stage(0x4e);
	}

	stage(0x4b);                                    // 40/41 loses changed lines 4 MB behind the target, and only those: the address of the lines that the CPU has read last stays as it is.  First with the target from the CPU: nothing is lost
	for (int k = 0; k < 2; k++) {
		const u32 t = FAST + A, o = t + NEXT, x = FAST + 0x580000;
		clear(o, 0x2000); for (u32 i = 0; i < 0x4000; i += 4) put(x + i, val(i, 7));
		flush(); lapse(); lapse();
		listed = 0; job(0, FAST + TEX, 9, RTG + A, 1); idle();
		at(LIST); listed = 1; words = 0; reg(0x54, t); done(); start_list(); finish(); idle(); lapse(); lapse(); listed = 0;
		for (u32 i = 0; i < 0x2000; i += 4) put(o + i, val(i, 8));
		for (u32 i = 0x2000; i < 0x4000; i += 64) (void)rd(x + i);
		if (!k) ML(0x54, t);
		MW(0x5e, 2047); idle(); flush();
		for (u32 i = 0; i < 0x4000; i += 4) same(val(i, 7), rd(x + i), x + i);
		if (!k) for (u32 i = 0; i < 0x2000; i += 4) same(val(i, 8), rd(o + i), o + i);
	}

	stage(0x4a);                                    // the CPU's job in the very moment in which the Copper's is over: its lines are dropped as ever, no flush (a job in the card and one in Fast RAM)
	for (int k = 0; k < 12; k++) {
		const u32 t = (k & 1 ? FAST : RTG) + A + 0x200000 + k * 0x1000;
		for (u32 i = 0; i < 0x800; i += 4) put(t + i, 0x55555555);
		flush(); for (u32 i = 0; i < 0x800; i += 4) same(0x55555555, rd(t + i), t + i);
		at(LIST); listed = 1; words = 0; job(k, FAST + TEX, 9, RTG + B2, 100 + 37 * k); done(); start_list(); finish(); idle();
		listed = 0; job(1, FAST + TEX, 9, t, 512); idle();
		for (u32 i = 0; i < 0x800; i += 4) if (rd(t + i) == 0x55555555) bad(0, 0x55555555, t + i);
	}

	for (int n = 0; n < 6; n++) {
		stage(0x50 + n);
		listed = 0; job(n, FAST + TEX, 9, RTG + 0x400000, 5); noise(); run_list(); pause(300 + 37 * n);
		__asm__ volatile("nop\n reset\n move.w #2000,%%d0\n1: dbra %%d0,1b\n move.b #3,0xbfe201\n move.b #2,0xbfe001\n nop" ::: "d0", "cc");
		W(0x9a) = 0x7fff; W(0x9c) = 0x7fff; W(0x96) = 0x7fff;
		idle(); setup(); W(0x96) = 0x8240; texture(); fresh(n);
	}
resets:
	if (phase == 4) { W(0x1fc) = 3; return; }
	stage(0x60 + phase);
	listed = 0; job(1, FAST + TEX, 9, RTG + 0x400000, 5); noise(); run_list(); pause(500);
	LOW(0x474) = phase + 1; LOW(0x470) = MAGIC;
	W(0x180) = 0xa01 + phase;
	for (;;) ;
}
