// Samples in Fast RAM that are changed while they play, and never flushed (run.sh NATTY=1 NCOH=1 ROM=nattyfill; natty.sh fill): the bench (+fill)
// compares every sample that a channel takes with the number of its frame.
//   1n one ring in the DDR3, 2n in the SDRAM's Fast RAM: 16 channels at 60 kHz, 16 bit stereo.  15 of them loop over 6 to 13 parts of 256 frames, and nobody writes a register of
//   theirs again; channel 15 is silent and loops over one part: its request says when the next one begins.  The CPU then fills the part behind it, and after that
//   n = 0 waits, 1 copies and empties the instruction cache, 2 stores into the card, 3 does CacheClearU with up to 64 KB changed, 4 reads chip RAM behind a blit with BLTPRI:
//   3 and 4 begin shortly before the new part does.
//   30 one stereo channel, block after block, each in another megabyte, with CacheClearU in between
#define EAGA_RUN eaga_run
#include "eaga.c"
#define CHAN(c) ((volatile u32 *)(0xdff400 + 16 * (c)))
enum { PART = 256, MOD = 2039, ROUNDS = 11, WORK = FAST + 0x1800000 };
#define PARTS(c) (6 + (c) % 8)                  // (not all loop at once: then 16 lines are wanted within a sample)
#define RING(c) (at + 0x4000 * (c))
static void fill(u32 at, u32 from)              // a part
{
	for (u32 i = 0; i < PART; i++, from = from == MOD - 1 ? 0 : from + 1) put(at + 4 * i, from << 20 | (-16 * from & 0xffff));
}
static void dirty(u32 a, u32 n) { for (u32 i = 0; i < n; i += 4) put(a + i, i); }
static u32 line(void) { return L(4) >> 8 & 0x1ff; }
static void lines(u32 from, u32 n) { u32 d; do { d = line() - from; if ((int)d < 0) d += 313; } while (d < n); }
static int tick(void) { int w = 0; while (!(W(0x21e) & 0x800)) w = 1; W(0x29c) = 0x800; return w; }      // 0: we are behind
static void load(int n, u32 k, u32 t)
{
	switch (n) {
	case 1: for (u32 i = 0; i < 0x2000; i += 4) { put(WORK + 0x40000 + i, rd(WORK + (k & 7) * 0x2000 + i)); if (!(i & 63)) __asm__ volatile("cinva %%ic" ::: "memory"); } break;
	case 2: dirty(RTG + 0x200000, 0x4000); break;
	case 3: dirty(WORK, 0x4000 * (1 + k % 3)); lines(t, 56); __asm__ volatile("cpusha %%dc\n nop" ::: "memory"); break;
	case 4: lines(t, 60); W(0x58) = 40 << 6 | 32; for (u32 i = 0; i < 64; i += 4) (void)LOW(0x30000 + i); break;
	}
}
static void rings(u32 at, int n)
{
	for (int c = 0; c < 16; c++) for (int p = 0; p < 2; p++) fill(RING(c) + 4 * PART * p, p * PART);
	for (int c = 0; c < 16; c++) {
		volatile u32 *const r = CHAN(c);
		r[0] = RING(c); r[1] = (c == 15 ? 1 : PARTS(c)) * PART / 2; r[2] = 0x08080005; *(volatile u16 *)(r + 3) = 59;
	}
	W(0x29c) = 0x0fff; W(0x96) = 0x820f; W(0x296) = 0x8fff;
	tick();
	for (u32 k = 1; k < ROUNDS; k++) {                // part k - 1 plays; k is there
		const int early = tick();
		const u32 t = line();
		for (int c = 0; c < 15; c++) fill(RING(c) + 4 * PART * ((k + 1) % PARTS(c)), (k + 1) * PART % MOD);
		if (early) load(n, k, t);
	}
	stage(0x40); W(0x96) = 0x000f; W(0x296) = 0x0fff; pause(20);
}
void run(void)
{
	stage(0); config();
	__asm__ volatile("movec %0,%%dtt0" :: "d"(0x00ffc020));      // copyback everywhere, as SetPatch has it
	W(0x96) = 0x8640; W(0x1fc) = 3; blit_pointers();
	for (int m = 0; m < 2; m++) for (int n = 0; n < 5; n++) { stage(0x10 * (m + 1) + n); rings(m ? 0x240000 : FAST + 0x1000000, n); idle(); }
	stage(0x30);
	volatile u32 *const r = CHAN(4);
	u32 at = FAST + 0x2000000;
	fill(at, 0);
	r[0] = at; r[1] = PART / 2; r[2] = 0x80800005; *(volatile u16 *)(r + 3) = 80;
	W(0x29c) = 0x0fff; W(0x296) = 0x8001;
	for (u32 k = 1; k < 30; k++) {
		while (!(W(0x21e) & 1)) ;
		W(0x29c) = 1;
		at += 0x100000 + 0x440; fill(at, k * PART % MOD); r[0] = at;
		if (k % 3 == 0) { dirty(WORK, 0xc000); __asm__ volatile("cpusha %%dc" ::: "memory"); }
	}
	stage(0x40); W(0x296) = 0x0fff;
	stage(0x70);
}
