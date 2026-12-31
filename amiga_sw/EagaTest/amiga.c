/* EagaTest: looks at the screen unit EAGA (Apollo's SAGA screen registers) and tests what a program can test.  README.md.
   AmigaOS goes on beneath: a screen of our own catches mouse and keys, and is what can be seen when the unit shows nothing. */
#include <exec/exec.h>
#include <exec/execbase.h>
#include <exec/interrupts.h>
#include <hardware/intbits.h>
#include <dos/dosextens.h>
#include <workbench/startup.h>
#include <intuition/intuition.h>
#include <graphics/modeid.h>
#include <devices/timer.h>
#include <proto/exec.h>
#include <proto/dos.h>
#include <proto/intuition.h>
#include <proto/graphics.h>
#include <proto/timer.h>
#include "pic.h"

struct ExecBase *SysBase;
struct DosLibrary *DOSBase;
struct IntuitionBase *IntuitionBase;
struct GfxBase *GfxBase;
struct Device *TimerBase;
static struct Library *P96Base;
__attribute__((used)) static const char ver[] = "$VER: EagaTest 0.1 (31.12.2026)";

void *memset(void *d, int v, unsigned long n) { u8 *p = d; while (n--) { *p++ = v; __asm__ volatile(""); } return d; }
void *memcpy(void *d, const void *s, unsigned long n) { u8 *p = d; const u8 *q = s; while (n--) { *p++ = *q++; __asm__ volatile(""); } return d; }

/* ----------------------------------------------- the two Picasso96 calls (as in HonigFlag) */
struct RenderInfo { UBYTE *Memory; WORD BytesPerRow, pad; ULONG RGBFormat; };
enum { FORMAT_16 = 10 };                        /* RGBFB_R5G6B5, SAGA's $02 */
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

/* ----------------------------------------------- the report: printed at the end, when the Shell can be seen again */
static char report[20000];
static int report_n, wrong;
void put_ch(void);
__asm__(".text\n.balign 4\nput_ch: move.l (%a3),%a0\n move.b %d0,(%a0)+\n move.l %a0,(%a3)\n rts\n");
static int format(char *to, const char *f, const LONG *a) { char *at = to; RawDoFmt((STRPTR)f, (APTR)a, (void (*)())put_ch, &at); return at - to - 1; }
static void say(const char *f, const LONG *a) { if (report_n < (int)sizeof report - 300) report_n += format(report + report_n, f, a); }
#define SAY(f, ...) do { const LONG a_[] = { __VA_ARGS__ }; say(f, a_); } while (0)
static const char *mark(int ok) { if (!ok) wrong++; return ok ? "right" : "WRONG"; }

/* ----------------------------------------------- time and the vertical blank */
static struct timerequest treq;
static ULONG efreq;                             /* CIA ticks a second */
static ULONG eclock(void) { struct EClockVal v; ReadEClock(&v); return v.ev_lo; }
volatile ULONG ints;
ULONG blank_sig;
struct Task *me;
void blank_server(void);
__asm__(".text\n.balign 4\nblank_server: addq.l #1,ints\n move.l me,%a1\n move.l blank_sig,%d0\n move.l 4.w,%a6\n jsr -324(%a6)\n lea 0xdff000,%a0\n moveq #0,%d0\n rts\n");
static struct Interrupt vbl = { { 0, 0, NT_INTERRUPT, -20, (char *)"EagaTest" }, 0, blank_server };
static BYTE sigbit = -1;
static int serving;

/* ----------------------------------------------- screens, mouse, keys */
struct view { struct Screen *scr; struct Window *win; };
static struct view aga, rtg;
static struct RenderInfo ri;                    /* the RTG screen's memory */
static UWORD *no_pointer;
static int quit, next;                          /* right button, Esc, Ctrl-C; left button or Space */
static int there, ours, forced;                 /* a screen unit; our core and not a Vampire; ANYWAY */
static struct saga was;
static int taken;                               /* the registers hold something of ours */
static APTR mem; static ULONG mem_size; static u8 *room;

