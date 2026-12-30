/* net_test: the network card's firmware (net/lance.c, net/link.c) on a model
 * of the card: CSR0 and the event bits as plan/complete/net-contract.md
 * sections 1, 2 and 6 say, the 32 KB RAM, the two FIFOs; the Amiga's driver
 * and the PC are this file.  The CRC of the PC's side is a second, bitwise one. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "net/net_hw.h"
#include "net/link.h"
#include "net/net.h"

static int fails, checks;
#define CHECK(c) do { checks++; if (!(c)) { fails++; printf("FAIL %s:%d: %s\n", __func__, __LINE__, #c); } } while (0)

/* ---- the card */
static uint8_t ram[32768];
static uint32_t csr0 = 4, csr1, csr2, event, irqen, ucfg, mark;
static uint8_t rxf[4096], out[1 << 20];
static unsigned rxn, outn, txlvl, slow;	/* slow: the line takes nothing */
static int stop_at;	/* after so many accesses of the firmware the Amiga writes STOP */
static void (*stop_more)(void);	/* and then does this */

static void amiga_csr0(uint32_t v)
{
	if (v & 4) {
		if (!(csr0 & 4))
			csr0 = 4;
		event = (event & 0x10) | 4;
		return;
	}
	csr0 = (csr0 & ~0x40u) | (v & 0x40);
	csr0 &= ~(v & 0x7F00);
	event |= (v & 1 ? EV_INIT : 0) | (v & 2 ? EV_STRT : 0) | (v & 8 ? EV_TDMD : 0);
}

static uint32_t card_id, macreg, accesses, waited;	/* waited: whole timer steps */
static int irq_on, legacy;	/* legacy: characters to the debug UART */
static void tick(void)
{
	accesses++;
	if (stop_at && !--stop_at) {
		amiga_csr0(4);
		if (stop_more)
			stop_more();
	}
}

uint32_t net_rd(unsigned off)
{
	uint32_t v;
	tick();
	switch (off) {
	case NET_ID: return card_id;
	case NET_EVENT: return event;
	case NET_CSR0:
		v = csr0;
		if (v & 0x7800) v |= 0x8000;
		if (v & 0x5F00) v |= 0x80;
		return v;
	case NET_CSR1: return csr1;
	case NET_CSR2: return csr2;
	case NET_RXLVL: return rxn;
	case NET_TXFREE: return (2048 - txlvl) | (txlvl ? 0x8000 : 0);
	case NET_UERR: return 0x0302;
	case NET_UDATA:
		CHECK(rxn >= 1);
		v = 0x100 | rxf[0];
		memmove(rxf, rxf + 1, --rxn);
		return v;
	case NET_UDATA2:
		CHECK(rxn >= 2);
		v = rxf[0] << 8 | rxf[1];
		rxn -= 2;
		memmove(rxf, rxf + 2, rxn);
		return v;
	}
	CHECK(!"read of an unknown register");
	return 0;
}

static void sent(uint32_t c)
{
	CHECK(txlvl < 2048);
	txlvl++;
	out[outn++] = c;
}

void net_wr(unsigned off, uint32_t v)
{
	tick();
	switch (off) {
	case NET_EVENT: event &= ~(event & 0x14 ? v & 0x14 : v); break;
	case NET_CSR0:
		CHECK(!(v & ~0x7F33u));
		if (!(event & 0x14)) csr0 |= v;
		break;
	case NET_CSR0C:
		if (!(event & 0x14)) csr0 &= ~v;
		break;
	case NET_UDATA: sent(v & 0xFF); break;
	case NET_UDATA2: sent(v >> 8 & 0xFF); sent(v & 0xFF); break;
	case NET_RXLVL: rxn = 0; break;
	case NET_UERR: break;
	case NET_UCFG:
		CHECK(!txlvl);	/* never in the middle of a byte */
		CHECK(waited >= 1);	/* the debug UART's last byte is out (contract 6.10) */
		ucfg = v;
		break;
	case NET_IRQEN: irqen = v; break;
	case NET_RXMARK: mark = v; break;
	case NET_MACLO: macreg = (macreg & 0xFF0000) | v; break;
	case NET_MACHI: macreg = (macreg & 0xFFFF) | v << 16; break;
	default: CHECK(!"write to an unknown register");
	}
}

uint32_t net_ram_rd(unsigned n)
{
	tick();
	CHECK(n < 16384);
	return ram[2 * n] << 8 | ram[2 * n + 1];
}

