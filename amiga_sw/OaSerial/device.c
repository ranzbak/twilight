/* oaserial.device: behaves like serial.device, but its bytes go over the network card to the PC's program
 * openaars-net, as Ethernet frames of a type of their own through a2065.device (README.md, proto.c).
 *
 * BeginIO and AbortIO run in the program's own task, everything about the card in a process of the device.
 * What both touch is guarded by Forbid(): nothing here runs in an interrupt but the two copy functions
 * that a2065.device calls.  Those work on buffers of the process only.
 *
 * a2065.device never gives a waiting CMD_READ back, so once started the process and this code stay. */
#include <exec/types.h>
#include <exec/memory.h>
#include <exec/execbase.h>
#include <exec/devices.h>
#include <exec/errors.h>
#include <exec/resident.h>
#include <devices/serial.h>
#include <devices/timer.h>
#include <dos/dosextens.h>
#include <dos/dostags.h>
#include <proto/exec.h>
#include <proto/dos.h>
#include <proto/timer.h>
#include <stddef.h>
#include "sana.h"
#include "proto.h"

#define VERSION   1
#define REVISION  0
#define NAME      "oaserial.device"
#define VERSTRING "oaserial.device 1.0 (31.12.2026)"
#define CARD      "networks/a2065.device"

#define RING      32768u	/* each way; a window of 23 full frames */
#define READS     32		/* more than fit in the window: what finds no waiting read is lost */
#define WRITES    4		/* a2065.device has 4 descriptors; what waits behind them it sends in another order */
#define PACKET    1500
#define TICK      100		/* ms */
#define PRIORITY  10		/* above the terminal program, under the system's own input */

struct Packet {
	struct IOSana2Req req;
	UBYTE data[PACKET];
};

enum { OFF, STARTING, RUNNING };

struct Base {
	struct Device dev;
	struct Unit unit;
	struct List reads, writes;	/* the first one is under way */
	struct oa oa;
	struct IOExtSer params;		/* only the fields behind IOSer */
	struct Process *process;
	struct Task *opener;
	ULONG work;			/* the process's signal for "look at the rings" */
	UBYTE state, stopped;
};

struct ExecBase *SysBase;
struct DosLibrary *DOSBase;
struct Device *TimerBase;
static struct Base *base;

/* first in the file: a program started by mistake ends at once */
extern const ULONG functions[];
__asm__(
"	.section .text.unlikely,\"ax\"\n"
"	.globl _start\n_start:\n	moveq #-1,%d0\n	rts\n	.even\n"
"romtag:	.word 0x4AFC\n	.long romtag\n	.long romend\n"
"	.byte 0,1,3,0\n"				/* flags, version, NT_DEVICE, priority */
"	.long device_name\n	.long device_id\n	.long start\n"
"device_name:	.asciz \"" NAME "\"\n"
"	.ascii \"$VER: \"\ndevice_id:	.ascii \"" VERSTRING "\"\n	.byte 13,10,0\n	.even\n"
"start:	move.l %a6,-(%sp)\n	move.l %a0,-(%sp)\n	jsr dev_init\n	addq.l #8,%sp\n	rts\n"
/* exec's registers to C's stack; C keeps d2-d7 and a2-a6 */
"v_open:	move.l %d1,-(%sp)\n	move.l %a1,-(%sp)\n	move.l %d0,-(%sp)\n	jsr dev_open\n	lea 12(%sp),%sp\n	rts\n"
"v_close:	move.l %a1,-(%sp)\n	jsr dev_close\n	addq.l #4,%sp\n	rts\n"
"v_none:	moveq #0,%d0\n	rts\n"
"v_begin:	move.l %a1,-(%sp)\n	jsr dev_begin\n	addq.l #4,%sp\n	rts\n"
"v_abort:	move.l %a1,-(%sp)\n	jsr dev_abort\n	addq.l #4,%sp\n	rts\n"
"	.globl functions\nfunctions:\n	.long v_open, v_close, v_none, v_none, v_begin, v_abort, -1\n"
/* a2065.device calls it for both ways, also in its interrupt: a0 to, a1 from, d0 bytes */
"	.globl card_copy\ncard_copy:\n	movem.l %d1/%a0-%a1,-(%sp)\n	cmp.l #1500,%d0\n	bhi.s 9f\n"
"	move.l %d0,%d1\n	lsr.l #4,%d1\n	bra.s 2f\n"
"1:	move.l (%a1)+,(%a0)+\n	move.l (%a1)+,(%a0)+\n	move.l (%a1)+,(%a0)+\n	move.l (%a1)+,(%a0)+\n"
"2:	dbra %d1,1b\n	and.w #15,%d0\n	bra.s 4f\n"
"3:	move.b (%a1)+,(%a0)+\n4:	dbra %d0,3b\n"
"	moveq #1,%d0\n	movem.l (%sp)+,%d1/%a0-%a1\n	rts\n"
"9:	moveq #0,%d0\n	movem.l (%sp)+,%d1/%a0-%a1\n	rts\n"
"romend:\n	.text\n");
extern const char device_name[], device_id[];
extern void card_copy(void);