static void listen(struct Window *w)
{
	struct IntuiMessage *m;
	while (w && (m = (struct IntuiMessage *)GetMsg(w->UserPort))) {
		if (m->Class == IDCMP_VANILLAKEY) { if (m->Code == 3 || m->Code == 27) quit = 1; else if (m->Code == ' ') next = 1; }
		if (m->Class == IDCMP_MOUSEBUTTONS) { if (m->Code == SELECTDOWN) next = 1; else if (m->Code == MENUDOWN) quit = 1; }
		ReplyMsg((struct Message *)m);
	}
}
static int stop(void)                           /* also: go on to the next picture */
{
	if (SetSignal(0, SIGBREAKF_CTRL_C) & SIGBREAKF_CTRL_C) quit = 1;
	listen(aga.win); listen(rtg.win);
	return quit || next;
}
static void hold(int ticks) { while (ticks-- > 0 && !stop()) WaitTOF(); }
static void until_click(void) { while (!stop()) WaitTOF(); }

static int window(struct view *v)
{
	v->win = OpenWindowTags(NULL, WA_CustomScreen, (ULONG)v->scr, WA_Left, 0, WA_Top, 0, WA_Width, v->scr->Width, WA_Height, v->scr->Height, WA_Borderless, TRUE,
		WA_Backdrop, TRUE, WA_Activate, TRUE, WA_RMBTrap, TRUE, WA_NoCareRefresh, TRUE, WA_SimpleRefresh, TRUE, WA_IDCMP, IDCMP_VANILLAKEY | IDCMP_MOUSEBUTTONS, TAG_DONE);
	if (v->win && no_pointer) SetPointer(v->win, no_pointer, 1, 16, 0, 0);
	return v->win != 0;
}
static void shut(struct view *v) { if (v->win) CloseWindow(v->win); if (v->scr) CloseScreen(v->scr); v->win = 0; v->scr = 0; }
static void line(int y, const char *t) { int n = 0; while (t[n]) n++; Move(&aga.scr->RastPort, 160 - 4 * n, y); Text(&aga.scr->RastPort, (STRPTR)t, n); }
static void note(const char *t)                 /* on the chipset's screen */
{
	struct RastPort *r = &aga.scr->RastPort;
	SetAPen(r, 0); RectFill(r, 0, 130, 319, 180);
	SetAPen(r, 1); line(150, t);
}
static int open_aga(void)                       /* PAL, 320 x 256: the raster of the unit follows it */
{
	static const struct ColorSpec col[] = { {0, 0, 0, 4}, {1, 15, 15, 15}, {2, 15, 6, 0}, {3, 0, 10, 15}, {-1, 0, 0, 0} };
	aga.scr = OpenScreenTags(NULL, SA_DisplayID, 0x21000, SA_Width, 320, SA_Height, 256, SA_Depth, 2, SA_Type, CUSTOMSCREEN, SA_Quiet, TRUE, SA_ShowTitle, FALSE,
		SA_Draggable, FALSE, SA_Colors, (ULONG)col, SA_Title, (ULONG)"EagaTest", TAG_DONE);
	if (!aga.scr || !window(&aga)) return 0;
	struct RastPort *r = &aga.scr->RastPort;
	for (int i = 0; i < 16; i++) { SetAPen(r, 1 + i % 3); RectFill(r, i * 20, 0, i * 20 + 19, 39); RectFill(r, i * 20, 216, i * 20 + 19, 255); }
	SetAPen(r, 1); SetBPen(r, 0);
	line(70, "EagaTest: the chipset's picture"); line(90, "Between two tests it is right."); line(102, "During a test it is WRONG:"); line(114, "the test picture is not shown.");
	return 1;
}
static const char *open_rtg(int pictures)       /* 640 x 360, 16 bit, so many pictures high */
{
	if (!P96Base && !(P96Base = OpenLibrary((STRPTR)"Picasso96API.library", 2))) return "no Picasso96API.library";
	struct TagItem mt[] = { { TAG_P96(3), 640 }, { TAG_P96(4), 360 }, { TAG_P96(5), 16 }, { TAG_P96(1), 1UL << FORMAT_16 }, { TAG_DONE, 0 } };
	const ULONG id = p96BestModeIDTagList(mt);
	if (id == (ULONG)INVALID_ID) return "no Picasso96 mode of 640x360 in 16 bit";
	rtg.scr = OpenScreenTags(NULL, SA_DisplayID, id, SA_Width, 640, SA_Height, 360 * pictures, SA_Depth, 16, SA_Type, CUSTOMSCREEN, SA_Quiet, TRUE, SA_ShowTitle, FALSE,
		SA_Draggable, FALSE, SA_AutoScroll, FALSE, SA_Title, (ULONG)"EagaTest", TAG_DONE);
	if (!rtg.scr || !window(&rtg)) return "the RTG screen does not open";
	const LONG lock = p96LockBitMap(rtg.scr->RastPort.BitMap, &ri);
	if (!lock) return "the RTG screen cannot be locked";
	p96UnlockBitMap(rtg.scr->RastPort.BitMap, lock);        /* it stays where it is: nothing else opens screens now */
	WaitTOF(); WaitTOF();
	saga_get(&was);
	return ri.RGBFormat == FORMAT_16 && ri.BytesPerRow == 1280 ? 0 : "the RTG screen has another format, or gaps between its rows";
}
static void close_rtg(void) { shut(&rtg); WaitTOF(); WaitTOF(); saga_get(&was); }
static struct pic on_card(int n) { const struct pic p = { ri.Memory + n * 360 * ri.BytesPerRow, ri.BytesPerRow, 640, 360, 2 }; return p; }

