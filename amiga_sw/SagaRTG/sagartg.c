/* SagaRTG: runs a program that shows its picture through the SAGA screen registers on a Picasso96 screen.  README.md. */
#include <exec/exec.h>
#include <exec/execbase.h>
#include <exec/interrupts.h>
#include <hardware/intbits.h>
#include <dos/dosextens.h>
#include <intuition/intuition.h>
#include <graphics/modeid.h>
#include <graphics/displayinfo.h>
#include <proto/exec.h>
#include <proto/dos.h>
#include <proto/intuition.h>
#include <proto/graphics.h>

struct ExecBase *SysBase;
struct DosLibrary *DOSBase;
struct IntuitionBase *IntuitionBase;
struct GfxBase *GfxBase;
static struct Library *P96Base;
__attribute__((used)) static const char ver[] = "$VER: SagaRTG 0.2 (29.12.2026)";

void *memset(void *d, int v, unsigned long n) { UBYTE *p = d; while (n--) { *p++ = v; __asm__ volatile(""); } return d; }

/* ----------------------------------------------- the two Picasso96 calls (as in HonigFlag) */
struct RenderInfo { UBYTE *Memory; WORD BytesPerRow, pad; ULONG RGBFormat; };
enum { FORMAT_32 = 6, FORMAT_16 = 10 };         /* RGBFB_A8R8G8B8, RGBFB_R5G6B5: SAGA's $05 and $02 */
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

/* ----------------------------------------------- the program's frames: memory on the card */
#define FRAMES 4
static struct Task *me;
static ULONG frame;                             /* bytes of one picture */
ULONG pool, pool_end;                           /* on the card */
static int taken;

/* A program asks for its frames in one piece, or one by one: whole pictures, and a few bytes to align them.  Everything else passes. */
__attribute__((used)) ULONG take(ULONG size, ULONG flags)
{
	const ULONG n = size / frame;
	if (SysBase->ThisTask != me || flags & MEMF_CHIP || !n || size % frame > 64) return 0;
	const ULONG at = pool + taken * (frame + 64);
	if (at + size > pool_end) return 0;
	for (volatile ULONG *d = (ULONG *)at, *e = (ULONG *)(at + size); d < e; ) *d++ = 0;
	taken += n;
	return at;
}
APTR old_mem, old_vec, old_fmem, old_fvec;
void new_mem(void); void new_vec(void); void new_fmem(void); void new_fvec(void);
#define ALLOC(name, old) #name ": movem.l %d0-%d1/%a0-%a1,-(%sp)\n move.l %d1,-(%sp)\n move.l %d0,-(%sp)\n jsr take\n addq.l #8,%sp\n" \
	" tst.l %d0\n jne 1f\n movem.l (%sp)+,%d0-%d1/%a0-%a1\n move.l " #old ",-(%sp)\n rts\n1: lea 16(%sp),%sp\n rts\n"
#define FREE(name, old) #name ": cmp.l pool,%a1\n jcs 1f\n cmp.l pool_end,%a1\n jcc 1f\n rts\n1: move.l " #old ",-(%sp)\n rts\n"
__asm__(".text\n .balign 4\n" ALLOC(new_mem, old_mem) ALLOC(new_vec, old_vec) FREE(new_fmem, old_fmem) FREE(new_fvec, old_fvec));

/* ----------------------------------------------- the program's code: other addresses for SAGA's */
#define CARD   0xb80100                         /* the scan-out's start address, from the next frame on; bits 31 to 24 do not count */
static ULONG shown, before;                     /* what the program shows; what it finds in $DFE1EC and puts back at its end */
static ULONG nowhere;
static int mode = -1, pointers;

static void patch(BPTR seg, ULONG to)           /* to = 0: only look */
{
	for (; seg; seg = *(BPTR *)BADDR(seg)) {
		UWORD *w = (UWORD *)((ULONG)BADDR(seg) + 4);
		const ULONG n = (((ULONG *)BADDR(seg))[-1] - 8) / 2;
		for (ULONG i = 0; i + 1 < n; i++) {
			ULONG *const l = (ULONG *)(w + i);
			ULONG v = 0;
			switch (*l) {
			case 0xdff1ec: v = to; pointers++; break;
			case 0xdfe1ec: v = (ULONG)&before; break;
			case 0xdff1f4: if (i >= 2 && w[i - 2] == 0x33fc) mode = w[i - 1];      /* move.w #mode,$dff1f4 */
				__attribute__((fallthrough));
			case 0xdfe1f4: case 0xdff1e6: case 0xdfe1e6: v = (ULONG)&nowhere; break;
			}
			if (to && v) *l = v;
		}
	}
}
static int any_mode(BPTR seg)                   /* the address was in a variable (the E sample): the first word that can be a mode of 640x360 */
{
	for (; seg; seg = *(BPTR *)BADDR(seg)) {
		const UWORD *w = (UWORD *)((ULONG)BADDR(seg) + 4);
		for (ULONG n = (((ULONG *)BADDR(seg))[-1] - 8) / 2; n; n--, w++) if (*w == 0x0b02 || *w == 0x0b05) return *w;
	}
	return -1;
}

