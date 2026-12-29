/* HonigFlag: tests the Honig 3D unit, measures it and lets it draw a waving flag on a Picasso96 screen.
   Screen, keys and start are from masagin 934a919. */
#include <exec/exec.h>
#include <exec/execbase.h>
#include <dos/dosextens.h>
#include <workbench/startup.h>
#include <intuition/intuition.h>
#include <graphics/gfxbase.h>
#include <graphics/modeid.h>
#include <graphics/displayinfo.h>
#include <devices/timer.h>
#include <proto/exec.h>
#include <proto/dos.h>
#include <proto/intuition.h>
#include <proto/graphics.h>
#include <proto/timer.h>
#include "flag.h"
#include "expect.h"

struct ExecBase *SysBase;
struct DosLibrary *DOSBase;
struct IntuitionBase *IntuitionBase;
struct GfxBase *GfxBase;
struct Device *TimerBase;
static struct Library *P96Base;

__attribute__((used)) static const char ver[] = "$VER: HonigFlag 0.1 (29.12.2026)";
__asm__(".section .rodata\n .balign 4\nflag_dds: .incbin \"build/flag.dds\"\nflag_end: .previous");
extern const u32 flag_dds[], flag_end[];

void *memset(void *d, int v, unsigned long n) { u8 *p = d; while (n--) { *p++ = v; __asm__ volatile(""); } return d; }
void *memcpy(void *d, const void *s, unsigned long n) { u8 *p = d; const u8 *q = s; while (n--) { *p++ = *q++; __asm__ volatile(""); } return d; }

/* ----------------------------------------------- the three Picasso96 calls */
struct RenderInfo { UBYTE *Memory; WORD BytesPerRow, pad; ULONG RGBFormat; };
enum { FORMAT_32 = 6, FORMAT_16 = 10 };         /* RGBFB_A8R8G8B8, RGBFB_R5G6B5: the byte order that Honig writes */
#define TAG_P96(n) (TAG_USER + 96 + (n))
static ULONG p96BestModeIDTagList(struct TagItem *t)
{
	register ULONG d0 __asm("d0"); register void *a0 __asm("a0") = t; register struct Library *a6 __asm("a6") = P96Base;
	__asm__ volatile("jsr -0x3c(%%a6)" : "=r"(d0), "+r"(a0) : "r"(a6) : "d1", "a1", "cc", "memory");
	return d0;
}
static LONG p96LockBitMap(struct BitMap *b, struct RenderInfo *r)
{
	register LONG d0 __asm("d0") = sizeof *r; register void *a0 __asm("a0") = b; register void *a1 __asm("a1") = r;
	register struct Library *a6 __asm("a6") = P96Base;
	__asm__ volatile("jsr -0x30(%%a6)" : "+r"(d0), "+r"(a0), "+r"(a1) : "r"(a6) : "d1", "cc", "memory");
	return d0;
}
static void p96UnlockBitMap(struct BitMap *b, LONG lock)
{
	register LONG d0 __asm("d0") = lock; register void *a0 __asm("a0") = b; register struct Library *a6 __asm("a6") = P96Base;
	__asm__ volatile("jsr -0x36(%%a6)" : "+r"(d0), "+r"(a0) : "r"(a6) : "d1", "a1", "cc", "memory");
}

/* ----------------------------------------------- time, and waiting for Honig */
static struct timerequest treq;
static ULONG efreq;                             /* E clock ticks a second */
static ULONG eclock(void) { struct EClockVal v; ReadEClock(&v); return v.ev_lo; }

#define DMACONR (*(volatile UWORD *)0xdff002)
#define STATUS  (*(volatile UWORD *)0xdff264)   /* only on our core: bit 0 busy, bit 1 an address outside its memory */
#define CORE    (*(volatile UWORD *)0xdff3ea)
#define BOARD   (*(volatile UWORD *)0xdff3fc)
static int ours;                                /* our core and not a Vampire V4: STATUS exists */
static int stuck;
static int busy(void) { return DMACONR & 0x4000 || (ours && STATUS & 1); }
static int idle(void)                           /* 0: still busy after two seconds */
{
	const ULONG t = eclock();
	while (!stuck && busy()) if (eclock() - t > 2 * efreq) stuck = 1;
	return !stuck;
}

