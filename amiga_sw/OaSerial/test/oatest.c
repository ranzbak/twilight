/* oatest LEG...: tests oaserial.device on the Amiga; agent.py is at the other end of the PC's virtual serial port.
   One line a check, "RESULT ok" at the end.  Legs: cmds blocks slow abort reset gone again stream=<bytes> down=<bytes> up=<bytes> */
#include <exec/types.h>
#include <exec/memory.h>
#include <exec/execbase.h>
#include <exec/errors.h>
#include <devices/serial.h>
#include <dos/dos.h>
#include <dos/dosextens.h>
#include <proto/exec.h>
#include <proto/dos.h>

struct ExecBase *SysBase;
struct DosLibrary *DOSBase;
#define NAME "oaserial.device"
#define BIG 65536
static struct MsgPort *port;
static struct IOExtSer *rd, *wr;
static UBYTE *buf, *buf2;
static int bad;

#define say(...) do { Printf(__VA_ARGS__); Flush(Output()); } while (0)
void *memset(void *d, int c, unsigned long n) { volatile UBYTE *a = d; while (n--) *a++ = c; return d; }
void *memcpy(void *d, const void *s, unsigned long n) { volatile UBYTE *a = d; const UBYTE *b = s; while (n--) *a++ = *b++; return d; }
static int equal(const void *a, const void *b, int n) { const UBYTE *p = a, *q = b; while (n--) if (*p++ != *q++) return 0; return 1; }
/* a call of the device itself: exec has none that takes the program's own IOF_QUICK */
static void begin(struct IOExtSer *io)
{
	register struct IOExtSer *a1 __asm("a1") = io;
	register struct Device *a6 __asm("a6") = io->IOSer.io_Device;
	__asm volatile("jsr -30(%%a6)" : "+r"(a1), "+r"(a6) : : "d0", "d1", "a0", "cc", "memory");
}
static void check(const char *what, int ok) { if (!ok) bad++; say("%s %s\n", (ULONG)(ok ? "ok    " : "FAILED"), (ULONG)what); }

static ULONG x_get, x_put;		/* the same numbers as agent.py's */
static void fill(UBYTE *p, int n, ULONG *x) { ULONG v = *x; while (n--) { v ^= v << 13; v ^= v >> 17; v ^= v << 5; *p++ = v; } *x = v; }
static int right(const UBYTE *p, int n) { ULONG v = x_get; int ok = 1; while (n--) { v ^= v << 13; v ^= v >> 17; v ^= v << 5; ok &= *p++ == (UBYTE)v; } x_get = v; return ok; }

static struct IOExtSer *request(void)
{
	struct IOExtSer *io = (struct IOExtSer *)CreateIORequest(port, sizeof *io);
	if (io && rd) io->IOSer.io_Device = rd->IOSer.io_Device, io->IOSer.io_Unit = rd->IOSer.io_Unit;
	return io;
}
static void start(struct IOExtSer *io, int cmd, void *p, LONG n)
{
	io->IOSer.io_Command = cmd; io->IOSer.io_Data = p; io->IOSer.io_Length = n; io->IOSer.io_Actual = 0x7777; io->IOSer.io_Flags = 0;
	SendIO((struct IORequest *)io);
}
/* 1: came back in time; else it is taken back */
static int ended(struct IOExtSer *io, int ticks)
{
	for (; ticks > 0 && !CheckIO((struct IORequest *)io); ticks--) Delay(1);
	if (CheckIO((struct IORequest *)io)) { WaitIO((struct IORequest *)io); return 1; }
	AbortIO((struct IORequest *)io); WaitIO((struct IORequest *)io);
	return 0;
}
static int cmd(struct IOExtSer *io, int c, void *p, LONG n)
{
	start(io, c, p, n);
	if (!ended(io, 500)) { say("       command %ld did not come back\n", c); return -100; }
	return io->IOSer.io_Error;
}
static ULONG waiting(void) { return cmd(wr, SDCMD_QUERY, 0, 0) ? 0xFFFFFFFF : wr->IOSer.io_Actual; }
static int comes(ULONG n) { int t; for (t = 0; t < 250; t++) { if (waiting() >= n) return 1; Delay(1); } return 0; }
static void ask(const char *s) { if (cmd(wr, CMD_WRITE, (void *)s, -1)) say("       asking failed\n"); }
static int answer(void)			/* "ok" from the agent */
{
	int e = cmd(rd, CMD_READ, buf, 3);
	return !e && rd->IOSer.io_Actual == 3 && equal(buf, "ok\n", 3);
}
__attribute__((noinline)) static void askf(const char *f, ...)
{
	__builtin_va_list a;
	static char s[200];
	static const UWORD put[] = { 0x16C0, 0x4E75 };	/* move.b d0,(a3)+; rts */
	__builtin_va_start(a, f);
	RawDoFmt((STRPTR)f, (APTR)a, (void (*)())put, s);
	__builtin_va_end(a);
	ask(s);
}