/* what the firmware wrote after a STOP: to the descriptors nothing may go */
static unsigned desc_lo, desc_hi, desc_after_stop;
void net_ram_wr(unsigned n, uint32_t v)
{
	if ((event & 4) && 2 * n >= desc_lo && 2 * n < desc_hi)
		desc_after_stop++;
	CHECK(n < 16384);
	ram[2 * n] = v >> 8;
	ram[2 * n + 1] = v;
	tick();
}

/* ---- the PC */
static uint32_t crc_bits(const uint8_t *p, unsigned n)
{
	uint32_t c = ~0u;
	while (n--) {
		c ^= *p++;
		for (int k = 0; k < 8; k++) c = c & 1 ? c >> 1 ^ 0xEDB88320 : c >> 1;
	}
	return ~c;
}

static unsigned encode(uint8_t *d, const uint8_t *content, unsigned n)
{
	uint8_t c[2100];
	unsigned i, k = 0;
	uint32_t crc = crc_bits(content, n);
	memcpy(c, content, n);
	for (i = 0; i < 4; i++) c[n + i] = crc >> 8 * i;
	d[k++] = 0x7E;
	for (i = 0; i < n + 4; i++)
		if (c[i] == 0x7E || c[i] == 0x7D) { d[k++] = 0x7D; d[k++] = c[i] ^ 0x20; }
		else d[k++] = c[i];
	d[k++] = 0x7E;
	return k;
}

/* the next frame in out[] from *pos on; returns its content length without CRC, 0 none, -1 damaged */
static int decode(unsigned *pos, uint8_t *c)
{
	unsigned n = 0;
	int esc = 0;
	while (*pos < outn && out[*pos] != 0x7E) ++*pos;
	if (*pos >= outn) return 0;
	for (++*pos; *pos < outn && out[*pos] != 0x7E; ++*pos) {
		if (out[*pos] == 0x7D) { esc = 0x20; continue; }
		c[n++] = out[*pos] ^ esc;
		esc = 0;
	}
	if (*pos >= outn) return 0;
	++*pos;
	if (n < 5) return -1;
	uint32_t w = c[n - 4] | c[n - 3] << 8 | c[n - 2] << 16 | (uint32_t)c[n - 1] << 24;
	return w == crc_bits(c, n - 4) ? (int)n - 4 : -1;
}

/* ---- as net.c */
static uint16_t ticks;
static int more;
static void service(void)
{
	link_time(ticks);
	lance_events();
	link_rx();
	link_tx(more = lance_transmit());
	if (!slow) txlvl = 0;
}
/* until nothing raises the interrupt any more; a level that stays up is a hang */
static void settle(void)
{
	int i;
	for (i = 0; i < 200; i++) {
		service();
		if (!event && !rxn && !((irqen & NIRQ_TX) && txlvl < 1024)) break;
	}
	CHECK(i < 200);
}

static void line_in(const uint8_t *p, unsigned n)
{
	while (n) {
		unsigned k = 4096 - rxn < n ? 4096 - rxn : n;
		memcpy(rxf + rxn, p, k);
		rxn += k; p += k; n -= k;
		settle();
	}
}
static void pc_send(uint8_t type, const uint8_t *data, unsigned n)
{
	uint8_t c[2100], d[4300];
	c[0] = type;
	if (n) memcpy(c + 1, data, n);
	line_in(d, encode(d, c, n + 1));
}

static const uint8_t mac[6] = { 0x00, 0x80, 0x10, 0x4F, 0x41, 0x01 };
static const uint8_t pcmac[6] = { 0x02, 1, 2, 3, 4, 5 };

/* ---- the driver: init block at 0, rings at 0x100 (rx) and 0x200 (tx) */
#define RXD 0x100
#define TXD 0x200
static void w16(unsigned a, unsigned v) { ram[a & 0x7FFF] = v >> 8; ram[(a + 1) & 0x7FFF] = v; }
static unsigned r16(unsigned a) { return ram[a] << 8 | ram[a + 1]; }

static void setdesc(unsigned d, unsigned addr, unsigned flags, unsigned size)
{
	w16(d, addr); w16(d + 2, flags); w16(d + 4, -size); w16(d + 6, 0);
}

static void drv_init(unsigned mode, unsigned rlen, unsigned tlen)
{
	memset(ram, 0, 0x300);
	w16(0, mode);
	for (int i = 0; i < 6; i += 2) w16(2 + i, mac[i] | mac[i + 1] << 8);
	w16(16, RXD); w16(18, rlen << 13);
	w16(20, TXD); w16(22, tlen << 13);
	csr1 = csr2 = 0;
	amiga_csr0(4);
	settle();
	CHECK(csr0 == 4);
	desc_lo = RXD; desc_hi = 0x300;
}

