/* MemRate: how fast the CPU reads, writes and copies 512 KB in each kind of memory: fast RAM (each board), chip RAM and the graphics card.  README.md.
   The start, the stack and the Picasso96 calls are from HonigFlag, the test for AMMX from Masagin. */
#include <exec/exec.h>
#include <exec/execbase.h>
#include <exec/memory.h>
#include <dos/dosextens.h>
#include <libraries/configvars.h>
#include <intuition/intuition.h>
#include <graphics/modeid.h>
#include <devices/timer.h>
#include <proto/exec.h>
#include <proto/dos.h>
#include <proto/expansion.h>
#include <proto/intuition.h>
#include <proto/timer.h>

struct ExecBase *SysBase;
struct DosLibrary *DOSBase;
struct ExpansionBase *ExpansionBase;
struct IntuitionBase *IntuitionBase;
struct Device *TimerBase;
static struct Library *P96Base;

__attribute__((used)) static const char ver[] = "$VER: MemRate 0.1 (30.12.2026)";
void *memset(void *d, int v, unsigned long n) { UBYTE *p = d; while (n--) { *p++ = v; __asm__ volatile(""); } return d; }

#define SIZE 0x80000UL                          /* eight times the CPU's data cache */

/* ----------------------------------------------- the loops: a0 from, a1 to, d1 lines of 64 bytes; d0: the last long read, or what is written.
   Unrolled 64 bytes; the AMMX ones as words, for the assembler does not know them */
#define LOOP(name, body) ".globl " #name "\n.balign 16\n" #name ": move.l 4(%sp),%a0\n move.l 8(%sp),%a1\n move.l 12(%sp),%d1\n move.l 16(%sp),%d0\n1:\n" body " subq.l #1,%d1\n bne.s 1b\n rts\n"
#define LOADQ  " .short 0xfe18,0x0801\n"        /* load  (a0)+,e0 */
#define LOADQ1 " .short 0xfe18,0x0901\n"        /* load  (a0)+,e1 */
#define STOREQ  " .short 0xfe19,0x8004\n"       /* store e0,(a1)+ */
#define STOREQ1 " .short 0xfe19,0x9004\n"       /* store e1,(a1)+ */
__asm__(".text\n"
LOOP(read_line,  " move.l (%a0),%d0\n lea 64(%a0),%a0\n")
LOOP(write_line, " move.l %d0,(%a1)\n lea 64(%a1),%a1\n")
LOOP(read_l,  " .rept 16\n move.l (%a0)+,%d0\n .endr\n")
LOOP(write_l, " .rept 16\n move.l %d0,(%a1)+\n .endr\n")
LOOP(copy_l,  " .rept 16\n move.l (%a0)+,(%a1)+\n .endr\n move.l -4(%a0),%d0\n")
LOOP(read_q,  " .rept 8\n" LOADQ " .endr\n move.l -4(%a0),%d0\n")
".globl write_q\n.balign 16\nwrite_q: move.l 8(%sp),%a1\n move.l 12(%sp),%d1\n move.l 16(%sp),%d0\n move.l %d0,-(%sp)\n move.l %d0,-(%sp)\n move.l %sp,%a0\n" LOADQ " addq.l #8,%sp\n1: .rept 8\n" STOREQ " .endr\n subq.l #1,%d1\n bne.s 1b\n rts\n"
/* only for the card: 8 registers at a time; 16 bytes at a time out of 64 that the cache has */
".globl write_m\n.balign 16\nwrite_m: move.l 8(%sp),%a1\n move.l 12(%sp),%d1\n move.l 16(%sp),%d0\n movem.l %d2-%d7/%a2,-(%sp)\n move.l %d0,%d2\n move.l %d0,%d3\n move.l %d0,%d4\n"
" move.l %d0,%d5\n move.l %d0,%d6\n move.l %d0,%d7\n move.l %d0,%a2\n1: movem.l %d0/%d2-%d7/%a2,(%a1)\n movem.l %d0/%d2-%d7/%a2,32(%a1)\n lea 64(%a1),%a1\n subq.l #1,%d1\n bne.s 1b\n"
" movem.l (%sp)+,%d2-%d7/%a2\n rts\n"
".globl write_16\n.balign 16\nwrite_16: move.l 8(%sp),%a1\n move.l 12(%sp),%d1\n move.l 16(%sp),%d0\n lea line16,%a0\n .rept 16\n move.l %d0,(%a0)+\n .endr\n"
"1: lea line16,%a0\n .rept 4\n .short 0xf620,0x9000\n .endr\n subq.l #1,%d1\n bne.s 1b\n rts\n"     /* move16 (a0)+,(a1)+ */
LOOP(copy_q,  " .rept 4\n" LOADQ LOADQ1 STOREQ STOREQ1 " .endr\n move.l -4(%a0),%d0\n")
);
typedef ULONG loop(const void *from, void *to, ULONG lines, ULONG v);
loop read_line, write_line, read_l, write_l, copy_l, read_q, write_q, copy_q, write_m, write_16;
__attribute__((used, externally_visible, aligned(64))) UBYTE line16[64];
enum { READ, WRITE, COPY };
static const struct { loop *f; UBYTE kind, ammx, line; } loops[] = {
	{ read_line, READ, 0, 1 }, { write_line, WRITE, 0, 1 }, { read_l, READ, 0, 0 }, { write_l, WRITE, 0, 0 }, { copy_l, COPY, 0, 0 },
	{ read_q, READ, 1, 0 }, { write_q, WRITE, 1, 0 }, { copy_q, COPY, 1, 0 },
	{ write_m, WRITE, 0, 0 }, { write_16, WRITE, 0, 0 } };
