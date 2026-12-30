/* A small LANCE after net-contract.md, written by the tester to prove the bench: standin_bug names a planted error.  Not the card's firmware. */
#include <string.h>
#include "net_hw.h"

const char *standin_bug = "";
#define BUG(n) (!strcmp(standin_bug, n))

static struct { unsigned base, len, at; } rx, tx;
static unsigned mode, inited, tdmd;
static uint8_t own[6];
static uint16_t ladrf[4];
uint32_t net_count[NC_N];

static uint32_t crc(const uint8_t *p, unsigned n)
{
	uint32_t c = ~0u;
	while (n--) {
		c ^= *p++;
		for (int i = 0; i < 8; i++)
			c = c >> 1 ^ (c & 1 ? 0xEDB88320u : 0);
	}
	return c;
}
static unsigned rd(unsigned a) { return net_ram_rd(a >> 1 & 0x3FFF); }
static uint8_t rb(unsigned a) { return a & 1 ? rd(a) : rd(a) >> 8; }
static void wb(unsigned a, uint8_t v) { net_ram_wr(a >> 1 & 0x3FFF, a & 1 ? (rd(a) & 0xFF00) | v : (rd(a) & 0xFF) | v << 8); }
static int stopped(void) { return !BUG("no-stop-check") && (net_rd(NET_EVENT) & (EV_STOP | EV_RESET)); }
static int wr(unsigned a, unsigned v) { if (stopped()) return 0; net_ram_wr(a >> 1 & 0x3FFF, v); return 1; }
static unsigned desc(unsigned base, unsigned n) { return base + n * 8; }

void lance_init(void) { memset(&rx, 0, sizeof rx); memset(&tx, 0, sizeof tx); mode = inited = 0; }

static void init_block(void)
{
	unsigned b = net_rd(NET_CSR1), i;
	mode = rd(b);
	for (i = 0; i < 6; i++)
		own[i] = rb(b + 2 + (BUG("padr-order") ? i : i ^ 1));
	for (i = 0; i < 4; i++)
		ladrf[i] = rd(b + 8 + 2 * i);
	rx.base = rd(b + 16) & 0x7FF8; rx.len = 1u << (rd(b + 18) >> 13);
	tx.base = rd(b + 20) & 0x7FF8; tx.len = 1u << (rd(b + 22) >> 13);
	if (BUG("tlen-minus-1") && tx.len > 1) tx.len--;
	if (!BUG("rx-pointer-kept")) rx.at = 0;
	tx.at = 0;
	rx.at %= rx.len;
	inited = 1;
	net_wr(NET_CSR0C, CSR0_STOP | (BUG("init-leaves-strt") ? 0 : CSR0_RXON | CSR0_TXON));
	net_wr(NET_CSR0, CSR0_INIT | (BUG("no-idon") ? 0 : CSR0_IDON));
}
static void start(void)
{
	if (!inited || (net_rd(NET_CSR0) & CSR0_STRT))
		return;
	net_wr(NET_CSR0C, CSR0_STOP);
	net_wr(NET_CSR0, CSR0_STRT | (mode & 2 ? 0 : CSR0_TXON) | (mode & 1 && !BUG("drx-ignored") ? 0 : CSR0_RXON));
}
void lance_events(void)
{
	unsigned e = net_rd(NET_EVENT) & 31, old = mode;
	/* STOP and reset are cleared alone and EVENT is read again: a clear of STOP and INIT together would also take a second STOP,
	   which the Amiga wrote after the read, and the INIT which that STOP has cancelled would be done */
	while (e & (EV_RESET | EV_STOP) && !BUG("clear-together")) {
		net_wr(NET_EVENT, e & (EV_RESET | EV_STOP));
		if (e & EV_RESET) lance_init();
		e = net_rd(NET_EVENT) & 31;
		if (e & (EV_RESET | EV_STOP) && !BUG("events-loop")) return;	/* the next call takes it */
	}
	net_wr(NET_EVENT, e);
	if (e & EV_RESET) lance_init();
	if (e & EV_STRT && BUG("strt-first")) start();
	if (e & EV_INIT && net_rd(NET_CSR0) & CSR0_STOP) {
		init_block();
		if (BUG("old-mode") && e & EV_STRT) { unsigned m = mode; mode = old; start(); mode = m; }
	}
	if (e & EV_STRT) start();
	if (e & EV_TDMD) tdmd = 1;
}