static int open_as(struct IOExtSer *io, int unit, int flags) { io->io_SerFlags = flags; io->IOSer.io_Error = 0; return OpenDevice(NAME, unit, (struct IORequest *)io, 0); }

static void commands(void)
{
	struct IOExtSer *a = request(), *b = request(), *c = request();
	int e;

	check("a second program is refused: SerErr_DevBusy", open_as(a, 0, 0) == SerErr_DevBusy && a->IOSer.io_Error == SerErr_DevBusy);
	check("shared after exclusive is refused too", open_as(a, 0, SERF_SHARED) == SerErr_DevBusy);
	check("only unit 0", open_as(a, 1, 0) != 0);
	CloseDevice((struct IORequest *)rd);
	check("shared, twice", !open_as(rd, 0, SERF_SHARED) && !open_as(a, 0, SERF_SHARED));
	check("exclusive after shared is refused", open_as(b, 0, 0) == SerErr_DevBusy);
	CloseDevice((struct IORequest *)a); CloseDevice((struct IORequest *)rd);
	check("open again, exclusive", !open_as(rd, 0, 0));
	a->IOSer.io_Device = b->IOSer.io_Device = c->IOSer.io_Device = rd->IOSer.io_Device;
	a->IOSer.io_Unit = b->IOSer.io_Unit = c->IOSer.io_Unit = rd->IOSer.io_Unit;
	check("the parameters after opening", rd->io_Baud == 115200 && rd->io_ReadLen == 8 && rd->io_WriteLen == 8 && rd->io_StopBits == 1 && rd->io_RBufLen >= 512 && rd->io_CtlChar == 0x11130000);

	check("SDCMD_QUERY: nothing there, lines ready", waiting() == 0 && wr->io_Status == 0);
	check("an unknown command", cmd(a, 77, 0, 0) == IOERR_NOCMD);
	check("SDCMD_BREAK", cmd(a, SDCMD_BREAK, 0, 0) == 0);
	check("nothing to read or write", !cmd(a, CMD_READ, buf, 0) && !a->IOSer.io_Actual && !cmd(a, CMD_WRITE, buf, 0) && !a->IOSer.io_Actual);

	ask("hex 48656C6C6F00776F726C640D6D6F7265\n");		/* Hello 0 world CR more */
	check("CMD_READ up to a zero byte (length -1)", !cmd(a, CMD_READ, buf, -1) && a->IOSer.io_Actual == 6 && equal(buf, "Hello", 6));
	e = rd->io_SerFlags;
	rd->io_SerFlags |= SERF_EOFMODE; rd->io_TermArray.TermArray0 = 0x0D0A0404; rd->io_TermArray.TermArray1 = 0x04040404; rd->io_Baud = 57600;
	check("SDCMD_SETPARAMS", !cmd(rd, SDCMD_SETPARAMS, 0, 0));
	a->io_SerFlags = SERF_EOFMODE;
	check("terminator mode", !cmd(a, CMD_READ, buf, 100) && a->IOSer.io_Actual == 6 && equal(buf, "world\r", 6));
	a->io_SerFlags = 0;
	check("the rest, without it", !cmd(a, CMD_READ, buf, 4) && a->IOSer.io_Actual == 4 && equal(buf, "more", 4));
	rd->io_SerFlags = e;

	ask("hex 3132333435\n");
	check("five bytes come", comes(5));
	a->IOSer.io_Command = CMD_READ; a->IOSer.io_Data = buf; a->IOSer.io_Length = 2; a->IOSer.io_Flags = IOF_QUICK;
	begin(a);
	check("IOF_QUICK with bytes there: done at once, no message", (a->IOSer.io_Flags & IOF_QUICK) && a->IOSer.io_Actual == 2 && equal(buf, "12", 2) && !GetMsg(port));
	a->IOSer.io_Length = 10; a->IOSer.io_Flags = IOF_QUICK;
	begin(a);
	check("IOF_QUICK without enough: goes on as SendIO", !(a->IOSer.io_Flags & IOF_QUICK) && !CheckIO((struct IORequest *)a));
	AbortIO((struct IORequest *)a);
	check("AbortIO: returned with IOERR_ABORTED", CheckIO((struct IORequest *)a) != 0 && WaitIO((struct IORequest *)a) == IOERR_ABORTED && (a->IOSer.io_Flags & 32));
	check("and says what it has got", a->IOSer.io_Actual == 3 && equal(buf, "345", 3));
	AbortIO((struct IORequest *)a);
	check("AbortIO of one that is done changes nothing", !GetMsg(port) && a->IOSer.io_Actual == 3);

	start(a, CMD_READ, buf, 4); start(b, CMD_READ, buf + 100, 2); start(c, CMD_READ, buf + 200, 1);
	check("three reads wait", !CheckIO((struct IORequest *)a) && !CheckIO((struct IORequest *)b) && !CheckIO((struct IORequest *)c));
	rd->io_SerFlags = SERF_XDISABLED;
	check("SDCMD_SETPARAMS while they wait: SerErr_DevBusy", cmd(rd, SDCMD_SETPARAMS, 0, 0) == SerErr_DevBusy);
	rd->io_SerFlags = e;
	ask("hex 61626364656667\n");
	check("served in order", ended(a, 250) && ended(b, 250) && ended(c, 250) && equal(buf, "abcd", 4) && equal(buf + 100, "ef", 2) && buf[200] == 'g');
	start(a, CMD_READ, buf, 4); start(b, CMD_READ, buf + 100, 2); start(c, CMD_READ, buf + 200, 1);
	check("CMD_FLUSH", !cmd(wr, CMD_FLUSH, 0, 0));
	check("takes back those that wait, not the one under way", CheckIO((struct IORequest *)b) && CheckIO((struct IORequest *)c) && !CheckIO((struct IORequest *)a));
	ended(b, 1); ended(c, 1);
	check("with IOERR_ABORTED", b->IOSer.io_Error == IOERR_ABORTED && c->IOSer.io_Error == IOERR_ABORTED);
	start(b, CMD_READ, buf + 100, 2);
	AbortIO((struct IORequest *)a); WaitIO((struct IORequest *)a);
	ask("hex 7879\n");
	check("the next one's turn after AbortIO", ended(b, 250) && equal(buf + 100, "xy", 2));

	ask("hex 000102030405060708090A0B0C0D0E0F\n");
	check("sixteen bytes come", comes(16));
	check("CMD_CLEAR throws them away", !cmd(a, CMD_CLEAR, 0, 0) && !waiting());

	rd->io_RBufLen = 64;
	check("a buffer of 64 bytes", !cmd(rd, SDCMD_SETPARAMS, 0, 0));
	ask("give 9 300\n");
	Delay(50);
	check("SDCMD_QUERY never says more than that", waiting() == 64);
	x_get = 9;
	check("and nothing is lost", !cmd(a, CMD_READ, buf, 300) && right(buf, 300));
	rd->io_RBufLen = 32;
	check("fewer than 64 are refused", cmd(rd, SDCMD_SETPARAMS, 0, 0) == SerErr_InvParam);
	rd->io_RBufLen = 4096; rd->io_ReadLen = 9;
	check("nine data bits too", cmd(rd, SDCMD_SETPARAMS, 0, 0) == SerErr_InvParam);

	cmd(a, CMD_STOP, 0, 0);
	start(a, CMD_WRITE, "hex 41\n", -1);
	start(b, CMD_READ, buf, 1);
	Delay(20);
	check("CMD_STOP: nothing moves", !CheckIO((struct IORequest *)a) && !CheckIO((struct IORequest *)b) && !cmd(c, SDCMD_QUERY, 0, 0) && (c->io_Status & 0x1800) == 0x1800);
	cmd(c, CMD_START, 0, 0);
	check("CMD_START: it goes on", ended(a, 250) && ended(b, 250) && buf[0] == 'A');

	start(a, CMD_READ, buf, 4); start(b, CMD_READ, buf + 100, 2);
	check("CMD_RESET", !cmd(c, CMD_RESET, 0, 0) && c->io_Baud == 115200 && c->io_ReadLen == 8);
	check("takes back all", CheckIO((struct IORequest *)a) && CheckIO((struct IORequest *)b));
	ended(a, 1); ended(b, 1);
	check("with IOERR_ABORTED", a->IOSer.io_Error == IOERR_ABORTED && b->IOSer.io_Error == IOERR_ABORTED);

	memcpy(buf2, "hex ", 4); memset(buf2 + 4, '4', 40000); buf2[40004] = '\n'; buf2[40005] = 0;
	check("a write of length -1, longer than the driver's buffer", !cmd(a, CMD_WRITE, buf2, -1) && a->IOSer.io_Actual == 40005);
	check("arrives", !cmd(a, CMD_READ, buf, 20000) && buf[0] == 0x44 && buf[19999] == 0x44);
	check("CMD_WRITE up to a zero byte leaves io_Length alone", !cmd(a, CMD_WRITE, "hex ", -1) && a->IOSer.io_Length == ~0ul && a->IOSer.io_Actual == 4);
	a->IOSer.io_Data = "4F4C44\n"; a->IOSer.io_Flags = 0;	/* the same request once more, as with serial.device */
	SendIO((struct IORequest *)a);
	check("the same request again writes all of another text", ended(a, 250) && a->IOSer.io_Actual == 7);
	check("and it arrives", comes(3));
	rd->io_Baud = 31250; rd->io_RBufLen = 1024; rd->io_StopBits = 2; rd->io_ReadLen = 8;
	check("SDCMD_SETPARAMS once more", !cmd(rd, SDCMD_SETPARAMS, 0, 0));
	cmd(c, CMD_STOP, 0, 0);
	buf[0] = 0x55;
	start(a, CMD_READ, buf, 50); start(b, CMD_WRITE, "hex 4F4C44\n", -1);
	CloseDevice((struct IORequest *)rd);			/* a program that leaves without AbortIO */
	check("closed: what still waits is dropped, without a message", !CheckIO((struct IORequest *)a) && !CheckIO((struct IORequest *)b));
	check("closed and opened: the buffer is empty", !open_as(rd, 0, 0) && !waiting());
	check("the parameters are those of a fresh start", rd->io_Baud == 115200 && rd->io_RBufLen == 4096 && rd->io_StopBits == 1);
	check("SDCMD_SETPARAMS: nothing under way", !cmd(rd, SDCMD_SETPARAMS, 0, 0));
	ask("hex 4E4557\n");
	check("and it works", !cmd(c, CMD_READ, buf + 100, 3) && equal(buf + 100, "NEW", 3) && buf[0] == 0x55);
	DeleteIORequest((struct IORequest *)a); DeleteIORequest((struct IORequest *)b); DeleteIORequest((struct IORequest *)c);
}

