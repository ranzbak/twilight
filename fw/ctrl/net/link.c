/* See link.h. */
#include "link.h"
#include "net_hw.h"

#define T_HELLO     0x00
#define T_HELLO_OK  0x01
#define T_ALIVE     0x02
#define T_LOG       0x03
#define T_ETHER     0x10
#define T_STREAM    0x20
#define T_CREDIT    0x21

#define TICKS_1S    172
#define TICKS_3S    517
#define TICKS_50MS  10
#define TICKS_300MS 52

#define BAUD_BOOT   115200u
#define BAUD_MAX    2000000u	/* what the board's CP2105 can do */
/* baud = 28,359,380 * step / 8192: 3461.84 a step, here times 4 */
#define STEP(baud)  (((baud) * 4 + 6923) / 13847)

/* Bytes for the line, already framed.  A frame of n content bytes takes at
   most 2 n + 2, and 3 more because escape() writes whole words; two full
   Ethernet frames fit whatever is in them. */
#define RING        8192u	/* a power of 2 */
#define WORST(n)    (2 * (1 + (n) + 4) + 2 + 3)
static uint8_t ring[RING] __attribute__((aligned(4)));
static uint32_t head, tail;	/* free running */
static uint32_t irqen;

/* A change of speed.  In every state but OPEN the line gets what lies before
   hold, the rest waits in the ring. */
static enum {
	OPEN,
	SWITCH,		/* until the last bit has left at the old speed */
	QUIET,		/* to frames: until the PC is heard at the new speed */
	FEED, PAUSE	/* to text: the line feeds, then 50 ms for the PC to follow */
} state;
static uint32_t hold;
static uint16_t new_step;

static uint8_t up;		/* 1: frames, 0: plain text */
static uint16_t now, last_good, last_alive, last_byte, pause_from;
static uint32_t baud;
static uint8_t mac[6];

static uint8_t logbuf[256];
static uint16_t logn;
static uint8_t log_due;		/* a line end came, or logbuf is full */
static uint32_t lost;		/* characters since the last one that found room */

/* one frame of the line: the type at [3], so that an Ethernet frame is
   aligned; behind the data there is room for lance_receive()'s padding */
#define RXMAX       1600
static uint8_t rxbuf[4 + RXMAX + 64] __attribute__((aligned(4)));
static unsigned rxlen;
static uint32_t rxpart, rxm = 1u << 24;	/* the last bytes, not in rxbuf yet */
static uint32_t rxcrc = 0xFFFFFFFF;
static uint8_t rxesc;

static void rx_start(void)
{
	rxlen = 0;
	rxcrc = 0xFFFFFFFF;
	rxesc = 0;
	rxpart = 0;
	rxm = 1u << 24;
}

static int room(unsigned n)
{
	return RING - (head - tail) >= n;
}

/* Can one of these four bytes be 7D or 7E?  (Also yes for 7F, FD, FE, FF.) */
static inline int special(uint32_t w)
{
	return (((w & 0x7F7F7F7F) + 0x03030303) & 0x80808080) != 0;
}

/* The bytes of a word that is not complete yet are in part, the next one goes
   to its bits m: m = 1, 1 << 8, 1 << 16, 1 << 24. */
static uint32_t escape(uint32_t crc, const uint8_t *p, unsigned n)
{
	uint32_t h = head, m = 1u << 8 * (h & 3), w, c;
	uint32_t part = net_ld32(&ring[h % RING & ~3u]) & (m - 1);
	unsigned k;

#define PUT(x) do { \
		part |= (x) * m; \
		m = net_shl(m, 8); \
		h++; \
		if (!m) { \
			net_st32(&ring[(h - 4) % RING], part); \
			part = 0; \
			m = 1; \
		} \
	} while (0)
	while (n) {
		if (n >= 4 && NET_ALIGNED(p)) {
			w = net_ld32(p);
			p += 4;
			n -= 4;
			if (!special(w)) {
				crc = net_crc4(crc, w);
				net_st32(&ring[h % RING & ~3u], part | w * m);
				part = (uint64_t)w * m >> 32;
				h += 4;
				continue;
			}
			k = 4;
		} else {
			w = *p++;
			n--;
			k = 1;
		}
		do {
			c = w & 0xFF;
			w = net_shr(w, 8);
			crc = net_crc1(crc, c);
			if (c - 0x7D < 2) {
				PUT(0x7Du);
				c ^= 0x20;
			}
			PUT(c);
		} while (--k);
	}