/* ----------------------------------------------- the screen */
static struct Screen *scr;
static struct Window *win;
static struct ScreenBuffer *sb[3];
static UWORD *blank;
static int high, top;                           /* the screen's lines, and the picture's first */
static int quit, fps_on;
static struct pic pic;                          /* the buffer being drawn */
static void *vec;                               /* fast RAM: the texture, then the tests' area, then depth values */
static ULONG tex, area, depth;

static int lock_pic(int b, LONG *lock)
{
	struct RenderInfo ri;
	if (!(*lock = p96LockBitMap(sb[b]->sb_BitMap, &ri))) return 0;
	pic.dst = (ULONG)ri.Memory + top * (long)ri.BytesPerRow; pic.bpr = ri.BytesPerRow;
	pic.bits = ri.RGBFormat == FORMAT_32 ? 32 : ri.RGBFormat == FORMAT_16 ? 16 : 0;
	return 1;
}
static void black(void)                         /* the buffer being drawn, with the borders */
{
	for (int y = -top; y < high - top; y++) {
		volatile ULONG *d = (ULONG *)(pic.dst + y * pic.bpr);
		for (int x = 640 * pic.sc * (pic.bits >> 3) >> 2; x; x--) *d++ = 0;
	}
}
static void events(void)
{
	struct IntuiMessage *m;
	if (SetSignal(0, SIGBREAKF_CTRL_C) & SIGBREAKF_CTRL_C) quit = 1;
	while ((m = (struct IntuiMessage *)GetMsg(win->UserPort))) {
		if (m->Class == IDCMP_RAWKEY && !(m->Qualifier & IEQUALIFIER_REPEAT)) {
			if (m->Code == 0x59 || m->Code == 0x45) quit = 1;       /* F10, Esc */
			else if (m->Code == 0x50) fps_on ^= 1;                  /* F1 */
		}
		if (m->Class == IDCMP_MOUSEBUTTONS && !(m->Code & IECODE_UP_PREFIX)) quit = 1;
		ReplyMsg((struct Message *)m);
	}
}
static void digits(int n)                       /* F1: pictures a second in tenths, "12.3" in the top right corner, by the CPU */
{
	static const UWORD digit[10] = { 075557, 026227, 071747, 071717, 055711, 074717, 074757, 071111, 075757, 075717 };
	const int dot = 4 * pic.sc, by = pic.bits >> 3;
	if (n > 9999) n = 9999;
	for (int y = 0; y < 7 * dot; y++) {
		const int k = y / dot - 1;
		ULONG b = 0;                            /* 20 dots a line */
		if (k >= 0 && k < 5) {
			if (n >= 1000) b |= (ULONG)(digit[n / 1000] >> (12 - 3 * k) & 7) << 16;
			if (n >= 100) b |= (ULONG)(digit[n / 100 % 10] >> (12 - 3 * k) & 7) << 12;
			b |= (ULONG)(digit[n / 10 % 10] >> (12 - 3 * k) & 7) << 8 | (ULONG)(digit[n % 10] >> (12 - 3 * k) & 7) << 2;
			if (k == 4) b |= 1 << 6;
		}
		volatile ULONG *d = (ULONG *)(pic.dst + y * pic.bpr + (640 * pic.sc - 20 * dot) * by);
		for (int x = 0; x < 20 * dot * by; x += 4) *d++ = b >> (19 - x / (dot * by)) & 1 ? ~0UL : 0;
	}
}

/* ----------------------------------------------- the report; everything is printed when the screen is closed */
static char text[4096];
static int text_n, wrong;
void put_ch(void);
__asm__(".text\n.balign 4\nput_ch: move.l (%a3),%a0\n move.b %d0,(%a0)+\n move.l %a0,(%a3)\n rts\n");
static void say(const char *f, const LONG *a)   /* RawDoFmt writes the 0 at the end, too */
{
	char *at = text + text_n;
	if (text_n > (int)sizeof text - 200) return;
	RawDoFmt((STRPTR)f, (APTR)a, (void (*)())put_ch, &at);
	text_n = at - text - 1;
}
#define SAY(f, ...) do { const LONG a_[] = { __VA_ARGS__ }; say(f, a_); } while (0)
static const char *mark(int ok) { if (!ok) wrong++; return ok ? "ok" : "WRONG"; }

