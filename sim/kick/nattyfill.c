// Samples in Fast RAM that are changed while they play, and never flushed (run.sh NATTY=1 NCOH=1 ROM=nattyfill; natty.sh fill): the bench (+fill)
// compares every sample that a channel takes with the number of its frame.
//   1n one ring in the DDR3, 2n in the SDRAM's Fast RAM: 16 channels at 60 kHz, 16 bit stereo.  15 of them loop over 1400 to 2660 frames, never two at once, and
//   nobody writes a register of theirs again; channel 15 is silent and loops over 256 frames: its request says that so many are over.  The CPU then writes the 256 that come 288
//   later, and after that
//   n = 0 waits, 1 copies and empties the instruction cache, 2 stores into the card, 3 does CacheClearU with up to 64 KB changed, 4 does CacheClearU, then reads chip RAM behind a blit with
//   BLTPRI (what is changed in the cache then cannot come out before that read ends: doc/natty.md):
//   3 and 4 are still at it when the first of these is due.
//   30 one stereo channel, block after block, each in another megabyte; 31 with CacheClearU now and then
#define EAGA_RUN eaga_run
#include "eaga.c"
#define CHAN(c) ((volatile u32 *)(0xdff400 + 16 * (c)))
enum { PART = 256, MOD = 2039, ROUNDS = 11, WORK = FAST + 0x1800000 };
#define RING(c) (at + 0x4000 * (c) + 0x30)       // (each begins with the last 16 bytes of 64: the store that leaves the cache last is the first that Natty wants)
#define FRAMES(c) (1400 + 90 * (c))
// (not inline: the stack is in chip RAM, and a loop that keeps a variable there takes twice as long)
static void __attribute__((noinline)) run_of(u32 *p, u32 v, u32 count) { do { *p++ = v << 20 | (-16 * v & 0xffff); if (++v == MOD) v = 0; } while (--count); }
static void __attribute__((noinline)) fill(u32 at, u32 size, u32 n, u32 count)       // frames n .. of a ring
{
	const u32 i = n % size, k = size - i < count ? size - i : count;
	run_of((u32 *)at + i, n % MOD, k);
	if (k < count) run_of((u32 *)at, (n + k) % MOD, count - k);
	__asm__ volatile("" ::: "memory");
}
static void __attribute__((noinline)) dirty(u32 a, u32 n) { for (u32 i = 0; i < n; i += 4) put(a + i, i); }
static u32 line(void) { return L(4) >> 8 & 0x1ff; }
static void lines(u32 from, u32 n) { u32 d; do { d = line() - from; if ((int)d < 0) d += 313; } while (d < n); }
static int tick(void) { int w = 0; while (!(W(0x21e) & 0x800)) w = 1; W(0x29c) = 0x800; return w; }      // 0: we are behind
static void load(int n, u32 k, u32 t)
{
	switch (n) {
	case 1: for (u32 i = 0; i < 0x2000; i += 4) { put(WORK + 0x40000 + i, rd(WORK + (k & 7) * 0x2000 + i)); if (!(i & 63)) __asm__ volatile("cinva %%ic" ::: "memory"); } break;
	case 2: dirty(RTG + 0x200000, 0x4000); break;
	case 3: lines(t, 66); __asm__ volatile("cpusha %%dc\n nop" ::: "memory"); break;
	case 4: __asm__ volatile("cpusha %%dc" ::: "memory"); lines(t, 60); W(0x58) = 40 << 6 | 32; for (u32 i = 0; i < 64; i += 4) (void)LOW(0x30000 + i); break;
	}
}
static void rings(u32 at, int n)
{
	for (int c = 0; c < 16; c++) fill(RING(c), FRAMES(c), 0, PART + 160);
	for (int c = 0; c < 16; c++) {
		volatile u32 *const r = CHAN(c);
		r[0] = RING(c); r[1] = (c == 15 ? PART / 2 : FRAMES(c)) / 2; r[2] = 0x08080005; *(volatile u16 *)(r + 3) = 59;
	}
	W(0x29c) = 0x0fff; W(0x96) = 0x820f; W(0x296) = 0x8fff;
	tick(); CHAN(15)[1] = PART / 2;                 // the first time only half of it
	for (u32 k = 1; k < ROUNDS; k++) {                // frame k * 256 - 128 begins
		const int early = tick();
		const u32 t = line();
		if (n < 3) same(1, early, k);                   // behind: then the samples come too late, whatever Natty does
		if (n == 3 && early) dirty(WORK, 0x4000 * (1 + k % 3));      // (before: then the samples are what stays in the cache)
		for (int c = 0; c < 15; c++) fill(RING(c), FRAMES(c), PART * k + 160, PART);
		if (early) load(n, k, t);
	}
	stage(0x40); W(0x96) = 0x000f; W(0x296) = 0x0fff; pause(20);
}
static void film(int n)
{
	volatile u32 *const r = CHAN(4);
	u32 at = FAST + 0x2000000 + 0x4000 * n;
	fill(at, PART, 0, PART);
	r[0] = at; r[1] = PART / 2; r[2] = 0x80800005; *(volatile u16 *)(r + 3) = 80;
	W(0x29c) = 0x0fff; W(0x296) = 0x8001;
	for (u32 k = 1; k < 30; k++) {
		while (!(W(0x21e) & 1)) ;
		W(0x29c) = 1;
		at += 0x100000 + 0x440;
		run_of((u32 *)at, k * PART % MOD, PART); __asm__ volatile("" ::: "memory");
		r[0] = at;
		if (n && k % 3 == 0) { dirty(WORK, 0xc000); __asm__ volatile("cpusha %%dc" ::: "memory"); }
	}
	stage(0x40); W(0x296) = 0x0fff; pause(20);
}
#ifndef FILL_RUN                                // (critpic.c has its own)
#define FILL_RUN run
#endif
void FILL_RUN(void)
{
	stage(0); config();
	__asm__ volatile("movec %0,%%dtt0" :: "d"(0x00ffc020));      // copyback everywhere, as SetPatch has it
	W(0x96) = 0x8640; W(0x1fc) = 3; blit_pointers();
	for (int m = 0; m < 2; m++) for (int n = 0; n < 5; n++) { stage(0x10 * (m + 1) + n); rings(m ? 0x240000 : FAST + 0x1000000, n); idle(); }
	for (int n = 0; n < 2; n++) { stage(0x30 + n); film(n); }
	stage(0x70);
}