/* the 68020 takes any address; no overlaps */
void *memcpy(void *d, const void *s, unsigned long n)
{
	ULONG *a = d;
	const ULONG *b = s;
	UBYTE *c;
	const UBYTE *e;

	for (; n >= 16; n -= 16, a += 4, b += 4) {
		a[0] = b[0]; a[1] = b[1]; a[2] = b[2]; a[3] = b[3];
	}
	for (c = (UBYTE *)a, e = (const UBYTE *)b; n; n--)
		*c++ = *e++;
	return d;
}

void *memset(void *d, int v, unsigned long n)
{
	volatile UBYTE *a = d;
	while (n--)
		*a++ = v;
	return d;
}

/* ---- the program's requests; all of this under Forbid() */

static void defaults(void)
{
	struct IOExtSer *p = &base->params;

	p->io_CtlChar = SER_DEFAULT_CTLCHAR;
	p->io_RBufLen = 4096;
	p->io_ExtFlags = 0;
	p->io_Baud = 115200;
	p->io_BrkTime = 250000;
	p->io_TermArray.TermArray0 = p->io_TermArray.TermArray1 = 0;
	p->io_ReadLen = p->io_WriteLen = 8;
	p->io_StopBits = 1;
	p->io_SerFlags &= SERF_SHARED;
	p->io_Status = 0;
}

/* everything behind the standard request */
static void parameters(struct IOExtSer *to, const struct IOExtSer *from)
{
	memcpy(&to->io_CtlChar, &from->io_CtlChar, sizeof *to - offsetof(struct IOExtSer, io_CtlChar));
}

static void clear(struct List *l)
{
	l->lh_Head = (struct Node *)&l->lh_Tail;
	l->lh_Tail = 0;
	l->lh_TailPred = (struct Node *)&l->lh_Head;
}

static int empty(const struct List *l)
{
	return l->lh_TailPred == (const struct Node *)l;
}

static void finish(struct IOExtSer *io, int error)
{
	io->IOSer.io_Error = error;
	if (!(io->IOSer.io_Flags & IOF_QUICK))
		ReplyMsg(&io->IOSer.io_Message);
}

/* 1: has all it wants */
static int read_step(struct IOExtSer *io)
{
	struct oa *o = &base->oa;
	int zero = io->IOSer.io_Length == ~0ul, eof = io->io_SerFlags & SERF_EOFMODE;
	ULONG want = io->IOSer.io_Length - io->IOSer.io_Actual, n = oa_waiting(o), i;
	int done = 0;

	if (n > want)
		n = want;
	if (zero || eof) {
		const UBYTE *t = (const UBYTE *)&base->params.io_TermArray;
		for (i = 0; i < n && !done; i++) {
			UBYTE c = o->rx[(o->rd + i) & (RING - 1)];
			int k;
			done = zero && !c;
			for (k = 0; eof && k < 8; k++)
				done |= c == t[k];
		}
		n = i;
	}
	oa_read(o, (UBYTE *)io->IOSer.io_Data + io->IOSer.io_Actual, n);
	io->IOSer.io_Actual += n;
	return done || n == want;
}

