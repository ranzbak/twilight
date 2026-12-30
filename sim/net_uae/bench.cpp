// The Am7990 firmware against UAE's A2065: scripts of Amiga accesses and frames, the same on both (README.md).
#include "card.h"
#include <coroutine>
#include <cstdarg>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <functional>
#include <map>
#include <memory>
#include <random>
#include <sstream>
extern "C" {
#include "net_hw_c.h"
extern const char *standin_bug __attribute__((weak));
}
using std::string; using std::vector;
typedef std::mt19937 Rng;
static int pick(Rng &r, int lo, int hi) { return lo + int(r() % unsigned(hi - lo + 1)); }
static bool chance(Rng &r, int percent) { return int(r() % 100) < percent; }

// ---- the seam: net_hw.h's functions
static vector<Frame> line;                               // what the firmware sent
static bool line_full;
extern "C" {
uint32_t net_rd(unsigned off) { return card::fw_reg_r(off); }
void net_wr(unsigned off, uint32_t v) { card::fw_reg_w(off, v); }
uint32_t net_ram_rd(unsigned n) { if (n >= 0x4000) throw Fault{"ram-address", "the firmware reads card RAM word " + std::to_string(n)}; return card::fw_ram_r(n); }
void net_ram_wr(unsigned n, uint32_t v) { card::fw_ram_w(n, v); }
int net_eth_room(void) { return !line_full; }
void net_eth_send(const uint8_t *f, unsigned len) {
	if (line_full) throw Fault{"send-without-room", "net_eth_send() although net_eth_room() said 0"};
	if (len < 14 || len > 1514) throw Fault{"send-length", "a frame of " + std::to_string(len) + " bytes to the line"};
	line.emplace_back(f, f + len);
}
}
static bool pass() {                                     // one service pass; true: something happened
	unsigned long was = card::activity; size_t sent = line.size();
	lance_events();
	for (int n = 0; lance_transmit(); n++) if (n > 1000) throw Fault{"no-end", "lance_transmit() says 1 for ever"};
	return card::activity != was || line.size() != sent || card::event_pending();
}
static void rest() {
	int n = 0;
	while (pass()) if (++n > 1000) throw Fault{"no-end", "the firmware does not come to rest"};
}
static void receive(const Frame &f) {                    // exactly the room that net_hw.h promises: the sanitizer sees a byte too many
	size_t room = std::max<size_t>(f.size(), 60) + 4;
	std::unique_ptr<uint8_t[]> b(new uint8_t[room]);
	memset(b.get(), 0xa5, room);
	memcpy(b.get(), f.data(), f.size());
	lance_receive(b.get(), f.size());
}
static void power_on() {
	card::power_on(0x040302); line.clear(); line_full = false;
	lance_init();
	card::reset(); rest(); card::activity = 0;
}

// ---- frames and scripts
static const uint8_t OWN[6] = { 0x00, 0x80, 0x10, 4, 3, 2 }, ALL[6] = { 255, 255, 255, 255, 255, 255 }, PEER[6] = { 2, 0, 0, 0, 0, 1 };
static Frame frame(int len, uint32_t seed, uint64_t dst, const uint8_t *src) {
	Frame f(len); Rng r(seed);
	for (auto &b : f) b = r();
	for (int i = 0; i < 6; i++) f[i] = dst >> (40 - 8 * i), f[6 + i] = src[i];
	f[12] = 0x88; f[13] = 0xb5;                      // a type for experiments: UAE's address translation keeps off
	return f;
}
static uint64_t mac64(const uint8_t *m) { uint64_t v = 0; for (int i = 0; i < 6; i++) v = v << 8 | m[i]; return v; }

