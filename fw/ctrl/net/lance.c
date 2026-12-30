/* The Am7990 (LANCE) of the A2065 network card in software.  CSR0's read
 * value, the register pointer and CSR1-3 are logic; this file does the init
 * block, the descriptor rings and the address filter, as
 * plan/complete/net-contract.md section 6 says ("not as UAE" is said there or
 * here).  The hardware is reached through net_hw.h only.
 *
 * Interrupts are off in all of this file.  The Amiga can still write STOP at
 * any moment, so EVENT is read right before each descriptor write: after a
 * STOP nothing of an older frame gets there.  CSR0 writes need no such check,
 * the logic ignores them while STOP or the card reset is pending. */
#include "net_hw.h"

#define RAM_MASK      0x7FFFu

#define MODE_PROM     0x8000
#define MODE_DTCR     0x0008
#define MODE_LOOP     0x0004
#define MODE_DTX      0x0002
#define MODE_DRX      0x0001

/* descriptor word 1; the low byte is the high byte of the buffer address */
#define MD1_OWN       0x8000
#define MD1_ERR       0x4000
#define MD1_STP       0x0200
#define MD1_ENP       0x0100
#define TMD1_ADDFCS   0x2000
#define TMD1_STATUS   0x5C00	/* ERR, MORE, ONE, DEF: the chip's to write */
#define RMD1_BUFF     0x0400
/* descriptor word 3 of a transmit descriptor */
#define TMD3_BUFF     0x8000
#define TMD3_UFLO     0x4000

struct ring {
	uint32_t base;
	uint16_t mask, i;
};

static struct ring rx, tx;
static uint8_t ready;		/* an INIT has been done */
static uint16_t mode;
static uint8_t padr[6], ladrf[8];
static uint8_t txbuf[ETH_MAX + 6] __attribute__((aligned(4)));	/* 4 for an FCS */

uint32_t net_crctab[256];
uint32_t net_count[NC_N];
uint32_t net_work;

uint32_t net_crc(uint32_t crc, const uint8_t *p, unsigned len)
{
	const uint8_t *end = p + len;
	while (p != end)
		crc = net_crc1(crc, *p++);
	return crc;
}

static uint32_t rd16(uint32_t a)
{
	return net_ram_rd((a & RAM_MASK) >> 1);
}

static void wr16(uint32_t a, uint32_t v)
{
	net_ram_wr((a & RAM_MASK) >> 1, v);
}

static uint32_t desc(const struct ring *r)
{
	return r->base + 8u * r->i;
}

static void advance(struct ring *r)
{
	r->i = (r->i + 1) & r->mask;
}

static int stopped(void)
{
	return net_rd(NET_EVENT) & (EV_STOP | EV_RESET);
}

/* Copies to the card's RAM (wraps at 32 KB).  0: a STOP came, given up. */
static int to_card(uint32_t a, const uint8_t *p, unsigned n)
{
	while (n) {
		unsigned i, k;

		if (stopped())
			return 0;
		a &= RAM_MASK;
		i = a >> 1;
		if ((a & 1) || n == 1) {	/* one byte, its neighbour stays */
			uint32_t w = net_ram_rd(i);
			net_ram_wr(i, a & 1 ? (w & 0xFF00) | *p : (w & 0xFF) | (uint32_t)*p << 8);
			k = 1;
			p++;
		} else {
			k = RAM_MASK + 1 - a;
			if (k > n)
				k = n & ~1u;
			if (k > 128)
				k = 128;	/* then look for a STOP again */
			if (k >= 4 && NET_ALIGNED(p)) {
				const uint8_t *end = p + (k &= ~3u);
				do {
					uint32_t w = net_ld32(p), m = net_shr(w, 8);
					net_ram_wr(i, net_shl(w, 8) | (m & 0xFF));
					net_ram_wr(i + 1, (m & 0xFF00) | net_shr(w, 24));
					i += 2;
				} while ((p += 4) != end);
			} else {
				const uint8_t *end = p + k;
				do
					net_ram_wr(i++, net_shl(p[0], 8) | p[1]);
				while ((p += 2) != end);
			}
		}
		a += k;
		n -= k;
	}
	return 1;
}

