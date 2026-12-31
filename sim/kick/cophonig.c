// Honig by the Copper (S09 step 3; run.sh COH=1 ECOH=1 NATTY=1 [CMAP=1] ROM=cophonig, README.md): the words' way from the chipset's bus, and the CPU's copyback cache, which hears of no
// address that the Copper writes (mg_cop in minimig_virtual_top.v).  The unit itself beside a Copper without a rule: sim/honig/run.sh w1.
//   1n jobs with every register written, 10 by moves of 16 bits and 11 of 32, into the card, 12 and 13 into Fast RAM: the picture is the one of the CPU's jobs
//   2n a job into Fast RAM with changed lines of the CPU's 4 MB away, which the unit's writes match in the cache: none is lost
//   30 (PARAM bit 1: a core with EXT_MAP) a texture that the CPU has just written, no flush: 25 lines after the list's first job the unit sees it; 31 with a picture on that the CPU has named
//   40 the CPU reads the unit's three registers while the Copper writes others
//   50 the CPU draws while the Copper writes registers that these jobs do not use, and other units: no word of the CPU's is lost
//   60 both write rubbish: the unit gets idle, and the next job is right
#define COPHONIG
#include "copper.c"
enum { A = 0x200000, B2 = 0x240000, OLD = 0x500000, NEXT = 0x400000 };
static int listed, words;                       // reg() writes into the list; ... by moves of 16 bits
static void flush(void) { __asm__ volatile("nop\n cpusha %%dc\n nop" ::: "memory"); }
static void lapse(void) { pause(1500); }        // more than the 2**17 clocks until stores are copyback again
static void reg(u32 r, u32 v)
{
	if (!listed) ML(r, v);
	else if (words) { w16(0x200 + r, v >> 16); w16(0x202 + r, v); } else w32(0x200 + r, v);
}
static void wait_line(u32 y) { *cl++ = y << 8 | 1; *cl++ = 0xfffe; }
static void half(u32 r, u32 v) { if (listed) w16(0x200 + r, v); else MW(r, v); }
static void job(u32 n, u32 tex, int size, u32 dst, u32 len)
{
	reg(0x50, tex); reg(0x54, dst); reg(0x58, RTG + 0x800000); half(0x60, size); half(0x62, 0); half(0x66, 4); reg(0x68, n * 3); reg(0x6c, 0); reg(0x70, n * 0x12345); reg(0x74, n * 0x31234);
	reg(0x78, 0x8000 + n * 0x111); reg(0x7c, n * 0x222); reg(0x80, (0xffff - n * 0x500) << 16 | 0x10); reg(0x84, 0xffffff - n * 0x030201); reg(0x88, n); reg(0x8c, n); half(0x5e, len);
}
static void start_list(void) { while (L(4) >> 8 & 0x1ff) ; turns = 0; W(0x9c) = COPER; L(0x80) = LIST; W(0x88) = 0; W(0x96) = 0x8280; }      // from line 0 on: a list for one frame
static void clear(u32 a, u32 bytes) { for (u32 i = 0; i < bytes; i += 4) put(a + i, 0); }
static u32 equal(u32 a, u32 b, u32 bytes) { u32 n = 0; flush(); for (u32 i = 0; i < bytes; i += 4) { const u32 v = rd(a + i); same(v, rd(b + i), b + i); n += v != 0; } return n; }
static u32 rnd(void) { return salt = salt * 0x9e3779b1 + 0x3c6ef372, salt ^ salt >> 15; }
static void rubbish(int by_copper)              // no target, or it might be this program; and no long that starts a job
{
	u32 r = 0x50 + (rnd() & 0x3e), v = rnd();
	if ((r >= 0x54 && r < 0x5e) || rnd() & 0x40000) { r = 0x5e; v &= 0x87ff; }
	if (r == 0x64) r = 0x66;
	if (r == 0x66) v &= 15;
	if (by_copper) w16(0x200 + r, v); else MW(r, v);
}