struct Op { string k; uint32_t a = 0, b = 0, c = 0; uint64_t dst = 0; uint32_t total = 0, off = 0; Frame raw = {}; };
static string text(const Op &o) {
	char b[120];
	if (o.k == "w" || o.k == "b") snprintf(b, sizeof b, "%s %04X %0*X", o.k.c_str(), o.a, o.k == "w" ? 4 : 2, o.b);
	else if (o.k == "r" || o.k == "q") snprintf(b, sizeof b, "%s %04X", o.k.c_str(), o.a);
	else if (o.k == "rx") snprintf(b, sizeof b, "rx %u %u %012lX", o.a, o.c, (unsigned long)o.dst);
	else if (o.k == "pkt") snprintf(b, sizeof b, "pkt %04X %u %u %012lX %u %u", o.a, o.b, o.c, (unsigned long)o.dst, o.total, o.off);
	else snprintf(b, sizeof b, "%s", o.k.c_str());
	if (o.k == "raw") { string t = "raw "; for (auto c : o.raw) { snprintf(b, sizeof b, "%02X", c); t += b; } return t; }
	return b;
}
static vector<Op> parse(std::istream &in) {
	vector<Op> v; string l;
	while (std::getline(in, l)) {
		std::istringstream s(l.substr(0, l.find('#'))); Op o;
		if (!(s >> o.k)) continue;
		if (o.k == "w" || o.k == "b") s >> std::hex >> o.a >> o.b;
		else if (o.k == "r" || o.k == "q") s >> std::hex >> o.a;
		else if (o.k == "rx") { s >> o.a >> o.c >> std::hex >> o.dst; }
		else if (o.k == "pkt") { s >> std::hex >> o.a >> std::dec >> o.b >> o.c >> std::hex >> o.dst >> std::dec >> o.total >> o.off; }
		else if (o.k == "raw") { string h; s >> h; for (size_t i = 0; i + 1 < h.size(); i += 2) o.raw.push_back(std::stoi(h.substr(i, 2), nullptr, 16)); }
		else if (o.k != "sync" && o.k != "reset") { fprintf(stderr, "what is '%s'?\n", l.c_str()); exit(2); }
		if (s.fail()) { fprintf(stderr, "cannot read '%s'\n", l.c_str()); exit(2); }
		v.push_back(o);
	}
	return v;
}

enum Mode { AT_ONCE, LATE, BETWEEN };                    // when the firmware runs: after every access; at a sync only; with the Amiga's next accesses in the middle of it
static const char *mode_name[] = { "at-once", "late", "between" };
struct Result { string check, text; size_t at = 0; string excluded; };

static void compare(bool all) {
	char b[200];
	uint16_t u = uae::r16(RAP), c = card::r16(RAP);
	if (u != c) { snprintf(b, sizeof b, "RAP: UAE %04X, here %04X", u, c); throw Fault{"csr", b}; }
	for (int n = 0; n < (all ? 4 : 1); n++) {
		uae::w16(RAP, n); card::w16(RAP, n);
		uint16_t x = uae::r16(RDP), y = card::r16(RDP);
		if (x != y) { snprintf(b, sizeof b, "CSR%d: UAE %04X, here %04X", n, x, y); throw Fault{n ? "csr" : "csr0", b}; }
	}
	uae::w16(RAP, u); card::w16(RAP, u);
	if (uae::irq() != card::irq()) { snprintf(b, sizeof b, "interrupt: UAE %d, here %d", uae::irq(), card::irq()); throw Fault{"irq", b}; }
	for (size_t i = 0; i < std::max(uae::tx.size(), line.size()); i++) {
		if (i >= line.size()) { snprintf(b, sizeof b, "UAE sent %zu frames, here %zu", uae::tx.size(), line.size()); throw Fault{"tx", b}; }
		if (i >= uae::tx.size()) { snprintf(b, sizeof b, "UAE sent %zu frames, here %zu", uae::tx.size(), line.size()); throw Fault{"tx", b}; }
		if (uae::tx[i] != line[i]) {
			size_t k = 0; while (k < std::min(line[i].size(), uae::tx[i].size()) && line[i][k] == uae::tx[i][k]) k++;
			snprintf(b, sizeof b, "frame %zu sent: %zu bytes in UAE, %zu here, first difference at byte %zu", i, uae::tx[i].size(), line[i].size(), k); throw Fault{"tx", b};
		}
	}
	uint8_t *p = uae::ram(), *q = card::ram();
	if (memcmp(p, q, 0x8000)) {
		int i = 0, n = 0; while (p[i] == q[i]) i++;
		for (int k = i; k < 0x8000; k++) n += p[k] != q[k];
		i &= ~1;
		snprintf(b, sizeof b, "RAM $%04X: UAE %02X%02X, here %02X%02X (%d bytes differ in all)", i + RAM, p[i], p[i + 1], q[i], q[i + 1], n); throw Fault{"ram", b};
	}
}