static int write_step(struct IOExtSer *io)
{
	const UBYTE *p = (UBYTE *)io->IOSer.io_Data + io->IOSer.io_Actual;
	ULONG n = io->IOSer.io_Length - io->IOSer.io_Actual, wrote;
	int all = 1;

	if (io->IOSer.io_Length == ~0ul) {	/* up to a zero byte */
		for (n = 0; n < RING && p[n]; n++)
			;
		all = n < RING;
	}
	wrote = oa_write(&base->oa, p, n);
	io->IOSer.io_Actual += wrote;
	return all && wrote == n;
}

static void pump(void)
{
	struct IOExtSer *io;

	if (base->stopped)
		return;
	while (!empty(&base->reads) && read_step(io = (struct IOExtSer *)base->reads.lh_Head)) {
		Remove((struct Node *)io);
		finish(io, 0);
	}
	while (!empty(&base->writes) && write_step(io = (struct IOExtSer *)base->writes.lh_Head)) {
		Remove((struct Node *)io);
		finish(io, 0);
	}
}

static void abort_request(struct IOExtSer *io)
{
	Remove((struct Node *)io);
	io->IOSer.io_Flags |= 1 << 5;	/* as serial.device's autodoc has it */
	finish(io, IOERR_ABORTED);
}

/* the first one is under way: serial.device's CMD_FLUSH leaves it */
static void abort_all(struct List *l, int first_too)
{
	while (!empty(l) && (first_too || l->lh_TailPred != l->lh_Head))
		abort_request((struct IOExtSer *)l->lh_TailPred);
}

/* 1: waits in a list */
static int transfer(struct IOExtSer *io, struct List *l, int (*step)(struct IOExtSer *))
{
	io->IOSer.io_Actual = 0;
	if (!io->IOSer.io_Length)
		return 0;
	if (empty(l) && !base->stopped && step(io))
		return 0;
	io->IOSer.io_Flags &= ~IOF_QUICK;
	AddTail(l, (struct Node *)io);
	return 1;
}

static int set_parameters(struct IOExtSer *io)
{
	struct IOExtSer *p = &base->params;

	if (!empty(&base->reads) || !empty(&base->writes)) {
		/* only this one may change now */
		p->io_SerFlags = (p->io_SerFlags & ~SERF_XDISABLED) | (io->io_SerFlags & SERF_XDISABLED);
		return SerErr_DevBusy;
	}
	if (!io->io_Baud || io->io_RBufLen < 64 || io->io_StopBits > 2 ||
	    !io->io_ReadLen || io->io_ReadLen > 8 || !io->io_WriteLen || io->io_WriteLen > 8)
		return SerErr_InvParam;
	UBYTE shared = p->io_SerFlags & SERF_SHARED;
	parameters(p, io);
	p->io_SerFlags = (p->io_SerFlags & ~SERF_SHARED) | shared;
	return 0;
}

void dev_begin(struct IOExtSer *io)
{
	int error = 0, waits = 0;

	io->IOSer.io_Message.mn_Node.ln_Type = NT_MESSAGE;	/* CheckIO() goes by it */
	io->IOSer.io_Error = 0;
	io->IOSer.io_Flags &= IOF_QUICK;
	Forbid();
	switch (io->IOSer.io_Command) {
	case CMD_READ:
		waits = transfer(io, &base->reads, read_step);
		break;
	case CMD_WRITE:
		waits = transfer(io, &base->writes, write_step);
		break;
	case CMD_CLEAR:
		oa_read(&base->oa, 0, RING);
		break;
	case CMD_RESET:
		abort_all(&base->reads, 1);
		abort_all(&base->writes, 1);
		oa_read(&base->oa, 0, RING);
		base->stopped = 0;
		defaults();
		parameters(io, &base->params);
		break;
	case CMD_FLUSH:
		abort_all(&base->reads, 0);
		abort_all(&base->writes, 0);
		break;
	case CMD_STOP:
		base->stopped = 1;
		break;
	case CMD_START:
		base->stopped = 0;
		pump();
		break;
	case SDCMD_QUERY:
		/* never more than the buffer the program knows of */
		io->IOSer.io_Actual = oa_waiting(&base->oa);
		if (io->IOSer.io_Actual > base->params.io_RBufLen)
			io->IOSer.io_Actual = base->params.io_RBufLen;
		io->io_Status = base->stopped ? IO_STATF_XOFFREAD | IO_STATF_XOFFWRITE : 0;	/* lines: 0 is ready */
		break;
	case SDCMD_SETPARAMS:
		error = set_parameters(io);
		break;
	case SDCMD_BREAK:	/* there is no line it could be sent on */
		break;
	default:
		error = IOERR_NOCMD;
	}
	Signal((struct Task *)base->process, base->work);
	if (!waits)
		finish(io, error);
	Permit();
}