static LONG clock(void) { struct DateStamp d; DateStamp(&d); return d.ds_Minute * 3000 + d.ds_Tick; }

/* n bytes to the PC and/or from it, in pieces; both compare.  abort: requests are taken back in the middle and go on where they stopped */
static void transfer(const char *what, int get, int put, int piece, int aborts, int pause)
{
	int got = 0, sent = 0, reading = 0, writing = 0, ok = 1, n = 0, m = 0, taken = 0, seed = piece + aborts + 11;
	LONG t;

	askf("both %ld %ld %ld %ld\n", seed, get, seed + 1, put);
	x_get = seed; x_put = seed + 1;
	t = clock();
	while (ok && (got < get || sent < put)) {
		if (!reading && got < get) { n = get - got < piece ? get - got : piece; start(rd, CMD_READ, buf, n); reading = 1; }
		if (!writing && sent < put) { if (!m) { m = put - sent < piece ? put - sent : piece; fill(buf2, m, &x_put); taken = 0; } start(wr, CMD_WRITE, buf2 + taken, m - taken); writing = 1; }
		if (aborts) {
			Delay((got + sent) & 1);
			if (reading) AbortIO((struct IORequest *)rd);
			if (writing) AbortIO((struct IORequest *)wr);
		} else if (!(reading && CheckIO((struct IORequest *)rd)) && !(writing && CheckIO((struct IORequest *)wr)))
			if (Wait(1ul << port->mp_SigBit | SIGBREAKF_CTRL_C) & SIGBREAKF_CTRL_C) { ok = 0; break; }
		if (reading && CheckIO((struct IORequest *)rd)) {
			WaitIO((struct IORequest *)rd); reading = 0;
			if (rd->IOSer.io_Error && rd->IOSer.io_Error != IOERR_ABORTED) ok = 0;
			if (!rd->IOSer.io_Error && rd->IOSer.io_Actual != (ULONG)n) ok = 0;
			if (!right(buf, rd->IOSer.io_Actual)) { say("       wrong byte between %ld and %ld\n", got, got + rd->IOSer.io_Actual); ok = 0; }
			got += rd->IOSer.io_Actual;
			if (pause) Delay(pause);
		}
		if (writing && CheckIO((struct IORequest *)wr)) {
			WaitIO((struct IORequest *)wr); writing = 0;
			if (wr->IOSer.io_Error && wr->IOSer.io_Error != IOERR_ABORTED) ok = 0;
			taken += wr->IOSer.io_Actual; sent += wr->IOSer.io_Actual;
			if (taken == m) m = 0;
		}
	}
	if (reading) ended(rd, 0);
	if (writing) ended(wr, 0);
	if (put) ok &= answer();
	t = clock() - t; if (t < 1) t = 1;
	say("       %ld bytes to the Amiga, %ld from it, %ld KB/s\n", got, sent, (got + sent) / 20 / t);
	check(what, ok && got == get && sent == put);
}