/* ----------------------------------------------- the pictures */
static void show(u16 mode, const struct pic *p) { taken = 1; saga_show(mode, p); }
static void give_back(void) { if (taken) saga_put(&was); taken = 0; }
static void make(struct pic *p, int nr, const char *third)
{
	char name[12], text[12];
	const LONG a[2] = { size[nr / 10].w, size[nr / 10].h }, b[1] = { nr };
	pic_make(p, nr, room);
	format(name, "%ldX%ld", a); format(text, "NR %ld", b);
	test_picture(p, name, third ? third : text);
}
static void picture(int nr, int seconds)
{
	const struct size *s = &size[nr / 10];
	struct pic p;
	struct rate r = { 0, 0, 0 };
	ULONG t0, t = 0, i0, n = 0, hz = 0;
	if (pic_bytes(nr) > mem_size) { SAY("%4ld  not enough fast RAM\n", nr); return; }
	make(&p, nr, 0);
	next = 0; show(pic_mode(nr), &p);
	const int back = BACK_W(0x1f4) == pic_mode(nr) && BACK_L(0x1ec) == (ULONG)p.at && BACK_W(0x1e6) == (UWORD)pic_modulo(&p);
	/* 100 pictures of the raster by the CIA's clock, and the chipset's interrupts in the same time */
	hold(4);
	t0 = eclock();
	while (!rate_look(&r) && eclock() - t0 < efreq) ;
	r.frames = 0; r.top = 0; t0 = eclock(); i0 = ints;
	while (r.frames < 100 && !stop()) {
		for (int k = 0; k < 50; k++) if (rate_look(&r)) { t = eclock() - t0; n = ints - i0; if (r.frames >= 100) break; }
		if (eclock() - t0 > 6 * efreq) break;
	}
	if (t > 100) hz = r.frames * efreq / (t / 100);
	if (r.frames >= 10 || !next) {
		const int rate = hz > 4950 && hz < 5050, theirs = hz > s->hz * 98UL && hz < s->hz * 102UL;
		const int ok = there && back && (ours ? rate && n + 1 >= (ULONG)r.frames && n <= (ULONG)r.frames + 1 && r.top < s->lines && r.top >= s->lines - 4 : rate || theirs);
		char name[12];
		const LONG a[2] = { s->w, s->h };
		format(name, "%ldx%ld", a);
		SAY("%4ld  %-10s%-12s", nr, (LONG)name, (LONG)kind_name[nr % 10]);
		SAY("%3ld.%02ld  %4ld /%4ld  %4ld /%4ld  ", hz / 100, hz % 100, r.frames, n, r.top + 1, s->lines);
		SAY(back ? "%s\n" : "%s: the registers read back as $%04lx $%08lx\n", (LONG)mark(ok), BACK_W(0x1f4), BACK_L(0x1ec));
	}
	if (seconds == 0) until_click(); else hold((seconds - 2) * 50);
	give_back();
}
static void pictures(int nr, int all, int seconds)
{
	static const u8 more[] = { 111, 113, 114, 115, 116, 117, 118, 101, 105 };
	SAY("\n  Nr  Size      Format         Hz  Pictures     Lines\n", 0);
	saga_palette();
	if (nr) { picture(nr, 0); return; }
	for (int s = 1; s <= SIZES && !quit; s++) for (int f = all ? 1 : 2; f <= (all ? 6 : 2) && !quit; f++) if (pic_ok(10 * s + f)) picture(10 * s + f, seconds);
	for (int i = all ? 5 : 0; i < (all ? 7 : 9) && !quit; i++) picture(more[i], seconds);
}