static uint8_t fr[1600];
static void mkframe(unsigned len, const uint8_t *dst, unsigned seed)
{
	srand(seed);
	for (unsigned i = 0; i < len; i++) fr[i] = rand();
	if (len > 40) memcpy(fr + 20, "\x7E\x7D\x7E\x7E\x7D\x5E", 6);
	memcpy(fr, dst, 6);
	memcpy(fr + 6, pcmac, 6);
}

static void t_text(void)
{
	settle();
	CHECK(outn == 40 && out[0] == '\n' && out[39] == '\n');
	outn = 0;
	link_putc('h'); link_putc('i'); link_putc('\n');
	settle();
	CHECK(outn == 3 && !memcmp(out, "hi\n", 3));
	/* a stuck line never blocks; what is lost is said */
	slow = 1; txlvl = 2048; outn = 0;
	uint32_t was = net_count[NC_LOG];
	for (int i = 0; i < 9000; i++) link_putc('a');
	CHECK(net_count[NC_LOG] - was == 9000 - 8192);
	slow = 0; txlvl = 0;
	settle();
	CHECK(outn == 8192);
	link_putc('b'); settle();
	CHECK(outn == 8200 && !memcmp(out + 8192, "\n[...]\nb", 8));
	CHECK(net_count[NC_LOG] - was == 9000 - 8192);
	outn = 0;
}

static void t_hello(void)
{
	uint8_t h[5] = { 1, 0, 0x1E, 0x84, 0x80 }, c[2100];	/* 2,000,000 */
	unsigned pos = 0;
	CHECK(ucfg == (1 | 33 << 1) && mark == 256);
	/* a byte still on the line holds the switch up */
	slow = 1;
	pc_send(0x00, h, 5);
	CHECK(ucfg == (1 | 33 << 1));
	link_putc('x'); link_putc('\n');	/* waits for the new speed */
	unsigned n = outn;
	settle();
	CHECK(outn == n);
	CHECK(decode(&pos, c) == 13 && c[0] == 0x01 && c[1] == 1 && !memcmp(c + 2, h + 1, 4) && !memcmp(c + 6, mac, 6));
	CHECK(pos == outn);
	slow = 0; txlvl = 0;
	settle();
	CHECK(ucfg == (1 | 578 << 1));
	/* not a byte before the PC is heard at the new speed: no log, no
	   ALIVE, no frame of the Amiga's; those do not wait either */
	ticks += 200; settle();
	uint8_t e[60] = { 0 };
	CHECK(net_eth_room());
	net_eth_send(e, 60);
	settle();
	CHECK(outn == n);
	pc_send(2, 0, 0); settle();
	CHECK(decode(&pos, c) == 3 && !memcmp(c, "\3x\n", 3));
	CHECK(decode(&pos, c) > 20 && c[0] == 2 && decode(&pos, c) == 0);
	outn = 0;
	/* limits */
	uint8_t lo[5] = { 1, 0, 0, 0x25, 0x80 }, bad[5] = { 2, 0, 0x1E, 0x84, 0x80 };
	pc_send(0, lo, 5); settle();
	CHECK(ucfg == (1 | 33 << 1));
	pc_send(2, 0, 0);
	uint32_t b = net_count[NC_BAD];
	outn = 0;
	pc_send(0, bad, 5);
	CHECK(net_count[NC_BAD] == b + 1 && outn == 0);
	pc_send(0, h, 5); settle();
	CHECK(ucfg == (1 | 578 << 1));
	pc_send(2, 0, 0);
	outn = 0;
}

/* the way back to text: 40 line feeds, more than 50 ms, the log */
static void back_to_text(void)
{
	outn = 0;
	link_putc('t'); link_putc('\n');
	settle(); settle();
	CHECK(ucfg == (1 | 33 << 1));
	CHECK(outn == 40 && out[0] == '\n' && out[39] == '\n');
	ticks += 8; settle();
	CHECK(outn == 40);
	ticks += 3; settle();
	CHECK(outn == 42 && !memcmp(out + 40, "t\n", 2));
	outn = 0;
}

