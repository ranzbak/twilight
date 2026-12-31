// Natty by the Copper (S09 step 2; run.sh NATTY=1 [COH=1 ECOH=1 NCOH=1] ROM=copnatty, natty.sh cop, README.md): the words' way from the chipset's bus into the real unit, which plays from the real
// memories.  Sample t is 40 frames, left t * 256 + i, right the negative of it; natty.sh compares what goes to the mixer: samples 1, 2, 3 and so on, each once.
//   10 to 15 a list writes every register of a channel and starts it with the next move: channels 15, 4 and 9 by DMACON2, 0, 3 and 1 by DMACON; odd steps by moves of 16 bits; chip RAM, both boards in the DDR3
//   20 the same while the CPU starts another channel, which is silent, again and again
//   30 the next block's PTR and LEN 16 colour clocks after the start, and its CTRL: played behind the first
//   40 INTENA2 and INTREQ2 by the Copper while the CPU writes other bits of them without a pause: none is lost
//   50 (PARAM bit 3: NATTY_COH) a sample that the CPU has written a moment before the list runs, copyback and no flush
#define COPHONIG
#include "copper.c"
enum { FRAMES = 40 };
static u32 tag;
static u32 sample(u32 a)
{
	tag++;
	for (u32 i = 0; i < FRAMES; i++) { const int v = tag * 256 + i; ((volatile u16 *)a)[2 * i] = 2 * v; ((volatile u16 *)a)[2 * i + 1] = -4 * v; }
	return a;
}
static void reg(int ch, u32 r, u32 v, int words) { r += 0x400 + 16 * ch; if (words) { w16(r, v >> 16); w16(r + 2, v); } else w32(r, v); }
static void block(int ch, u32 a, int once, int words) { reg(ch, 0, a, words); reg(ch, 4, FRAMES / 2, words); reg(ch, 8, 0x80400005 | once << 1, words); w16(0x40c + 16 * ch, 64); }
static void on(int ch) { if (ch < 4) w16(0x96, 0x8200 | 1 << ch); else w16(0x296, 0x8000 | 1 << (ch - 4)); }
static int plays(int ch) { return ch < 4 ? W(2) >> ch & 1 : W(0x202) >> (ch - 4) & 1; }
static void run_list(void) { turns = 0; W(0x9c) = COPER; L(0x80) = LIST; W(0x88) = 0; W(0x96) = 0x8280; }      // (go() without its push)
static void ends(int ch) { finish(); for (int n = 0; plays(ch); n++) if (n > 20000) bad(0, 1 << ch, 0xdff202); }

void run(void)
{
	static const u8 chan[6] = {15, 0, 4, 3, 9, 1};
	static const u32 mem[3] = {0x5fff0, FAST + 0x25fff0, RTG + 0x25fff0};        // (over a 64 KB border)
	stage(0); setup();
	__asm__ volatile("movec %0,%%dtt0" :: "d"(0x00ffc020));      // copyback everywhere, as SetPatch has it
	W(0x96) = 0x8240; W(0x1fc) = ON; W(0x9a) = 0x7fff;

	for (int k = 0; k < 6; k++) {
		stage(0x10 + k);
		const int ch = chan[k];
		sample(mem[k % 3]); at(LIST); block(ch, mem[k % 3], 1, k & 1); on(ch); done(); push(); run_list(); ends(ch);
		if (ch < 4) { same(0x80 << ch, W(0x1e) & 0x780, 0xdff01e); W(0x9c) = 0x780; } else { same(1 << (ch - 4), W(0x21e), 0xdff21e); W(0x29c) = 0xfff; }
	}

	stage(0x20);
	*(volatile u32 *)0x70000 = 0; push(); L(0x4e0) = 0x70000; L(0x4e4) = 1; L(0x4e8) = 5; W(0x4ec) = 200; W(0x296) = 0x8400;
	for (int k = 0; k < 3; k++) {
		sample(mem[k]); at(LIST); block(8, mem[k], 1, 0); on(8); done(); push(); run_list();
		while (busy()) W(0x296) = 0x8400;                                    // the CPU's own next write to a channel would wait all that time
		ends(8);
	}
	W(0x296) = 0x0400;

	stage(0x30);
	for (int k = 0; k < 2; k++) {
		const int ch = k ? 2 : 6;
		sample(mem[1]); at(LIST); block(ch, mem[1], 0, k); on(ch); for (int i = 0; i < 3; i++) w16(0x1fe, 0);      // (4 colour clocks each)
		sample(mem[2] + 0x1000); reg(ch, 0, mem[2] + 0x1000, k); reg(ch, 4, FRAMES / 2, k); w16(0x40a + 16 * ch, 7); done(); push(); run_list(); ends(ch);
	}

	stage(0x40);
	W(0x29a) = 0x0fff; W(0x29c) = 0x0fff;
	at(LIST); for (int i = 0; i < 2000; i++) { const u32 b = 1 << i % 6; w16(i & 1 ? 0x29a : 0x29c, i % 24 < 12 ? 0x8000 | b : b); } done(); run_list();
	for (u32 i = 0; busy(); i++) {
		const u32 r = i & 1 ? 0x29a : 0x29c, q = i & 1 ? 0x21c : 0x21e, b = 0x40 << i % 6;
		W(r) = 0x8000 | b; same(b, W(q) & 0xfc0, 0xdff000 + q); W(r) = b; same(0, W(q) & 0xfc0, 0xdff000 + q);
	}
	finish();
	at(LIST); w16(0x29a, 0x8035); w16(0x29c, 0x802a); w16(0x29a, 0x000f); done(); W(0x29a) = 0x0fff; W(0x29c) = 0x0fff; push(); run_list(); finish(); same(0x0030002a, L(0x21c), 0xdff21c);
	W(0x29a) = 0x0fff; W(0x29c) = 0x0fff;

	if (*(const u32 *)0xf80008 & 8) for (int k = 0; k < 8; k++) {
		stage(0x50 + k);
		const u32 a = (k & 1 ? FAST : RTG) + 0x280000;                       // the same lines every time: with the last sample in memory
		at(LIST); block(15 - k, a, 1, 0); on(15 - k); done(); push();
		sample(a); run_list(); ends(15 - k);
	}
	W(0x1fc) = 3;
}