/* ----------------------------------------------- the flip */
static ULONG fill(const struct pic *p)          /* a picture written by the CPU: tenths of a ms */
{
	const ULONG t = eclock();
	volatile ULONG *d = (ULONG *)p->at;
	for (int n = 640 * 360 * 2 / 32; n; n--) { *d++ = 0; *d++ = 0; *d++ = 0; *d++ = 0; *d++ = 0; *d++ = 0; *d++ = 0; *d++ = 0; }
	return (eclock() - t) * 1000 / (efreq / 10);
}
static void flip(const char *what, u16 mode, int card, int seconds)
{
	struct pic p[2];
	const int raster = !(mode >> 8);                /* the driver's raster: it is not in step with the chipset */
	ULONG t, last, late = 0, longest = 0, before, during = 0;
	int n;
	for (int i = 0; i < 2; i++) {
		if (card) p[i] = on_card(1 + i);
		else { p[i] = on_card(0); p[i].at = room + i * 360 * 1280; p[i].bpr = 1280; p[i].w = 640; p[i].h = 360; }
		p[i].fmt = mode & 7;
	}
	before = fill(&p[1]);
	flip_start(&p[0], what); flip_start(&p[1], what);
	flip_draw(&p[0], 0);
	next = 0; show(mode, &p[0]);
	hold(20);
	SetTaskPri(me, 1);
	SetSignal(0, blank_sig); Wait(blank_sig); last = eclock();
	struct rate r = { 0, 0, 0 };
	for (n = 1; n < seconds * 50 && !stop(); n++) {
		t = eclock(); flip_draw(&p[n & 1], n); t = eclock() - t;
		if (t > longest) longest = t;
		if (raster) {                                   /* its address is taken as the blank begins: written before, and drawn after */
			SAGA_L(0x1ec) = (ULONG)p[n & 1].at;
			while (!rate_look(&r) && eclock() - last < efreq) ;
		} else { SetSignal(0, blank_sig); Wait(blank_sig); SAGA_L(0x1ec) = (ULONG)p[n & 1].at; }     /* taken at the blank's end */
		t = eclock(); late += (t - last + efreq / 100) / (efreq / 50) > 1; last = t;
	}
	SetTaskPri(me, 0);
	WaitTOF(); WaitTOF();
	if (!quit) during = fill(&p[n & 1]);              /* (n: the buffer that is not shown) */
	give_back();
	SAY("%-14s mode $%04lx: %4ld pictures, %ld late (%s); the bar takes %ld.%ld ms; ", (LONG)what, mode, n, late, (LONG)mark(late <= (ULONG)n / 100), longest * 1000 / (efreq / 10) / 10, longest * 1000 / (efreq / 10) % 10);
	SAY("a whole picture written in %ld.%ld ms before, %ld.%ld ms while it is on\n", before / 10, before % 10, during / 10, during % 10);
}
static void flips(int seconds)
{
	const char *no;
	SAY("\nTwo buffers, 640x360 in 16 bit\n", 0);
	if (mem_size < 2 * 360 * 1280) { SAY("not enough fast RAM\n", 0); return; }
	flip("FAST RAM", 0x0b02, 0, seconds);
	if (quit) return;
	if ((no = open_rtg(3))) SAY("not tested with an RTG screen: %s\n", (LONG)no);
	else {
		flip("CARD MEMORY", 0x0b02, 1, seconds);
		if (!quit) flip("RIVA FAST RAM", 0x0006, 0, seconds);
		if (!quit) flip("RIVA CARD", 0x0006, 1, seconds);
	}
	close_rtg();
}

