/* EagaTest: looks at the screen unit EAGA (Apollo's SAGA screen registers) and tests what a program can test.  README.md.
   AmigaOS goes on beneath: a screen of our own catches mouse and keys, and is what can be seen when the unit shows nothing. */
#include <exec/exec.h>
#include <exec/execbase.h>
#include <exec/interrupts.h>
#include <hardware/intbits.h>
#include <dos/dosextens.h>
#include <workbench/startup.h>
#include <intuition/intuition.h>
#include <graphics/gfxbase.h>
#include <graphics/modeid.h>
#include <libraries/configvars.h>
#include <devices/timer.h>
#include <proto/exec.h>
#include <proto/dos.h>
#include <proto/intuition.h>
#include <proto/graphics.h>
#include <proto/timer.h>
#include <proto/expansion.h>
#include "pic.h"

struct ExecBase *SysBase;
struct DosLibrary *DOSBase;
struct IntuitionBase *IntuitionBase;
struct GfxBase *GfxBase;
struct ExpansionBase *ExpansionBase;
struct Device *TimerBase;
static struct Library *P96Base;
__attribute__((used)) static const char ver[] = "$VER: EagaTest 0.3 (1.1.2027)";

void *memset(void *d, int v, unsigned long n) { u8 *p = d; while (n--) { *p++ = v; __asm__ volatile(""); } return d; }
void *memcpy(void *d, const void *s, unsigned long n) { u8 *p = d; const u8 *q = s; while (n--) { *p++ = *q++; __asm__ volatile(""); } return d; }