LONG dev_abort(struct IOExtSer *io)
{
	struct List *l;
	struct Node *n;

	Forbid();
	for (l = &base->reads; l; l = l == &base->reads ? &base->writes : 0)
		for (n = l->lh_Head; n->ln_Succ; n = n->ln_Succ)
			if (n == (struct Node *)io) {
				abort_request(io);
				Permit();
				return 0;
			}
	Permit();
	return -1;
}

/* ---- the process that has the card */

struct Card {
	struct MsgPort *rport, *wport, *eport;
	struct Packet *rd, *wr;
	struct IOSana2Req *event;
	struct timerequest *timer;
	UBYTE me[6], to[6];
};

static struct IOSana2Req *card_request(struct MsgPort *port, struct IOSana2Req *like, struct IOSana2Req *r)
{
	*r = *like;
	r->ios2_Req.io_Message.mn_Node.ln_Type = NT_REPLYMSG;
	r->ios2_Req.io_Message.mn_ReplyPort = port;
	r->ios2_Req.io_Message.mn_Length = sizeof *r;
	return r;
}

static void post(struct Packet *p)
{
	struct IOSana2Req *r = &p->req;

	r->ios2_Req.io_Command = CMD_READ;
	r->ios2_Req.io_Flags = 0;
	r->ios2_Req.io_Error = 0;
	r->ios2_WireError = 0;
	r->ios2_PacketType = OA_TYPE;
	r->ios2_Data = p->data;
	r->ios2_DataLength = PACKET;
	SendIO((struct IORequest *)r);
}

static int card_open(struct Card *c)
{
	static const struct TagItem tags[] = {
		{ S2_CopyToBuff, (ULONG)card_copy }, { S2_CopyFromBuff, (ULONG)card_copy }, { TAG_DONE, 0 }
	};
	struct IOSana2Req *r;
	struct EClockVal e;
	struct timeval t;
	int i;

	c->rport = CreateMsgPort();
	c->wport = CreateMsgPort();
	c->eport = CreateMsgPort();
	c->rd = AllocMem((READS + WRITES) * sizeof(struct Packet) + 2 * RING, MEMF_PUBLIC | MEMF_CLEAR);
	if (!c->rport || !c->wport || !c->eport || !c->rd)
		return 0;
	c->wr = c->rd + READS;
	c->timer = (struct timerequest *)CreateIORequest(c->eport, sizeof *c->timer);
	c->event = r = (struct IOSana2Req *)CreateIORequest(c->eport, sizeof *r);
	if (!r || !c->timer || OpenDevice(TIMERNAME, UNIT_VBLANK, (struct IORequest *)c->timer, 0))
		return 0;
	TimerBase = c->timer->tr_node.io_Device;
	r->ios2_BufferManagement = (APTR)tags;
	if (OpenDevice(CARD, 0, (struct IORequest *)r, 0)) {
		CloseDevice((struct IORequest *)c->timer);
		return 0;
	}
	/* from here on the card's driver knows us and nothing is given back */
	r->ios2_Req.io_Command = S2_GETSTATIONADDRESS;
	DoIO((struct IORequest *)r);
	memcpy(c->me, r->ios2_DstAddr, 6);
	memcpy(r->ios2_SrcAddr, c->me, 6);
	r->ios2_Req.io_Command = S2_CONFIGINTERFACE;	/* fails when a network program has done it: good too */
	DoIO((struct IORequest *)r);
	memset(c->to, 0xFF, 6);

	GetSysTime(&t);
	ReadEClock(&e);		/* also on an Amiga without a clock no two starts are the same */
	ULONG session = e.ev_lo ^ (t.tv_secs * 2654435761u) ^ (t.tv_micro << 12);
	UBYTE *rings = (UBYTE *)(c->wr + WRITES);
	oa_init(&base->oa, session ? session : 1, rings, RING, rings + RING, RING, 0);

	for (i = 0; i < READS; i++) {
		card_request(c->rport, r, &c->rd[i].req);
		post(&c->rd[i]);
	}
	for (i = 0; i < WRITES; i++) {
		card_request(c->wport, r, &c->wr[i].req);
		PutMsg(c->wport, &c->wr[i].req.ios2_Req.io_Message);	/* free */
	}
	return 1;
}

