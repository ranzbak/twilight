// The OpenAARS's network card in FS-UAE with its real line: the register file of sim/net_uae/card.cpp, the firmware's lance.c and
// link.c, and the serial port as a pty, to which the real openaars-net connects.  Takes the place of sim/net_uae's glue.cpp and line.cpp.
//   OA_PORT=<path>      symbolic link to the pty, for --port
//   OA_STATS=<file>     the firmware's counters, once a second
//   OA_LOSE=<n>:<seed>  bytes lost of a million, each way
#include "glue.h"
#include "card.h"
#include <asm/termbits.h>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <fcntl.h>
#include <random>
#include <sys/ioctl.h>
#include <unistd.h>
extern "C" {
#include "net_hw_c.h"
#include "link.h"
int posix_openpt(int); int grantpt(int); int unlockpt(int); char *ptsname(int);
}
bool glue_on = true;
static int pty = -1, lose; static std::mt19937 dice;
static std::deque<uint8_t> in, out;               // the FIFOs of the UART: 4 KB and 2 KB
static unsigned step = 33; static bool enabled;
static long overrun, lost, faults, bytes_in, bytes_out; static double can_in, can_out;

static long lines;                                // the Amiga's time: a slow emulator has a slow line
static double now() { return lines / 15625.; }
static double rate() { return 28359380. * step / 8192 / 10; }      // bytes a second
static bool same_speed() {                        // the other side's setting; a wrong one gives no byte
	termios2 t; if (ioctl(pty, TCGETS2, &t)) return false;
	return t.c_ospeed > rate() * 9.8 && t.c_ospeed < rate() * 10.2;
}
static bool gone() { return lose && int(dice() % 1000000) < lose && ++lost; }

extern "C" {
uint32_t net_rd(unsigned off) {
	auto pop = [] { uint32_t v = in.front(); in.pop_front(); return v; };
	switch (off) {
	case NET_UDATA: return in.empty() ? 0 : 0x100 | pop();
	case NET_UDATA2: if (in.size() < 2) return 0; { uint32_t v = pop() << 8; return v | pop(); }
	case NET_RXLVL: return in.size();
	case NET_TXFREE: return (2048 - out.size()) | (out.empty() ? 0 : TXFREE_BUSY);
	case NET_UERR: return overrun > 255 ? 255 : overrun;
	}
	return card::fw_reg_r(off);
}
void net_wr(unsigned off, uint32_t v) {
	auto push = [](uint8_t c) { if (out.size() < 2048) out.push_back(c); };
	switch (off) {
	case NET_UDATA: push(v); return;
	case NET_UDATA2: push(v >> 8); push(v); return;
	case NET_RXLVL: if (v & 1) in.clear(); return;
	case NET_UCFG: enabled = v & 1; step = v >> 1 & 0x7ff; return;
	case NET_UERR: overrun = 0; return;
	case NET_IRQEN: case NET_RXMARK: return;
	}
	card::fw_reg_w(off, v);
}
uint32_t net_ram_rd(unsigned n) { return card::fw_ram_r(n & 0x3fff); }
void net_ram_wr(unsigned n, uint32_t v) { card::fw_ram_w(n, v); }
}
template <class F> static void guard(F f) {       // what the watch in card.cpp finds
	try { f(); } catch (Fault &e) { faults++; fprintf(stderr, "# FAULT %s: %s\n", e.check.c_str(), e.text.c_str()); }
}
static void line() {
	static double last = now(); double t = now(), d = (t - last) * rate(); last = t;
	bool same = same_speed(); uint8_t b[4096];
	can_in = in.empty() && can_in > 64 ? d + 64 : can_in + d; can_out = out.empty() ? d : can_out + d;
	if (can_in > 4000) can_in = 4000;         // an emulator that stood still
	if (can_out > 4000) can_out = 4000;
	int n = can_in >= 1 ? read(pty, b, size_t(can_in)) : 0;
	if (n > 0) { can_in -= n; bytes_in += n; }
	for (int i = 0; same && i < n; i++) if (gone()) {} else if (in.size() < 4096) in.push_back(b[i]); else overrun++;
	n = 0; while (n < can_out && n < int(out.size()) && n < int(sizeof b)) { b[n] = out[n]; n++; }
	if (n && enabled) {
		int k = 0; for (int i = 0; i < n; i++) if (same && !gone()) b[k++] = b[i];
		if (k && write(pty, b, k) != k) lost++;
		out.erase(out.begin(), out.begin() + n); can_out -= n; bytes_out += n;
	}
}
static void stats(double t) {
	static double next; static const char *name = getenv("OA_STATS"); if (!name || t < next) return; next = t + 1;
	FILE *f = fopen(name, "w"); if (!f) return;
	fprintf(f, "tx %u rx %u miss %u filter %u txerr %u bad %u overrun %ld lost %ld faults %ld in %ld out %ld\n", net_count[NC_TX], net_count[NC_RX],
		net_count[NC_MISS], net_count[NC_FILTER], net_count[NC_TXERR], net_count[NC_BAD], overrun, lost, faults, bytes_in, bytes_out);
	fclose(f);
}
uint8_t *glue_ram() { return card::ram(); }
void glue_reset(uint32_t mac) {
	static bool once;
	if (!once) {
		once = true; unsigned seed = 1; if (const char *e = getenv("OA_LOSE")) sscanf(e, "%d:%u", &lose, &seed); dice.seed(seed);
		pty = posix_openpt(O_RDWR | O_NOCTTY | O_NONBLOCK); grantpt(pty); unlockpt(pty);
		static int keep = open(ptsname(pty), O_RDWR | O_NOCTTY); (void)keep;      // else a read says "gone" while nobody has it open
		termios2 t; ioctl(keep, TCGETS2, &t); t.c_iflag = t.c_oflag = t.c_lflag = 0; ioctl(keep, TCSETS2, &t);
		if (const char *p = getenv("OA_PORT")) if (symlink(ptsname(pty), p)) perror(p);
		card::power_on(mac); lance_init();
		uint8_t m[6] = { 0, 0x80, 0x10, uint8_t(mac >> 16), uint8_t(mac >> 8), uint8_t(mac) };
		link_init(m); fprintf(stderr, "A2065: lance.c and link.c on %s\n", ptsname(pty));
	}
	card::reset(); guard([] { lance_events(); });
}
uint16_t glue_r(uint32_t a) { return card::r16(a); }
void glue_w(uint32_t a, uint16_t v) { card::w16(a, v); }
void glue_poll() {                                // once a raster line, as net.c's service()
	lines++; double t = now(); line(); link_time(uint16_t(uint64_t(t / 0.005805))); card::accesses = 0;
	guard([] { lance_events(); }); guard([] { link_rx(); }); guard([] { for (int n = 0; n < 4 && lance_transmit(); n++) {} }); guard([] { link_tx(0); });
	stats(t);
}
bool glue_irq() { return card::irq(); }
void glue_rx(const uint8_t *, int) {}
void glue_trace(const char *, uint32_t, uint32_t) {}
void glue_trace_rx(const uint8_t *, int) {}
void line_tx(const uint8_t *, int) {}
bool line_room() { return true; }
void line_got(const uint8_t *, int) {}            // slirp has no part in this
void line_before() {}
void line_look(bool) {}
void line_w(uint32_t, uint16_t) {}
void line_r(uint32_t, uint16_t) {}
