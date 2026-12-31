// The span unit in the whole machine (run.sh HONIG=1 ROM=honig, README.md): a ROM of our own with the tests of amiga_sw/HonigFlag.
// COLOR00 is the display and the bench's clock, as in memtest.s: a number begins a step, $0F0 PASS, $F00 FAIL with the record at $400.
//   01 identity, 02 the blitter's pointers and FMODE keep their values, 03 busy in the next instruction, 04 the CPU's writes come first,
//   05 the CPU works in the same 64 bytes as the unit
//   1n/2n case n of flag.c in the RTG card / in DDR3 Fast RAM, compared with the model's sums, the blitter at work at the same time,
//   4n costs (see main), 5n/6n picture speed: 512 x 256 pixels of fill_draw n into the card / Fast RAM
#include "../../amiga_sw/HonigFlag/flag.h"
#include "../../amiga_sw/HonigFlag/expect.h"
__asm__(".section .rodata\n .balign 4\nflag_dds: .incbin \"flag.dds\"\nflag_end: .previous");
extern const u32 flag_dds[], flag_end[];
#define W(r)  (*(volatile u16 *)(0xdff000 + (r)))
#define L(r)  (*(volatile u32 *)(0xdff000 + (r)))
#define B(a)  (*(volatile u8 *)(a))
#define LOW(a) (*(volatile u32 *)(a))
#define TEX  0x080000
#define AREA 0x100000
#define DST  0x200000
#define BSRC 0x080000                           // the blitter's, in chip RAM
#define BDST 0x090000
enum { RTG = 0x40000000, FAST = 0x48000000, BYTES = 8192 };

static void stage(u32 n) { LOW(0x400) = n; W(0x180) = n; }
static void bad(u32 want, u32 got, u32 at) { LOW(0x408) = want; LOW(0x40c) = got; LOW(0x410) = at; W(0x180) = 0xf00; for (;;) ; }
static void same(u32 want, u32 got, u32 at) { if (want != got) bad(want, got, at); }
#ifdef COH                                      // the core's data cache knows of the unit (HONIG_COH): nobody has to push
static inline void push(void) { __asm__ volatile("" ::: "memory"); }
enum { FAST_TOO = 2 };
#else
enum { FAST_TOO = 1 };                          // copyback: a push writes whole lines, over the unit's pixels
static inline void push(void) { __asm__ volatile("nop\n cpusha %%dc\n nop" ::: "memory"); }
#endif
static void idle(void) { while (W(2) & 0x4000) ; }

// autoconfig as memtest.s and Kickstart do it: Zorro II memory to $200000, a card to $E90000, Zorro III from $40000000, each at its size
static u32 er(int n) { return (B(0xe80000 + 4 * n) & 0xf0) | B(0xe80002 + 4 * n) >> 4; }
static void config(void)
{
	volatile u32 *t = (u32 *)0x480;                 // kick.cpp prints this list
	u32 next = RTG, n = 0;
	t[4 * n] = 0; t[4 * n++ + 1] = 0x200000;
	for (;;) {
		const u32 m = er(4), type = er(0), flags = ~er(2) & 255;
		u32 size = type & 7 ? 0x8000 << (type & 7) : 0x800000, at;
		if (m == 0 || m == 255 || n > 11) break;
		if ((type & 0xc0) == 0xc0) {
			at = type & 0x20 ? 0x200000 : 0xe90000;
			B(0xe8004a) = 0; B(0xe80048) = at >> 16;
			if (!(type & 0x20)) continue;
		} else {
			if (flags & 0x20) size = 0x1000000 << (type & 7);
			at = (next + size - 1) & -size; next = at + size;
			*(volatile u16 *)0xe80044 = at >> 16; B(0xe80048) = at >> 16;
		}
		t[4 * n] = at; t[4 * n + 1] = size; t[4 * n++ + 3] = type;
	}
	LOW(0x428) = n;
	u32 found = 0;
	for (u32 i = 0; i < n; i++) found |= t[4 * i] == RTG && t[4 * i + 1] == 0x1000000 ? 1 : t[4 * i] == FAST && t[4 * i + 1] == 0x8000000 ? 2 : 0;
	same(3, found, 0x480);
}

