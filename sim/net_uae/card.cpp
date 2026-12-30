// The register file as net-contract.md has it, for firmware that runs on the PC; and a watch on what the firmware writes.
#include "card.h"
#ifdef RTL
#include "rtl_card.h"
#endif
#include <cstdio>
#include <cstring>
using std::string;

uint32_t crc32_le(const uint8_t *p, int n) {
	uint32_t c = ~0u;
	while (n--) { c ^= *p++; for (int i = 0; i < 8; i++) c = c >> 1 ^ (c & 1 ? 0xedb88320 : 0); }
	return c;
}
int ladrf_bit(const uint8_t *mac) { return crc32_le(mac, 6) >> 26; }

namespace card {
string bug;
unsigned long activity, accesses, misses, taken;
void (*between)();
void (*on_event_clear)(uint16_t);
bool watch = true;
static uint8_t mem[0x8000];
static void access() {
	if (++accesses > 50000000) throw Fault{"no-end", "50 million accesses by the firmware"};
	if (between) between();
}
static uint16_t c0, c1, c2, c3, rap, ev;
static uint32_t mac;
// The watch: rings of the last INIT.  The firmware may write only into a descriptor it owns and into the buffer of a receive descriptor it owns.
static struct { uint32_t rx, tx; int rlen, tlen; bool on; } ring;
static int released[2];                                  // since the last RINT, TINT

static uint16_t g(uint32_t a) { a &= 0x7ffe; return mem[a] << 8 | mem[a + 1]; }
static uint16_t sources() { return c0 & (BABL | MISS | MERR | RINT | TINT | IDON | (bug == "intr-cerr" ? CERR : 0)); }
static bool m_irq() { return (c0 & INEA) && sources(); }
bool event_pending() { return ev; }
uint8_t *ram() { return mem; }

static void m_reset() { c0 = STOP; c1 = c2 = c3 = rap = 0; ev = EV_RESET; ring.on = false; ring.rlen = 0; released[0] = released[1] = 0; }
static void m_power_on(uint32_t m) { memset(mem, 0, sizeof mem); m_reset(); ev = 0; mac = m; activity = accesses = misses = taken = 0; between = nullptr; watch = true; }

static uint16_t csr0() { return c0 | (c0 & (BABL | CERR | MISS | MERR) ? ERR : 0) | (sources() ? INTR : 0); }
uint16_t fw_csr0() { return csr0(); }
static uint16_t m_r16(uint32_t a) {
	a &= 0xfffe;
	if (a >= RAM) return g(a);
	if (a == RAP) return rap;
	if (a != RDP) return 0;
	return rap == 0 ? csr0() : rap == 1 ? c1 : rap == 2 ? c2 : c3;
}
static uint8_t m_r8(uint32_t a) {
	a &= 0xffff;
	if (a >= RAM) return mem[a - RAM];
	if (a >= 0x40) return 0;
	static const int at[] = { 0x00, 0x04, 0x10, 0x14, 0x18, 0x1c, 0x20, 0x24 };
	const uint8_t val[] = { 0xc1, 0x70, 0x02, 0x02, 0x10, uint8_t(mac >> 16), uint8_t(mac >> 8), uint8_t(mac) };
	for (int i = 0; i < 8; i++) for (int lo = 0; lo < 2; lo++) if (a == uint32_t(at[i] + 2 * lo)) {
		uint8_t n = lo ? val[i] << 4 : val[i] & 0xf0;
		return at[i] ? ~n : n;
	}
	return 0xff;
}
static void m_w8(uint32_t a, uint8_t v) { a &= 0xffff; if (a >= RAM) mem[a - RAM] = v; }

static void m_w16(uint32_t a, uint16_t v) {
	a &= 0xfffe;
	if (a >= RAM) { mem[a - RAM] = v >> 8; mem[a - RAM + 1] = v; return; }
	if (a == RAP) { rap = v & 3; return; }
	if (a != RDP) return;
	if (rap) {
		if (!(c0 & STOP) && bug != "csr-while-running") return;
		if (rap == 1) c1 = v & (bug == "csr1-mask" ? 0xffff : 0xfffe);
		if (rap == 2) c2 = v & 0xff;
		if (rap == 3) c3 = v & 7;
		return;
	}
	c0 = (c0 & ~INEA) | (v & INEA);
	c0 &= ~(v & 0x7f00);
	if (v & STOP) {
		if (!(c0 & STOP)) { c0 = STOP; if (bug != "stop-keeps-csr3") c3 = 0; }
		// Also if STOP is still 1: the firmware may be in the middle of an INIT that has not cleared it yet.
		if (bug == "stop-keeps-events") ev |= EV_STOP; else ev = (ev & EV_RESET) | EV_STOP;
		ring.on = false; released[0] = released[1] = 0;
		return;
	}
	if (v & INIT) {
		ev |= EV_INIT;
		if (c0 & STOP) {
			uint32_t ib = c1;
			ring = { g(ib + 16) & 0x7ff8u, g(ib + 20) & 0x7ff8u, 1 << (g(ib + 18) >> 13), 1 << (g(ib + 22) >> 13), true };
		}
	}
	if (v & STRT) { ev |= EV_STRT; if (ring.rlen) ring.on = true; }
	if (v & TDMD) ev |= EV_TDMD;
}

static uint16_t m_fw_reg_r(int off) {
	access();
	switch (off) {
	case 0x00: return 0xa265;
	case 0x04: return ev;
	case 0x08: return csr0();
	case 0x10: return c1;
	case 0x14: return c2;
	case 0x18: return c3;
	}
	return 0;
}
static void m_fw_reg_w(int off, uint16_t v) {
	access();
	if (off == 0x04 && on_event_clear) on_event_clear(v);
	bool blocked = (ev & (EV_STOP | EV_RESET)) && bug != "no-stop-guard";
	switch (off) {
	case 0x04: ev &= ~(blocked && bug != "clear-while-stop" ? v & (EV_STOP | EV_RESET) : v); break;    // logic 8
	case 0x08: if (blocked) break;
		v &= 0x7f33;
		for (int t = 0; t < 2; t++) if (v & (t ? TINT : RINT)) {
			if (!released[t] && ring.on && watch) throw Fault{"irq-without-release", t ? "TINT set, but no transmit descriptor was given back" : "RINT set, but no receive descriptor was given back"};
			released[t] = 0;
		}
		if (v & MISS) misses++;
		if (v & ~c0) activity++;
		c0 |= v; break;
	case 0x0c: if (blocked) break;
		if (v & c0 & 0x7f37) activity++;
		c0 &= ~(v & 0x7f37); break;
	case 0x1c: mac = (mac & 0xff0000) | v; break;
	case 0x20: mac = (mac & 0xffff) | (v & 0xff) << 16; break;
	}
}
static uint16_t m_fw_ram_r(int w) { access(); return g(w * 2); }
static void m_fw_ram_w(int w, uint16_t v) {
	access();
	if (w < 0 || w >= 0x4000) throw Fault{"ram-address", "the firmware writes card RAM word " + std::to_string(w)};
	uint32_t a = w * 2;
	if (ring.on && watch) {
		bool may[2] = { v >> 8 == mem[a], (v & 255) == mem[a + 1] };    // a byte that keeps its value: half a word at an odd buffer's end
		for (int t = 0; t < 2; t++) for (int i = 0; i < (t ? ring.tlen : ring.rlen); i++) {
			uint32_t d = ((t ? ring.tx : ring.rx) + i * 8) & 0x7fff;
			uint16_t s = g(d + 2);
			if (!(s & 0x8000)) {                     // the one thing written into a descriptor of the host: the error of a broken transmit chain, as UAE
				if (t && ((a == d + 2 && v == (s | 0x4000)) || (a == d + 6 && v == (g(d + 6) | 0xc000)))) may[0] = may[1] = true;
				continue;
			}
			if (a >= d && a < d + 8) { may[0] = may[1] = true; if (a == d + 2 && !(v & 0x8000)) released[t]++, taken += !t; }
			else if (!t) for (int k = 0; k < 2; k++) may[k] |= ((a + k - g(d)) & 0x7fff) < 0x10000u - g(d + 4);
		}
		if (!may[0] || !may[1]) { char b[80]; snprintf(b, sizeof b, "the firmware writes $%04X = $%04X, which it does not own", a + RAM, v); throw Fault{"write-not-owned", b}; }
	}
	activity++;
	mem[a] = v >> 8; mem[a + 1] = v;
}
void idle_check() {
	if (!watch) return;
	for (int t = 0; t < 2; t++) if (released[t])
		throw Fault{"release-without-irq", t ? "a transmit descriptor was given back and no TINT followed" : "a receive descriptor was given back and no RINT followed"};
}

// What the bench calls: the model, and beside it the RTL if there is one.
#ifdef RTL
static void same(const char *check, const char *what, uint32_t a, unsigned model, unsigned real) {
	if (model == real) return;
	char b[120]; snprintf(b, sizeof b, "%s $%04X: the model %04X, the RTL %04X", what, a, model, real); throw Fault{check, b};
}
static void same_irq() { same("rtl-irq", "interrupt, CSR0", csr0(), m_irq(), rtl::irq()); }
void power_on(uint32_t m) { rtl::power_on(m, mem); m_power_on(m); }
void reset() { rtl::reset(); m_reset(); same_irq(); }
bool irq() { same_irq(); return m_irq(); }
uint16_t r16(uint32_t a) { uint16_t v = m_r16(a); same("rtl-read", "word read", a, v, rtl::amiga(false, a, 0, true, true)); return v; }
uint8_t r8(uint32_t a) { uint8_t v = m_r8(a); uint16_t q = rtl::amiga(false, a, 0, !(a & 1), a & 1); same("rtl-read", "byte read", a, v, a & 1 ? q & 255 : q >> 8); return v; }
void w16(uint32_t a, uint16_t v) { m_w16(a, v); rtl::amiga(true, a, v, true, true); same_irq(); }
void w8(uint32_t a, uint8_t v) { m_w8(a, v); rtl::amiga(true, a, v * 257, !(a & 1), a & 1); same_irq(); }
// the model lets the Amiga in first (between), then both do the access
uint16_t fw_reg_r(int off) { uint16_t v = m_fw_reg_r(off); same("rtl-host", "firmware reads register", off, v, rtl::host(false, 0x10000 | off, 0)); return v; }
void fw_reg_w(int off, uint16_t v) { m_fw_reg_w(off, v); rtl::host(true, 0x10000 | off, v); same("rtl-host", "CSR0 after a write to register", off, csr0(), rtl::host(false, 0x10008, 0)); same_irq(); }
uint16_t fw_ram_r(int w) { uint16_t v = m_fw_ram_r(w); same("rtl-host", "firmware reads RAM word", w, v, rtl::host(false, w * 4, 0)); return v; }
void fw_ram_w(int w, uint16_t v) { m_fw_ram_w(w, v); rtl::host(true, w * 4, v); }
void verify() { for (int w = 0; w < 0x4000; w++) same("rtl-ram", "RAM word", w, g(w * 2), rtl::host(false, w * 4, 0)); }
#else
void power_on(uint32_t m) { m_power_on(m); }
void reset() { m_reset(); }
bool irq() { return m_irq(); }
uint16_t r16(uint32_t a) { return m_r16(a); }
uint8_t r8(uint32_t a) { return m_r8(a); }
void w16(uint32_t a, uint16_t v) { m_w16(a, v); }
void w8(uint32_t a, uint8_t v) { m_w8(a, v); }
uint16_t fw_reg_r(int off) { return m_fw_reg_r(off); }
void fw_reg_w(int off, uint16_t v) { m_fw_reg_w(off, v); }
uint16_t fw_ram_r(int w) { return m_fw_ram_r(w); }
void fw_ram_w(int w, uint16_t v) { m_fw_ram_w(w, v); }
void verify() {}
#endif
}