static void t_alive(void)
{
	uint8_t c[2100];
	unsigned pos = 0;
	ticks += 172;
	settle();
	int n = decode(&pos, c);
	CHECK(n > 20 && c[0] == 2 && !memcmp(c + 1, "tx ", 3));
	c[n > 0 ? n : 0] = 0;
	CHECK(strstr((char *)c + 1, " framing 3 overrun 2 baud 2000000"));
	/* no good frame for 3 s: back to text, damaged ones do not count */
	uint8_t junk[] = { 0x7E, 2, 1, 2, 3, 4, 0x7E };
	pc_send(2, 0, 0);
	ticks += 500; settle();
	line_in(junk, sizeof junk);
	CHECK(ucfg == (1 | 578 << 1));
	ticks += 18;
	slow = 1; txlvl = 100;	/* the end of the last frame leaves first */
	link_time(ticks);
	link_tx(0);
	CHECK(ucfg == (1 | 578 << 1));
	slow = 0; txlvl = 0;
	back_to_text();
	/* a HELLO, and then nothing more from the PC */
	uint8_t h[5] = { 1, 0, 0x1E, 0x84, 0x80 };
	pc_send(0, h, 5); settle();
	CHECK(ucfg == (1 | 578 << 1));
	ticks += 517; settle();
	CHECK(ucfg == (1 | 578 << 1));
	ticks += 1; link_time(ticks);
	back_to_text();
	pc_send(0, h, 5); settle();
	pc_send(2, 0, 0);
	CHECK(ucfg == (1 | 578 << 1));
	outn = 0;
}

static void t_init(void)
{
	drv_init(0, 2, 2);
	amiga_csr0(1); settle();
	CHECK(net_rd(NET_CSR0) == 0x0181);
	amiga_csr0(0x42); settle();
	CHECK(net_rd(NET_CSR0) == 0x01F3);
	amiga_csr0(0x140); settle();
	CHECK(net_rd(NET_CSR0) == 0x0073);
	/* INIT without STOP does nothing */
	w16(0, 3); amiga_csr0(0x41); settle();
	CHECK(net_rd(NET_CSR0) == 0x0073);
	drv_init(3, 2, 2);
	amiga_csr0(3); settle();
	CHECK(net_rd(NET_CSR0) == 0x0183);
	/* STRT with nothing initialised after a card reset: no ring is touched */
	csr0 = 4; event = 0x10; settle();
	amiga_csr0(2); settle();
	mkframe(60, mac, 1);
	uint32_t f = net_count[NC_FILTER];
	pc_send(0x10, fr, 60);
	CHECK(net_count[NC_FILTER] == f + 1);
}

/* a frame of len bytes into buffers of size bytes at addr */
static void rx_one(unsigned len, unsigned size, unsigned addr, unsigned seed)
{
	unsigned total = (len < 60 ? 60 : len) + 4, need = (total + size - 1) / size, i;
	uint8_t want[1600];
	drv_init(0, 7, 0);	/* 128 receive descriptors do not fit: put them elsewhere */
	w16(16, 0x7C00);
	desc_lo = desc_hi = 0;
	for (i = 0; i < 128; i++) setdesc(0x7C00 + 8 * i, addr + i * size, 0x8000 | 0x5A, size);
	for (i = 0; i < 0x7000; i++) if (i >= 0x400) ram[i] = 0xEE;
	amiga_csr0(0x43); settle();
	mkframe(len, mac, seed);
	pc_send(0x10, fr, len);
	memset(want, 0, sizeof want);
	memcpy(want, fr, len);
	uint32_t crc = crc_bits(want, total - 4);
	for (i = 0; i < 4; i++) want[total - 4 + i] = crc >> 8 * i;
	CHECK(net_rd(NET_CSR0) == 0x05F3);
	CHECK(!memcmp(ram + addr, want, total));
	CHECK(ram[addr - 1] == 0xEE && ram[addr + total] == 0xEE);
	for (i = 0; i < need; i++)
		CHECK(r16(0x7C02 + 8 * i) == (0x5A | (i ? 0 : 0x200) | (i == need - 1 ? 0x100 : 0)));
	CHECK(r16(0x7C06 + 8 * (need - 1)) == total);
	CHECK(r16(0x7C02 + 8 * need) == 0x805A);
}

