/* nettest DEVICE [COUNT]: opens a SANA-II Ethernet device and talks to the emulator's gateway 10.0.2.2: ARP, then COUNT pings of all sizes,
   every reply compared byte for byte; multicast added and the card taken off and on in the middle of it.  One line a step, "RESULT ok" at the end. */
#include <exec/types.h>
#include <exec/memory.h>
#include <exec/execbase.h>
#include <dos/dos.h>
#include <dos/dosextens.h>
#include <proto/exec.h>
#include <proto/dos.h>
#include "sana2.h"

struct ExecBase *SysBase;
struct DosLibrary *DOSBase;

/* the device calls these with a0 = to, a1 = from, d0 = length */
__asm__("	.globl _copy\n_copy:\n	movem.l %d0/%a0-%a1,-(%sp)\n	bra.s 2f\n1:	move.b (%a1)+,(%a0)+\n2:	subq.l #1,%d0\n	bcc.s 1b\n	movem.l (%sp)+,%d0/%a0-%a1\n	moveq #1,%d0\n	rts\n");
extern void copy(void) __asm__("_copy");
#define say(...) do { Printf(__VA_ARGS__); Flush(Output()); } while (0)
static struct TagItem tags[] = { { S2_CopyToBuff, (ULONG)copy }, { S2_CopyFromBuff, (ULONG)copy }, { TAG_DONE, 0 } };

#define READS 8
static struct IOSana2Req *tx, *rd[READS], *arp;
static struct MsgPort *port, *rport;
static UBYTE out[1500], in[READS][1500], arpbuf[1500], me[6], gw[6];