static unsigned long n_ops, n_rx, n_tx, n_runs;
static struct Player {
	const vector<Op> *ops; size_t i; Mode mode; Rng rng; bool in_fw;
	static bool barrier(const Op &o) { return o.k == "sync" || o.k == "rx" || o.k == "raw" || o.k == "reset"; }
	void amiga(const Op &o) {                        // one access, on both cards
		if (o.k == "w") { uae::w16(o.a, o.b); card::w16(o.a, o.b); }
		else if (o.k == "b") { uae::w8(o.a, o.b); card::w8(o.a, o.b); }
		else if (o.k == "r" || o.k == "q") {
			bool w = o.k == "r";
			if (mode == AT_ONCE) { uae::settle(); rest(); }
			uint16_t x = w ? uae::r16(o.a) : uae::r8(o.a), y = w ? card::r16(o.a) : card::r8(o.a);
			char b[80]; snprintf(b, sizeof b, "read of $%04X: UAE %04X, here %04X", o.a, x, y);
			if (mode == AT_ONCE && x != y) throw Fault{"read", b};
		} else if (o.k == "pkt") {
			Frame f = frame(o.total, o.c, o.dst, OWN);
			for (uint32_t k = 0; k < o.b && o.off + k < f.size(); k++) { uint32_t a = RAM | ((o.a + k) & 0x7fff); uae::w8(a, f[o.off + k]); card::w8(a, f[o.off + k]); }
		}
	}
	void next() { n_ops++; size_t n = i++; amiga((*ops)[n]); }
	Result run(const vector<Op> &v, Mode m, uint32_t seed);
} play;
static void amiga_between() {
	if (play.i < play.ops->size() && !Player::barrier((*play.ops)[play.i]) && chance(play.rng, 30)) play.next();
}
Result Player::run(const vector<Op> &v, Mode m, uint32_t seed) {
	ops = &v; i = 0; mode = m; rng.seed(seed); n_runs++;
	Result res;
	uae::power_on(); power_on();
	auto fw = [&](std::function<void()> f) { if (mode == BETWEEN) card::between = amiga_between; f(); card::between = nullptr; };
	auto sync = [&] { uae::settle(); line_full = false; rest(); card::idle_check(); compare(true); };
	try {
		try {
			while (i < v.size()) {
				const Op &o = v[i];
				if (o.k == "sync") { i++; sync(); }
				else if (o.k == "reset") { i++; uae::reset(); card::reset(); rest(); }
				else if (o.k == "rx" || o.k == "raw") {
					i++; uae::settle(); rest();
					Frame f = o.k == "raw" ? o.raw : frame(o.a, o.c, o.dst, PEER);
					uae::rx(f); fw([&] { receive(f); });
				} else {
					if (mode == BETWEEN && chance(rng, 30)) { line_full = chance(rng, 10); fw([] { pass(); }); line_full = false; }
					else next();
					if (mode == AT_ONCE) rest();
				}
			}
			sync(); card::verify();
		} catch (Excluded &e) { card::between = nullptr; res.excluded = e.name; }
	} catch (Fault &f) { card::between = nullptr; res.check = f.check; res.text = f.text; }
	res.at = i;
	n_rx += card::taken; n_tx += line.size();
	return res;
}