static void card_close(struct Card *c)		/* only after a card_open() that failed */
{
	DeleteIORequest((struct IORequest *)c->event);
	DeleteIORequest((struct IORequest *)c->timer);
	if (c->rd)
		FreeMem(c->rd, (READS + WRITES) * sizeof(struct Packet) + 2 * RING);
	DeleteMsgPort(c->eport);
	DeleteMsgPort(c->wport);
	DeleteMsgPort(c->rport);
}

static void card_serve(struct Card *c)
{
	ULONG now = 0, n;
	struct Packet *p, *lame = 0;	/* reads that came back with an error: the card is offline */
	struct Message *m;
	int asked = 0, online = 0;

	c->timer->tr_node.io_Command = TR_ADDREQUEST;
	c->timer->tr_time.tv_secs = 0;
	c->timer->tr_time.tv_micro = TICK * 1000;
	SendIO((struct IORequest *)c->timer);
	for (;;) {
		Wait(base->work | 1ul << c->rport->mp_SigBit | 1ul << c->wport->mp_SigBit | 1ul << c->eport->mp_SigBit);
		while ((m = GetMsg(c->eport))) {
			if (m == (struct Message *)c->event) {
				asked = 0;
				online = !c->event->ios2_Req.io_Error;
				continue;
			}
			now += TICK;
			c->timer->tr_time.tv_secs = 0;
			c->timer->tr_time.tv_micro = TICK * 1000;
			SendIO((struct IORequest *)c->timer);
			if (lame && online) {
				while ((p = lame)) {
					lame = (struct Packet *)p->req.ios2_Req.io_Message.mn_Node.ln_Succ;
					post(p);
				}
				online = 0;
			} else if (lame && !asked) {
				c->event->ios2_Req.io_Command = S2_ONEVENT;
				c->event->ios2_Req.io_Flags = 0;
				c->event->ios2_Req.io_Error = 0;
				c->event->ios2_WireError = S2EVENT_ONLINE;
				SendIO((struct IORequest *)c->event);
				asked = 1;
			}
		}
		while ((p = (struct Packet *)GetMsg(c->rport))) {
			if (p->req.ios2_Req.io_Error) {
				p->req.ios2_Req.io_Message.mn_Node.ln_Succ = (struct Node *)lame;
				lame = p;
				continue;
			}
			if (!base->dev.dd_Library.lib_OpenCnt)
				p->data[24] = p->data[25] = 0;	/* nobody reads: its acks count, its bytes come again */
			Forbid();
			if (oa_in(&base->oa, p->data, p->req.ios2_DataLength, now))
				memcpy(c->to, p->req.ios2_SrcAddr, 6);
			Permit();
			post(p);
		}
		Forbid();
		pump();
		Permit();
		/* closed: silent, but for what the last program has written */
		while ((base->dev.dd_Library.lib_OpenCnt || base->oa.end != base->oa.una) && (p = (struct Packet *)GetMsg(c->wport))) {
			Forbid();
			n = oa_out(&base->oa, p->data, now);
			Permit();
			if (!n) {
				PutMsg(c->wport, &p->req.ios2_Req.io_Message);
				SetSignal(0, 1ul << c->wport->mp_SigBit);	/* it was only put back */
				break;
			}
			p->req.ios2_Req.io_Command = CMD_WRITE;
			p->req.ios2_Req.io_Flags = 0;
			p->req.ios2_Req.io_Error = 0;
			p->req.ios2_WireError = 0;
			p->req.ios2_PacketType = OA_TYPE;
			p->req.ios2_Data = p->data;
			p->req.ios2_DataLength = n;
			memcpy(p->req.ios2_SrcAddr, c->me, 6);
			memcpy(p->req.ios2_DstAddr, c->to, 6);
			SendIO((struct IORequest *)p);
		}
	}
}