/* ----------------------------------------------- the old pointer */
static void pointers(void)
{
	static const struct { short x, y; } at[] = { {320, 40}, {603, 20}, {603, 324}, {21, 324}, {500, 100} };
	struct pic p;
	int i;
	make(&p, 112, "POINTER");
	for (i = 0; i < 5; i++) { box(&p, at[i].x - 2, at[i].y - 2, 20, 20, 0xffffff); box(&p, at[i].x - 1, at[i].y - 1, 18, 18, 0); }
	next = 0; show(0x0b02, &p);
	if (there) pointer_image();                     /* without the unit $DFF800 is the chipset's again, DSKLEN and all: writes there start the disk's DMA */
	for (i = 0; i < 10 && !stop(); i++) { pointer_at(at[i % 5].x, at[i % 5].y); hold(50); }
	for (i = 0; i < 150 && !stop(); i++) { pointer_at(400 + i, 50 + i / 2); WaitTOF(); }
	pointer_hide(); hold(75);
	give_back();
	SAY("\nPointer: shown; whether it stood in the boxes only you can see.\n", 0);
}

/* ----------------------------------------------- over other screens, and given back */
static void caption(struct pic *p, int nr, const char *step, u16 mode) { make(p, nr, step); saga_palette(); show(mode, p); }
static void overs(int seconds)
{
	const char *no;
	struct pic p, c;
	const int t = seconds * 50;
	SAY("\nOver other screens, and back\n", 0);
	next = 0; note("Step 1"); hold(t); next = 0;
	if (!quit) { caption(&p, 112, "STEP 2", 0x0b02); hold(t); give_back(); note("Step 3"); next = 0; }
	if (!quit) { hold(t); next = 0; }
	if (quit) return;
	if ((no = open_rtg(1))) { SAY("not tested with an RTG screen: %s\n", (LONG)no); close_rtg(); return; }
	c = on_card(0); test_picture(&c, "RTG SCREEN", "STEP 4 AND 6 AND 8");
	SAY("An RTG screen reads back as mode $%04lx, address $%08lx: ", was.mode, was.at);
	SAY("%s\n", (LONG)mark(!ours || (was.mode == 2 && was.at == (ULONG)ri.Memory)));
	hold(t); next = 0;
	if (!quit) { caption(&p, 32, "STEP 5", 0x0302); hold(t); give_back(); next = 0; }
	if (!quit) { hold(t); next = 0; }
	if (!quit) { caption(&p, 116, "STEP 7", 0x0006); hold(t); give_back(); next = 0; }
	if (!quit) { hold(t); next = 0; }
	{ struct saga s; saga_get(&s); SAY("... and after the test: %s\n", (LONG)mark(!ours || (s.mode == was.mode && s.at == was.at))); }
	note("Step 9: the end");
	close_rtg();
	hold(t);
}