#undef PUT
	if (m != 1)
		net_st32(&ring[h % RING & ~3u], part);
	head = h;
	return crc;
}

/* the caller has asked for room */
static void frame(uint8_t type, const uint8_t *p, unsigned n)
{
	uint8_t c[4];
	uint32_t crc;
	unsigned i;

	ring[head++ % RING] = 0x7E;
	crc = ~escape(escape(0xFFFFFFFF, &type, 1), p, n);
	for (i = 0; i < 4; i++, crc >>= 8)
		c[i] = crc;
	escape(0, c, 4);
	ring[head++ % RING] = 0x7E;
}

/* ---- lance.c's side.  Without a PC the frames go nowhere, as with the
   cable pulled out, and the Amiga's driver does not wait. */
int net_eth_room(void)
{
	return !up || state != OPEN || room(WORST(ETH_MAX));
}

void net_eth_send(const uint8_t *f, unsigned len)
{
	if (up && state == OPEN)
		frame(T_ETHER, f, len);
}

/* ---- speed */
static void set_speed(uint32_t b)
{
	baud = b;
	hold = head;
	new_step = STEP(b);
	state = SWITCH;
}

static void hello(const uint8_t *p)
{
	uint32_t b = (uint32_t)p[1] << 24 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 8 | p[4];
	uint8_t ok[12];
	unsigned i;

	/* the answer to the last one is still on its way, or no room: the PC
	   asks again */
	if (state == SWITCH || !room(WORST(sizeof ok)))
		return;
	if (b < BAUD_BOOT)
		b = BAUD_BOOT;
	if (b > BAUD_MAX)
		b = BAUD_MAX;
	ok[0] = 1;
	for (i = 0; i < 4; i++)
		ok[1 + i] = b >> (24 - 8 * i);
	for (i = 0; i < 6; i++)
		ok[5 + i] = mac[i];
	ok[11] = 0;	/* features: none (no STREAM yet, N06) */
	frame(T_HELLO_OK, ok, sizeof ok);
	set_speed(b);
	up = 1;
}

/* the PC looks for them to find the speed */
static void feed(void)
{
	unsigned i;
	for (i = 0; i < LINK_FEED; i++)
		ring[head++ % RING] = '\n';
}

static void link_down(void)
{
	unsigned i;

	up = 0;
	tail = head;	/* frames nobody hears */
	set_speed(BAUD_BOOT);
	feed();
	for (i = 0; i < logn; i++)
		ring[head++ % RING] = logbuf[i];
	logn = log_due = 0;
}

/* ---- log */
static void log_flush(void)
{
	if (logn && room(WORST(sizeof logbuf))) {
		frame(T_LOG, logbuf, logn);
		logn = log_due = 0;
	}
}

/* no printf: this runs in the interrupt handler too, on the main loop's stack */
static uint8_t *number(uint8_t *p, const char *name, uint32_t v)
{
	char d[10];
	unsigned n = 0;

	while (*name)
		*p++ = *name++;
	do
		d[n++] = '0' + v % 10;
	while (v /= 10);
	while (n)
		*p++ = d[--n];
	return p;
}

int link_full(void)
{
	return !up && !room(lost ? 512 : 1);
}