static u32 salt;                                // (no .data: this is a ROM)
static void blit_pointers(void) { L(0x40) = 0x09f00000; L(0x44) = 0xffffffff; L(0x64) = 0; L(0x50) = BSRC; L(0x54) = BDST; }
static void blit_prepare(void)
{
	salt = salt * 0x9e3779b1 + 1;
	for (u32 i = 0; i < BYTES; i += 4) { LOW(BSRC + i) = salt + i * 0x10001; LOW(BDST + i) = 0; }
	push(); blit_pointers();
}
static void blit_go(void) { W(0x58) = (BYTES / 64) << 6 | 32; }
static void blit_check(void) { idle(); push(); for (u32 i = 0; i < BYTES; i += 4) same(salt + i * 0x10001, LOW(BDST + i), BDST + i); }

static void every_register(int n, u32 dst)      // a job with all of them written
{
	do {
		ML(0x50, RTG + TEX); ML(0x54, dst); ML(0x58, dst + 0x4000); MW(0x60, 9); MW(0x62, 0); MW(0x66, 4); ML(0x68, 0); ML(0x6c, 0); ML(0x70, n);
		ML(0x74, n); ML(0x78, 32768); ML(0x7c, 0); ML(0x80, 0xff000000); ML(0x84, 0xffffff); ML(0x88, 0); ML(0x8c, 0); MW(0x5e, 1);
	} while (--n);
}