#ifndef COPHCRIT                                // cophcrit.c has its own
void run(void)
{
	stage(0); setup();
	__asm__ volatile("movec %0,%%dtt0" :: "d"(0x00ffc020));      // copyback everywhere, as SetPatch has it
	W(0x96) = 0x8240; W(0x1fc) = ON; W(0x9a) = 0x7fff;
	{ const u32 *f = flag_dds + 32; volatile u32 *t = (u32 *)(FAST + TEX); while (f < flag_end) *t++ = *f++; }

	for (int m = 0; m < 4; m++) {
		stage(0x10 + m);
		const u32 a = (m & 2 ? FAST : RTG) + A, b = (m & 2 ? FAST : RTG) + B2;
		clear(a, 0x6000); clear(b, 0x6000); flush();
		listed = 0; for (int n = 0; n < 12; n++) job(n, FAST + TEX, 9, a + n * 0x800, 1 + n * 43);
		idle(); lapse();
		listed = 1; words = !(m & 1); at(LIST);
		for (int n = 0; n < 12; n++) { job(n, FAST + TEX, 9, b + n * 0x800, 1 + n * 43); wait_line(20 + 4 * n); }
		done(); start_list(); finish(); idle();
		if (equal(a, b, 0x6000) < 2000) bad(2000, 0, a);
	}

	for (int k = 0; k < 6; k++) {
		stage(0x20 + k);
		const u32 t = FAST + A + k * 0x1000, o = t + NEXT * (1 + (k & 1));
		clear(o, 0x2000); flush(); lapse();
		at(LIST); job(k, FAST + TEX, 9, t, 2047); wait_line(40); done();
		for (u32 i = 0; i < 0x2000; i += 4) put(o + i, k + i * 0x9e3779b1);
		start_list(); finish(); idle();
		for (int turn = 0; turn < 2; turn++) { for (u32 i = 0; i < 0x2000; i += 4) same(k + i * 0x9e3779b1, rd(o + i), o + i); flush(); }
	}

	if (*(const u32 *)0xf80008 & 2) for (int k = 0; k < 4; k++) {
		stage(0x30 + (k >> 1));
		const u32 old = FAST + OLD + k * 0x40000;        // (no block that a job of the CPU's has named: with a picture on the core would mark that again)
		if (k == 2) { W(0x1f4) = 0x0402; L(0x1ec) = FAST + 0x600000; pause(18000); }     // (a frame of the new raster: its length is known then)
		for (u32 i = 0; i < 512; i += 4) put(old + i, 0x11111111 * k);
		clear(RTG + A, 0x1000); clear(RTG + B2, 0x1000); flush(); lapse(); if (k > 1) { L(0x1ec) = FAST + 0x600000; lapse(); }     // (a flip: from its push on, stores are copyback again)
		at(LIST); job(1, FAST + TEX, 9, SCREEN, 1); wait_line(40); job(k, old, 5, RTG + B2, 1000); wait_line(50); done();
		for (u32 i = 0; i < 512; i += 4) put(old + i, rnd());
		start_list(); finish(); idle();
		listed = 0; job(k, old, 5, RTG + A, 1000); idle(); listed = 1;
		if (equal(RTG + A, RTG + B2, 4000) < 500) bad(500, 0, RTG + A);
		lapse();
	}

	W(0x1f4) = 0; L(0x1ec) = 0;
	stage(0x40);
	at(LIST); for (int i = 0; i < 1500; i++) w16(i & 1 ? 0x272 : i & 2 ? 0x268 : 0x28c, i);
	done(); start_list();
	while (busy()) { same(0x0510, W(0x3fc), 0xdff3fc); same(12847, W(0x3ea), 0xdff3ea); same(0, W(0x264) & 0xfffe, 0xdff264); }
	finish();

	stage(0x50);
	clear(RTG + A, 0x6000); clear(RTG + B2, 0x6000);
	listed = 0; for (int n = 0; n < 48; n++) job(n, FAST + TEX, 9, RTG + A + n * 0x200, 100 + n / 2);
	idle();
	at(LIST); for (int i = 0; i < 8000; i++) if (i % 3) w16(0x258 + (i & 2), i & 2 ? i : 0x4080); else w16(i & 1 ? 0x1c2 : 0x5a0, i);      // (the depth pointer: these jobs have no depth)
	done(); start_list();
	for (int n = 0; n < 48; n++) job(n, FAST + TEX, 9, RTG + B2 + n * 0x200, 100 + n / 2);
	if (!busy()) bad(COPER, 0, 0xdff01e);           // the Copper was at work all the time
	finish(); idle();
	if (equal(RTG + A, RTG + B2, 0x6000) < 2000) bad(2000, 0, RTG + A);

	stage(0x60);
	for (int k = 0; k < 3; k++) {
		listed = 0; job(k, FAST + TEX, 9, RTG + 0x400000, 5); idle();
		at(LIST); for (int i = 0; i < 1500; i++) rubbish(1);
		done(); start_list();
		do rubbish(0); while (busy());
		finish();
		for (int n = 0; W(2) & 0x4000; n++) if (n > 100000) bad(0, 0x4000, 0xdff002);
		clear(RTG + A, 0x1000); clear(RTG + B2, 0x1000);
		at(LIST); listed = 1; job(7 + k, FAST + TEX, 9, RTG + B2, 900); wait_line(20); done(); start_list(); finish(); idle();
		listed = 0; job(7 + k, FAST + TEX, 9, RTG + A, 900); idle();
		if (equal(RTG + A, RTG + B2, 3600) < 500) bad(500, 0, RTG + A);
	}
	W(0x1fc) = 3;
}
#endif