/* ----------------------------------------------- the Picasso96 calls (as in HonigFlag) */
struct RenderInfo { UBYTE *Memory; WORD BytesPerRow, pad; ULONG RGBFormat; };
enum { FORMAT_16 = 10 };                        /* RGBFB_R5G6B5, SAGA's $02 */
#define TAG_P96(n) (TAG_USER + 96 + (n))
static ULONG p96BestModeIDTagList(struct TagItem *t)
{
	register ULONG d0 __asm("d0"); register void *a0 __asm("a0") = t; register struct Library *a6 __asm("a6") = P96Base;
	__asm__ volatile("jsr -0x3c(%%a6)" : "=r"(d0), "+r"(a0) : "r"(a6) : "d1", "a1", "cc", "memory");
	return d0;
}
static LONG p96GetModeIDAttr(ULONG id, ULONG attribute)
{
	register ULONG d0 __asm("d0") = id; register ULONG d1 __asm("d1") = attribute; register struct Library *a6 __asm("a6") = P96Base;
	__asm__ volatile("jsr -0x54(%%a6)" : "+r"(d0), "+r"(d1) : "r"(a6) : "a0", "a1", "cc", "memory");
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
static int report_n, wrong, skipped;
void put_ch(void);
__asm__(".text\n.balign 4\nput_ch: move.l (%a3),%a0\n move.b %d0,(%a0)+\n move.l %a0,(%a3)\n rts\n");
static int format(char *to, const char *f, const LONG *a) { char *at = to; RawDoFmt((STRPTR)f, (APTR)a, (void (*)())put_ch, &at); return at - to - 1; }
static void say(const char *f, const LONG *a) { if (report_n < (int)sizeof report - 300) report_n += format(report + report_n, f, a); }
#define SAY(f, ...) do { const LONG a_[] = { __VA_ARGS__ }; say(f, a_); } while (0)
static const char *mark(int ok) { if (!ok) wrong++; return ok ? "right" : "WRONG"; }
static void skip(const char *what, const char *why) { skipped++; SAY("%s: NOT TESTED, %s\n", (LONG)what, (LONG)why); }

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
static struct RenderInfo ri;                    /* the RTG screen's memory, ... */
static LONG card_size;                          /* ... so many bytes */
static int rows = 360;                          /* lines of the RTG mode: the driver's raster shows them all, also with a picture of ours */
static UWORD *no_pointer;
static int quit, next;                          /* right button, Esc, Ctrl-C; left button or Space */
static int there, ours, forced;                 /* a screen unit; our core and not a Vampire; ANYWAY */
static struct saga was;
static int taken;                               /* the registers hold something of ours */
static APTR mem; static LONG mem_size; static u8 *room;

static void remember(int chipset)               /* what is there now is to be given back; chipset: AmigaOS shows a chipset screen */
{
	saga_get(&was);
	if (!there || !(chipset || ours) || !(was.mode >> 8)) return;     /* (behind a Vampire's RTG screen there is a size, its driver's) */
	SAY("Mode $%04lx was on: left behind by a program.  Switched off.\n", was.mode);
	was.mode = 0; was.at = 0; was.modulo = 0;
	saga_put(&was);
}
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
/* The card's memory is written only between these two.  The unit goes on reading it between them: Picasso96 moves no screen that is in front, and
   lock_card() looks whether it did.  Not locked for the whole test: AmigaOS could not change a screen in that time, and mouse and keys come from it. */
static struct RenderInfo now;
static LONG card_lock;
static int lock_card(void) { return (card_lock = p96LockBitMap(rtg.scr->RastPort.BitMap, &now)) != 0; }
static void unlock_card(void) { p96UnlockBitMap(rtg.scr->RastPort.BitMap, card_lock); }
static const char *open_rtg(int pictures)       /* 640 x 360 or taller, 16 bit, so many pictures high */
{
	if (!P96Base && !(P96Base = OpenLibrary((STRPTR)"Picasso96API.library", 2))) return "no Picasso96API.library";
	struct TagItem mt[] = { { TAG_P96(3), 640 }, { TAG_P96(4), 360 }, { TAG_P96(5), 16 }, { TAG_P96(1), 1UL << FORMAT_16 }, { TAG_DONE, 0 } };
	const ULONG id = p96BestModeIDTagList(mt);
	if (id == (ULONG)INVALID_ID) return "no Picasso96 mode of 640x360 in 16 bit";
	const LONG a[2] = { p96GetModeIDAttr(id, 0), p96GetModeIDAttr(id, 1) };       /* P96IDA_WIDTH, P96IDA_HEIGHT: Picasso96 gives the nearest it has */
	SAY("RTG mode %ldx%ld", a[0], a[1]);
	SAY(a[0] == 640 && a[1] > 360 ? ": %ld black rows beneath each picture\n" : "\n", a[1] - 360);
	if (a[0] != 640 || a[1] < 360) return "no Picasso96 mode of 640x360 in 16 bit, nor a taller one";
	rows = a[1];
	rtg.scr = OpenScreenTags(NULL, SA_DisplayID, id, SA_Width, 640, SA_Height, rows * pictures, SA_Depth, 16, SA_Type, CUSTOMSCREEN, SA_Quiet, TRUE, SA_ShowTitle, FALSE,
		SA_Draggable, FALSE, SA_AutoScroll, FALSE, SA_Title, (ULONG)"EagaTest", TAG_DONE);
	if (!rtg.scr || !window(&rtg)) return "the RTG screen does not open";
	if (!lock_card()) return "the RTG screen cannot be locked";
	unlock_card();
	ri = now;
	if (ri.RGBFormat != FORMAT_16 || ri.BytesPerRow != 1280) return "the RTG screen has another format, or gaps between its rows";
	card_size = GetBitMapAttr(rtg.scr->RastPort.BitMap, BMA_HEIGHT) * 1280;
	if (card_size < 1280 * rows * pictures) return "the RTG screen has too few rows";
	WaitTOF(); WaitTOF();
	remember(0);
	return 0;
}
static void close_rtg(void) { shut(&rtg); WaitTOF(); WaitTOF(); remember(1); }

/* ----------------------------------------------- the pictures */
static void show(u16 mode, const struct pic *p) { taken = 1; saga_show(mode, p); }
static const char few[] = "not enough fast RAM", moved[] = "the RTG screen cannot be locked or has moved", clicked[] = "clicked away before it was measured";
static int in_raster(struct pic *p, int nr, int card, int n)     /* a picture of 640x360 in the n-th piece of memory of the driver's raster */
{
	const LONG at = n * 1280 * rows;
	return pic_rows(p, nr, (card ? ri.Memory : room) + at, (card ? card_size : mem_size) - at, rows);
}
static int begin(int card) { if (!card) return 1; if (!lock_card()) return 0; if (now.Memory == ri.Memory) return 1; unlock_card(); return 0; }     /* drawing, ... */
static void end(int card) { if (card) unlock_card(); }                                                                                        /* ... and done */
static void give_back(void) { if (taken) saga_put(&was); taken = 0; }
static int make(struct pic *p, int nr, const char *third)
{
	char name[12], text[12];
	const LONG a[2] = { size[nr / 10].w, size[nr / 10].h }, b[1] = { nr };
	if (!pic_make(p, nr, room, mem_size)) return 0;
	format(name, "%ldX%ld", a); format(text, "NR %ld", b);
	test_picture(p, name, third ? third : text);
	return 1;
}
static void picture(int nr, int seconds)
{
	const struct size *s = &size[nr / 10];
	struct pic p;
	struct rate r = { 0, 0, 0 };
	ULONG t0, t = 0, i0, n = 0, hz = 0;
	char name[12];
	if (!make(&p, nr, 0)) { format(name, "%4ld", (const LONG[]){ nr }); skip(name, few); return; }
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
	if (r.frames < 10 && (next || quit)) { format(name, "%4ld", (const LONG[]){ nr }); skip(name, clicked); }
	else {
		const int rate = hz > 4950 && hz < 5050, theirs = hz > s->hz * 98UL && hz < s->hz * 102UL;
		const int ok = there && back && (ours ? rate && n + 1 >= (ULONG)r.frames && n <= (ULONG)r.frames + 1 && r.top < s->lines && r.top >= s->lines - 4 : rate || theirs);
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
	for (int n = p->bpr * p->h / 32; n; n--) { *d++ = 0; *d++ = 0; *d++ = 0; *d++ = 0; *d++ = 0; *d++ = 0; *d++ = 0; *d++ = 0; }
	return (eclock() - t) * 1000 / (efreq / 10);
}
static void flip(const char *what, u16 mode, int card, int seconds)
{
	struct pic p[2];
	const int raster = !(mode >> 8);                /* the driver's raster: it is not in step with the chipset */
	ULONG t, last, late = 0, longest = 0, before, during = 0;
	int n;
	if (!begin(card)) { skip(what, moved); return; }
	for (int i = 0; i < 2; i++) if (!in_raster(&p[i], 110 + (mode & 7), card, card + i)) { end(card); skip(what, few); return; }     /* (the screen's own picture is the first on the card) */
	before = fill(&p[1]);
	flip_start(&p[0], what); flip_start(&p[1], what);
	flip_draw(&p[0], 0);
	end(card);
	next = 0; show(mode, &p[0]);
	hold(20);
	const LONG pri = SetTaskPri(me, 1);
	int lost = 0;
	SetSignal(0, blank_sig); Wait(blank_sig); last = eclock();
	struct rate r = { 0, 0, 0 };
	for (n = 1; n < seconds * 50 && !stop(); n++) {
		if (!begin(card)) { lost = 1; break; }
		t = eclock(); flip_draw(&p[n & 1], n); t = eclock() - t;
		end(card);
		if (t > longest) longest = t;
		if (raster) {                                   /* its address is taken as the blank begins: written before, and drawn after */
			SAGA_L(0x1ec) = (ULONG)p[n & 1].at;
			while (!rate_look(&r) && eclock() - last < efreq) ;
		} else { SetSignal(0, blank_sig); Wait(blank_sig); SAGA_L(0x1ec) = (ULONG)p[n & 1].at; }     /* taken at the blank's end */
		t = eclock(); late += (t - last + efreq / 100) / (efreq / 50) > 1; last = t;
	}
	SetTaskPri(me, pri);
	WaitTOF(); WaitTOF();
	if (!quit && !lost && begin(card)) { during = fill(&p[n & 1]); end(card); }     /* (n: the buffer that is not shown) */
	give_back();
	if (lost) { skip(what, moved); return; }
	if (n < 100) { skip(what, clicked); return; }
	SAY("%-14s mode $%04lx: %4ld pictures, %ld late (%s); the bar takes %ld.%ld ms; ", (LONG)what, mode, n, late, (LONG)mark(late <= (ULONG)n / 100), longest * 1000 / (efreq / 10) / 10, longest * 1000 / (efreq / 10) % 10);
	SAY("a whole picture written in %ld.%ld ms before", before / 10, before % 10);
	SAY(during ? ", %ld.%ld ms while it is on\n" : "\n", during / 10, during % 10);
	if (raster) SAY("               the driver's raster has %ld lines for %ld rows, the picture 360 rows: %s\n", r.top + 1, rows, (LONG)mark(!ours || (r.top >= rows && r.top < rows + 128)));
}
static void flips(int seconds)
{
	static const struct { const char *name; u16 mode, card; } test[] = { {"CARD MEMORY", 0x0b02, 1}, {"RIVA FAST RAM", 0x0006, 0}, {"RIVA CARD", 0x0006, 1} };
	SAY("\nTwo buffers, 640x360 in 16 bit\n", 0);
	flip("FAST RAM", 0x0b02, 0, seconds);
	if (quit) return;
	const char *no = open_rtg(3);
	for (int i = 0; i < 3 && !quit; i++) if (no) skip(test[i].name, no); else flip(test[i].name, test[i].mode, test[i].card, seconds);
	close_rtg();
}

/* ----------------------------------------------- the old pointer */
static void pointers(void)
{
	static const struct { short x, y; } at[] = { {320, 40}, {603, 20}, {603, 324}, {21, 324}, {500, 100} };
	struct pic p;
	int i;
	if (!make(&p, 112, "POINTER")) { skip("Pointer", few); return; }
	for (i = 0; i < 5; i++) { box(&p, at[i].x - 2, at[i].y - 2, 20, 20, 0xffffff); box(&p, at[i].x - 1, at[i].y - 1, 18, 18, 0); }
	next = 0; show(0x0b02, &p);
	if (there) pointer_image();                     /* without the unit $DFF800 is the chipset's again, DSKLEN and all: writes there start the disk's DMA */
	for (i = 0; i < 10 && !stop(); i++) { pointer_at(at[i % 5].x, at[i % 5].y); hold(50); }
	for (i = 0; i < 150 && !stop(); i++) { pointer_at(400 + i, 50 + i / 2); WaitTOF(); }
	pointer_hide(); hold(75);
	give_back();
	if (!quit) SAY("\nPointer: shown; whether it stood in the boxes only you can see.\n", 0);
}

/* ----------------------------------------------- over other screens, and given back */
static void caption(struct pic *p, int nr, const char *step, u16 mode) { if ((!(mode >> 8) && !in_raster(p, nr, 0, 0)) || !make(p, nr, step)) { skip(step, few); return; } saga_palette(); show(mode, p); }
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
	if ((no = open_rtg(1))) { skip("Over an RTG screen", no); close_rtg(); return; }
	if (!begin(1)) { skip("Over an RTG screen", moved); close_rtg(); return; }
	in_raster(&c, 112, 1, 0);
	test_picture(&c, "RTG SCREEN", "STEP 4 AND 6 AND 8");
	end(1);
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

/* ----------------------------------------------- the Copper above $DFF1FE (cop.c): lists of our own instead of AmigaOS's, which runs on beneath and is back at the end */
static u8 *chip;                                /* two lists, the tone, 16 bytes of 0 */
enum { CHIP = 2 * COP_LIST + TONE + 16 };
static int cop_list, cop_on, tone_on = -1, table_kept;     /* the list that runs; a list of ours does; the channel that is ours */
static u32 table_was[17];
static void frames(int n) { while (n--) WaitTOF(); }
static void cop_open(void)
{
	const struct BitMap *b = aga.scr->RastPort.BitMap;
	cop_begin((u16 *)(chip + (cop_list ^ 1) * COP_LIST), (ULONG)b->Planes[0], (ULONG)b->Planes[1], b->BytesPerRow, (ULONG)chip + 2 * COP_LIST + TONE);
}
static void cop_run(void) { cop_end(); CacheClearU(); cop_list ^= 1; cop_on = 1; SAGA_L(0x080) = (ULONG)chip + cop_list * COP_LIST; frames(3); }     /* 3: the old list has ended, the new one has run */
static u32 colour(int n)                        /* read in the middle of the picture, where neither AmigaOS's list nor ours writes, and nobody else meanwhile */
{
	u32 v;
	for (;;) {
		Disable();
		const int y = SAGA_L(0x004) >> 8 & 0x7ff;
		if (y >= 150 && y < 240) break;
		Enable();
	}
	v = table_get(n);
	Enable();
	return v;
}
static void cop_back(void)
{
	if (cop_on) { SAGA_L(0x080) = (ULONG)GfxBase->copinit; cop_on = 0; frames(2); RethinkDisplay(); }     /* (ours has cleared bit 4 at its end, and AmigaOS's has its own FMODE) */
	if (tone_on >= 0) { SAGA_W(0x296) = 1 << (tone_on - 4); SAGA_W(0x29c) = 1 << (tone_on - 4); tone_on = -1; }
	if (table_kept) { for (int i = 0; i < 17; i++) SAGA_L(0x380) = (i < 16 ? 240 + i : PROBE) << 24 | table_was[i]; table_kept = 0; }     /* (by the CPU: this register needs no bit 4) */
}
static int opened(struct Node *n) { return n && ((struct Library *)n)->lib_OpenCnt; }
static const char *free_channel(int *ch)        /* a channel of Natty's, 4 to 15, or why not */
{
	if ((SAGA_W(0x016) >> 1 & 0x7f) != 1) return "this core has no Natty, and no Arne";
	Forbid();
	const int used = opened(FindName(&SysBase->DeviceList, (STRPTR)"ahi.device")) || opened(FindName(&SysBase->LibList, (STRPTR)"arne.audio"));
	Permit();
	if (used) return "another program has AHI open, so Natty was left alone";
	const int busy = SAGA_W(0x202) | SAGA_W(0x21c);
	for (*ch = 15; *ch > 3; --*ch) if (!(busy >> (*ch - 4) & 1)) return 0;
	return "all of Natty's channels are in use";
}
static int engine_idle(void)                    /* 0: still busy after a second */
{
	const ULONG t = eclock();
	while (SAGA_W(0x002) & 0x4000 || (ours && SAGA_W(0x264) & 1)) if (eclock() - t > efreq) return 0;
	return 1;
}
static void tone(int hold_for)
{
	int ch = 0;
	const char *no = free_channel(&ch);
	if (no) { skip("  A tone by Natty", no); return; }
	const int bit = 1 << (ch - 4);
	SAGA_W(0x29c) = bit; tone_on = ch;
	note("Right: you hear one steady tone"); cop_open(); cop_bars(); cop_tone(ch, (ULONG)chip + 2 * COP_LIST, 1); cop_run();
	const int on = SAGA_W(0x202) & bit && SAGA_W(0x21e) & bit;
	hold(hold_for); next = 0;
	note("Right: the tone has stopped"); cop_open(); cop_bars(); cop_tone(ch, 0, 0); cop_run();
	const int off = !(SAGA_W(0x202) & bit);
	SAY("  A tone by Natty, channel %ld: started %s, ", ch, (LONG)mark(on)); SAY("ended %s\n", (LONG)mark(off));
	hold(hold_for);
}
static void squares(struct pic *p, int maggie, int hold_for)
{
	const u32 mine = (ULONG)room + pic_bytes(112), tex = mine + SQUARE * 128;
	const u32 left = (ULONG)p->at + SQUARE_Y * p->bpr + 2 * LEFT_X, right = left + 2 * (RIGHT_X - LEFT_X);
	if (!maggie) { skip("  Drawing by Honig", "this core has no Honig, and no Maggie"); return; }
	if (!engine_idle()) { skip("  Drawing by Honig", "the 3D engine is busy"); return; }
	cop_picture(p, "COPPER AND 3D ENGINE", "RIGHT: TWO EQUAL SQUARES", "LEFT: CPU. OTHER: COPPER");
	for (int i = 0; i < SQUARE * 128; i += 4) *(volatile u32 *)(mine + i) = 0;
	box(p, LEFT_X, SQUARE_Y, SQUARE, SQUARE, 0); box(p, RIGHT_X, SQUARE_Y, SQUARE, SQUARE, 0);
	tex_make((u8 *)tex);
	CacheClearU();
	square_draw(tex, mine, 128, 0); square_draw(tex, left, p->bpr, 0);
	int ok = engine_idle();
	next = 0; show(0x0b02, p);
	cop_open(); square_draw(tex, right, p->bpr, 1); cop_run();
	ok &= engine_idle();
	CacheClearU();
	SAY("  Drawing by Honig: the engine's done flag %s, ", (LONG)mark(ok));
	SAY("the picture in memory %s\n", (LONG)mark(square_same(mine, 128, right, p->bpr)));
	hold(hold_for);
}
static void pointer_by_list(struct pic *p, int new, int hold_for)
{
	cop_picture(p, new ? "COPPER: THE NEW POINTER" : "COPPER: THE OLD POINTER", new ? "RIGHT: A GREEN FRAME IN THE BOX" : "RIGHT: A YELLOW FRAME IN THE BOX",
		new ? "HALF RED INSIDE. A HOLE IN IT" : "CYAN CROSS. MAGENTA MIDDLE");
	cop_boxes(p, new ? 32 : 16);
	next = 0; show(0x0b02, p);
	pointer_hide();                                 /* only the list brings it here */
	if (!new) pointer_image();
	cop_open(); if (new) cop_new_pointer(); else cop_pointer(); cop_place(POINT_X, POINT_Y); cop_run();
	SAY(new ? "  The new pointer: shown, its place by the list %s\n" : "  The old pointer: shown, its place by the list %s\n", (LONG)mark(BACK_L(0x1d0) == ((POINT_X + 16) << 16 | (POINT_Y + 8))));
	hold(hold_for);
	cop_open(); cop_run(); pointer_hide();          /* (else the list brings it back) */
}
static void coppers(int maggie, int seconds)
{
	const char *no = 0;
	struct pic p;
	int bad = 0;
	const int t = seconds * 50;
	SAY("\nThe Copper above $DFF1FE (FMODE bit 4)\n", 0);
	SetAPen(&aga.scr->RastPort, 0); RectFill(&aga.scr->RastPort, 0, 44, 319, 125);
	next = 0; note("The Copper's new registers");
	if (mem_size < COP_ROOM) no = few;
	else if (!(chip = AllocMem(CHIP, MEMF_CHIP | MEMF_CLEAR))) no = "not enough chip RAM";
	else if ((SAGA_W(0x07c) & 0xff) != 0xf8) no = "this chipset is not AGA";
	else {
		tone_make(chip + 2 * COP_LIST);
		for (int i = 0; i < 17; i++) table_was[i] = colour(i < 16 ? 240 + i : PROBE);
		cop_open(); cop_probe(); cop_run();
		if (colour(PROBE) != PROBE_RGB) no = "this core's Copper does not reach there: an image older than i10a, or bit 4 does nothing";
	}
	if (no) { skip("The Copper", no); cop_back(); return; }
	table_kept = 1;
	cop_open(); cop_table(); cop_run();
	for (int n = 240; n < 256; n++) bad += colour(n) != cop_shade(n);
	SAY("  Colours of the chipset's table by $DFF380: %s\n", (LONG)mark(!bad));
	note("Right: a smooth rainbow behind this"); cop_open(); cop_bars(); cop_run(); hold(t); next = 0;
	if (!quit) { tone(t); next = 0; }
	if (!quit && pic_make(&p, 111, room, mem_size)) {
		note("WRONG: a test picture is missing here");
		saga_palette(); cop_rainbow_picture(&p); show(0x0b01, &p); hold(t); next = 0;
		SAY("  Colours of the unit's table by $DFF388: shown\n", 0);
	}
	cop_open(); cop_run();
	if (!quit && pic_make(&p, 112, room, mem_size)) {
		squares(&p, maggie, t);
		if (!quit) pointer_by_list(&p, 0, t);
		if (!quit) pointer_by_list(&p, 1, t);
	}
	next = 0;
	give_back(); cop_back(); note("");
	saga_palette();
}

/* ----------------------------------------------- */
/* Our unit shows what is in the DDR3: the fast RAM boards $1399 / $11 with the serial numbers 3 and, smaller ones behind it, 5 to 7 (minimig_autoconfig.v;
   4 is SDRAM).  A Vampire has none of these: then nothing is known. */
static int can_show(ULONG at)
{
	struct ConfigDev *c = 0;
	int boards = 0;
	while ((c = FindConfigDev(c, 0x1399, 0x11))) {
		const ULONG nr = c->cd_Rom.er_SerialNumber;
		if (nr != 3 && (nr < 5 || nr > 7)) continue;
		if (at - (ULONG)c->cd_BoardAddr < c->cd_BoardSize) return 1;
		boards++;
	}
	return !boards;
}
static const char *run(int nr, int what, int all, int seconds)
{
	enum { AUTO = 1, FLIP = 2, POINTER = 4, OVER = 8, COPPER = 16, TALL = 1280 * 512 };       /* TALL: the driver's raster is not known yet, but this is enough */
	u32 reg = 0, want = 0, got = 0;
	if (nr && !pic_ok(nr)) return "No such picture: its number is size x 10 + format, 11 to 218 (EagaTest HELP).";
	/* The core's number first: without it $DFF3FC is the mirror of FMODE, and a read there changes FMODE on some Amigas */
	const int core = *(volatile UWORD *)0xdff3ea, board = core >= 10000 && core < 20000 ? *(volatile UWORD *)0xdff3fc >> 8 : 0;
	ours = board == 5 && core == 12847;
	there = saga_there();
	if (board) SAY("Core %ld, board %ld: %s\n", core, board, (LONG)(ours ? "OpenAARS" : "an Apollo card")); else SAY("No Apollo card and no OpenAARS 68080 core with its 3D engine.\n", 0);
	if (!there && !forced) return "No SAGA screen: $DFF1E6 does not read back at $DFE1E6. Nothing was changed.";
	if (!there) { wrong++; SAY("No SAGA screen: WRONG, going on all the same.\n", 0); }
	saga_get(&was);

	me = FindTask(NULL);
	if (OpenDevice((STRPTR)TIMERNAME, UNIT_ECLOCK, &treq.tr_node, 0)) return "No timer.";
	TimerBase = treq.tr_node.io_Device;
	{ struct EClockVal v; efreq = ReadEClock(&v); }
	if ((sigbit = AllocSignal(-1)) < 0) return "No signal.";
	blank_sig = 1UL << sigbit;
	AddIntServer(INTB_VERTB, &vbl); serving = 1;

	/* as much as the largest picture and the flip need, or less, but never less than the parts that cannot do without */
	LONG least = what & COPPER ? COP_ROOM : what & (POINTER | OVER) ? pic_bytes(112) : 0, most = what & FLIP ? 2 * TALL : what & OVER ? TALL : least;
	if (nr && least < (LONG)pic_bytes(nr)) least = pic_bytes(nr);
	if (!nr && what & AUTO) most = pic_bytes(all ? 185 : 172);
	if (most < least) most = least;
	if (least < (LONG)pic_bytes(12)) least = pic_bytes(12);
	for (mem_size = most; !(mem = AllocMem(mem_size + 64, MEMF_FAST)); mem_size = mem_size / 2 > least ? mem_size / 2 : least)
		if (mem_size <= least) { SAY("%ld KB are needed.\n", (least + 1023) >> 10); return "Not enough fast RAM."; }
	room = (u8 *)(((ULONG)mem + 63) & ~63UL);
	SAY("Test pictures at $%08lx, %ld KB\n", (ULONG)room, mem_size >> 10);
	if (!can_show((ULONG)room)) { wrong++; SAY("WRONG MEMORY: this is not the DDR3, the screen unit cannot show it.  Run DDR3First and start again.\n", 0); }
	no_pointer = AllocVec(12, MEMF_CHIP | MEMF_CLEAR);
	if (!open_aga()) return "Cannot open the screen.";
	hold(25);
	remember(1);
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
	if (what & COPPER && !quit) coppers(board == 3 || board == 4 || board == 5 || board == 7 || board == 8, seconds < 4 ? 4 : seconds);
	return 0;
}
static void cleanup(void)
{
	give_back(); cop_back();
	shut(&rtg); shut(&aga);
	if (chip) FreeMem(chip, CHIP);
	if (no_pointer) FreeVec(no_pointer);
	if (mem) FreeMem(mem, mem_size + 64);
	if (serving) RemIntServer(INTB_VERTB, &vbl);
	if (sigbit >= 0) FreeSignal(sigbit);
	if (P96Base) CloseLibrary(P96Base);
	if (TimerBase) CloseDevice(&treq.tr_node);
}

static const char help[] =
	"EagaTest: test pictures through Apollo's screen registers (EAGA)\n"
	"  EagaTest                all five parts below, one after the other\n"
	"  EagaTest AUTO           30 pictures, two seconds each: every size, every format\n"
	"  EagaTest AUTO ALL       every size in every format, 126 pictures\n"
	"  EagaTest 112            one picture until a mouse button: size 11, format 2\n"
	"  EagaTest FLIP           two buffers and a moving bar, in fast RAM and on the card\n"
	"  EagaTest POINTER        the old pointer, in its boxes\n"
	"  EagaTest OVER           over an AGA and an RTG screen, and back, in 9 steps\n"
	"  EagaTest COPPER         the Copper's new registers: colours, a tone, the 3D engine, pointers\n"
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
	LONG arg[10] = { 0 };
	int rc = 20;
	if (!pr->pr_CLI) { WaitPort(&pr->pr_MsgPort); struct Message *m = GetMsg(&pr->pr_MsgPort); Forbid(); ReplyMsg(m); return 0; }     /* a Shell program */
	DOSBase = (struct DosLibrary *)OpenLibrary((STRPTR)"dos.library", 39);
	IntuitionBase = (struct IntuitionBase *)OpenLibrary((STRPTR)"intuition.library", 39);
	GfxBase = (struct GfxBase *)OpenLibrary((STRPTR)"graphics.library", 39);
	ExpansionBase = (struct ExpansionBase *)OpenLibrary((STRPTR)"expansion.library", 37);
	if (DOSBase && IntuitionBase && GfxBase && ExpansionBase) {
		if (!(ra = ReadArgs((STRPTR)"PICTURE/N,AUTO/S,ALL/S,FLIP/S,POINTER/S,OVER/S,COPPER/S,SECONDS/K/N,ANYWAY/S,HELP/S", arg, NULL))) PrintFault(IoErr(), (STRPTR)"EagaTest");
		else if (arg[9]) { PutStr((STRPTR)help); rc = 0; }
		else {
			const int nr = arg[0] ? *(LONG *)arg[0] : 0;
			int what = (arg[1] || arg[2] ? 1 : 0) | (arg[3] ? 2 : 0) | (arg[4] ? 4 : 0) | (arg[5] ? 8 : 0) | (arg[6] ? 16 : 0), seconds = arg[7] ? *(LONG *)arg[7] : 2;
			if (!what && !arg[0]) what = 31;
			if (seconds < 2) seconds = 2;
			forced = arg[8] != 0;
			const char *err = arg[0] && !nr ? "No such picture." : run(nr, what, arg[2] != 0, seconds);
			cleanup();
			PutStr((STRPTR)report);
			if (err) { PutStr((STRPTR)err); PutStr((STRPTR)"\n"); }
			else {
				const LONG a[2] = { wrong, skipped };
				PutStr((STRPTR)"\n");
				if (wrong) VPrintf((STRPTR)"%ld WRONG\n", (APTR)a);
				if (skipped) VPrintf((STRPTR)"%ld parts NOT TESTED\n", (APTR)(a + 1));
				if (quit) PutStr((STRPTR)"Stopped before the end\n");
				if (!(wrong || skipped || quit)) PutStr((STRPTR)"All right\n");
			}
			rc = err ? 10 : wrong || skipped || quit ? 5 : 0;
		}
		if (ra) FreeArgs(ra);
	}
	if (ExpansionBase) CloseLibrary((struct Library *)ExpansionBase);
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