static void t_receive(void)
{
	static const unsigned lens[] = { 14, 59, 60, 61, 127, 128, 129, 600, 1513, 1514 };
	for (unsigned i = 0; i < sizeof lens / sizeof *lens; i++)
		for (unsigned odd = 0; odd < 2; odd++) {
			rx_one(lens[i], 1600, 0x1000 + odd, i);
			rx_one(lens[i], 128, 0x1000 + odd, i);
			rx_one(lens[i], 101, 0x1000 + odd, i);
		}
	/* the buffer goes over the end of the RAM */
	drv_init(0, 0, 0);
	setdesc(RXD, 0x7FF0, 0x8000, 1600);
	memset(ram + 0x300, 0, 0x100);
	amiga_csr0(0x43); settle();
	mkframe(60, mac, 3);
	pc_send(0x10, fr, 60);
	CHECK(!memcmp(ram + 0x7FF0, fr, 16) && !memcmp(ram, fr + 16, 44));
}

static void t_filter(void)
{
	static const struct { unsigned mode; int hash; uint8_t dst[6]; int take; } t[] = {
		{ 0, 0, { 0, 0x80, 0x10, 0x4F, 0x41, 1 }, 1 },
		{ 0, 0, { 0, 0x80, 0x10, 0x4F, 0x41, 2 }, 0 },
		{ 0, 0, { 255, 255, 255, 255, 255, 255 }, 1 },
		{ 0, 0, { 1, 0, 0x5E, 0, 0, 0xFB }, 0 },
		{ 0, 1, { 1, 0, 0x5E, 0, 0, 0xFB }, 1 },
		{ 0, 2, { 1, 0, 0x5E, 0, 0, 0xFB }, 0 },
		{ 0, 2, { 0, 0x80, 0x10, 0x4F, 0x41, 2 }, 0 },
		{ 0x8000, 0, { 0, 0x80, 0x10, 0x4F, 0x41, 2 }, 1 },
		{ 0x8000, 0, { 1, 0, 0x5E, 0, 0, 0xFB }, 1 },
	};
	for (unsigned i = 0; i < sizeof t / sizeof *t; i++) {
		drv_init(t[i].mode, 0, 0);
		unsigned bit = ~crc_bits(t[i].dst, 6) >> 26;
		if (t[i].hash == 1) w16(8 + bit / 16 * 2, 1 << bit % 16);
		if (t[i].hash == 2) {
			for (int k = 0; k < 8; k += 2) w16(8 + k, 0xFFFF);
			w16(8 + bit / 16 * 2, 0xFFFF ^ 1 << bit % 16);
		}
		setdesc(RXD, 0x1000, 0x8000, 1600);
		amiga_csr0(0x143); settle();
		mkframe(80, t[i].dst, i);
		pc_send(0x10, fr, 80);
		CHECK(!!(csr0 & CSR0_RINT) == t[i].take);
	}
}

static void t_ring_dry(void)
{
	drv_init(0, 1, 0);
	amiga_csr0(0x43); settle(); amiga_csr0(0x140);
	mkframe(300, mac, 1);
	pc_send(0x10, fr, 300);
	CHECK(net_rd(NET_CSR0) == 0x90F3);	/* ERR MISS INTR */
	amiga_csr0(0x1040);
	setdesc(RXD, 0x1000, 0x8000, 100);
	pc_send(0x10, fr, 300);
	CHECK(net_rd(NET_CSR0) == 0x04F3);
	CHECK(r16(RXD + 2) == 0x4600 && r16(RXD + 10) == 0);
	/* the next goes into the next descriptor */
	setdesc(RXD + 8, 0x2000, 0x8000, 1600);
	pc_send(0x10, fr, 300);
	CHECK(r16(RXD + 10) == 0x0300 && r16(RXD + 14) == 304 && !memcmp(ram + 0x2000, fr, 300));
	/* one descriptor, too small */
	drv_init(0, 0, 0);
	setdesc(RXD, 0x1000, 0x8000, 100);
	amiga_csr0(0x43); settle();
	pc_send(0x10, fr, 300);
	CHECK(r16(RXD + 2) == 0x4600 && (csr0 & CSR0_RXON));
}

static int eth_out(unsigned *pos, const uint8_t *want, unsigned len)
{
	uint8_t c[2100];
	int n = decode(pos, c);
	return n == (int)len + 1 && c[0] == 0x10 && !memcmp(c + 1, want, len);
}