/* Not on our card (another one, or an emulator): copy the picture to the screen, 50 times a second */
static ULONG screen_at;
static LONG copy(void)
{
	const volatile ULONG *s = (ULONG *)shown; volatile ULONG *d = (ULONG *)screen_at;
	if (s) for (ULONG n = frame / 16; n; n--) { *d++ = *s++; *d++ = *s++; *d++ = *s++; *d++ = *s++; }
	return 0;
}
static struct Interrupt vbl = { { 0, 0, NT_INTERRUPT, -20, (char *)"SagaRTG" }, 0, (void (*)())copy };

/* ----------------------------------------------- the program */
static struct Screen *scr;
static struct Window *win;
static UWORD *blank;
static LONG result;

static const char *run(const char *name, BPTR seg, STRPTR args)
{
	static const struct { UWORD w, h; } size[] = { {0, 0}, {320, 200}, {320, 240}, {320, 256}, {640, 400}, {640, 480}, {640, 512}, {960, 540},
		{480, 270}, {304, 224}, {1280, 720}, {640, 360}, {800, 600}, {1024, 768}, {720, 576}, {848, 480} };
	patch(seg, 0);
	if (!pointers) return "This program does not use $DFF1EC, or not in a way that SagaRTG can see: start it without.";
	const int own = mode == -1 && (mode = any_mode(seg)) == -1;     /* no mode: it opens a screen of its own and only swaps the frames */
	if (own) mode = 0x0102;                                         /* ZBuffer_v2 */
	const int r = mode >> 8, bytes = (mode & 255) == 5 ? 4 : (mode & 255) == 2 ? 2 : 0;
	if (r < 1 || r > 15 || !bytes) return "SagaRTG knows the modes $01 to $0F, 16 and 32 bit, only.";
	const int w = size[r].w, h = size[r].h;
	frame = w * h * bytes;

	if (!(P96Base = OpenLibrary((STRPTR)"Picasso96API.library", 2))) return "No Picasso96API.library.";
	struct TagItem mt[] = { { TAG_P96(3), own ? 640 : w }, { TAG_P96(4), own ? 360 : h }, { TAG_P96(5), bytes * 8 },
				{ TAG_P96(1), 1UL << (bytes == 4 ? FORMAT_32 : FORMAT_16) }, { TAG_DONE, 0 } };
	const ULONG id = p96BestModeIDTagList(mt);
	if (id == (ULONG)INVALID_ID) return "No Picasso96 mode of this size and depth.";
	const int sw = own ? 640 : w, lines = (FRAMES + 1) * (own ? 320 : h) + 1;       /* own: 320 lines of 640 hold more than a frame of 320x200 */
	scr = OpenScreenTags(NULL, SA_DisplayID, id, SA_Width, sw, SA_Height, lines, SA_Depth, bytes * 8, SA_Type, CUSTOMSCREEN,
			     SA_Quiet, TRUE, SA_ShowTitle, FALSE, SA_Draggable, FALSE, SA_AutoScroll, FALSE, SA_Title, (ULONG)"SagaRTG", TAG_DONE);
	if (!scr) return "Cannot open the screen.";
	blank = AllocVec(12, MEMF_CHIP | MEMF_CLEAR);
	win = OpenWindowTags(NULL, WA_CustomScreen, (ULONG)scr, WA_Left, 0, WA_Top, 0, WA_Width, sw, WA_Height, h, WA_Borderless, TRUE,
			     WA_Backdrop, TRUE, WA_Activate, TRUE, WA_RMBTrap, TRUE, WA_NoCareRefresh, TRUE, WA_SimpleRefresh, TRUE, TAG_DONE);
	if (win && blank) SetPointer(win, blank, 1, 16, 0, 0);
	struct RenderInfo ri;
	const LONG lock = p96LockBitMap(scr->RastPort.BitMap, &ri);
	if (!lock) return "The screen cannot be locked.";
	p96UnlockBitMap(scr->RastPort.BitMap, lock);                    /* it stays where it is: nothing else opens screens now */
	if (ri.BytesPerRow != sw * bytes || ri.RGBFormat != (bytes == 4 ? FORMAT_32 : FORMAT_16)) return "The screen has another format, or gaps between its lines.";
	before = screen_at = (ULONG)ri.Memory;
	pool_end = screen_at + (ULONG)lines * ri.BytesPerRow;
	pool = (screen_at + (own ? 0 : frame) + 63) & ~63UL;            /* the first picture stays black: the start, the end, and the copy's target */
	for (volatile ULONG *d = (ULONG *)screen_at; d < (ULONG *)pool_end; ) *d++ = 0;

	const int ours = *(volatile UWORD *)0xb80160 >> 8 == 0xc7;
	if (!ours && own) return "Without the OpenAARS card this program shows nothing.";
	patch(seg, ours ? CARD : (ULONG)&shown);
	CacheClearU();
	if (!ours) AddIntServer(INTB_VERTB, &vbl);

	{
		const LONG say[] = { (LONG)name, w, h, bytes * 8, pointers, pool, (LONG)(ours ? "shown by the card" : "copied to the screen") };
		VPrintf((STRPTR)"SagaRTG: %s, %ldx%ld, %ld bit, %ld places changed, frames at $%08lx, %s\n", (APTR)say);
		Flush(Output());
	}
	me = FindTask(NULL);
	Forbid();
	old_mem = SetFunction((struct Library *)SysBase, -198, (ULONG (*)())new_mem); old_fmem = SetFunction((struct Library *)SysBase, -210, (ULONG (*)())new_fmem);
	old_vec = SetFunction((struct Library *)SysBase, -684, (ULONG (*)())new_vec); old_fvec = SetFunction((struct Library *)SysBase, -690, (ULONG (*)())new_fvec);
	CacheClearU();
	Permit();
	ULONG len = 0; while (args[len]) len++;
	result = RunCommand(seg, 65536, args, len);
	Forbid();
	SetFunction((struct Library *)SysBase, -198, (ULONG (*)())old_mem); SetFunction((struct Library *)SysBase, -210, (ULONG (*)())old_fmem);
	SetFunction((struct Library *)SysBase, -684, (ULONG (*)())old_vec); SetFunction((struct Library *)SysBase, -690, (ULONG (*)())old_fvec);
	CacheClearU();
	Permit();
	if (!ours) RemIntServer(INTB_VERTB, &vbl);
	return taken ? 0 : "The program did not ask for its frames in a size that SagaRTG knows: they were not on the card.";
}

