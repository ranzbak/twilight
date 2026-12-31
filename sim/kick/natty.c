// The audio unit Natty in the whole machine (run.sh NATTY=1 ROM=natty; natty.sh): the CPU writes its registers, the unit reads a short sample from
// every memory that the machine has, through the real wrapper, controllers and arbiters.  The bench prints what goes to the mixer (NATTY left right).
//   01 the chip ID and the registers at rest, 1n memory n of the list that config() makes (0 chip, last slow RAM) on channel 15 - n, 20 channel 0 with Paula's bits
//   3n interrupts: channels 4-15 by vector 20, Paula's level 4 by its autovector (a core with ipl_v20): 30 one request, one entry; 31 the enables and the mask
//   hold it off; 32 both at once, Paula's first; 33 STOP twice, for the begin and the end of a sample; 34 a handler that ends with the acknowledge and RTE, at many distances;
//   37 a Copper list switches voice 0 off and on without a pause: the CPU's writes to another channel go on all the same
//   35 STOP with mask 4 and both level 6 and Natty waiting: level 6 ends it, Natty's comes when the mask goes down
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
// The handlers show their number in SEQ, count, answer their unit's requests with the last instruction and return
#define SEQ 0x440
#define NIRQ 0x444
#define HANDLER(name, id, reg, bits) extern void name(void); __asm__(".text\n" #name ": move.l %d0,-(%sp)\n move.l " SEQ_S ",%d0\n lsl.l #4,%d0\n addq.l #" #id ",%d0\n" \
	" move.l %d0," SEQ_S "\n addq.l #1," NIRQ_S "\n move.l (%sp)+,%d0\n move.w #" #bits "," #reg "\n rte\n .previous");
#define SEQ_S "0x440"
#define NIRQ_S "0x444"
HANDLER(natty_irq, 2, 0xdff29c, 0x0fff)
HANDLER(paula_irq, 4, 0xdff09c, 0x0780)
HANDLER(exter_irq, 6, 0xdff09c, 0x2000)
#define SR(v) __asm__ volatile("nop\n move.w %0,%%sr\n nop" :: "di"((u16)(v)) : "cc", "memory")
static void nothing(int n) { while (n--) W(6); }                    // (a chip bus cycle each)
static void took(u32 seq) { nothing(20); same(seq, LOW(SEQ), 0x440); LOW(SEQ) = 0; }
static void interrupts(void)
{
	stage(0x30);
	SR(0x2700); LOW(0x50) = (u32)natty_irq; LOW(0x70) = (u32)paula_irq; LOW(SEQ) = 0; LOW(NIRQ) = 0;
	W(0x9c) = 0x7fff; W(0x29c) = 0x0fff; W(0x9a) = 0xc080; W(0x29a) = 0x8fff;
	SR(0x2000); took(0); W(0x29c) = 0x8001; took(2);
	stage(0x31);
	W(0x9a) = 0x4000; W(0x29c) = 0x8800; took(0); W(0x9a) = 0xc000; took(2);         // Disable()
	W(0x29a) = 0x0800; W(0x29c) = 0x8800; took(0); W(0x29a) = 0x8800; took(2);
	SR(0x2400); W(0x29c) = 0x8010; took(0); SR(0x2300); took(2);
	SR(0x2400); W(0x29c) = 0x8010; nothing(4); W(0x29c) = 0x0010; SR(0x2000); took(0);   // gone before it is taken
	stage(0x32);
	SR(0x2700); W(0x29c) = 0x8001; W(0x9c) = 0x8080; nothing(4); SR(0x2000); took(0x42);
	for (u32 i = 0; i < 40; i++) {                                // Paula's a little later: before, while or after the other is taken
		u16 j = i;
		LOW(SEQ) = 0; __asm__ volatile("move.w %1,0xdff29c\n1: dbra %0,1b\n move.w #0x8080,0xdff09c" : "+d"(j) : "d"((u16)0x8001) : "cc", "memory");
		nothing(20); if (LOW(SEQ) != 0x42) same(0x24, LOW(SEQ), 0x440);
	}
	LOW(SEQ) = 0;
	stage(0x33);
	SR(0x2700); play(15, 30, 0x60000); W(0x296) = 0x8800; __asm__ volatile("stop #0x2000\n stop #0x2000" ::: "cc", "memory"); same(0, W(0x202), 0xdff202); took(0x22);
	stage(0x34);
	LOW(NIRQ) = 0;
	for (u32 i = 0; i < 200; i++) { W(0x29c) = 0x8000 | 1 << i % 12; for (volatile u32 j = i % 23; j; j--) ; }
	nothing(20); same(200, LOW(NIRQ), 0x444);
	stage(0x35);
	SR(0x2700); LOW(SEQ) = 0; LOW(0x78) = (u32)exter_irq; W(0x9a) = 0xa000;
	W(0x29c) = 0x8001; W(0x9c) = 0xa000; nothing(4); __asm__ volatile("stop #0x2400" ::: "cc", "memory"); took(6);
	SR(0x2000); took(2);
	SR(0x2700); W(0x9a) = 0x6080; W(0x29a) = 0x0fff;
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
	interrupts();
	stage(0x36);
	stage(0x37);
	*(volatile u32 *)0xdff400 = 0x60000; *(volatile u32 *)0xdff404 = FRAMES / 2; *(volatile u32 *)0xdff408 = 5; *(volatile u16 *)0xdff40c = 200;     // (volume 0)
	volatile u16 *l = (u16 *)0xa0000;
	for (u32 i = 0; i < 6000; i++) { *l++ = 0x96; *l++ = 0x8001; *l++ = 0x96; *l++ = 1; }
	*l++ = 0x88; *l++ = 0; push();
	LOW(0xdff080) = 0xa0000; W(0x88) = 0; W(0x96) = 0x8280;
	for (u32 i = 0; i < 4000; i++) *(volatile u16 *)0xdff4bc = 200 + i;
	W(0x96) = 0x0081;
	stage(0x38);
}