static void t_transmit(void)
{
	unsigned pos = 0, i;
	drv_init(0, 0, 2);
	amiga_csr0(0x143); settle();
	outn = 0;
	/* one, at an odd address, length odd; under 60 bytes; chained in three; the longest */
	mkframe(333, pcmac, 5);
	memcpy(ram + 0x1001, fr, 333);
	setdesc(TXD, 0x1001, 0x8300 | 0x5C00 | 0x33, 333);
	settle();	/* no TDMD */
	CHECK(eth_out(&pos, fr, 333) && r16(TXD + 2) == 0x0333 && net_rd(NET_CSR0) == 0x03F3);
	setdesc(TXD + 8, 0x1001, 0x8300, 42);
	amiga_csr0(0x248); settle();
	CHECK(eth_out(&pos, fr, 42) && net_rd(NET_CSR0) == 0x03F3);
	setdesc(TXD + 24, 0x1001 + 33, 0x8000, 100);
	setdesc(TXD, 0x1001 + 133, 0x8100, 200);
	setdesc(TXD + 16, 0x1001, 0x8200, 33);
	amiga_csr0(0x48); settle();
	CHECK(eth_out(&pos, fr, 333));
	CHECK(r16(TXD + 18) == 0x0200 && r16(TXD + 26) == 0 && r16(TXD + 2) == 0x0100);
	mkframe(1514, pcmac, 6);
	memset(fr + 14, 0x7E, 1500);
	memcpy(ram + 0x1000, fr, 1514);
	for (i = 0; i < 4; i++) setdesc(TXD + 8 * i, 0x1000, 0x8300, 1514);
	slow = 1;	/* three fit in the FIFO and the memory, the fourth waits */
	amiga_csr0(0x48); settle(); service(); service(); service();
	CHECK(!(r16(TXD + 26) & 0x8000) && (r16(TXD + 2) & 0x8000));
	slow = 0; txlvl = 0; settle();
	for (i = 0; i < 4; i++) CHECK(eth_out(&pos, fr, 1514) && !(r16(TXD + 8 * i + 2) & 0x8000));
	/* too long */
	amiga_csr0(0x7F48);
	setdesc(TXD + 8, 0x1000, 0x8300, 1515);
	settle();
	CHECK(net_rd(NET_CSR0) == 0xC2F3 && r16(TXD + 10) == 0x0300);
	/* pieces without a start go back unused */
	setdesc(TXD + 16, 0x1000, 0x8000, 100);
	setdesc(TXD + 24, 0x1000, 0x8300, 100);
	settle();
	CHECK(eth_out(&pos, fr, 100) && r16(TXD + 18) == 0);
	/* no end */
	amiga_csr0(0x7F40);
	setdesc(TXD, 0x1000, 0x8200, 100);
	setdesc(TXD + 8, 0x1000, 0x0011, 100);
	settle();
	CHECK(r16(TXD + 2) == 0x0200 && r16(TXD + 10) == 0x4011 && r16(TXD + 14) == 0xC000);
	CHECK(net_rd(NET_CSR0) == 0x02E3 && pos == outn);
	/* DTCR: the driver's FCS goes, but not with ADD_FCS */
	drv_init(8, 0, 1);
	setdesc(TXD, 0x1000, 0x8300, 1518);
	setdesc(TXD + 8, 0x1000, 0xA300, 104);
	amiga_csr0(0x143); settle();
	CHECK(eth_out(&pos, fr, 1514));
	CHECK(eth_out(&pos, fr, 104));
	CHECK(pos == outn);
	outn = 0;
}

static void t_loop(void)
{
	uint32_t was;
	drv_init(0x44, 0, 0);
	setdesc(RXD, 0x2000, 0x8000, 1600);
	setdesc(TXD, 0x1000, 0x8300, 32);
	memcpy(ram + 0x1000, mac, 6); memcpy(ram + 0x1006, mac, 6);
	outn = 0;
	amiga_csr0(0x43); settle();
	CHECK(net_rd(NET_CSR0) == 0x07F3 && outn == 0);
	CHECK(r16(RXD + 2) == 0x0300 && r16(RXD + 6) == 36 && !memcmp(ram + 0x2000, ram + 0x1000, 32));
	was = crc_bits(ram + 0x1000, 32);
	CHECK(ram[0x2020] == (was & 0xFF) && ram[0x2023] == was >> 24);
	/* not addressed to us */
	drv_init(4, 0, 0);
	ram[0x1005]++;
	setdesc(RXD, 0x2000, 0x8000, 1600);
	setdesc(TXD, 0x1000, 0x8300, 32);
	amiga_csr0(0x43); settle();
	CHECK(net_rd(NET_CSR0) == 0x03F3 && r16(RXD + 2) == 0x8000);
}