/* n in so many ticks, a second, in tenths; ticks below 3 seconds' worth */
static ULONG tenths(ULONG n, ULONG ticks) { const ULONG q = ticks * 1024 / (efreq / 2); return q ? n * 20480 / q : 0; }
/* n times 131,072 pixels in so many ticks below 0.7 seconds' worth: 100,000 pixels a second */
static ULONG megapixels(ULONG n, ULONG ticks) { const ULONG q = ticks * 4096 / (efreq / 2); return q ? n * 10737 / q : 0; }
static ULONG ns(ULONG e, ULONG n) { return e * 1000 / (efreq / 1000) * 10 / (n / 100); }       /* e below 4 million ticks, n in hundreds */

static void tests(void)                         /* in fast RAM and in the locked buffer on the card */
{
	const ULONG at[2] = { area, (pic.dst + 15) & ~15UL };
	int stale = 0;
	SAY("Drawing against the right answer          fast RAM    card\n", 0);
	for (int i = 0; i < CASES && !stuck; i++) {
		SAY("  %-38s", (LONG)case_name[i]);
		for (int c = 0; c < 2; c++) {
			ULONG s, s2;
			test_fill(i, at[c]); CacheClearU();     /* the careful way: nothing is left in the CPU's cache */
			test_draw(i, at[c], tex); idle(); CacheClearU();
			s = test_sum(at[c]);
			SAY(" %8s", (LONG)mark(s == expect[i]));
			if (s != expect[i]) SAY(" (%08lx, not %08lx)", s, expect[i]);
			test_fill(i, at[c]); test_sum(at[c]);   /* and without a flush: the cache is full of these bytes */
			test_draw(i, at[c], tex); idle();
			s2 = test_sum(at[c]);
			if (s2 != s) stale |= 1 << c;
		}
		SAY("\n", 0);
	}
	if (stuck) return;
	SAY("  %-38s", (LONG)"without a flush of the CPU's cache");
	SAY(" %8s", (LONG)mark(!(stale & 1)));
	SAY(" %8s\n", (LONG)mark(!(stale & 2)));
}

static void speeds(void)                        /* on the locked buffer: far enough from the end for 256 lines */
{
	ULONG t, e[4];
	SAY("Speed\n", 0);
	for (int i = 0; i < FILLS && !stuck; i++) {
		int n = 0;
		if (i == 2) { for (int k = 0; k < 16 * 1024; k += 4) put(depth + k, ~0UL); CacheClearU(); }
		t = eclock();
		do { fill_draw(i, &pic, tex, depth); n++; } while (eclock() - t < efreq / 10);
		idle(); e[0] = eclock() - t;
		const ULONG r = megapixels(n, e[0]);
		SAY("  %-20s %4ld.%ld million pixels a second\n", (LONG)fill_name[i], r / 10, r % 10);
	}
	job_setup(&pic, tex); idle();
	t = eclock(); job_regs(20000); e[0] = eclock() - t;
	t = eclock(); job_one(20000, pic.dst); idle(); e[1] = eclock() - t;
	t = eclock(); job_run(20000, pic.dst); idle(); e[2] = eclock() - t;
	t = eclock(); job_store(20000, pic.dst); idle(); e[3] = eclock() - t;
	for (int i = 0; i < 4; i++) {
		static const char *const what[4] = { "a register write", "a job of 1 pixel", "a run of 16 pixels", "... and 4 stores" };
		const ULONG q = ns(e[i], 20000);
		SAY("  %-20s %4ld ns, %3ld clocks at 113.44 MHz\n", (LONG)what[i], q, (q * 1134 + 5000) / 10000);
	}
}