// The shortest script with the same failure: pieces are taken out as long as the check of that name still fails.
static vector<Op> shrink(vector<Op> v, Mode m, uint32_t seed, const string &check) {
	auto fails = [&](const vector<Op> &t) { Result r = play.run(t, m, seed); return r.check == check; };
	Result r = play.run(v, m, seed); if (r.at < v.size()) { auto t = v; t.resize(r.at); if (fails(t)) v = t; }
	for (size_t n = std::max<size_t>(v.size() / 2, 1);; n = std::max<size_t>(n / 2, 1)) {
		bool cut = false;
		for (size_t at = 0; at < v.size();) {
			auto t = v; t.erase(t.begin() + at, t.begin() + std::min(at + n, t.size()));
			if (fails(t)) { v = t; cut = true; } else at += n;
		}
		if (n == 1 && !cut) return v;
	}
}

// ---- random scripts: an Amiga driver that does everything the card allows
struct Gen {
	Rng r; vector<Op> o; int layout;
	struct Desc { int at, buf, size, state = 0; };   // state: 0 the host's, 1 the card's
	vector<Desc> rx, tx; int rxp = 0, txp = 0, rx_clean = 0, base = 0, mode = 0, spare = 0; uint32_t mem = 0; bool on = false, inited = false; uint64_t ladrf = 0;
	uint32_t seed = 1;
	Gen(uint32_t s) : r(s) {}
	void w(uint32_t a, uint16_t v) { o.push_back({"w", RAM | (a & 0x7fff), v}); }
	void reg(int n, uint16_t v) { o.push_back({"w", RAP, uint32_t(n)}); o.push_back({"w", RDP, v}); }
	void read(int n) { o.push_back({"w", RAP, uint32_t(n)}); o.push_back({"r", RDP}); }
	void sync() { o.push_back({"sync", 0}); }
	int alloc(int n, int align) { mem = (mem + align - 1) / align * align; int a = mem; mem += n; return a; }
	int hadr = 0;                                    // address bits 23:16 in a descriptor: ignored, and left as they are
	void give(Desc &d, uint16_t st) { w(d.at + 2, 0x8000 | st | hadr); d.state = 1; }
	uint64_t multicast(int wantbit) { for (;;) { uint8_t m[6] = { 1, 0, 0x5e, uint8_t(r()), uint8_t(r()), uint8_t(r()) }; if (wantbit < 0 || ladrf_bit(m) == wantbit) return mac64(m); } }