/* a STOP at every possible access of the firmware during a receive and a transmit */
static void t_stop(void)
{
	uint8_t c[2100], d[4300];
	desc_after_stop = 0;
	mkframe(500, mac, 9);
	c[0] = 0x10; memcpy(c + 1, fr, 500);
	unsigned n = encode(d, c, 501);
	for (int k = 1; k < 900; k++) {
		drv_init(0, 3, 3);
		desc_lo = desc_hi = 0;
		for (int i = 0; i < 8; i++) setdesc(RXD + 8 * i, 0x1000 + 128 * i, 0x8000, 128);
		for (int i = 0; i < 8; i++) setdesc(TXD + 8 * i, 0x4000 + 128 * i, 0x8000 | (i == 0) << 9 | (i == 7) << 8, 128);
		amiga_csr0(0x41); settle();
		amiga_csr0(0x42);
		desc_lo = RXD; desc_hi = 0x300;
		memcpy(rxf, d, n); rxn = n;
		stop_at = k;
		service(); service(); service();
		if (!stop_at)
			CHECK(csr0 == 4);
		stop_at = 0;
		settle();
	}
	CHECK(desc_after_stop == 0);
	outn = 0;
}

/* the same during an INIT, alone and with a new INIT behind it, which has its receive ring elsewhere */
static void second_init(void)
{
	w16(16, RXD + 8);
	amiga_csr0(1);
}
static void t_stop_init(void)
{
	mkframe(80, mac, 2);
	for (int k = 1; k < 80; k++)
		for (int two = 0; two < 2; two++) {
			drv_init(0, 0, 0);
			desc_lo = desc_hi = 0;
			setdesc(RXD, 0x1000, 0x8000, 1600);
			setdesc(RXD + 8, 0x2000, 0x8000, 1600);
			memset(ram + 0x2000, 0, 80);
			amiga_csr0(4);
			amiga_csr0(1);
			stop_more = two ? second_init : 0;
			stop_at = k;
			settle(); settle();
			while (stop_at) tick();
			settle();
			CHECK(net_rd(NET_CSR0) == (two ? 0x0181 : 4));
			if (!two) continue;
			amiga_csr0(2);
			pc_send(0x10, fr, 80);
			CHECK(!memcmp(ram + 0x2000, fr, 80) && r16(RXD + 2) == 0x8000);
		}
	stop_more = 0;
}

/* a frame that stands still for 0.3 s is lost, also when the rest comes; a pause of 0.2 s is nothing */
static void t_standstill(void)
{
	uint8_t c[200], d[500];
	mkframe(80, mac, 2);
	c[0] = 0x10; memcpy(c + 1, fr, 80);
	unsigned n = encode(d, c, 81);
	uint32_t bad = net_count[NC_BAD];
	for (int pause = 34; pause <= 60; pause += 26) {
		drv_init(0, 0, 0);
		setdesc(RXD, 0x1000, 0x8000, 1600);
		amiga_csr0(0x43); settle();
		line_in(d, 40);
		ticks += pause; settle();
		line_in(d + 40, n - 40);
		CHECK(!!(csr0 & CSR0_RINT) == (pause == 34));
		CHECK((net_count[NC_BAD] == bad) == (pause == 34));
	}
	line_in(d, n);
	CHECK(csr0 & CSR0_RINT);
	outn = 0;
}

/* HELLO while connected, at every speed the PC uses; STREAM is not there yet: features 0, and its frames change nothing */
static void t_again(void)
{
	static const struct { uint32_t baud; unsigned step; } s[] = { { 1000000, 289 }, { 460800, 133 }, { 115200, 33 }, { 2000000, 578 } };
	uint8_t c[2100];
	for (int i = 0; i < 4; i++) {
		uint8_t h[5] = { 1, s[i].baud >> 24, s[i].baud >> 16, s[i].baud >> 8, s[i].baud };
		unsigned pos = 0;
		uint32_t bad = net_count[NC_BAD];
		pc_send(0x20, (const uint8_t *)"\0\0\0\0\0abc", 8);
		pc_send(0x21, (const uint8_t *)"\0\0\0\1\0", 5);
		outn = 0;
		pc_send(0, h, 5); settle();
		CHECK(ucfg == (1 | s[i].step << 1) && net_count[NC_BAD] == bad);
		CHECK(decode(&pos, c) == 13 && c[0] == 1 && !memcmp(c + 2, h + 1, 4) && c[12] == 0 && pos == outn);
		pc_send(2, 0, 0); settle();
		CHECK(pos == outn);
	}
	outn = 0;
}