__attribute__((used, section(".text.unlikely"))) int _start(void)
{
	SysBase = *(struct ExecBase *volatile *)4;
	LONG arg[2] = { 0 };
	const char *err = "Cannot load the program.";
	static char args[256];
	int rc = 20;
	const struct Task *const t = FindTask(NULL);
	if (!((struct Process *)t)->pr_CLI) return 20;                  /* a Shell program */
	DOSBase = (struct DosLibrary *)OpenLibrary((STRPTR)"dos.library", 39);
	IntuitionBase = (struct IntuitionBase *)OpenLibrary((STRPTR)"intuition.library", 39);
	GfxBase = (struct GfxBase *)OpenLibrary((STRPTR)"graphics.library", 39);
	if (DOSBase && IntuitionBase && GfxBase) {
		struct RDArgs *ra = ReadArgs((STRPTR)"PROGRAM/A,ARGS/F", arg, NULL);
		if (!ra) PrintFault(IoErr(), (STRPTR)"SagaRTG");
		else {
			int n = 0;
			if (arg[1]) for (const char *s = (char *)arg[1]; *s && n < 254; ) args[n++] = *s++;
			args[n] = '\n';
			const BPTR seg = LoadSeg((STRPTR)arg[0]);
			if ((ULONG)t->tc_SPUpper - (ULONG)t->tc_SPLower < 32000) err = "Type \"Stack 65536\" first: Picasso96 needs it.";
			else if (seg) err = run((char *)arg[0], seg, (STRPTR)args);
			if (win) CloseWindow(win);
			if (scr) CloseScreen(scr);
			if (blank) FreeVec(blank);
			if (P96Base) CloseLibrary(P96Base);
			if (seg) UnLoadSeg(seg);
			if (err) { PutStr((STRPTR)err); PutStr((STRPTR)"\n"); }
			rc = err ? 10 : result;
			FreeArgs(ra);
		}
	}
	if (GfxBase) CloseLibrary((struct Library *)GfxBase);
	if (IntuitionBase) CloseLibrary((struct Library *)IntuitionBase);
	if (DOSBase) CloseLibrary((struct Library *)DOSBase);
	return rc;
}