static void reset_leg(void)
{
	BPTR f = Open("SYS:oatest.phase", MODE_OLDFILE);
	if (!f) {
		f = Open("SYS:oatest.phase", MODE_NEWFILE); Close(f);
		ask("junk 36000\n");			/* the PC writes 36,000 old bytes and throws away all it gets */
		Delay(50);
		start(wr, CMD_WRITE, buf, BIG);
		Delay(25);				/* 0.5 s into it */
		say("       reset now, %ld bytes waiting here\n", waiting());
		Delay(10);
		ColdReboot();
	}
	Close(f);
	Delay(100);
	check("after the reset: nothing of the old bytes", waiting() == 0);
	ask("@@START@@\n");
	transfer("after the reset: both ways", 100000, 100000, 8192, 0, 0);
}

/* the PC's program ends and comes again as another session */
static void gone(void)
{
	ask("stop\n");
	Delay(100);
	start(wr, CMD_WRITE, buf2, BIG);
	start(rd, CMD_READ, buf, 10);
	Delay(200);		/* 4 s without an answer */
	check("without the PC: reading and writing wait", !CheckIO((struct IORequest *)rd) && !CheckIO((struct IORequest *)wr));
	AbortIO((struct IORequest *)wr); AbortIO((struct IORequest *)rd);
	check("AbortIO works", CheckIO((struct IORequest *)rd) && CheckIO((struct IORequest *)wr) && WaitIO((struct IORequest *)wr) == IOERR_ABORTED && WaitIO((struct IORequest *)rd) == IOERR_ABORTED);
	check("32,768 bytes are in the driver", wr->IOSer.io_Actual == 32768);
	Delay(500);
	transfer("the PC is there again: both ways, nothing of the old bytes", 100000, 100000, 8192, 0, 0);
}