void link_putc(int c)
{
	uint8_t text[24], *p = text;	/* "\n[... 4294967295]\n" and c */
	unsigned i;

	if (up ? logn == sizeof logbuf : link_full()) {
		net_count[NC_LOG]++;
		lost++;
		return;
	}
	if (lost) {
		p = number(p, "\n[... ", lost);
		*p++ = ']';
		*p++ = '\n';
		lost = 0;
	}
	*p++ = c;
	for (i = 0; i < (unsigned)(p - text); i++)
		if (up)
			logbuf[logn++] = text[i];	/* after a loss it is empty */
		else
			ring[head++ % RING] = text[i];
	if (up && (c == '\n' || logn == sizeof logbuf))
		log_due = 1;
}

/* ---- statistics */
static void alive(void)
{
	static const char names[NC_N][10] = {
		"tx ", " rx ", " miss ", " filter ", " txerr ", " bad ", " loglost "
	};
	uint8_t text[160], *p = text;
	uint32_t e = net_rd(NET_UERR);
	unsigned i;

	if (!room(WORST(sizeof text)))
		return;
	for (i = 0; i < NC_N; i++)
		p = number(p, names[i], net_count[i]);
	p = number(p, " framing ", e >> 8);
	p = number(p, " overrun ", e & 0xFF);
	p = number(p, " baud ", baud);
	frame(T_ALIVE, text, p - text);
}

void link_time(uint16_t ticks)
{
	now = ticks;
	if (rxlen && (uint16_t)(now - last_byte) > TICKS_300MS) {
		net_count[NC_BAD]++;	/* the rest of it, if it comes, has no CRC */
		rx_start();
	}
	if (!up)
		return;
	if ((uint16_t)(now - last_good) > TICKS_3S) {
		link_down();
	} else if (state == OPEN && (uint16_t)(now - last_alive) >= TICKS_1S) {
		last_alive = now;
		log_flush();	/* a line without an end */
		alive();
	}
}

/* ---- receive */

/* The frame's own FCS from the line's CRC.  Both run over the same bytes from
   different starts (the line's has the type in front), and as a CRC is linear
   the difference depends on the length alone; kept for the next frame, which
   mostly has the same length. */
static uint32_t eth_fcs(uint32_t line_crc, unsigned n)
{
	static uint32_t diff;
	static unsigned len;

	if (!len || n < len) {
		diff = net_crctab[0xFF ^ T_ETHER] ^ 0x00FFFFFF ^ 0xFFFFFFFF;
		len = 0;
	}
	for (; len < n; len++)
		diff = net_crc1(diff, 0);
	return line_crc ^ diff;
}

static void frame_in(void)
{
	uint8_t *data = rxbuf + 4;
	unsigned n = rxlen - 5;

	if (rxlen < 5 || rxlen > RXMAX || rxcrc != 0xDEBB20E3)
		goto bad;
	switch (rxbuf[3]) {
	case T_HELLO:
		if (n < 5 || data[0] != 1)
			goto bad;
		hello(data);
		break;
	case T_ETHER:
		if (n < ETH_MIN || n > ETH_MAX)
			goto bad;
		if (up)
			lance_receive_fcs(data, n, eth_fcs((uint32_t)data[n + 3] << 24 |
				(uint32_t)data[n + 2] << 16 | data[n + 1] << 8 | data[n], n));
		break;
	case T_ALIVE:
	case T_STREAM:	/* shortcut: taken and dropped, until N06 gives it a far end */
	case T_CREDIT:
		break;
	default:
		goto bad;
	}
	last_good = now;
	if (state == QUIET)
		state = OPEN;
	return;
bad:
	net_count[NC_BAD]++;
}