/* ----------------------------------------------- the program */
static const char *run(int stats, int noshow, int hires, int bits)
{
	ULONG id = INVALID_ID, t0, begin, ft, cpu = 0, wait = 0, flip = 0;
	long drawn = 0, fn = 0;
	int b = 0, fps = 0;
	LONG lock;

	if (OpenDevice((STRPTR)TIMERNAME, UNIT_ECLOCK, &treq.tr_node, 0)) return "No timer.";
	TimerBase = treq.tr_node.io_Device;
	{ struct EClockVal v; efreq = ReadEClock(&v); }

	/* CORE first: without Honig it is the mirror of an unused register, but BOARD is that of FMODE, and there a read writes $FFFF into it */
	const int core = CORE, board = core >= 10000 && core < 20000 ? BOARD >> 8 : 0;
	ours = board == 5 && core == 12847;
	if (board != 3 && board != 4 && board != 5 && board != 7 && board != 8) {
		SAY("$DFF3EA says core %ld, board %ld.\n", core, board);
		return "This core has no Honig 3D engine, and no Maggie 3D.";
	}
	SAY("%s: board %ld, core %ld%s\n", (LONG)(ours ? "Honig 3D engine found" : "Maggie 3D found"), board, core, (LONG)(ours ? "" : ": where we had to guess it may draw other pixels"));

	if (!(vec = AllocVec(TEX_BYTES + TEST_BYTES + 0x4000 + 64, MEMF_FAST | MEMF_CLEAR))) return "Not enough fast RAM.";
	tex = ((ULONG)vec + 31) & ~31UL; area = tex + TEX_BYTES; depth = area + TEST_BYTES;
	SAY("Texture at $%08lx\n", tex);
	if (ours && tex < 0x40000000) return "The texture must lie in Zorro III fast RAM: the engine sees no other.";
	{ const u32 *s = flag_dds + 32; volatile ULONG *d = (ULONG *)tex; while (s < flag_end) *d++ = *s++; }
	tex2_make(tex);
	CacheClearU();

	pic.sc = hires ? 2 : 1;
	if ((P96Base = OpenLibrary((STRPTR)"Picasso96API.library", 2))) {
		struct TagItem mt[] = { { TAG_P96(3), 640 * pic.sc }, { TAG_P96(4), 360 * pic.sc }, { TAG_P96(5), bits },  /* width, height, depth */
					{ TAG_P96(1), 1UL << (bits == 32 ? FORMAT_32 : FORMAT_16) }, { TAG_DONE, 0 } };
		id = p96BestModeIDTagList(mt);
	}
	if (id == (ULONG)INVALID_ID) return hires ? "No Picasso96 mode of 1280x720 in this depth." : "No Picasso96 mode of 640x360 or 640x480 in this depth.";
	{
		struct DimensionInfo di;
		high = GetDisplayInfoData(NULL, &di, sizeof di, DTAG_DIMS, id) >= 40 ? di.Nominal.MaxY + 1 : 0;
		if (high < 360 * pic.sc) high = 360 * pic.sc;
		top = (high - 360 * pic.sc) / 2;
	}
	blank = AllocVec(12, MEMF_CHIP | MEMF_CLEAR);
	scr = OpenScreenTags(NULL, SA_DisplayID, id, SA_Width, 640 * pic.sc, SA_Height, high, SA_Depth, bits, SA_Type, CUSTOMSCREEN,
			     SA_Quiet, TRUE, SA_ShowTitle, FALSE, SA_Draggable, FALSE, SA_Title, (ULONG)"HonigFlag", TAG_DONE);
	if (!scr) return "Cannot open the screen.";
	win = OpenWindowTags(NULL, WA_CustomScreen, (ULONG)scr, WA_Left, 0, WA_Top, 0, WA_Width, 640 * pic.sc, WA_Height, high,
			     WA_Borderless, TRUE, WA_Backdrop, TRUE, WA_Activate, TRUE, WA_RMBTrap, TRUE, WA_NoCareRefresh, TRUE,
			     WA_SimpleRefresh, TRUE, WA_IDCMP, IDCMP_RAWKEY | IDCMP_MOUSEBUTTONS, TAG_DONE);
	if (!win) return "Cannot open the window.";
	if (blank) SetPointer(win, blank, 1, 16, 0, 0);
	sb[0] = AllocScreenBuffer(scr, NULL, SB_SCREEN_BITMAP);
	sb[1] = AllocScreenBuffer(scr, NULL, 0);
	sb[2] = AllocScreenBuffer(scr, NULL, 0);
	if (!sb[0] || !sb[1] || !sb[2]) return "Not enough card memory for three screens.";
	for (b = 0; b < 3; b++) {
		if (!lock_pic(b, &lock)) return "The screen cannot be locked.";
		if (pic.bits) black();
		p96UnlockBitMap(sb[b]->sb_BitMap, lock);
		if (pic.bits != bits) return "The screen has another pixel format.";
	}
	SAY("Screen %ldx%ld, %ld bit, at $%08lx\n", 640 * pic.sc, high, bits, pic.dst);

	/* the tests, on a buffer that is not shown */
	if (!lock_pic(1, &lock)) return "The screen cannot be locked.";
	if (!idle()) SAY("The 3D engine or the blitter is busy before the first job.\n", 0);
	else {
		fill_draw(0, &pic, tex, depth);
		const int at_once = DMACONR & 0x4000;
		SAY("The busy bit in $DFF002 stands for the engine %s\n", (LONG)mark(at_once && idle()));
		if (ours) {
			STATUS = 0;
			const struct pic p = { pic.dst, pic.bpr, pic.bits, pic.sc };
			job_setup(&p, 0x1000); idle();          /* a texture in chip RAM is read as 0, and noted */
			const int bad = STATUS & 2;
			STATUS = 0;
			SAY("An address outside its memory is noted        %s\n", (LONG)mark(bad && !(STATUS & 2)));
		}
		if (!stuck) tests();
		if (!stuck) speeds();
	}
	black();
	p96UnlockBitMap(sb[1]->sb_BitMap, lock);
	if (stuck) return "The 3D engine stays busy.";
	SAY(wrong ? "%ld WRONG\n" : "All tests passed\n", wrong);
	if (noshow) return 0;

	begin = ft = eclock(); b = 0;
	while (events(), !quit) {
		ULONG t1, t2;
		t0 = eclock();
		if (t0 - ft >= efreq) { fps = tenths(drawn - fn, t0 - ft); ft = t0; fn = drawn; }
		if (t0 - begin > 1UL << 31) { begin = t0; cpu = wait = flip = 0; fn -= drawn; drawn = 0; }  /* the sums would run over after 100 minutes: start again every 50 */
		b = b == 2 ? 0 : b + 1;
		if (!lock_pic(b, &lock)) { WaitTOF(); continue; }
		jobs = pixels = 0;
		flag_picture(&pic, tex, (t0 - begin) / (efreq * 5 / 4 / PHASES) % PHASES);      /* a wave in 1.25 seconds */
		t1 = eclock(); cpu += t1 - t0;
		idle();
		t2 = eclock(); wait += t2 - t1;
		if (fps_on) digits(fps);
		p96UnlockBitMap(sb[b]->sb_BitMap, lock);
		if (stuck) return "The 3D engine stays busy.";
		t1 = eclock();
		while (!ChangeScreenBuffer(scr, sb[b])) WaitTOF();
		flip += eclock() - t1;
		drawn++;
	}
	begin = eclock() - begin;
	if (stats && drawn) {
		#define MS(e) ((e) / drawn * 1000 / (efreq / 10))
		ULONG r = begin / drawn;                        /* ticks a picture */
		r = r ? efreq * 10 / r : 0;
		SAY("%ldx%ld, %ld bit: %ld.%ld pictures a second\n", 640 * pic.sc, 360 * pic.sc, bits, r / 10, r % 10);
		SAY("  the CPU's jobs          %4ld.%ld ms a picture\n", MS(cpu) / 10, MS(cpu) % 10);
		SAY("  waiting for the engine  %4ld.%ld ms\n", MS(wait) / 10, MS(wait) % 10);
		SAY("  page flip               %4ld.%ld ms\n", MS(flip) / 10, MS(flip) % 10);
		SAY("  the last picture: %ld jobs, %ld pixels\n", jobs, pixels);
	}
	return 0;
}