static int wanted(const uint8_t *f)
{
	static const uint8_t all[6] = { 255, 255, 255, 255, 255, 255 };
	unsigned h = crc(f, 6) >> 26;
	if (BUG("hash-order")) h = (h & 1) << 5 | (h & 2) << 3 | (h & 4) << 1 | (h & 8) >> 1 | (h & 16) >> 3 | h >> 5;
	if (BUG("prom-no-multicast") && f[0] & 1 && memcmp(f, all, 6)) return ladrf[h >> 4] >> (h & 15) & 1;
	return mode & 0x8000 || !memcmp(f, all, 6) || (f[0] & 1 ? ladrf[h >> 4] >> (h & 15) & 1 : !memcmp(f, own, 6) || BUG("no-filter"));
}
void lance_receive(uint8_t *f, unsigned len)
{
	unsigned done = 0, first = 1, d, st, size, i;
	uint32_t c;
	if (!(net_rd(NET_CSR0) & CSR0_RXON) || !wanted(f)) return;
	if (len < 60 && !BUG("no-pad")) { memset(f + len, 0, 60 - len); len = 60; }
	c = ~crc(f, len);
	for (i = 0; i < 4; i++) f[len + i] = c >> 8 * (BUG("fcs-order") ? 3 - i : i);
	if (!BUG("no-fcs")) len += 4;
	d = desc(rx.base, rx.at); st = rd(d + 2);
	if (!(st & 0x8000)) {
		net_wr(NET_CSR0, CSR0_MISS);
		net_count[NC_MISS]++;
		if (BUG("miss-advances")) rx.at = (rx.at + 1) % rx.len;
		return;
	}
	if (BUG("rint-early")) net_wr(NET_CSR0, CSR0_RINT);
	for (;;) {
		unsigned next = (rx.at + 1) % rx.len, s2 = 0, buf = rd(d);
		size = 0x10000 - rd(d + 4);
		for (i = 0; i < size && done < len; i++) {
			if (!(i & 63) && stopped()) return;
			wb(buf + i, f[done++]);
		}
		st = (st & 0xFF) | (first && !BUG("no-stp") ? 0x200 : 0);
		first = 0;
		if (done >= len) {
			st |= 0x100;
			if (BUG("own-before-length")) { wr(d + 2, st); wr(d + 6, len); }
			else if (!wr(d + 6, len) || !wr(d + 2, st)) return;
			rx.at = next;
			break;
		}
		s2 = rd(desc(rx.base, next) + 2);
		if (!(s2 & 0x8000)) st |= BUG("rx-overrun-silent") ? 0x100 : 0x4400;
		if (!wr(d + 2, st)) return;
		rx.at = BUG("chain-same") ? rx.at : next;
		if (!(s2 & 0x8000)) break;
		d = desc(rx.base, next); st = s2;
	}
	net_count[NC_RX]++;
	if (!BUG("rint-early") && !BUG("no-rint")) net_wr(NET_CSR0, CSR0_RINT);
}

int lance_transmit(void)
{
	static uint8_t f[ETH_MAX + 6];
	unsigned at = tx.at, st, st0, i, n = 0, size, buf, k = 0, broken = 0;
	if (!(net_rd(NET_CSR0) & CSR0_TXON)) return 0;
	if (BUG("tdmd-only") && !tdmd) return 0;
	if (!net_eth_room() && !BUG("room-ignored")) return 0;
	st0 = st = rd(desc(tx.base, at) + 2);
	if (!(st & 0x8000)) {
		tdmd = 0;
		if (BUG("tx-walks")) for (i = 0; i < tx.len; i++) if (rd(desc(tx.base, i) + 2) & 0x8000) tx.at = i;
		return 0;
	}
	if (!(st & 0x200) && !BUG("no-stp-waits")) {
		if (!wr(desc(tx.base, at) + 2, st & 0x7FFF)) return 0;
		tx.at = (at + 1) % tx.len;
		return 1;
	}
	for (; k < tx.len || BUG("tx-no-ring-end"); k++) {
		unsigned d = desc(tx.base, (at + k) % tx.len);
		st = rd(d + 2);
		if (!(st & 0x8000)) { broken = 1; break; }
		size = 0x10000 - rd(d + 4);
		buf = rd(d);
		if (!(BUG("tx-first-only") && k)) for (i = 0; i < size && i < 4096; i++) { if (n < sizeof f) f[n] = rb(buf + i); n++; }
		if (st & 0x100) { k++; break; }
	}
	if (mode & 8 && !(st0 & 0x2000) && !BUG("dtcr-ignored")) n -= 4;
	if (stopped()) return 0;
	if (broken) {				/* as UAE: in the descriptor that is not ours */
		unsigned d = desc(tx.base, (at + k) % tx.len);
		if (BUG("chain-error-lost")) ;
		else if (!wr(d + 6, rd(d + 6) | 0xC000) || !wr(d + 2, rd(d + 2) | 0x4000)) return 0;
		net_wr(NET_CSR0C, CSR0_TXON);
	}
	else if (n > ETH_MAX) net_wr(NET_CSR0, CSR0_BABL);
	else if (n < ETH_MIN) ;
	else if (mode & 4 && !BUG("loop-to-line")) lance_receive(f, n);
	else if (n < 60 && BUG("short-refused")) net_wr(NET_CSR0C, CSR0_TXON);
	else net_eth_send(f, n);
	if (BUG("tx-release-first")) k = 1;
	if (BUG("tint-early")) net_wr(NET_CSR0, CSR0_TINT);
	while (k--) {
		unsigned d = desc(tx.base, (at + k) % tx.len);
		if (!wr(d + 2, BUG("tx-status-lost") ? 0 : rd(d + 2) & 0x23FF)) return 0;
		tx.at = (tx.at + 1) % tx.len;
	}
	net_count[NC_TX]++;
	if (!BUG("tint-early")) net_wr(NET_CSR0, CSR0_TINT);
	return 1;
}