#define LOOPS 8                                 /* the columns; the last two are for the card */
#define MOVEM 8
#define MOVE16 9

extern UBYTE ammx_trap[];                       /* no flag tells of AMMX for sure, so try PACK3216 E0,E0,E0.  Without it: vector 11 */
static __attribute__((noinline)) int has_ammx(void)
{
	struct Task *me = FindTask(NULL);
	APTR old = me->tc_TrapCode;
	int yes;
	me->tc_TrapCode = (APTR)ammx_trap;
	__asm__ volatile("moveq #1,%0\n .short 0xfe08,0x8807\n1: bra.s 2f\n"
			 ".globl ammx_trap\nammx_trap: addq.l #4,%%sp\n moveq #0,%0\n addq.l #4,2(%%sp)\n rte\n2:" : "=d"(yes) : : "cc", "memory");
	me->tc_TrapCode = old;
	return yes;
}

/* ----------------------------------------------- Picasso96 */
struct RenderInfo { UBYTE *Memory; WORD BytesPerRow, pad; ULONG RGBFormat; };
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

/* ----------------------------------------------- the memory: every board that is in the system's list, and what lies there without a board */
struct range { ULONG lo, hi; const char *name; UBYTE *mem; };     /* mem: SIZE twice (chip RAM: once), ours */
static struct range range[12];
static int ranges, chip = -1, quick = -1;                          /* quick: the first fast RAM, copies to chip RAM and the card come from there */
static void find_ranges(void)
{
	struct ConfigDev *c = NULL;
	struct MemHeader *h;
	while (ranges < 8 && (c = FindConfigDev(c, -1, -1))) {
		const struct ExpansionRom *r = &c->cd_Rom;
		if (!(r->er_Type & ERTF_MEMLIST)) continue;
		range[ranges++] = (struct range){ (ULONG)c->cd_BoardAddr, (ULONG)c->cd_BoardAddr + c->cd_BoardSize,
			r->er_Manufacturer != 0x1399 ? "a board" : r->er_Product == 0x11 && r->er_SerialNumber == 3 ? "DDR3" : "SDRAM", 0 };
	}
	const int boards = ranges;
	Forbid();
	for (h = (struct MemHeader *)SysBase->MemList.lh_Head; h->mh_Node.ln_Succ && ranges < 12; h = (struct MemHeader *)h->mh_Node.ln_Succ) {
		int i;
		for (i = 0; i < boards; i++) if ((ULONG)h->mh_Lower < range[i].hi && (ULONG)h->mh_Upper > range[i].lo) break;
		if (i < boards) continue;
		if (h->mh_Attributes & MEMF_CHIP) chip = ranges;
		range[ranges++] = (struct range){ (ULONG)h->mh_Lower, (ULONG)h->mh_Upper, h->mh_Attributes & MEMF_CHIP ? "chip RAM" : "other", 0 };
	}
	Permit();
}
static UBYTE *take(const struct range *r, ULONG n)       /* n bytes of just this memory */
{
	UBYTE *p = NULL;
	Forbid();
	for (struct MemHeader *h = (struct MemHeader *)SysBase->MemList.lh_Head; h->mh_Node.ln_Succ && !p; h = (struct MemHeader *)h->mh_Node.ln_Succ)
		for (struct MemChunk *c = h->mh_First; c && !p; c = c->mc_Next) {
			ULONG lo = (ULONG)c, hi = lo + c->mc_Bytes;
			if (lo < r->lo) lo = r->lo;
			if (hi > r->hi) hi = r->hi;
			lo = (lo + 63) & ~63UL;
			if (lo < hi && hi - lo >= n) { p = AllocAbs(n, (APTR)lo); break; }     /* (the list has changed) */
		}
	Permit();
	return p;
}

