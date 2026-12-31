// Natty and the CPU's data cache (run.sh NCOH=1 ROM=nattyco , README.md): 16 channels play 16 bit stereo at 60 kHz from Fast RAM in the DDR3; what the CPU does
// meanwhile changes with the step, and the bench prints how long Natty's questions to the core took (ASK).
//   10 nothing  11 copies  12 stores  13 64 KB changed and CPUSHA  14 changed lines pushed one by one  15 chip RAM read, with six bitplanes  16 ... and a blitter that comes
//   first  17 stores into the card  18 the instruction cache emptied  19 pictures flipped, 64 KB changed  1a jobs of the 3D engine into Fast RAM  1b STOP  1c 1 MB pushed by CPUSHP
//   1d one channel from the SDRAM, and one longword there stored again and again, write-through: its line stays open in the SDRAM controller until somebody asks for it
#define EAGA_RUN eaga_run
#include "eaga.c"
#define CHAN(c) ((volatile u32 *)(0xdff400 + 16 * (c)))
enum { BUF = FAST + 0x1000000, WORK = FAST + 0x1800000 };
static void channels(void)
{
	for (int c = 0; c < 16; c++) {
		volatile u32 *const r = CHAN(c);
		r[0] = BUF + c * 0x10000; r[1] = 0x10000 / 8; r[2] = 0x01000005; *(volatile u16 *)(r + 3) = 59;
	}
	W(0x96) = 0x820f; W(0x296) = 0x8fff;
}
static void cpusha(void) { __asm__ volatile("cpusha %%dc" ::: "memory"); }
static void dirty(u32 a, u32 n) { for (u32 i = 0; i < n; i += 4) put(a + i, i); }
void run(void)
{
	stage(0); config();
	__asm__ volatile("movec %0,%%dtt0" :: "d"(0x00ffc020));      // copyback everywhere, as SetPatch has it
	W(0x96) = 0x8240; W(0x1fc) = 3;
	W(0x1f4) = 0; L(0x1ec) = 0;
	channels();
	stage(0x10); pause(4000);
	stage(0x11); for (u32 i = 0; i < 0x20000; i += 4) put(WORK + 0x40000 + i, rd(WORK + i));
	stage(0x12); dirty(WORK, 0x20000);
	stage(0x13); for (int k = 0; k < 4; k++) { dirty(WORK, 0x10000); cpusha(); }
	stage(0x14); for (int k = 0; k < 3; k++) { dirty(WORK, 0x8000); for (u32 a = WORK; a < WORK + 0x8000; a += 16) __asm__ volatile("cpushl %%dc,(%0)" :: "a"(a) : "memory"); }
	stage(0x15);
	W(0x100) = 0x6200; W(0x92) = 0x38; W(0x94) = 0xd0; W(0x8e) = 0x2c81; W(0x90) = 0x2cc1; W(0x96) = 0x8300;
	{ const u32 y = L(4) >> 8 & 0x1ff; while ((L(4) >> 8 & 0x1ff) < 0x30 || y > 0x130) if ((L(4) >> 8 & 0x1ff) > 0x30) break; }
	for (u32 i = 0; i < 0x4000; i += 4) (void)LOW(0x20000 + i);
	stage(0x16);
	blit_pointers(); W(0x96) = 0x8400; W(0x58) = 256 << 6 | 32;             // 8192 words
	for (u32 i = 0; i < 0x2000; i += 4) (void)LOW(0x30000 + i);
	idle(); W(0x96) = 0x0500;
	stage(0x17); for (int k = 0; k < 2; k++) dirty(RTG + 0x200000, 0x10000);
	stage(0x18); for (int k = 0; k < 1500; k++) __asm__ volatile("cinva %%ic\n nop" ::: "memory");
	stage(0x19);
	W(0x1f4) = MODE; L(0x1ec) = pic(0); taken();
	for (int k = 0; k < 4; k++) { draw(pic(~k & 1), 0x10000); note(ALL, pic(~k & 1), 0x10000); L(0x1ec) = pic(~k & 1); pause(100); }
	stage(0x1a);
	{ const u32 *f = flag_dds + 32; volatile u32 *t = (u32 *)(FAST + TEX); while (f < flag_end) *t++ = *f++; }
	tex2_make(FAST + TEX);
	for (int n = 0; n < 4; n++) { dirty(WORK, 0x10000); test_draw(n, FAST + AREA, FAST + TEX); }
	idle();
	stage(0x1b);
	LOW(0x6c) = (u32)blitirq; irq_a = (u32)&irqs; W(0x9c) = 0x40; W(0x9a) = 0xc040;
	blit_pointers(); W(0x58) = 256 << 6 | 32; __asm__ volatile("stop #0x2000" ::: "cc", "memory");
	__asm__ volatile("move.w #0x2700,%%sr" ::: "cc"); W(0x9a) = 0x40;
	stage(0x1c); off(); dirty(WORK, 0x10000); __asm__ volatile("cpushp %%dc,(%0)" :: "a"(WORK) : "memory"); pause(20);
	stage(0x1d);
	W(0x96) = 0x000f; W(0x296) = 0x0fff; __asm__ volatile("movec %0,%%dtt0" :: "d"(0x00ffc000));
	CHAN(4)[0] = 0x280000; CHAN(4)[1] = 0x1000 / 8; CHAN(4)[2] = 0x01000005; *(volatile u16 *)(CHAN(4) + 3) = 80; W(0x296) = 0x8001;
	{ u32 n = 40000; __asm__ volatile("1: move.l %0,(%1)\n move.l %0,(%1)\n move.l %0,(%1)\n move.l %0,(%1)\n subq.l #1,%0\n bne.s 1b" : "+d"(n) : "a"(0x2c0000) : "cc", "memory"); }
	stage(0x70);
}
