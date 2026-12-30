#include "glue.h"
#include "card.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <mutex>
extern "C" {
#include "net_hw_c.h"
}
static bool env(const char *n, const char *v) { const char *e = getenv(n); return e && !strcmp(e, v); }
static bool on() { static bool v = env("A2065_CARD", "lance"); return v; }   // asked for before glue_on has its value
bool glue_on = on();
static std::mutex lock;                           // the emulator's thread and slirp's
static std::vector<Frame> waiting;
static FILE *trace_file() { static FILE *f = getenv("A2065_TRACE") && *getenv("A2065_TRACE") ? fopen(getenv("A2065_TRACE"), "w") : nullptr; return f; }
void glue_trace(const char *k, uint32_t a, uint32_t v) {
	FILE *f = trace_file(); if (!f) return;
	std::lock_guard<std::mutex> l(lock);
	if (*k == 'r' || *k == 'q') fprintf(f, "%s %04X # %04X\n", k, a, v); else fprintf(f, "%s %04X %0*X\n", k, a, *k == 'w' ? 4 : 2, v & (*k == 'w' ? 0xffff : 0xff));
	fflush(f);
}
void glue_trace_rx(const uint8_t *p, int n) {
	FILE *f = trace_file(); if (!f) return;
	std::lock_guard<std::mutex> l(lock);
	fprintf(f, "raw "); for (int i = 0; i < n; i++) fprintf(f, "%02X", p[i]); fprintf(f, "\n"); fflush(f);
}

extern "C" {
uint32_t net_rd(unsigned off) { return card::fw_reg_r(off); }
void net_wr(unsigned off, uint32_t v) { card::fw_reg_w(off, v); }
uint32_t net_ram_rd(unsigned n) { return card::fw_ram_r(n & 0x3fff); }
void net_ram_wr(unsigned n, uint32_t v) { card::fw_ram_w(n, v); }
int net_eth_room(void) { return line_room(); }
void net_eth_send(const uint8_t *f, unsigned len) { line_tx(f, len); }
}
template <class F> static void guard(F f) {       // what the watch in card.cpp finds is said, and the card goes on
	try { f(); } catch (Fault &e) { for (FILE *o : { stderr, trace_file() }) if (o) fprintf(o, "# FAULT %s: %s\n", e.check.c_str(), e.text.c_str()); }
}
static void pass() {
	card::accesses = 0;                       // its limit is for the bench
	guard([] { lance_events(); });
	for (;;) {
		Frame f;
		{ std::lock_guard<std::mutex> l(lock); if (waiting.empty()) break; f = waiting.front(); waiting.erase(waiting.begin()); }
		if (f.size() < 14 || f.size() > 1514) continue;
		size_t n = f.size(); f.resize((n < 60 ? 60 : n) + 4);
		guard([&] { lance_receive(f.data(), n); });
	}
	guard([] { for (int n = 0; n < 200 && lance_transmit(); n++) {} card::idle_check(); });
}
uint8_t *glue_ram() { static uint8_t own[0x8000]; return on() ? card::ram() : own; }
void glue_reset(uint32_t mac) {
	static bool once;
	if (!once) { once = true; card::power_on(mac); lance_init(); fprintf(stderr, "A2065: %s\n", glue_on ? "lance.c" : "UAE's own"); }
	card::reset(); if (glue_on) pass();
}
uint16_t glue_r(uint32_t a) { return card::r16(a); }
void glue_w(uint32_t a, uint16_t v) { card::w16(a, v); }   // the firmware comes later, at the next line: nearer to the board
void glue_poll() { pass(); }
bool glue_irq() { return card::irq(); }
void glue_rx(const uint8_t *f, int len) { std::lock_guard<std::mutex> l(lock); if (waiting.size() < 32) waiting.emplace_back(f, f + len); }