static void process(void)
{
	struct Card c;
	BYTE sig;
	int ok;

	memset(&c, 0, sizeof c);
	sig = AllocSignal(-1);
	base->process = (struct Process *)FindTask(0);
	base->work = 1ul << sig;
	ok = card_open(&c);
	Forbid();
	base->state = ok ? RUNNING : OFF;
	Signal(base->opener, SIGF_SINGLE);
	if (ok) {
		Permit();
		card_serve(&c);
	}
	card_close(&c);
	FreeSignal(sig);	/* still under Forbid(): the end of the process breaks it */
}

/* ---- open and close */

LONG dev_open(ULONG unit, struct IOExtSer *io, ULONG flags)
{
	int first, error = 0;
	(void)flags;

	Forbid();
	first = !base->dev.dd_Library.lib_OpenCnt;
	if (unit)
		error = IOERR_OPENFAIL;
	else if (base->state == STARTING)
		error = SerErr_DevBusy;
	else if (!first && !(io->io_SerFlags & base->params.io_SerFlags & SERF_SHARED))
		error = SerErr_DevBusy;
	else if (base->state == OFF && FindTask(0)->tc_Node.ln_Type != NT_PROCESS)
		error = IOERR_OPENFAIL;			/* dos.library makes processes for processes only */
	else {
		base->dev.dd_Library.lib_OpenCnt++;
		if (base->state == OFF) {
			base->state = STARTING;
			base->opener = FindTask(0);
			SetSignal(0, SIGF_SINGLE);
			if (!CreateNewProcTags(NP_Entry, (ULONG)process, NP_Name, (ULONG)device_name, NP_Priority, PRIORITY, NP_StackSize, 8192, TAG_DONE))
				base->state = OFF;
			while (base->state == STARTING)
				Wait(SIGF_SINGLE);
			if (base->state == OFF) {
				base->dev.dd_Library.lib_OpenCnt--;
				error = IOERR_OPENFAIL;
			}
		}
	}
	if (!error) {
		if (first) {
			base->params.io_SerFlags = 0;
			defaults();
			base->stopped = 0;
			oa_open(&base->oa);
		}
		base->params.io_SerFlags |= io->io_SerFlags & (SERF_SHARED | SERF_7WIRE);
		parameters(io, &base->params);
		io->IOSer.io_Device = &base->dev;
		io->IOSer.io_Unit = &base->unit;
		Signal((struct Task *)base->process, base->work);
	} else {
		io->IOSer.io_Device = (struct Device *)-1;
	}
	io->IOSer.io_Error = error;
	io->IOSer.io_Message.mn_Node.ln_Type = NT_REPLYMSG;	/* so that a CheckIO() before the first command does not wait */
	Permit();
	return error;
}

LONG dev_close(struct IOExtSer *io)
{
	Forbid();
	io->IOSer.io_Device = (struct Device *)-1;
	io->IOSer.io_Unit = (struct Unit *)-1;
	if (!--base->dev.dd_Library.lib_OpenCnt) {
		oa_read(&base->oa, 0, RING);
		base->stopped = 0;
		/* a program that left requests here may be gone: no reply */
		clear(&base->reads);
		clear(&base->writes);
	}
	Permit();
	return 0;	/* never out of memory */
}

struct Base *dev_init(BPTR segments, struct ExecBase *exec)
{
	struct Base *b;
	(void)segments;

	SysBase = exec;
	DOSBase = (struct DosLibrary *)OpenLibrary("dos.library", 37);
	if (!DOSBase)
		return 0;
	b = (struct Base *)MakeLibrary((APTR)functions, 0, 0, sizeof *b, 0);
	if (!b)
		return 0;
	base = b;
	b->dev.dd_Library.lib_Node.ln_Type = NT_DEVICE;
	b->dev.dd_Library.lib_Node.ln_Name = (char *)device_name;
	b->dev.dd_Library.lib_Flags = LIBF_CHANGED | LIBF_SUMUSED;
	b->dev.dd_Library.lib_Version = VERSION;
	b->dev.dd_Library.lib_Revision = REVISION;
	b->dev.dd_Library.lib_IdString = (APTR)device_id;
	clear(&b->reads);
	clear(&b->writes);
	defaults();
	AddDevice(&b->dev);
	return b;
}