void run(void)                                  // (gcc would put main() before the reset vectors)
{
	stage(0); config();
	W(0x96) = 0x8240;                               // the blitter's DMA

	stage(1);
	same(12847, W(0x3ea), 0xdff3ea); same(0x0510, W(0x3fc), 0xdff3fc);
	W(0x1fc) = 3;                                   // must be there at the end, +fmode=3
	{ const u32 *s = flag_dds + 32; volatile u32 *d = (u32 *)(RTG + TEX); while (s < flag_end) *d++ = *s++; }
	tex2_make(RTG + TEX);
	for (u32 i = 0; i < TEX_BYTES; i += 4) put(FAST + TEX + i, rd(RTG + TEX + i));

	stage(2);
	blit_prepare();
	for (int r = 0x50; r < 0x90; r += 4) if (r != 0x5c && r != 0x64) ML(r, 0x01234567);     // no start; $264 reads the status
	blit_go(); blit_check();
	ML(0x68, 0); ML(0x6c, 0);                       // (job_setup leaves the second steps as they are)

	const u32 base[2] = { RTG, FAST };
	stage(3);
	for (int m = 0; m < 2; m++) {
		const struct pic p = { base[m] + DST, 0, 32, 1 };
		job_setup(&p, base[m] + TEX); idle();
		for (int len = 1; len < 600; len += 37) {
			u32 q;
			__asm__ volatile("move.w %1,0xdff25e\n move.w 0xdff002,%0" : "=d"(q) : "d"(len) : "memory");
			if (len > 1) same(0x4000, q & 0x4000, 0xdff002);       // (one pixel is in memory 92 clocks behind the start, and the chipset's answer can come later than that)
			idle();
			MW(0x5e, len); same(1, W(0x264) & 1, 0xdff264);
			idle(); same(0, W(0x264) & 3, 0xdff264);
		}
	}

	stage(4);                                       // add nothing to what the CPU has just written
	for (int m = 0; m < 2; m++) {
		const struct pic p = { base[m] + DST, 0, 32, 1 };
		job_setup(&p, base[m] + TEX); MW(0x62, 0x40); ML(0x84, 0);
		for (u32 k = 1; k < 200; k++) {
			const u32 v = k * 0x9e3779b1, d = base[m] + DST + (k & 63) * 16;
			ML(0x54, d); idle();
			for (int i = 0; i < 4; i++) put(d + 4 * i, v + i);
			if (m) push();
			MW(0x5e, 4); idle(); push();
			for (int i = 0; i < 4; i++) same((v + i) & 0xffffff, rd(d + 4 * i) & 0xffffff, d + 4 * i);
		}
	}

	stage(5);                                       // the CPU's stores and reads in the 64 bytes that the unit writes into
	for (int m = 0; m < FAST_TOO; m++) {
		const struct pic p = { base[m] + DST, 0, 32, 1 };
		u32 last = 0;
		job_setup(&p, base[m] + TEX); ML(0x70, 300 * 32768); ML(0x74, 304 * 32768); ML(0x78, 0);      // a white texel
		for (u32 k = 1; k < 200; k++) {
			const u32 v = k * 0x9e3779b1, d = base[m] + DST + 0x40000 + (k & 31) * 64, fresh = RTG + DST + 0x80000 + k * 64;
			ML(0x84, (k * 0x010203 + 0x101010) & 0xffffff);
			ML(0x54, fresh); MW(0x5e, 1); idle();
			const u32 want = rd(fresh);             // (an address that no cache has seen)
			if (want == last) bad(~want, want, fresh);
			last = want;
			ML(0x54, d + 16);
			if (k & 1) (void)rd(d);                 // the line is in the cache already, or not
			put(d, v); put(d + 12, v + 1);
			MW(0x5e, 8);
			put(d + 48, v + 2); B(d + 63) = v; (void)rd(d + 16 + (k & 28)); put(d + 4, v + 3); *(volatile u16 *)(d + 10) = v; put(d + 56, v + 4);
			B(d + 63) = v;
			idle(); push();
			same(v, rd(d), d); same(v + 3, rd(d + 4), d + 4); same(v & 0xffff, *(volatile u16 *)(d + 10), d + 10); same(v + 1, rd(d + 12), d + 12);
			for (int i = 16; i < 48; i += 4) same(want, rd(d + i), d + i);
			same(v + 2, rd(d + 48), d + 48); same(v + 4, rd(d + 56), d + 56); same(v & 255, B(d + 63), d + 63);
		}
	}

	for (int m = 0; m < 2; m++) for (int n = 0; n < CASES; n++) {
		stage(0x10 * (m + 1) + n);
		blit_prepare();
		test_fill(n, base[m] + AREA);
		if (m) push();                              // the card is written through, Fast RAM is not
		blit_go();
		test_draw(n, base[m] + AREA, base[m] + TEX);
		idle(); push();
		same(expect[n], test_sum(base[m] + AREA), base[m] + AREA);
		blit_check();
	}

	const struct pic p = { RTG + DST, 0, 32, 1 };
	job_setup(&p, RTG + TEX); idle();
	stage(0x40); job_regs(1000);                    // 1000 writes that start nothing
	stage(0x41); idle();
	stage(0x42); job_one(1000, RTG + DST);          // 1000 jobs of 1 pixel: address, start
	stage(0x43); idle();
	stage(0x44); job_one(1000, FAST + DST);
	stage(0x45); idle();
	stage(0x46); job_run(1000, RTG + DST);          // 1000 runs of 16 pixels that go on: 3 writes
	stage(0x47); idle();
	stage(0x48); every_register(1000, RTG + DST);   // 1000 jobs, all 17 writes
	stage(0x49); idle();
	for (int m = 0; m < 2; m++) for (int n = 0; n < FILLS; n++) {
		const struct pic q = { base[m] + DST, 512 * 4, 32, 1 };
		stage(0x10 * (m + 5) + n); fill_draw(n, &q, base[m] + TEX, base[m] + AREA); idle();
	}
	stage(0x70);
}