static void from_card(uint8_t *p, uint32_t a, unsigned n)
{
	while (n) {
		uint32_t w;
		a &= RAM_MASK;
		if (n >= 4 && !(a & 1) && NET_ALIGNED(p) && a <= RAM_MASK - 3) {
			unsigned i = a >> 1, k = RAM_MASK + 1 - a;
			uint8_t *end;
			if (k > n)
				k = n;
			end = p + (k &= ~3u);
			do {
				w = net_ram_rd(i);
				net_st32(p, net_le32(w, net_ram_rd(i + 1)));
				i += 2;
			} while ((p += 4) != end);
			a += k;
			n -= k;
		} else {
			w = net_ram_rd(a >> 1);
			*p++ = a & 1 ? w : w >> 8;
			a++;
			n--;
		}
	}
}

static int same_addr(const uint8_t *a, const uint8_t *b)
{
	unsigned i;
	for (i = 0; i < 6; i++)
		if (a[i] != b[i])
			return 0;
	return 1;
}

static int wanted(const uint8_t *f, int loop)
{
	static const uint8_t bcast[6] = { 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF };
	unsigned h;

	if (mode & MODE_PROM)
		return 1;
	if (same_addr(f, padr) || same_addr(f, bcast))
		return loop || !same_addr(f + 6, padr);	/* our own frame come back: as UAE */
	if (!(f[0] & 1))
		return 0;
	h = net_crc(0xFFFFFFFF, f, 6) >> 26;
	return (ladrf[h >> 3] >> (h & 7)) & 1;
}

/* fcs: of the frame as it is, 0: to be calculated */
static void deliver(uint8_t *f, unsigned len, int loop, uint32_t fcs)
{
	uint32_t a, md1, next1 = 0, flags = MD1_STP;
	unsigned pos = 0, n, left = rx.mask;

	net_work += WORK_FRAME;
	if (!ready || !(net_rd(NET_CSR0) & CSR0_RXON) || !wanted(f, loop)) {
		net_count[NC_FILTER]++;
		return;
	}
	a = desc(&rx);
	md1 = rd16(a + 2);
	if (!(md1 & MD1_OWN)) {
		net_count[NC_MISS]++;
		net_wr(NET_CSR0, CSR0_MISS);
		return;
	}
	if (!loop && len < 60) {
		fcs = 0;
		do
			f[len++] = 0;
		while (len < 60);
	}
	if (!fcs)
		fcs = ~net_crc(0xFFFFFFFF, f, len);
	for (n = 0; n < 4; n++, fcs >>= 8)
		f[len++] = fcs;

	for (;;) {
		n = 0x10000 - rd16(a + 4);
		if (n > len - pos)
			n = len - pos;
		if (!to_card(rd16(a) | md1 << 16, f + pos, n))
			return;
		pos += n;
		advance(&rx);
		net_work += WORK_DESC;
		if (pos == len) {
			flags |= MD1_ENP;
		} else {
			/* each descriptor once: in a ring of one the next is this
			   one, and the Amiga may set OWN again behind our back */
			next1 = left ? rd16(desc(&rx) + 2) : 0;
			left--;
			if (!(next1 & MD1_OWN))
				flags |= MD1_ERR | RMD1_BUFF;
		}
		if (stopped())
			return;
		if (flags & MD1_ENP)
			wr16(a + 6, len);
		wr16(a + 2, (md1 & 0xFF) | flags);	/* gives it back: last */
		if (flags & (MD1_ENP | MD1_ERR))
			break;
		a = desc(&rx);
		md1 = next1;
		flags = 0;
	}
	net_count[flags & MD1_ENP ? NC_RX : NC_MISS]++;
	net_wr(NET_CSR0, CSR0_RINT);
}

void lance_receive_fcs(uint8_t *frame, unsigned len, uint32_t fcs)
{
	if (len >= ETH_MIN && len <= ETH_MAX)
		deliver(frame, len, 0, fcs);
}

void lance_receive(uint8_t *frame, unsigned len)
{
	lance_receive_fcs(frame, len, 0);
}