/* ----------------------------------------------- */
static const char *run(int nr, int what, int all, int seconds)
{
	enum { AUTO = 1, FLIP = 2, POINTER = 4, OVER = 8 };
	u32 reg = 0, want = 0, got = 0;
	if (nr && !pic_ok(nr)) return "No such picture: its number is size x 10 + format, 11 to 218 (EagaTest HELP).";
	/* The core's number first: without it $DFF3FC is the mirror of FMODE, and a read there changes FMODE on some Amigas */
	const int core = *(volatile UWORD *)0xdff3ea, board = core >= 10000 && core < 20000 ? *(volatile UWORD *)0xdff3fc >> 8 : 0;
	ours = board == 5 && core == 12847;
	there = saga_there();
	if (board) SAY("Core %ld, board %ld: %s\n", core, board, (LONG)(ours ? "OpenAARS" : "an Apollo card")); else SAY("No Apollo card and no OpenAARS 68080 core with its 3D engine.\n", 0);
	if (!there && !forced) return "No SAGA screen: $DFF1E6 does not read back at $DFE1E6. Nothing was changed.";
	if (!there) SAY("No SAGA screen: going on all the same, nothing can be right.\n", 0);
	saga_get(&was);

	me = FindTask(NULL);
	if (OpenDevice((STRPTR)TIMERNAME, UNIT_ECLOCK, &treq.tr_node, 0)) return "No timer.";
	TimerBase = treq.tr_node.io_Device;
	{ struct EClockVal v; efreq = ReadEClock(&v); }
	if ((sigbit = AllocSignal(-1)) < 0) return "No signal.";
	blank_sig = 1UL << sigbit;
	AddIntServer(INTB_VERTB, &vbl); serving = 1;

	mem_size = nr ? pic_bytes(nr) : all ? pic_bytes(185) : pic_bytes(172);
	while (!(mem = AllocMem(mem_size + 64, MEMF_FAST))) if ((mem_size >>= 1) < 200000) return "Not enough fast RAM.";
	room = (u8 *)(((ULONG)mem + 63) & ~63UL);
	SAY("Test pictures at $%08lx, %ld KB%s\n", (ULONG)room, mem_size >> 10, (LONG)(ours && (ULONG)room < 0x40000000 ? ": WRONG MEMORY, the screen unit cannot show this address" : ""));
	no_pointer = AllocVec(12, MEMF_CHIP | MEMF_CLEAR);
	if (!open_aga()) return "Cannot open the screen.";
	hold(25);
	saga_get(&was);
	if (there) {
		const int ok = saga_registers(&reg, &want, &got);
		SAY("Registers $DFF1E6, 1EC, 1D0, 1D2 read back: %s", (LONG)mark(ok));
		if (!ok) SAY(" ($DFE%03lx: $%08lx, not $%08lx)", reg, got, want);
		SAY("\n", 0);
	}
	if (nr || what & AUTO) { note(""); pictures(nr, all, seconds); }
	if (what & FLIP && !quit) flips(seconds < 5 ? 5 : seconds);
	if (what & POINTER && !quit) pointers();
	if (what & OVER && !quit) overs(seconds);
	return 0;
}
static void cleanup(void)
{
	give_back();
	shut(&rtg); shut(&aga);
	if (no_pointer) FreeVec(no_pointer);
	if (mem) FreeMem(mem, mem_size + 64);
	if (serving) RemIntServer(INTB_VERTB, &vbl);
	if (sigbit >= 0) FreeSignal(sigbit);
	if (P96Base) CloseLibrary(P96Base);
	if (TimerBase) CloseDevice(&treq.tr_node);
}

