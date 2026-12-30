// The real register file (rtl/net/a2065.v, Verilator) beside the model in card.cpp: every access goes to both, what they read is compared.
// Only the module's ports are used.  One access after the other: two in the same clock are the matter of the RTL's own bench.
#include "Va2065.h"
#include "card.h"
#include <cstdio>
#include "rtl_card.h"

static Va2065 *t;                                        // never deleted: Verilator's own statics go first at the end
static void clk() { t->clk = 1; t->eval(); t->clk = 0; t->eval(); }
static void idle(int n) { while (n--) clk(); }
static void gap() { static uint32_t r = 1; r = r * 1103515245 + 12345; idle(1 + (r >> 16) % 6); }     // the phase between the two sides changes with every access

void rtl::power_on(uint32_t mac, const uint8_t *was) {
	bool first = !t; if (first) t = new Va2065;
	t->rxd = 1; t->rst = 1; t->h_rst_n = 0; t->clk = 0; t->eval(); idle(8);
	t->h_rst_n = 1; idle(4);
	host(true, 0x10000 | 0x1c, mac & 0xffff); host(true, 0x10000 | 0x20, mac >> 16);
	t->rst = 0; idle(4);
	host(true, 0x10000 | 0x04, 0x1f);
	for (int w = 0; w < 0x4000; w++) if (first || was[2 * w] || was[2 * w + 1]) host(true, w * 4, 0);
}
void rtl::reset() { t->rst = 1; idle(4); t->rst = 0; idle(4); }
uint16_t rtl::host(bool wr, uint32_t a, uint16_t v) {
	t->h_addr = a >> 2; t->h_wr = wr; t->h_d = v; t->h_req = 1; t->eval();
	int n = 0;
	do { clk(); if (++n > 100) throw Fault{"rtl-host", "no h_ack"}; } while (!t->h_ack);
	uint16_t q = t->h_q;
	t->h_req = 0; t->h_wr = 0; t->eval(); gap();
	return q;
}
uint16_t rtl::amiga(bool wr, uint32_t a, uint16_t v, bool hi, bool lo) {
	t->addr = (a & 0xffff) >> 1; t->data_in = v; t->sel = 1; t->uds = hi; t->lds = lo; t->eval(); idle(1);
	if (wr) { t->hwr = hi; t->lwr = lo; } else t->rd = 1;
	t->eval(); idle(3);
	uint16_t q = t->data_out;
	t->rd = t->hwr = t->lwr = 0; t->eval(); idle(1);
	t->sel = 0; t->uds = t->lds = 0; t->eval(); gap();
	return q;
}
bool rtl::irq() { return t->irq; }