int lance_transmit(void)
{
	uint32_t a, md1, first, irq = CSR0_TINT;
	unsigned len = 0, n, left = tx.mask + 1u;	/* each descriptor once a call */

	if (!ready || !(net_rd(NET_CSR0) & CSR0_TXON))
		return 0;
	for (;;) {
		a = desc(&tx);
		md1 = rd16(a + 2);
		if (!(md1 & MD1_OWN))
			return 0;
		if (md1 & MD1_STP)
			break;
		/* not the start of a frame: given back unused */
		if (stopped())
			return 0;
		wr16(a + 2, md1 & ~MD1_OWN);
		advance(&tx);
		net_work += WORK_DESC;
		if (!--left)
			return 1;
	}
	if (!(mode & MODE_LOOP) && !net_eth_room())
		return 0;

	first = md1;
	for (;;) {
		n = 0x10000 - rd16(a + 4);
		if (len + n <= ETH_MAX + 4)
			from_card(txbuf + len, rd16(a) | md1 << 16, n);
		len += n;
		if (stopped())
			return 0;
		wr16(a + 2, md1 & ~(MD1_OWN | TMD1_STATUS));
		advance(&tx);
		net_work += WORK_DESC;
		if (md1 & MD1_ENP)
			break;
		a = desc(&tx);
		md1 = rd16(a + 2);
		if (!(md1 & MD1_OWN) || !--left) {
			/* the frame has no end, not even once round the ring: as
			   UAE, on the descriptor that is missing, and the
			   transmitter goes off */
			uint32_t md3 = rd16(a + 6);
			if (stopped())
				return 0;
			wr16(a + 6, md3 | TMD3_BUFF | TMD3_UFLO);
			wr16(a + 2, (md1 & ~MD1_OWN) | MD1_ERR);
			net_wr(NET_CSR0C, CSR0_TXON);
			net_wr(NET_CSR0, CSR0_TINT);
			net_count[NC_TXERR]++;
			return 1;
		}
	}
	net_work += WORK_FRAME + (len <= ETH_MAX + 4 ? len : 0);
	if ((mode & MODE_DTCR) && !(first & TMD1_ADDFCS))
		len = len > 4 ? len - 4 : 0;	/* the driver's own FCS */
	if (len > ETH_MAX) {
		irq |= CSR0_BABL;
		net_count[NC_TXERR]++;
	} else if (len < ETH_MIN) {
		net_count[NC_TXERR]++;
	} else {
		if (mode & MODE_LOOP)
			deliver(txbuf, len, 1, 0);
		else
			net_eth_send(txbuf, len);
		net_count[NC_TX]++;
	}
	net_wr(NET_CSR0, irq);
	return 1;
}

static void init_block(void)
{
	uint32_t a = net_rd(NET_CSR1) | net_rd(NET_CSR2) << 16, w;
	unsigned i;

	mode = rd16(a);
	for (i = 0; i < 3; i++) {
		w = rd16(a + 2 + 2 * i);
		padr[2 * i] = w;
		padr[2 * i + 1] = w >> 8;
	}
	for (i = 0; i < 4; i++) {
		w = rd16(a + 8 + 2 * i);
		ladrf[2 * i] = w;
		ladrf[2 * i + 1] = w >> 8;
	}
	w = rd16(a + 18);
	rx.base = (rd16(a + 16) | w << 16) & 0xFFFFF8;
	rx.mask = (1u << (w >> 13)) - 1;
	w = rd16(a + 22);
	tx.base = (rd16(a + 20) | w << 16) & 0xFFFFF8;
	tx.mask = (1u << (w >> 13)) - 1;
	rx.i = tx.i = 0;
	ready = 1;
}

/* STOP needs no work: the logic has set CSR0 to 4 (receiver and transmitter
   off) and the rings are not touched while they are off. */
void lance_events(void)
{
	uint32_t ev = net_rd(NET_EVENT), csr0, set = 0;

	/* STOP and the card reset are cleared alone: one that comes after the
	   read must not go with the clear, and an INIT before it is void.  Is
	   there another one, the rest waits for the next call: an Amiga that
	   writes STOP all the time must not keep this CPU here. */
	if (ev & (EV_STOP | EV_RESET)) {
		net_wr(NET_EVENT, ev & (EV_STOP | EV_RESET));
		if (ev & EV_RESET)
			ready = mode = 0;
		ev = net_rd(NET_EVENT);
	}
	if (!ev || (ev & (EV_STOP | EV_RESET)))
		return;
	net_wr(NET_EVENT, ev);
	csr0 = net_rd(NET_CSR0);
	if ((ev & EV_INIT) && (csr0 & CSR0_STOP)) {
		init_block();
		set = CSR0_INIT | CSR0_IDON;
	}
	if ((ev & EV_STRT) && !(csr0 & CSR0_STRT) && (csr0 & (CSR0_STOP | CSR0_INIT)))
		set |= CSR0_STRT | (mode & MODE_DTX ? 0 : CSR0_TXON)
		                 | (mode & MODE_DRX ? 0 : CSR0_RXON);
	if (set) {
		net_wr(NET_CSR0C, CSR0_STOP);
		net_wr(NET_CSR0, set);
	}
}

void lance_init(void)
{
	uint32_t c;
	unsigned i, k;

	for (i = 0; i < 256; i++) {
		for (c = i, k = 0; k < 8; k++)
			c = c & 1 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
		net_crctab[i] = c;
	}
	ready = mode = 0;
}
