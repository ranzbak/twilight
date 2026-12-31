// The audio unit Natty in the whole machine (run.sh NATTY=1 ROM=natty; natty.sh): the CPU writes its registers, the unit reads a short sample from
// every memory that the machine has, through the real wrapper, controllers and arbiters.  The bench prints what goes to the mixer (NATTY left right).
//   01 the chip ID and the registers at rest, 1n memory n of the list that config() makes (0 chip, last slow RAM) on channel 15 - n, 20 channel 0 with Paula's bits
#define run honig_run
#include "honig.c"
#undef run
enum { FRAMES = 40 };
static void play(int ch, u32 tag, u32 at)       // 16 bit stereo, once: left tag * 256 + i, right the negative of it
{
	volatile u32 *const r = (u32 *)(0xdff400 + 16 * ch);
	for (u32 i = 0; i < FRAMES; i++) { const int v = tag * 256 + i; ((volatile u16 *)at)[2 * i] = 2 * v; ((volatile u16 *)at)[2 * i + 1] = -4 * v; }
	push();
	r[0] = at; r[1] = FRAMES / 2; r[2] = 0x80400007; *(volatile u16 *)(r + 3) = 64;
}
void run(void)
{
	stage(0); config();
	stage(1);
	same(2, W(0x16) & 0xfe, 0xdff016); same(0, W(0x202) | W(0x21c) | W(0x21e), 0xdff202);
	volatile u32 *const t = (u32 *)0x480; const u32 n = LOW(0x428);
	u32 hi = 0x3a0000;                                      // the sample in chip RAM: over $400000 with 8 MB of it,
	for (u32 i = 1; i < n; i++) if (t[4 * i] == 0x200000) hi = 0;   // which is there when the Zorro II board is not
	W(0x29a) = 0x8fff; same(0xfff, W(0x21c), 0xdff21c);
	for (u32 i = 0; i <= n; i++) {
		const u32 bit = 1 << (11 - i);
		stage(0x10 + i);
		play(15 - i, i + 1, (i == n ? 0xc00000 : t[4 * i] ? t[4 * i] : hi) + 0x5fff0);      // (over a 64 KB border)
		W(0x296) = 0x8000 | bit; same(bit, W(0x202), 0xdff202);
		while (W(0x202)) (void)*(volatile u32 *)(hi + 0x60800);     // (chipset cycles in the bank that Natty may be reading)
		same(bit, W(0x21e), 0xdff21e); W(0x29c) = 0x0fff; same(0, W(0x21e), 0xdff21e);
	}
	stage(0x20);
	play(0, 31, 0x60000);
	W(0x96) = 0x8201; same(1, W(2) & 15, 0xdff002);
	while (W(2) & 1) ;
	same(0x80, W(0x1e) & 0x780, 0xdff01e);
	stage(0x21);
}