/* ----------------------------------------------- measuring */
static struct timerequest treq;
static ULONG efreq;                             /* E clock ticks a second */
static ULONG eclock(void) { struct EClockVal v; ReadEClock(&v); return v.ev_lo; }
static int ammx, checked, wrong;

/* Ticks, the best of three.  Each loop runs once before: so the cache is full of the end of the same block, dirty after a write, and every line that comes in throws one out.
   Other tasks wait meanwhile, interrupts do not */
static ULONG measure(int l, const UBYTE *from, UBYTE *to)
{
	ULONG best = ~0UL;
	for (int i = 0; i < 4; i++) {
		Forbid();
		const ULONG t = eclock();
		loops[l].f(from, to, SIZE / 64, l);
		const ULONG e = eclock() - t;
		Permit();
		if (i && e < best) best = e;
	}
	return best ? best : 1;
}
static void check(int l, ULONG *from, ULONG *to)      /* CHECK: the loop again on known data */
{
	const ULONG n = SIZE / 4;
	ULONG i, bad = 0;
	if (loops[l].kind != WRITE) for (i = 0; i < n; i++) from[i] = i * 0x01000193;
	if (loops[l].kind != READ) for (i = 0; i < n; i++) to[i] = 0x55555555;
	const ULONG v = loops[l].f(from, to, n / 16, l);
	if (loops[l].kind == READ) bad = v != from[loops[l].line ? n - 16 : n - 1];
	else for (i = 0; i < n; i++) bad += to[i] != (loops[l].kind == COPY ? i * 0x01000193 : loops[l].line && i & 15 ? 0x55555555 : l);
	checked++;
	if (bad) { wrong++; Printf("loop %ld is WRONG, %ld times\n", (LONG)l, (LONG)bad); }
}
static ULONG rate(ULONG e) { return 5243 * (efreq / 1000) / e; }      /* tenths of MB/s */
static int row(const char *name, UBYTE *from, UBYTE *to, UBYTE *copy, int checking)      /* reads `from`, writes `to`, copies `copy` to `to`; 0: Ctrl-C */
{
	int bad = 0;
	Printf("%-9s $%08lx", (LONG)name, (LONG)from);
	for (int l = 0; l < LOOPS; l++) {
		const UBYTE *s = loops[l].kind == COPY ? copy : from;
		if (SetSignal(0, SIGBREAKF_CTRL_C) & SIGBREAKF_CTRL_C) { bad = 1; break; }
		if ((loops[l].ammx && !ammx) || !s) { Printf(loops[l].line ? "       -" : "      -"); continue; }
		const ULONG e = measure(l, s, to);
		if (loops[l].line) Printf("  %6ld", e * 1221 / (efreq / 100));                       /* ns for each of the 8192 lines */
		else { const ULONG r = rate(e); Printf(" %4ld.%ld", r / 10, r % 10); }
		if (checking) check(l, (ULONG *)s, (ULONG *)to);
	}
	Printf("\n");
	Flush(Output());
	return !bad;
}
static int fast_rows(int checking)
{
	for (int i = 0; i < ranges; i++) if (i != chip) {
		UBYTE *m = range[i].mem;
		if (!m) Printf("%-9s $%08lx  has no free block of 1 MB\n", (LONG)range[i].name, range[i].lo);
		else if (!row(range[i].name, m, m + SIZE, m, checking)) return 0;
	}
	return 1;
}