/* the terminal program is closed when the PC's program starts again, and writes at once when it opens */
static void again(void)
{
	ask("stop\n");
	Delay(25);
	CloseDevice((struct IORequest *)rd);
	Delay(1000);
	open_as(rd, 0, 0);
	ask("hex 4F4B\n");
	check("the first line after opening arrives at a PC program that has started again", ended((start(rd, CMD_READ, buf, 2), rd), 250) && equal(buf, "OK", 2));
}

static int run(void)
{
	static char arg[256]; char *a = arg, *w; LONG v; int i;
	const char *s = GetArgStr();
	for (i = 0; i < 255 && s[i]; i++) arg[i] = s[i];
	port = CreateMsgPort();
	buf = AllocMem(2 * BIG, MEMF_PUBLIC | MEMF_CLEAR); buf2 = buf + BIG;
	rd = request();
	if (open_as(rd, 0, 0)) { say("FAILED OpenDevice: error %ld\n", (LONG)rd->IOSer.io_Error); return 1; }
	wr = request();
	say("open: %s\n", (ULONG)rd->IOSer.io_Device->dd_Library.lib_IdString);
	while (*a) {
		while (*a && *a <= ' ') a++;
		for (w = a; *a > ' '; a++) ;
		if (*a) *a++ = 0;
		if (!*w) break;
		if (equal(w, "cmds", 5)) commands();
		else if (equal(w, "blocks", 7)) {
			transfer("1 MB to the Amiga", 1000000, 0, 32768, 0, 0);
			transfer("1 MB from the Amiga", 0, 1000000, 32768, 0, 0);
			transfer("both ways, 1,024 bytes at a time", 500000, 500000, 1024, 0, 0);
			transfer("both ways, 7 bytes at a time", 20000, 20000, 7, 0, 0);
			transfer("to the Amiga, one byte at a time", 5000, 0, 1, 0, 0);
		} else if (equal(w, "slow", 5)) {
			transfer("a slow program on the Amiga", 300000, 0, 4096, 0, 5);
			askf("slow %ld %ld\n", 77, 300000);
			x_put = 77;
			for (i = 0; i < 300000; i += v) { v = 300000 - i < 30000 ? 300000 - i : 30000; fill(buf, v, &x_put); start(wr, CMD_WRITE, buf, v); WaitIO((struct IORequest *)wr); }
			check("a slow program on the PC", answer());
		} else if (equal(w, "abort", 6)) transfer("AbortIO all the time: every byte once", 150000, 150000, 20000, 1, 0);
		else if (equal(w, "reset", 6)) reset_leg();
		else if (equal(w, "gone", 5)) gone();
		else if (equal(w, "again", 6)) again();
		else if (equal(w, "stream=", 7) && StrToLong(w + 7, &v) > 0) transfer("a long one, both ways", v, v, 32768, 0, 0);
		else if (equal(w, "down=", 5) && StrToLong(w + 5, &v) > 0) transfer("a long one to the Amiga", v, 0, 32768, 0, 0);
		else if (equal(w, "up=", 3) && StrToLong(w + 3, &v) > 0) transfer("a long one from the Amiga", 0, v, 32768, 0, 0);
		else { say("no such leg: %s\n", (ULONG)w); bad++; }
	}
	ask("end\n");
	Delay(25);
	CloseDevice((struct IORequest *)rd);
	say(bad ? "RESULT bad, %ld failed\n" : "RESULT ok\n", bad);
	return bad != 0;
}

__attribute__((used, section(".text.unlikely"))) int _start(void)
{
	int r;
	SysBase = *(struct ExecBase **)4;
	DOSBase = (struct DosLibrary *)OpenLibrary("dos.library", 37);
	if (!DOSBase) return 20;
	r = run();
	CloseLibrary((struct Library *)DOSBase);
	return r ? 10 : 0;
}