static void *copymem(void *d, const void *s, int n) { UBYTE *a = d; const UBYTE *b = s; while (n--) *a++ = *b++; return d; }
void *memset(void *d, int c, unsigned long n) { volatile UBYTE *a = d; while (n--) *a++ = c; return d; }
void *memcpy(void *d, const void *s, unsigned long n) { volatile UBYTE *a = d; const UBYTE *b = s; while (n--) *a++ = *b++; return d; }
static UWORD sum(const UBYTE *p, int n)
{
	ULONG s = 0;
	for (; n > 1; n -= 2, p += 2) s += p[0] << 8 | p[1];
	if (n) s += p[0] << 8;
	while (s >> 16) s = (s & 0xffff) + (s >> 16);
	return ~s;
}
static struct IOSana2Req *req(struct MsgPort *p)
{
	struct IOSana2Req *r = (struct IOSana2Req *)CreateIORequest(p, sizeof *r);
	if (r && tx) { r->ios2_Req.io_Device = tx->ios2_Req.io_Device; r->ios2_Req.io_Unit = tx->ios2_Req.io_Unit; r->ios2_BufferManagement = tx->ios2_BufferManagement; }
	return r;
}
static int cmd(int c, const char *name)
{
	tx->ios2_Req.io_Command = c; tx->ios2_Req.io_Error = 0;
	DoIO((struct IORequest *)tx);
	if (tx->ios2_Req.io_Error) say("%s: error %ld, wire error %ld\n", (ULONG)name, (LONG)tx->ios2_Req.io_Error, tx->ios2_WireError);
	return tx->ios2_Req.io_Error;
}
static void post(struct IOSana2Req *r, int type, UBYTE *buf)
{
	r->ios2_Req.io_Command = CMD_READ; r->ios2_Req.io_Flags = 0; r->ios2_Req.io_Error = 0; r->ios2_WireError = 0;	/* the driver sets them only when something is wrong */
	r->ios2_PacketType = type; r->ios2_Data = buf; r->ios2_DataLength = 1500;
	SendIO((struct IORequest *)r);
}
static int send(int type, const UBYTE *to, int len)
{
	copymem(tx->ios2_DstAddr, to, 6); tx->ios2_PacketType = type; tx->ios2_Data = out; tx->ios2_DataLength = len; tx->ios2_Req.io_Flags = 0;
	return cmd(CMD_WRITE, "CMD_WRITE");
}
static int size_of(int i) { return i < 4 ? i + 1 : i % 5 == 0 ? 1472 : (i * 397) % 1473; }
static void ping(int i)
{
	static const UBYTE ip[] = { 0x45, 0, 0, 0, 0, 0, 0, 0, 64, 1, 0, 0, 10, 0, 2, 15, 10, 0, 2, 2 };
	int n = size_of(i), k; UWORD s;
	copymem(out, ip, 20); out[2] = (n + 28) >> 8; out[3] = n + 28; out[4] = i >> 8; out[5] = i;
	s = sum(out, 20); out[10] = s >> 8; out[11] = s;
	out[20] = 8; out[21] = out[22] = out[23] = 0; out[24] = 0x4f; out[25] = 0x41; out[26] = i >> 8; out[27] = i;
	for (k = 0; k < n; k++) out[28 + k] = k * 7 + i + (k >> 8);
	s = sum(out + 20, n + 8); out[22] = s >> 8; out[23] = s;
	send(0x800, gw, n + 28);
}
/* asks for 10.0.2.2.  Also after every restart of the card: the emulator's network starts again with it, and learns our address from this */
static void who_is(void)
{
	static const UBYTE all[] = { 255, 255, 255, 255, 255, 255 }, h[] = { 0, 1, 8, 0, 6, 4, 0, 1 }, from[] = { 10, 0, 2, 15 }, whom[] = { 10, 0, 2, 2 };
	copymem(out, h, 8); copymem(out + 8, me, 6); copymem(out + 14, from, 4); memset(out + 18, 0, 6); copymem(out + 24, whom, 4);
	send(0x806, all, 28);
}
static int good, bad;
static void look(int count)
{
	struct IOSana2Req *r;
	while ((r = (struct IOSana2Req *)GetMsg(rport))) {
		UBYTE *p = r->ios2_Data; int k, i = p[26] << 8 | p[27], n, wrong = 0;
		if (r->ios2_Req.io_Error) { say("CMD_READ: error %ld, %ld\n", (LONG)r->ios2_Req.io_Error, r->ios2_WireError); }
		else if (p[9] == 1 && p[20] == 0 && i < count) {
			n = size_of(i);
			if ((p[2] << 8 | p[3]) != n + 28 || r->ios2_DataLength < (ULONG)n + 28 || sum(p + 20, n + 8)) wrong = 1;
			for (k = 0; k < n; k++) if (p[28 + k] != (UBYTE)(k * 7 + i + (k >> 8))) wrong = 1;
			if (wrong) { bad++; say("reply %ld is damaged, %ld bytes\n", i, r->ios2_DataLength); } else good++;
		}
		post(r, 0x800, p);
	}
}
static int run(void)
{
	static char arg[200]; char *a = arg, *name; int count = 200, i, t; struct DateStamp d0, d1;
	copymem(arg, GetArgStr(), 199);
	while (*a == ' ') a++;
	name = a; while (*a > ' ') a++;
	if (*a) { *a++ = 0; LONG v; if (StrToLong(a, &v) > 0) count = v; }
	port = CreateMsgPort(); rport = CreateMsgPort();
	tx = req(port); if (!tx) return 1;
	tx->ios2_BufferManagement = tags;
	if (OpenDevice(name, 0, (struct IORequest *)tx, 0)) { say("OpenDevice %s: error %ld\n", (ULONG)name, (LONG)tx->ios2_Req.io_Error); return 1; }
	if (cmd(S2_GETSTATIONADDRESS, "S2_GETSTATIONADDRESS")) return 1;
	copymem(me, tx->ios2_DstAddr, 6);
	say("open, address %02lx:%02lx:%02lx:%02lx:%02lx:%02lx\n", me[0], me[1], me[2], me[3], me[4], me[5]);
	copymem(tx->ios2_SrcAddr, me, 6);
	if (cmd(S2_CONFIGINTERFACE, "S2_CONFIGINTERFACE")) return 1;
	arp = req(rport); post(arp, 0x806, arpbuf);
	for (t = 0; t < 5; t++) {
		who_is();
		for (i = 0; i < 50 && !CheckIO((struct IORequest *)arp); i++) Delay(1);
		if (CheckIO((struct IORequest *)arp)) break;
	}
	if (t == 5) { say("no ARP reply\n"); return 1; }
	WaitIO((struct IORequest *)arp); copymem(gw, arpbuf + 8, 6);
	say("10.0.2.2 is at %02lx:%02lx:%02lx:%02lx:%02lx:%02lx\n", gw[0], gw[1], gw[2], gw[3], gw[4], gw[5]);
	for (i = 0; i < READS; i++) { rd[i] = req(rport); post(rd[i], 0x800, in[i]); }
	DateStamp(&d0);
	int off = 0;
	for (i = 0; i < count; i++) {
		if (i == count / 2) {
			static const UBYTE mc[] = { 1, 0, 0x5e, 0, 0, 1 };
			copymem(tx->ios2_SrcAddr, mc, 6); if (!cmd(S2_ADDMULTICASTADDRESS, "S2_ADDMULTICASTADDRESS")) { say("multicast address added\n"); who_is(); Delay(10); }
		}
		if (i == count * 3 / 4) {                /* the open reads come back with an error: ask again */
			Delay(10); look(count); 
			if (!cmd(S2_OFFLINE, "S2_OFFLINE")) { off = 1; Delay(5); cmd(S2_ONLINE, "S2_ONLINE"); Delay(10); say("off and on again\n"); who_is(); Delay(10); off = i - good - bad; }
		}
		ping(i); look(count);
		for (t = 0; t < 25 && good + bad < i - 3 - off; t++) { Delay(1); look(count); }
	}
	for (t = 0; t < 100 && good + bad < count; t++) { Delay(1); look(count); }
	DateStamp(&d1);
	say("%ld pings: %ld right, %ld damaged, %ld lost, %ld ticks\n", count, good, bad, count - good - bad, (d1.ds_Minute - d0.ds_Minute) * 3000 + d1.ds_Tick - d0.ds_Tick);
	{ struct Sana2DeviceStats s; tx->ios2_StatData = &s;
	  if (!cmd(S2_GETGLOBALSTATS, "S2_GETGLOBALSTATS")) say("received %ld, sent %ld, bad %ld, overruns %ld\n", s.PacketsReceived, s.PacketsSent, s.BadData, s.Overruns); }
	cmd(S2_OFFLINE, "S2_OFFLINE");           /* gives the open reads back; AbortIO() does not with this driver */
	for (i = 0; i < READS; i++) WaitIO((struct IORequest *)rd[i]);
	CloseDevice((struct IORequest *)tx);
	say(bad || good < count - 4 ? "RESULT bad\n" : "RESULT ok\n");
	return bad != 0;
}
__attribute__((used, section(".text.unlikely"))) int _start(void)
{
	SysBase = *(struct ExecBase **)4;
	DOSBase = (struct DosLibrary *)OpenLibrary("dos.library", 37);
	if (!DOSBase) return 20;
	int r = run();
	CloseLibrary((struct Library *)DOSBase);
	return r ? 10 : 0;
}