static void t_damage(void)
{
	uint8_t c[2100], d[4300];
	uint32_t bad, got = 0, sent = 0;
	drv_init(0, 0, 0);
	amiga_csr0(0x43); settle();
	srand(4);
	bad = net_count[NC_BAD];
	for (int k = 0; k < 4000; k++) {
		unsigned len = 60 + rand() % 200, n, hit = rand() % 4;
		for (unsigned i = 0; i < len; i++) c[1 + i] = rand();
		c[0] = 0x10; memcpy(c + 1, mac, 6); memcpy(c + 7, pcmac, 6);
		n = encode(d, c, len + 1);
		if (hit == 1) d[1 + rand() % (n - 2)] ^= 1 << rand() % 8;
		if (hit == 2) { unsigned p = 1 + rand() % (n - 2), m = 1 + rand() % 3; if (p + m >= n - 1) m = 1; memmove(d + p, d + p + m, n - p - m); n -= m; }
		if (hit == 3) n = 1 + rand() % (n - 2);	/* cut off: the next frame's flag ends it */
		setdesc(RXD, 0x1000, 0x8000, 1600);
		amiga_csr0(0x440);
		line_in(d, n);
		if (csr0 & CSR0_RINT) {
			got++;
			CHECK(hit != 0 || r16(RXD + 6) == len + 4);
			CHECK(!memcmp(ram + 0x1000, c + 1, len));
		}
		sent += !hit;
	}
	CHECK(got >= sent * 99 / 100 && got <= sent + 20);
	CHECK(net_count[NC_BAD] - bad > 2000);
	printf("     damage: %u whole frames sent, %u delivered, %u dropped\n", sent, got, net_count[NC_BAD] - bad);
	/* too long, unknown type, content without a flag for ever */
	bad = net_count[NC_BAD];
	line_in((const uint8_t *)"\x7E", 1);
	memset(c, 0x55, sizeof c);
	c[0] = 0x10; line_in(d, encode(d, c, 1700));
	c[0] = 0x10; line_in(d, encode(d, c, 1516));
	c[0] = 0x33; line_in(d, encode(d, c, 20));
	CHECK(net_count[NC_BAD] - bad >= 3);
	memset(c, 0x55, 2000);
	for (int i = 0; i < 100; i++) line_in(c, 2000);
	line_in((const uint8_t *)"\x7E", 1);
	setdesc(RXD, 0x1000, 0x8000, 1600);
	amiga_csr0(0x440);
	mkframe(77, mac, 1); pc_send(0x10, fr, 77);
	CHECK(csr0 & CSR0_RINT);
	outn = 0;
}

/* ---- what net.c needs from the rest of the firmware */
unsigned short hosttest_timer(void) { return ticks; }
void hosttest_uart(int c) { (void)c; legacy++; }
void WaitTimer(unsigned long n) { waited += n; }
uint32_t hosttest_irq_save(void) { return 0; }
void hosttest_irq_restore(uint32_t s) { (void)s; }
void IrqSetHandler(unsigned bit, void (*h)(void)) { CHECK(bit == 5 && h); }
void IrqSetMode(unsigned bit, int level) { CHECK(bit == 5 && level); }
void IrqEnable(unsigned bit) { CHECK(bit == 5); irq_on = 1; }
void rv_putc(int c);

/* Contract 6.9 and 6.12: without the card one read of the ID and nothing
   else, ever; with it the power-up's card reset is taken like any other. */
static void t_boot(void)
{
	static const uint32_t other[] = { 0, 0xFFFF, 0xA264, 0x65A2, 0xFFFFA265 };
	unsigned i;

	for (i = 0; i < sizeof other / sizeof *other; i++) {
		card_id = other[i];
		accesses = 0;
		net_init();
		net_poll();
		CHECK(!net_putc('x'));
		rv_putc('x');
		CHECK(accesses == 1 && !irq_on && !waited && legacy == (int)i + 1);
	}
	card_id = NET_ID_VALUE;
	event = EV_RESET;
	net_init();
	CHECK(irq_on && macreg == 0x4F4101 && (ucfg & 1) && mark == 256 && (irqen & 1));
	lance_events();
	CHECK(!event && csr0 == 4);
}

int main(void)
{
	t_boot();	/* lance_init() and link_init() are in net_init() */
	t_text();
	t_hello();
	t_alive();
	t_init();
	t_receive();
	t_filter();
	t_ring_dry();
	t_transmit();
	t_loop();
	t_stop();
	t_stop_init();
	t_standstill();
	t_again();
	t_damage();
	printf("%s net_test: %d checks, %d failed\n", fails ? "FAIL" : "PASS", checks, fails);
	return fails != 0;
}