static void cleanup(void)
{
	idle();                                         /* nothing is freed that Honig still writes to */
	if (scr && sb[0]) while (!ChangeScreenBuffer(scr, sb[0])) WaitTOF();
	WaitTOF(); WaitTOF();
	for (int i = 2; i >= 0; i--) if (sb[i]) FreeScreenBuffer(scr, sb[i]);
	if (win) CloseWindow(win);
	if (scr) CloseScreen(scr);
	if (blank) FreeVec(blank);
	if (vec) FreeVec(vec);
	if (P96Base) CloseLibrary(P96Base);
	if (TimerBase) CloseDevice(&treq.tr_node);
}

int go(void)
{
	struct Process *pr = (struct Process *)FindTask(NULL);
	struct Message *wb = 0;
	struct RDArgs *ra = 0;
	LONG arg[4] = { 0 };
	int rc = 20;

	if (!pr->pr_CLI) { WaitPort(&pr->pr_MsgPort); wb = GetMsg(&pr->pr_MsgPort); }
	DOSBase = (struct DosLibrary *)OpenLibrary((STRPTR)"dos.library", 39);
	IntuitionBase = (struct IntuitionBase *)OpenLibrary((STRPTR)"intuition.library", 39);
	GfxBase = (struct GfxBase *)OpenLibrary((STRPTR)"graphics.library", 39);
	if (DOSBase && IntuitionBase && GfxBase) {
		if (!wb && !(ra = ReadArgs((STRPTR)"HIRES/S,STATS/S,NOSHOW/S,BITS/K/N", arg, NULL))) PrintFault(IoErr(), (STRPTR)"HonigFlag");
		else {
			const int bits = arg[3] ? *(LONG *)arg[3] : arg[0] ? 16 : 32;
			const char *err = bits != 16 && bits != 32 ? "BITS is 16 or 32." :
				!(SysBase->AttnFlags & AFF_68040) ? "HonigFlag needs a 68080." : run(arg[1], arg[2], arg[0], bits);
			if (TimerBase) cleanup();
			rc = err ? 10 : wrong ? 5 : 0;
			if (err && !wb) { say(err, 0); say("\n", 0); }
			if (wb && (err || wrong)) {
				struct EasyStruct es = { sizeof es, 0, (STRPTR)"HonigFlag", (STRPTR)"%s", (STRPTR)"OK" };
				const ULONG a[1] = { (ULONG)(err ? err : "Some tests went wrong: start HonigFlag from a Shell to see which.") };
				EasyRequestArgs(NULL, &es, NULL, (APTR)a);
			}
			if (!wb) PutStr((STRPTR)text);
		}
		if (ra) FreeArgs(ra);
	}
	if (GfxBase) CloseLibrary((struct Library *)GfxBase);
	if (IntuitionBase) CloseLibrary((struct Library *)IntuitionBase);
	if (DOSBase) CloseLibrary((struct Library *)DOSBase);
	if (wb) { Forbid(); ReplyMsg(wb); }
	return rc;
}

