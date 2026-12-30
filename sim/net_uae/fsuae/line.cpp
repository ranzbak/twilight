// The Ethernet line of both cards in FS-UAE (UAE's own and ours), so that they are tested alike: what may pass, a speed, lost frames, and what the rings look like.
//   A2065_LINE=<bytes a second, 0 = no limit>:<frames lost of 1000>:<seed>      A2065_STATS=<file>, written once a second
#include "glue.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <mutex>
#include <random>
#include <vector>
typedef std::vector<uint8_t> Bytes;
static int rate, lose; static std::mt19937 dice;
static std::mutex lock;                           // slirp's thread brings frames
struct Way { std::deque<Bytes> q; double credit = 0; long frames = 0, bytes = 0, lost = 0, full = 0; size_t most = 0; } out, in;
static long lines, forbidden, inits, stops, polls_miss, csr_reads; static unsigned csr_bits;
static uint16_t rap, csr1;
struct Ring { int base = 0, len = 0; long released = 0, errors = 0, hist[129] = {}; unsigned bits = 0; bool own[128] = {}; } tx, rx;
static bool running;
static uint8_t *ram() { static uint8_t *r = glue_ram(); return r; }
static int g(int a) { a &= 0x7fff; return ram()[a] << 8 | ram()[(a + 1) & 0x7fff]; }

// Only the emulator's own 10.0.2.2 (this PC's loopback) and DHCP: slirp would carry everything else, names too, to the network.
static bool allowed(const uint8_t *f, int n) {
	if (n < 34) return false;
	int type = f[12] << 8 | f[13];
	if (type == 0x806) return true;
	static const uint8_t gw[4] = { 10, 0, 2, 2 }, all[4] = { 255, 255, 255, 255 };
	return type == 0x800 && (!memcmp(f + 30, gw, 4) || (!memcmp(f + 30, all, 4) && f[23] == 17 && n >= 38 && f[36] == 0 && f[37] == 67));
}
static void put(Way &w, const uint8_t *f, int n, size_t room) {
	w.frames++; w.bytes += n;
	if (int(dice() % 1000) < lose) { w.lost++; return; }
	if (w.q.size() >= room) { w.full++; return; }
	w.q.emplace_back(f, f + n); w.most = std::max(w.most, w.q.size());
}
void line_tx(const uint8_t *f, int n) {
	std::lock_guard<std::mutex> l(lock);
	if (!allowed(f, n)) { forbidden++; return; }
	put(out, f, n, 256);
}
bool line_room() { return !rate || out.q.size() < 2; }
void line_got(const uint8_t *f, int n) { std::lock_guard<std::mutex> l(lock); put(in, f, n, 256); }
static bool next(Way &w, Bytes &f) {
	std::lock_guard<std::mutex> l(lock);
	if (w.q.empty() || (rate && w.credit <= 0)) return false;
	f = std::move(w.q.front()); w.q.pop_front(); w.credit -= f.size(); return true;
}
static void look(Ring &r, bool after) {           // called before and behind the card's work: the driver cannot get between
	for (int i = 0; i < r.len; i++) {
		int s = g(r.base + 8 * i + 2); bool o = s & 0x8000;
		if (after && r.own[i] && !o) { r.released++; r.bits |= s; if (s & 0x4000) r.errors++; }
		r.own[i] = o;
	}
}
void line_look(bool after) { if (running) { look(tx, after); look(rx, after); } }
static void write() {
	static const char *name = getenv("A2065_STATS"); if (!name) return;
	FILE *f = fopen(name, "w"); if (!f) return;
	fprintf(f, "%.0f s, INIT %ld, STOP %ld; CSR0 read %ld times, bits seen %04X, with MISS %ld\n", lines / 15625., inits, stops, csr_reads, csr_bits, polls_miss);
	for (Way *w : { &out, &in }) fprintf(f, "%s: %ld frames, %ld bytes, %ld lost on purpose, %ld lost because the line was full, at most %zu waiting\n",
		w == &out ? "from the Amiga" : "to the Amiga", w->frames, w->bytes, w->lost, w->full, w->most);
	fprintf(f, "not let through: %ld\n", forbidden);
	for (Ring *r : { &tx, &rx }) {
		fprintf(f, "%s ring of %d: %ld given back, %ld with ERR, status bits %04X; lines with that many owned by the card:", r == &tx ? "transmit" : "receive", r->len, r->released, r->errors, r->bits);
		for (int i = 0; i <= r->len; i++) if (r->hist[i]) fprintf(f, " %d:%ld", i, r->hist[i]);
		fprintf(f, "\n");
	}
	fclose(f);
}
void line_before() {
	static bool once;
	if (!once) { once = true; unsigned seed = 1; if (const char *e = getenv("A2065_LINE")) sscanf(e, "%d:%d:%u", &rate, &lose, &seed); dice.seed(seed); }
	if (++lines % 15625 == 0) write();
	double c = rate / 15625.;
	for (Way *w : { &out, &in }) w->credit = w->q.empty() ? std::min(w->credit + c, c) : w->credit + c;
	line_look(false);
	if (running) for (Ring *r : { &tx, &rx }) { int own = 0; for (int i = 0; i < r->len; i++) own += r->own[i]; r->hist[own]++; }
	for (Bytes f; next(out, f);) line_out(f.data(), f.size());
	for (Bytes f; next(in, f);) line_in(f.data(), f.size());
}
void line_w(uint32_t a, uint16_t v) {
	if (a == 0x4002) { rap = v & 3; return; }
	if (a != 0x4000) return;
	if (rap == 1) csr1 = v;
	if (rap) return;
	if (v & 4) { stops++; running = false; }
	else if (v & 1) {
		inits++; running = true;
		rx.base = g(csr1 + 16); rx.len = 1 << (g(csr1 + 18) >> 13); tx.base = g(csr1 + 20); tx.len = 1 << (g(csr1 + 22) >> 13);
		for (Ring *r : { &tx, &rx }) for (int i = 0; i < r->len; i++) r->own[i] = false;
	}
}
void line_r(uint32_t a, uint16_t v) { if (a == 0x4000 && !rap) { csr_reads++; csr_bits |= v; polls_miss += v >> 12 & 1; } }