	void init() {
		if (on || inited) { sync(); }
		if (chance(r, 95) || on) reg(0, STOP);
		on = false;
		layout = pick(r, 0, 2);                  // 0: as a2065.device 2.16 has it; 1: big buffers; 2: small, odd and chained ones
		mem = layout ? pick(r, 0, 0x3fff) * 2 : 0;
		uint32_t first = mem;
		base = alloc(24, 2); hadr = layout ? r() & 0xff : 0;
		int rl = layout == 0 ? 4 : pick(r, 0, 4), tl = layout == 0 ? 2 : pick(r, 0, 3);
		tx.assign(1 << tl, {}); rx.assign(1 << rl, {});
		int ta = alloc(8 << tl, 8), ra = alloc(8 << rl, 8);
		for (size_t i = 0; i < tx.size(); i++) tx[i].at = ta + 8 * i;
		for (size_t i = 0; i < rx.size(); i++) rx[i].at = ra + 8 * i;
		if (layout) for (auto &d : tx) d.at &= 0x7fff;
		if (layout) for (auto &d : rx) d.at &= 0x7fff;
		size_t left = 0x7e00 - (mem - first), n = rx.size() + tx.size();
		for (auto *ring : { &tx, &rx }) for (auto &d : *ring) {
			d.size = layout == 0 ? 1536 : layout == 1 ? std::min<int>(1536, left / n & ~7) : pick(r, 16, std::min<int>(400, left / n));
			int odd = layout == 2 && chance(r, 40); d.buf = alloc(d.size + 2 * odd, 2) + odd; d.state = 0;   // no two share a word: the firmware writes words only
		}
		spare = alloc(2, 2) & 0x7fff;
		mode = chance(r, 15) ? 0x8000 : 0;
		if (layout) mode |= (chance(r, 10) ? 8 : 0) | (chance(r, 4) ? 1 : 0) | (chance(r, 4) ? 2 : 0) | (chance(r, 10) ? 0x70 : 0);
		ladrf = chance(r, 40) ? 0 : chance(r, 30) ? ~0ull : (uint64_t(r()) << 32 | r());
		reg(3, layout ? r() : 4);
		reg(1, 0x8000 | (base & 0x7ffe) | (layout ? r() & 1 : 0)); reg(2, layout ? r() : 0);
		if (chance(r, 20)) { read(1); read(2); read(3); }
		w(base, mode);
		for (int i = 0; i < 3; i++) w(base + 2 + 2 * i, OWN[2 * i + 1] << 8 | OWN[2 * i]);
		for (int i = 0; i < 4; i++) w(base + 8 + 2 * i, ladrf >> 16 * i);
		w(base + 16, 0x8000 | (rx[0].at & 0x7fff)); w(base + 18, rl << 13 | (layout ? r() & 0xff : 0));
		w(base + 20, 0x8000 | (tx[0].at & 0x7fff)); w(base + 22, tl << 13 | (layout ? r() & 0xff : 0));
		for (auto &d : tx) { w(d.at, d.buf); w(d.at + 2, 0x300); w(d.at + 4, 0xf000 | (-d.size & 0xfff)); w(d.at + 6, 0); }
		for (auto &d : rx) { w(d.at, d.buf); w(d.at + 4, 0xf000 | (-d.size & 0xfff)); w(d.at + 6, 0); if (chance(r, 95)) give(d, 0); else w(d.at + 2, 0); }
		rxp = txp = rx_clean = 0; inited = true;
		int how = layout ? pick(r, 0, 3) : 0;
		if (how == 0) { reg(0, INIT | INEA); sync(); ack(); reg(0, STRT | INEA); }
		if (how == 1) { reg(0, INIT); if (chance(r, 50)) reg(0, STRT | (chance(r, 50) ? INEA : 0)); else { sync(); reg(0, STRT); } }
		if (how == 2) reg(0, INIT | STRT | INEA);
		if (how == 3) { reg(0, INIT | INEA); sync(); frame_in(); sync(); reg(0, IDON | STRT | INEA); }
		sync(); on = true;
	}
	void ack() {
		sync();
		if (chance(r, 80)) { o.push_back({"w", RAP, 0}); if (chance(r, 50)) o.push_back({"r", RDP}); o.push_back({"w", RDP, chance(r, 70) ? 0x7f40u : uint32_t((r() & 0x7f00) | (chance(r, 80) ? INEA : 0))}); }
	}
	void clean() {                                   // the driver's interrupt: take what the card has given back
		ack();
		for (size_t n = 0; n < rx.size(); n++) {
			Desc &d = rx[rx_clean % rx.size()];
			if (d.state) break;
			if (chance(r, 50)) w(d.at + 6, 0);
			give(d, 0); rx_clean++;
		}
	}
	void frame_in() {
		if (chance(r, 3)) { return; }
		int len = chance(r, 30) ? pick(r, 14, 70) : chance(r, 30) ? pick(r, 1490, 1514) : pick(r, 14, 1514);
		uint64_t dst; bool take; int k = pick(r, 0, 9);
		if (k < 5) dst = mac64(OWN), take = true;
		else if (k < 7) dst = mac64(ALL), take = true;
		else if (k == 7) dst = mac64(OWN) ^ (1ull << pick(r, 1, 39)), take = mode & 0x8000;
		else if (ladrf == 0) { dst = multicast(-1); take = false; if (mode & 0x8000) return; }
		else { int b; do b = pick(r, 0, 63); while (!(ladrf >> b & 1)); dst = multicast(b); take = true; }
		int need = std::max(len, 60) + 4, n = 0;
		if (take && on && !(mode & 1)) {
			int p = rxp;
			if (rx[p % rx.size()].state) {
				for (; need > 0; n++, p++) { Desc &d = rx[p % rx.size()]; if (n == int(rx.size()) || !d.state) return; need -= d.size; }
				for (; n > 0; n--) rx[rxp++ % rx.size()].state = 0;
			}
		}
		o.push_back({"rx", uint32_t(len), 0, seed++, dst});
	}
	void frame_out() {
		if (!on || mode & 2) return;
		int cut = mode & 8 && !(chance(r, 30)) ? 4 : 0, add = (mode & 8 && !cut) || chance(r, 5) ? 0x2000 : 0;
		if (mode & 8 && !cut) add = 0x2000;
		if (!(mode & 8)) cut = 0;
		int len = (chance(r, 30) ? pick(r, 60, 70) : chance(r, 30) ? pick(r, 1500, 1514) : pick(r, 60, 1514)) + cut, room = 0, n = 0;
		vector<int> part;
		for (int left = len; left > 0; n++) {
			if (n == int(tx.size())) return;
			Desc &d = tx[(txp + n) % tx.size()]; if (d.state) { sync(); for (auto &t : tx) t.state = 0; }
			int s = std::min(left, chance(r, 50) ? d.size : pick(r, 1, d.size)); part.push_back(s); left -= s; room += s;
		}
		uint32_t sd = seed++; int off = 0;
		bool broken = chance(r, 3) && n < int(tx.size()) && !tx[(txp + n) % tx.size()].state && len >= 64;   // no ENP, and the next one is not the card's
		for (int i = 0; i < n; i++) { o.push_back({"pkt", uint32_t(RAM | (tx[(txp + i) % tx.size()].buf & 0x7fff)), uint32_t(part[i]), sd, mac64(PEER), uint32_t(len), uint32_t(off)}); off += part[i]; }
		for (int i = n - 1; i >= 0; i--) {
			Desc &d = tx[(txp + i) % tx.size()];
			w(d.at + 4, 0xf000 | (-part[i] & 0xfff)); w(d.at + 6, chance(r, 80) ? 0 : r() & 0x3ff);
			give(d, (i == 0 ? 0x200 | add : 0) | (i == n - 1 && !broken ? 0x100 : 0));
		}
		if (broken) { if (chance(r, 50)) reg(0, TDMD | INEA); sync(); read(0); init(); return; }
		txp += n;
		if (chance(r, 60)) reg(0, TDMD | (chance(r, 80) ? INEA : 0));
	}
	vector<Op> make(int steps) {
		if (chance(r, 10)) { read(0); o.push_back({"q", uint32_t(pick(r, 0, 0x7f))}); }
		init();
		while (steps--) {
			int k = pick(r, 0, 99);
			if (k < 35) frame_in();
			else if (k < 60) frame_out();
			else if (k < 78) clean();
			else if (k < 82) { sync(); read(pick(r, 0, 3)); }
			else if (k < 84) reg(pick(r, 1, 3), r());                // ignored while it runs
			else if (k < 86) reg(0, chance(r, 50) ? INEA : 0);
			else if (k < 88) reg(0, STRT | INEA);                    // again
			else if (k < 89) o.push_back({"b", uint32_t(pick(r, 0x4000, 0x4003)), uint32_t(r() & 0xff)});
			else if (k < 90) o.push_back({"q", uint32_t(pick(r, 0x4000, 0x4003))});
			else if (k < 92) o.push_back({chance(r, 50) ? "b" : "q", uint32_t(RAM | spare | (r() & 1)), uint32_t(r() & 0xff)});
			else if (k < 93) o.push_back({"r", uint32_t(RAM | (r() & 0x7ffe))});
			else if (k < 95) { sync(); reg(0, STOP); if (chance(r, 50)) { reg(0, chance(r, 50) ? INEA : 0); frame_in_off(); } sync(); read(0); reg(0, STRT | INEA); sync(); }
			else if (k < 96) { sync(); o.push_back({"reset", 0}); on = inited = false; read(0); read(1); init(); }
			else if (k < 98) init();
			else sync();
		}
		return o;
	}
	void frame_in_off() { bool was = on; on = false; frame_in(); on = was; }
};