static const char help[] =
	"EagaTest: test pictures through Apollo's screen registers (EAGA)\n"
	"  EagaTest                all four parts below, one after the other\n"
	"  EagaTest AUTO           30 pictures, two seconds each: every size, every format\n"
	"  EagaTest AUTO ALL       every size in every format, 126 pictures\n"
	"  EagaTest 112            one picture until a mouse button: size 11, format 2\n"
	"  EagaTest FLIP           two buffers and a moving bar, in fast RAM and on the card\n"
	"  EagaTest POINTER        the old pointer, in its boxes\n"
	"  EagaTest OVER           over an AGA and an RTG screen, and back, in 9 steps\n"
	"  SECONDS n               longer than two seconds each;  ANYWAY: without a screen unit too\n"
	"Left button or Space: go on.  Right button, Esc or Ctrl-C: stop.  The table comes at the end.\n"
	"Sizes: 1 320x200   2 320x240   3 320x256   4 640x400   5 640x480   6 640x512   7 960x540\n"
	"       8 480x270   9 304x224  10 1280x720 11 640x360  12 800x600  13 1024x768 14 720x576\n"
	"      15 848x480  16 640x200  17 1920x1080 18 1280x1024 19 1280x800 20 1440x900 21 720x405\n"
	"Formats: 1 8 bit   2 16 bit   3 15 bit   4 24 bit   5 32 bit   6 YUV   7, 8 16 bit with a modulo\n";
int go(void)
{
	struct Process *pr = (struct Process *)FindTask(NULL);
	struct RDArgs *ra;
	LONG arg[9] = { 0 };
	int rc = 20;
	if (!pr->pr_CLI) { WaitPort(&pr->pr_MsgPort); struct Message *m = GetMsg(&pr->pr_MsgPort); Forbid(); ReplyMsg(m); return 0; }     /* a Shell program */
	DOSBase = (struct DosLibrary *)OpenLibrary((STRPTR)"dos.library", 39);
	IntuitionBase = (struct IntuitionBase *)OpenLibrary((STRPTR)"intuition.library", 39);
	GfxBase = (struct GfxBase *)OpenLibrary((STRPTR)"graphics.library", 39);
	if (DOSBase && IntuitionBase && GfxBase) {
		if (!(ra = ReadArgs((STRPTR)"PICTURE/N,AUTO/S,ALL/S,FLIP/S,POINTER/S,OVER/S,SECONDS/K/N,ANYWAY/S,HELP/S", arg, NULL))) PrintFault(IoErr(), (STRPTR)"EagaTest");
		else if (arg[8]) { PutStr((STRPTR)help); rc = 0; }
		else {
			const int nr = arg[0] ? *(LONG *)arg[0] : 0;
			int what = (arg[1] || arg[2] ? 1 : 0) | (arg[3] ? 2 : 0) | (arg[4] ? 4 : 0) | (arg[5] ? 8 : 0), seconds = arg[6] ? *(LONG *)arg[6] : 2;
			if (!what && !arg[0]) what = 15;
			if (seconds < 2) seconds = 2;
			forced = arg[7] != 0;
			const char *err = arg[0] && !nr ? "No such picture." : run(nr, what, arg[2] != 0, seconds);
			cleanup();
			PutStr((STRPTR)report);
			if (err) { PutStr((STRPTR)err); PutStr((STRPTR)"\n"); }
			else { const LONG a[1] = { wrong }; VPrintf((STRPTR)(quit ? "\nStopped.\n" : wrong ? "\n%ld WRONG\n" : "\nAll right\n"), (APTR)a); }
			rc = err ? 10 : wrong ? 5 : 0;
		}
		if (ra) FreeArgs(ra);
	}
	if (GfxBase) CloseLibrary((struct Library *)GfxBase);
	if (IntuitionBase) CloseLibrary((struct Library *)IntuitionBase);
	if (DOSBase) CloseLibrary((struct Library *)DOSBase);
	return rc;
}

/* a Shell gives 4 KB of stack: too little for Picasso96 (as HonigFlag) */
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