void link_rx(void)
{
	unsigned n = net_rd(NET_RXLVL), len = rxlen, esc = rxesc, k;
	uint32_t crc = rxcrc, part = rxpart, m = rxm, w, c;	/* part, m: as in escape() */

	if (n)
		last_byte = now;
	if (n > LINK_RX_MAX)
		n = LINK_RX_MAX;
	net_work += n;
	while (n) {
		if (n >= 4) {
			w = net_rd(NET_UDATA2);
			w = net_le32(w, net_rd(NET_UDATA2));
			n -= 4;
			if (!special(w) && !esc) {
				crc = net_crc4(crc, w);
				if (len <= RXMAX)
					net_st32(&rxbuf[(3 + len) & ~3u], part | w * m);
				part = (uint64_t)w * m >> 32;
				len += 4;
				continue;
			}
			k = 4;
		} else {
			w = net_rd(NET_UDATA) & 0xFF;
			n--;
			k = 1;
		}
		do {
			c = w & 0xFF;
			w = net_shr(w, 8);
			if (c == 0x7D) {
				esc = 0x20;
			} else if (c == 0x7E) {
				if (len) {	/* not between two frames */
					rxlen = len;
					rxcrc = crc;
					if (len <= RXMAX)
						net_st32(&rxbuf[(3 + len) & ~3u], part);
					frame_in();
				}
				len = 0;
				crc = 0xFFFFFFFF;
				esc = 0;
				part = 0;
				m = 1u << 24;
			} else {
				c ^= esc;
				esc = 0;
				crc = net_crc1(crc, c);
				part |= c * m;
				m = net_shl(m, 8);
				len++;
				if (!m) {
					if (len <= RXMAX)
						net_st32(&rxbuf[len - 1], part);
					part = 0;
					m = 1;
				}
			}
		} while (--k);
	}
	rxlen = len;
	rxcrc = crc;
	rxesc = esc;
	rxpart = part;
	rxm = m;
}

/* ---- send */
int link_tx_busy(void)
{
	return head != tail || state != OPEN;
}

void link_tx(uint32_t irqs)
{
	uint32_t avail, n, line;

	if (log_due)
		log_flush();
	if (head == tail && state == OPEN) {
		avail = 0;
	} else {
		line = net_rd(NET_TXFREE);
		if (hold == tail && !(line & TXFREE_BUSY)) {
			if (state == SWITCH) {
				net_wr(NET_UCFG, 1 | new_step << 1);
				last_good = now;
				state = QUIET;
				if (!up) {
					hold += LINK_FEED;
					state = FEED;
				}
			} else if (state == FEED) {
				pause_from = now;
				state = PAUSE;
			} else if (state == PAUSE && (uint16_t)(now - pause_from) > TICKS_50MS) {
				state = OPEN;
			}
		}
		avail = (state == OPEN ? head : hold) - tail;
		line &= TXFREE_MASK;
		n = line < avail ? line : avail;
		avail -= n;
		/* the last bytes at the old speed: stay with it, the main loop can be
		   far away.  HELLO-OK is about 25 bytes, 2.2 ms at 115,200. */
		if (state == SWITCH && !avail && line - n >= 2048 - 32)
			irqs |= NIRQ_TX;
		while (n) {
			const uint8_t *p = ring + tail % RING;
			if (n >= 4 && !(tail & 3)) {
				uint32_t w = net_ld32(p), m = net_shr(w, 8);
				net_wr(NET_UDATA2, (net_shl(w, 8) & 0xFF00) | (m & 0xFF));
				net_wr(NET_UDATA2, (m & 0xFF00) | net_shr(w, 24));
				tail += 4;
				n -= 4;
			} else {
				net_wr(NET_UDATA, *p);
				tail++;
				n--;
			}
		}
	}
	irqs |= NIRQ_RX | (avail ? NIRQ_TX : 0);
	if (irqs != irqen)
		net_wr(NET_IRQEN, irqen = irqs);
}

void link_init(const uint8_t m[6])
{
	unsigned i;

	for (i = 0; i < 6; i++)
		mac[i] = m[i];
	baud = BAUD_BOOT;
	net_wr(NET_RXLVL, 1);
	net_wr(NET_UERR, 0);
	/* 256 bytes: at 2 Mbaud an interrupt every 1.3 ms; the end of a frame
	   comes with the idle line */
	net_wr(NET_RXMARK, 256);
	net_wr(NET_UCFG, 1 | STEP(BAUD_BOOT) << 1);
	feed();
	link_tx(0);
}