static const char *run(int nortg, int checking)
{
	static struct Screen *scr;
	const char *err = NULL;
	ULONG id = INVALID_ID;

	if (OpenDevice((STRPTR)TIMERNAME, UNIT_ECLOCK, &treq.tr_node, 0)) return "No timer.";
	TimerBase = treq.tr_node.io_Device;
	{ struct EClockVal v; efreq = ReadEClock(&v); }
	ammx = has_ammx();
	find_ranges();
	for (int i = 0; i < ranges; i++) {
		range[i].mem = take(&range[i], i == chip ? SIZE : 2 * SIZE);
		if (range[i].mem && i != chip && quick < 0) quick = i;
	}
	UBYTE *const src = quick < 0 ? NULL : range[quick].mem;

	Printf("512 KB with the CPU; MB = 1,000,000 bytes%s\n", (LONG)(ammx ? "" : "; no AMMX here"));
	Printf("                     a line, 64 bytes        MOVE.L, MB/s      LOAD, STORE, MB/s\n");
	Printf("memory    address     read ns write ns   read  write   copy   read  write   copy\n");
	if (!fast_rows(checking)) err = "Break";
	if (!err && chip >= 0) {
		UBYTE *m = range[chip].mem;
		if (!m) Printf("chip RAM             has no free block of 512 KB\n");
		else if (!row(range[chip].name, m, m, src, checking)) err = "Break";
	}
	if (!err && !nortg && (P96Base = OpenLibrary((STRPTR)"Picasso96API.library", 2))) {
		struct TagItem mt[] = { { TAG_P96(3), 640 }, { TAG_P96(4), 480 }, { TAG_P96(5), 16 }, { TAG_DONE, 0 } };        /* width, height, depth: 614,400 bytes */
		id = p96BestModeIDTagList(mt);
		if (id != (ULONG)INVALID_ID) scr = OpenScreenTags(NULL, SA_DisplayID, id, SA_Width, 640, SA_Height, 480, SA_Depth, 16, SA_Type, CUSTOMSCREEN,
								 SA_Quiet, TRUE, SA_ShowTitle, FALSE, SA_Title, (ULONG)"MemRate", TAG_DONE);
	}
	if (scr) {
		struct RenderInfo ri;
		const LONG lock = p96LockBitMap(scr->RastPort.BitMap, &ri);
		if (lock) {
			UBYTE *m = (UBYTE *)(((ULONG)ri.Memory + 63) & ~63UL);
			if (ri.BytesPerRow * 480UL < SIZE + 64) Printf("the card's screen is too small\n");
			else if (!row("the card", m, m, src, checking)) err = "Break";
			else {
				const ULONG a = rate(measure(MOVEM, m, m)), b = SysBase->AttnFlags & AFF_68040 ? rate(measure(MOVE16, m, m)) : 0;
				if (checking) { check(MOVEM, (ULONG *)m, (ULONG *)m); if (b) check(MOVE16, (ULONG *)m, (ULONG *)m); }
				Printf("          written with MOVEM.L (8 registers) %ld.%ld, with MOVE16 %ld.%ld\n", a / 10, a % 10, b / 10, b % 10);
			}
			p96UnlockBitMap(scr->RastPort.BitMap, lock);
		}
		if (!err) {
			Printf("fast RAM again, with the card's screen in front (640x480, 16 bit)\n");
			if (!fast_rows(0)) err = "Break";
		}
		CloseScreen(scr);
	}
	else if (!err) Printf(nortg ? "" : "the card  no Picasso96 screen of 640x480 in 16 bit\n");
	return err;
}
static void cleanup(void)
{
	for (int i = 0; i < ranges; i++) if (range[i].mem) FreeMem(range[i].mem, i == chip ? SIZE : 2 * SIZE);
	if (P96Base) CloseLibrary(P96Base);
	if (TimerBase) CloseDevice(&treq.tr_node);
}

int go(void)
{
	struct Process *pr = (struct Process *)FindTask(NULL);
	struct RDArgs *ra;
	LONG arg[2] = { 0 };
	int rc = 20;

	if (!pr->pr_CLI) {                              /* from the Workbench: there is nowhere to print */
		struct Message *wb;
		WaitPort(&pr->pr_MsgPort); wb = GetMsg(&pr->pr_MsgPort);
		Forbid(); ReplyMsg(wb);
		return 0;
	}
	DOSBase = (struct DosLibrary *)OpenLibrary((STRPTR)"dos.library", 39);
	ExpansionBase = (struct ExpansionBase *)OpenLibrary((STRPTR)"expansion.library", 37);
	IntuitionBase = (struct IntuitionBase *)OpenLibrary((STRPTR)"intuition.library", 39);
	if (DOSBase && ExpansionBase && IntuitionBase) {
		if (!(ra = ReadArgs((STRPTR)"NORTG/S,CHECK/S", arg, NULL))) PrintFault(IoErr(), (STRPTR)"MemRate");
		else {
			const char *err = run(arg[0], arg[1]);
			if (TimerBase) cleanup();
			if (err) Printf("%s\n", (LONG)err);
			rc = err ? 10 : wrong ? 5 : 0;
			if (arg[1] && !err) {
				ULONG left = 0;
				for (int i = 0; i < ranges; i++) if (range[i].mem) { UBYTE *p = take(&range[i], i == chip ? SIZE : 2 * SIZE); if (p) FreeMem(p, i == chip ? SIZE : 2 * SIZE); else left++; }
				Printf(wrong || left || !checked ? "something is WRONG\n" : "all loops right, no memory lost\n");
			}
			FreeArgs(ra);
		}
	}
	if (IntuitionBase) CloseLibrary((struct Library *)IntuitionBase);
	if (ExpansionBase) CloseLibrary((struct Library *)ExpansionBase);
	if (DOSBase) CloseLibrary((struct Library *)DOSBase);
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