/* a shell gives 4 KB of stack: too little for Picasso96 */
#define STACK 32768
int on_stack(struct StackSwapStruct *s, int (*f)(void));
__asm__(".text\n.balign 4\non_stack: move.l 4(%sp),%d0\n move.l 8(%sp),%d1\n movem.l %a2-%a3/%a6,-(%sp)\n move.l %d0,%a2\n move.l %d1,%a3\n"
	" move.l 4.w,%a6\n move.l %a2,%a0\n jsr -732(%a6)\n jsr (%a3)\n move.l %d0,%a3\n move.l 4.w,%a6\n move.l %a2,%a0\n jsr -732(%a6)\n" /* StackSwap */
	" move.l %a3,%d0\n movem.l (%sp)+,%a2-%a3/%a6\n rts\n");
__attribute__((used, section(".text.unlikely"))) int _start(void)
{
	struct StackSwapStruct s;
	int rc = 20;
	SysBase = *(struct ExecBase *volatile *)4;
	if ((s.stk_Lower = AllocMem(STACK, MEMF_ANY))) {
		s.stk_Upper = (ULONG)s.stk_Lower + STACK; s.stk_Pointer = (APTR)s.stk_Upper;
		rc = on_stack(&s, go);
		FreeMem(s.stk_Lower, STACK);
	}
	return rc;
}