#include "directed.h"

static int report(const vector<Op> &v, Mode m, uint32_t seed, const Result &r, const string &name) {
	printf("FAIL %s: %s: %s (firmware runs %s, at step %zu)\n", name.c_str(), r.check.c_str(), r.text.c_str(), mode_name[m], r.at);
	auto s = shrink(v, m, seed, r.check);
	Result t = play.run(s, m, seed);
	printf("  the shortest script with this failure, %zu steps: %s\n  run it with: bench --play FILE --mode %s --seed %u\n", s.size(), t.text.c_str(), mode_name[m], seed);
	for (auto &o : s) printf("    %s\n", text(o).c_str());
	return 1;
}

int main(int argc, char **argv) {
	setvbuf(stdout, nullptr, _IOLBF, 0);
	uint32_t seed = 1; int count = 2000, steps = 60; string file, only; int mode = -1; bool list = false, random = true, direct = true, dump = false;
	for (int i = 1; i < argc; i++) {
		string a = argv[i]; auto val = [&] { if (++i >= argc) exit(2); return string(argv[i]); };
		if (a == "--seed") seed = std::stoul(val()); else if (a == "--count") count = std::stoi(val()); else if (a == "--steps") steps = std::stoi(val());
		else if (a == "--play") file = val(); else if (a == "--test") only = val(), random = false;
		else if (a == "--mode") { string m = val(); for (int k = 0; k < 3; k++) if (m == mode_name[k]) mode = k; }
		else if (a == "--bug") { string b = val(); card::bug = b; if (&standin_bug) standin_bug = strdup(b.c_str()); }
		else if (a == "--random") direct = false; else if (a == "--directed") random = false; else if (a == "--list") list = true; else if (a == "--dump") dump = true;
		else { fprintf(stderr, "bench [--seed N] [--count N] [--steps N] [--mode at-once|late|between] [--random|--directed] [--test NAME] [--list] [--play FILE] [--bug NAME] [--dump]\n"); return 2; }
	}
	if (list) { for (auto &t : tests()) printf("%s\n", t.first.c_str()); return 0; }
	if (!file.empty()) {
		std::ifstream in(file); if (!in) { perror(file.c_str()); return 2; }
		auto v = parse(in); int bad = 0;
		for (int m = 0; m < 3; m++) if (mode < 0 || mode == m) {
			Result r = play.run(v, Mode(m), seed);
			if (!r.check.empty()) bad += report(v, Mode(m), seed, r, file);
			else printf("%s %s, firmware runs %s%s%s\n", r.excluded.empty() ? "ok  " : "LEFT", file.c_str(), mode_name[m], r.excluded.empty() ? "" : ": not compared from here, ", r.excluded.c_str());
			if (!r.excluded.empty()) bad++;
		}
		return bad != 0;
	}
	int bad = 0;
	if (direct) bad += directed(only, seed);
	if (random) {
		printf("random scripts: seeds %u to %u, %d steps\n", seed, seed + count - 1, steps);
		std::map<string, int> left, failed;
		n_ops = n_rx = n_tx = 0;
		for (uint32_t s = seed; s < seed + count; s++) {
			auto v = Gen(s).make(steps);
			if (dump) for (auto &o : v) printf("%s\n", text(o).c_str());
			for (int m = 0; m < 3; m++) if (mode < 0 || mode == m) {
				Result r = play.run(v, Mode(m), s);
				if (!r.excluded.empty()) left[r.excluded]++;
				if (!r.check.empty() && !failed[r.check]++) { bad++; auto a = n_ops, b = n_rx, c = n_tx; report(v, Mode(m), s, r, "random seed " + std::to_string(s)); n_ops = a; n_rx = b; n_tx = c; }
			}
		}
		printf("random: %d scripts, %lu Amiga accesses, %lu receive descriptors filled, %lu frames sent\n", count, n_ops, n_rx, n_tx);
		for (auto &[k, n] : left) printf("  not compared from there on, %s: %d scripts\n", k.c_str(), n);
		for (auto &[k, n] : failed) printf("  FAILED check %s: %d runs\n", k.c_str(), n);
	}
	printf(bad ? "FAILED: %d\n" : "all good\n", bad);
	return bad != 0;
}
