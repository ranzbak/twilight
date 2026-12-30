// Tests with an expectation of their own: what contract section 6 wants "not as UAE", races, and a model of the real driver.
// Included by bench.cpp.
#pragma once
static void wr(uint32_t a, uint16_t v) { card::w16(a, v); }
static uint16_t rd(uint32_t a) { return card::r16(a); }
static void csr(int n, uint16_t v) { wr(RAP, n); wr(RDP, v); }
static uint16_t csr0() { wr(RAP, 0); return rd(RDP); }
static void want(bool ok, const char *fmt, ...) __attribute__((format(printf, 2, 3)));
static string test_name;
static void want(bool ok, const char *fmt, ...) {
	if (ok) return;
	char b[300]; va_list v; va_start(v, fmt); vsnprintf(b, sizeof b, fmt, v); va_end(v);
	throw Fault{test_name, b};
}

// The layout of a2065.device 2.16 (from its code): block at $8000, 4 transmit descriptors at $8018, 16 receive descriptors at $8038, buffers of 1536 bytes from $80B8.
struct Drv {
	int block = 0x8000, tdra = 0x8018, rdra = 0x8038, tlen = 2, rlen = 4, tbuf = 0x80b8, rbuf = 0x98b8, size = 1536;
	int mode = 0; uint64_t ladrf = 0; const uint8_t *mac = OWN;
	int td(int i) const { return tdra + 8 * (i & ((1 << tlen) - 1)); }
	int rdd(int i) const { return rdra + 8 * (i & ((1 << rlen) - 1)); }
	int tb(int i) const { return tbuf + size * (i & ((1 << tlen) - 1)); }
	int rb(int i) const { return rbuf + size * (i & ((1 << rlen) - 1)); }
	vector<std::pair<uint32_t, uint16_t>> restart() const {   // every access of its (re)start, in its order
		vector<std::pair<uint32_t, uint16_t>> v;
		auto w = [&](uint32_t a, int x) { v.push_back({a, uint16_t(x)}); };
		w(RAP, 0); w(RDP, STOP); w(RAP, 3); w(RDP, 4); w(RAP, 1); w(RDP, block); w(RAP, 2); w(RDP, 0);
		w(block, mode);
		for (int i = 0; i < 3; i++) w(block + 2 + 2 * i, mac[2 * i + 1] << 8 | mac[2 * i]);
		for (int i = 0; i < 4; i++) w(block + 8 + 2 * i, ladrf >> 16 * i);
		w(block + 16, rdra); w(block + 18, rlen << 13); w(block + 20, tdra); w(block + 22, tlen << 13);
		for (int i = 0; i < 1 << tlen; i++) { w(td(i), tb(i)); w(td(i) + 2, 0x300); w(td(i) + 4, -size); w(td(i) + 6, 0); }
		for (int i = 0; i < 1 << rlen; i++) { w(rdd(i), rb(i)); w(rdd(i) + 2, 0x8000); w(rdd(i) + 4, -size); w(rdd(i) + 6, 0); }
		w(RAP, 0); w(RDP, INIT | INEA);
		return v;
	}
	void start() const {                             // up to the point where frames flow
		for (auto [a, v] : restart()) wr(a, v);
		rest();
		want(csr0() == (IDON | INTR | INEA | INIT), "after INIT CSR0 is %04X", csr0());
		wr(RDP, 0x140); wr(RDP, 0x42); rest();
		int run = (mode & 2 ? 0 : TXON) | (mode & 1 ? 0 : RXON);
		want(csr0() == (INEA | INIT | STRT | run), "after STRT CSR0 is %04X", csr0());
	}
	void put(int i, const Frame &f, int st = 0x8300) const {
		for (size_t k = 0; k < f.size(); k++) card::w8(tb(i) + k, f[k]);
		wr(td(i) + 4, -int(f.size())); wr(td(i) + 6, 0); wr(td(i) + 2, st);
	}
	Frame got(int i) const { Frame f(rd(rdd(i) + 6)); for (size_t k = 0; k < f.size(); k++) f[k] = card::r8(rb(i) + k); return f; }
	void expect(int i, Frame f, const char *what) const {
		want(rd(rdd(i) + 2) == 0x300, "%s: RMD1 of descriptor %d is %04X", what, i, rd(rdd(i) + 2));
		if (f.size() < 60) f.resize(60);
		uint32_t c = ~crc32_le(f.data(), f.size()); for (int k = 0; k < 4; k++) f.push_back(c >> 8 * k);
		want(rd(rdd(i) + 6) == f.size(), "%s: RMD3 is %d, %zu wanted", what, rd(rdd(i) + 6), f.size());
		want(got(i) == f, "%s: the bytes in the buffer are wrong", what);
	}
};
static Frame in_frame(int len, uint32_t seed, const uint8_t *dst = OWN) { return frame(len, seed, mac64(dst), PEER); }
static Frame out_frame(int len, uint32_t seed, const uint8_t *dst = PEER) { return frame(len, seed, mac64(dst), OWN); }

// The driver as it behaves (its code: open, interrupt, transmit), one access at a time, so that it can run in the middle of the firmware.
struct Task {
	struct promise_type {
		std::exception_ptr e;
		Task get_return_object() { return { std::coroutine_handle<promise_type>::from_promise(*this) }; }
		std::suspend_always initial_suspend() { return {}; }
		std::suspend_always final_suspend() noexcept { return {}; }
		void return_void() {}
		void unhandled_exception() { e = std::current_exception(); }
	};
	std::coroutine_handle<promise_type> h;
	void step() { if (h.done()) return; h.resume(); if (h.promise().e) std::rethrow_exception(h.promise().e); }
};
struct Live {
	Drv d; Rng r; int restarts = 0, more_tx = 40; bool restart_wanted = false;
	int tx_seq = 0, tx_done = 0, irqs = 0, misses = 0, epoch = 0; bool up = false;
	vector<int> rx_seen;
	Live(uint32_t seed) : r(seed) {}
};
static Live *live; static Task driver;
#define W(a, v) do { co_await std::suspend_always{}; wr(a, v); } while (0)
#define R(x, a) do { co_await std::suspend_always{}; x = rd(a); } while (0)
static Task driver_code(Live &l) {
	int tnext = 0, tclean = 0, rnext = 0, waiting = 0;
	auto &d = l.d;
restart:
	l.up = false; l.epoch++;
	for (auto [a, v] : d.restart()) W(a, v);
	tnext = tclean = rnext = waiting = 0; l.up = true;
	for (;;) {
		co_await std::suspend_always{};
		if (l.restart_wanted && !card::irq()) { l.restart_wanted = false; goto restart; }
		if (card::irq()) {                       // 0:03A0 ff. of the driver
			uint16_t s, x; int idle = 0; l.irqs++;
			for (;;) {
				W(RAP, 0); R(s, RDP); W(RDP, (s & 0x7f00) | INEA);
				if (!(s & 0xff80)) break;
				if (++idle > 5000) throw Fault{"interrupt-stuck", "the driver's interrupt does not end"};
				if (s & (MERR | BABL | CERR)) throw Fault{"error-bits", "CSR0 " + std::to_string(s)};
				// (The real one moves its pointer on by one after a round in which it found nothing: it may then read two frames in the wrong order.  Not modelled.)
				if (s & RINT) for (int empty = 0; empty < 16;) {
					R(x, d.rdd(rnext) + 2);
					if (x & 0x8000) { empty++; rnext = (rnext + 1) & 15; continue; }
					if ((x & 0x4300) != 0x300) throw Fault{"rx-status", "RMD1 " + std::to_string(x)};
					uint16_t len; R(len, d.rdd(rnext) + 6);
					Frame f(len);
					for (int k = 0; k < len; k++) f[k] = card::r8(d.rb(rnext) + k);
					co_await std::suspend_always{};
					if (len < 64 || crc32_le(f.data(), len) != 0xdebb20e3) throw Fault{"rx-content", "a received frame of " + std::to_string(len) + " bytes is damaged"};
					l.rx_seen.push_back(f[14] << 8 | f[15]);
					W(d.rdd(rnext) + 6, 0); W(d.rdd(rnext) + 2, 0x8000);
					rnext = (rnext + 1) & 15; empty = 0;
				}
				if (s & TINT) while (tclean != tnext) {
					R(x, d.td(tclean) + 2); if (x & 0x8000) break;
					if (x & 0x4000) throw Fault{"tx-status", "TMD1 " + std::to_string(x)};
					tclean++; l.tx_done++;
				}
				if (s & IDON) { W(RAP, 0); W(RDP, 0x140); W(RDP, 0x42); waiting = 1; }
				if (s & MISS) l.misses++;
			}
		} else if (waiting && l.more_tx && tnext - tclean < 4) {
			l.more_tx--;
			Frame f = out_frame(pick(l.r, 60, 300), l.r()); int q = l.tx_seq++;
			f[14] = q >> 8; f[15] = q; uint32_t c = ~crc32_le(f.data(), f.size() - 4); for (int k = 0; k < 4; k++) f[f.size() - 4 + k] = c >> 8 * k;
			for (size_t k = 0; k + 1 < f.size() + 1; k += 2) W(d.tb(tnext) + k, f[k] << 8 | (k + 1 < f.size() ? f[k + 1] : 0));
			W(d.td(tnext) + 4, -int(f.size())); W(d.td(tnext) + 6, 0); W(d.td(tnext) + 2, 0x8300);
			tnext++;
			W(RAP, 0); W(RDP, TDMD | INEA);
		}
	}
}
#undef W
#undef R
static int live_speed;
static void live_between() { for (int n = pick(live->r, 0, live_speed); n > 0; n--) driver.step(); }

static struct { long rx, tx, irqs, misses, restarts; } live_sum;
static void live_run(uint32_t seed, bool with_restart) {
	Live l(seed); live = &l; l.restarts = with_restart ? 6 : 0; live_speed = pick(l.r, 1, 6);
	power_on();
	driver = driver_code(l);
	struct End { ~End() { card::between = nullptr; driver.h.destroy(); } } end;
	int rx_seq = 0; vector<std::pair<int, bool>> given;   // sequence number, must be seen
	size_t lost_from = 0;
	card::between = live_between;
	for (int turn = 0; turn < 3000; turn++) {
		int k = pick(l.r, 0, 99);
		if (k < 40) for (int n = pick(l.r, 1, 200); n > 0; n--) driver.step();
		else if (k < 80) pass();
		else if (k < 84 && rx_seq < 200) {
			Frame f = in_frame(pick(l.r, 60, 400), l.r()); f[14] = rx_seq >> 8; f[15] = rx_seq;
			auto took = card::taken, miss = card::misses; int ep = l.epoch; bool on = card::fw_csr0() & RXON;
			receive(f);
			bool same = ep == l.epoch && l.up;
			if (same && on && took == card::taken && miss == card::misses) throw Fault{"rx-vanished", "a frame was neither delivered nor missed"};
			if (same && took != card::taken) given.push_back({rx_seq, true});
			rx_seq++;
		} else if (k == 90 && l.restarts && l.up && chance(l.r, 30)) { l.restarts--; l.restart_wanted = true; }
		if (l.restart_wanted) lost_from = given.size();
	}
	if (l.restart_wanted) lost_from = given.size();
	for (int n = 0; n < 200000 && (n < 20000 || card::irq() || l.more_tx || l.tx_done < 0); n++) { if (n % 50 == 0) pass(); driver.step(); }
	want(!l.more_tx, "%d frames could not be sent: the card has stopped (CSR0 %04X)", l.more_tx, card::fw_csr0());
	for (size_t i = 1; i < l.rx_seen.size(); i++) want(l.rx_seen[i] > l.rx_seen[i - 1], "received frame %d came after %d", l.rx_seen[i], l.rx_seen[i - 1]);
	for (size_t i = lost_from; i < given.size(); i++) {
		bool seen = false; for (int s : l.rx_seen) seen |= s == given[i].first;
		want(seen, "received frame %d went into the ring, but the driver never saw it (a lost interrupt?)", given[i].first);
	}
	live_sum.rx += l.rx_seen.size(); live_sum.tx += line.size(); live_sum.irqs += l.irqs; live_sum.misses += l.misses; live_sum.restarts += l.epoch - 1;
	int last = -1;
	for (auto &f : line) {
		want(crc32_le(f.data(), f.size()) == 0xdebb20e3, "a damaged frame of %zu bytes went to the line", f.size());
		int q = f[14] << 8 | f[15]; want(q > last, "frame %d was sent after %d", q, last); last = q;
	}
	if (!with_restart) {
		want(l.tx_done == l.tx_seq && int(line.size()) == l.tx_seq, "%d frames given, %d came back, %zu on the line", l.tx_seq, l.tx_done, line.size());
		want(l.rx_seen.size() == given.size(), "%zu frames delivered, the driver saw %zu", given.size(), l.rx_seen.size());
	}
}

// The Amiga stops and restarts the card at every single access of the firmware, one Amiga access per firmware access from there on.
static vector<std::pair<uint32_t, uint16_t>> race_ops; static size_t race_at; static long race_wait; static int race_rate;
static void race_between() {
	if (race_wait-- > 0) return;
	for (int n = 0; n < race_rate && race_at < race_ops.size(); n++) { auto [a, v] = race_ops[race_at++]; wr(a, v); }
}
// One call of the firmware while the Amiga does the same thing before every access of it: it must end by itself.
static std::function<void()> poke; static long poke_left;
static void one_call(const char *what, std::function<void()> p, std::function<void()> call) {
	poke = p; poke_left = 20000;
	static const char *w; w = what;
	card::between = [] { want(poke_left-- > 0, "%s: one call does not end", w); poke(); };
	call(); card::between = nullptr;
}
static void works_after(const char *what) {
	poke = nullptr; card::watch = true; Drv d; d.start(); line.clear();
	Frame f = in_frame(100, 7), g = out_frame(90, 8); receive(f); d.expect(0, f, what); d.put(0, g); wr(RDP, 0x48); rest();
	want(line.size() == 1 && line[0] == g, "%s: the next frame out did not come", what);
}
enum Shape { SAME, MOVED, RINGS };                       // the restart: the same layout; everything elsewhere; the new rings over the old ones, the other way round
// "INIT" also with the whole restart between two accesses: while it reads the block the firmware writes nothing but CSR0, so that is fair.
static void race(const char *what, Shape shape, std::function<void(Drv &)> before, std::function<void(Drv &)> during) {
	long hurt = 0, worst = 0;
	for (int rate : what[0] == 'I' ? vector<int>{ 1, 2, 3, 1000 } : vector<int>{ 1, 2, 3 }) for (long at = 0;; at++) {
		Drv d; power_on(); before(d);
		Drv n; bool moved = shape == MOVED; if (shape == RINGS) { n.rdra = 0x8018; n.tdra = 0x8098; } if (moved) { n.block = 0xc000; n.tdra = 0xa000; n.rdra = 0xb000; n.tlen = 2; n.rlen = 2; n.tbuf = 0xc100; n.rbuf = 0xd900; }
		race_ops = n.restart(); race_at = 0; race_wait = at; race_rate = rate;
		if (moved) for (int i = 0x98b8; i < 0xa000; i += 2) race_ops.insert(race_ops.end() - 2, {uint32_t(i), 0x5a5a});
		card::between = race_between;
		during(d);
		card::between = nullptr;
		bool reached = race_at > 0;
		while (race_at < race_ops.size()) { auto [a, v] = race_ops[race_at++]; wr(a, v); }
		rest(); card::idle_check();
		auto say = [&](const char *t) { return string(what) + ", STOP at access " + std::to_string(at) + " of the firmware (" + std::to_string(rate) + " to 1): " + t; };
		want(csr0() == (IDON | INTR | INEA | INIT), "%s %04X", say("CSR0 after the new INIT is").c_str(), csr0());
		wr(RAP, 1); want(rd(RDP) == n.block, "%s %04X", say("CSR1 is").c_str(), rd(RDP));
		for (auto [a, v] : n.restart()) if (a >= RAM) want(rd(a) == v, "%s", say(("word $" + ([](int x) { char b[8]; snprintf(b, 8, "%04X", x); return string(b); })(a) + " of the new block or ring was overwritten").c_str()).c_str());
		if (moved) for (int i = 0x98b8; i < 0xa000; i += 2) hurt += rd(i) != 0x5a5a;
		wr(RAP, 0); wr(RDP, 0x140); wr(RDP, 0x42); rest(); line.clear();
		Frame f = in_frame(100, 7), g = out_frame(90, 8); receive(f); n.expect(0, f, say("the next frame in").c_str());
		n.put(0, g); wr(RDP, 0x48); rest();
		want(line.size() == 1 && line[0] == g, "%s", say("the next frame out did not come").c_str());
		worst = std::max(worst, hurt); hurt = 0;
		if (!reached) break;
	}
	if (worst) printf("     note, %s: up to %ld words of the old frame overwrite it after the STOP (the contract speaks of descriptors only)\n", what, worst);
}

static void live_note() { printf("     note: %ld frames in, %ld out, %ld interrupts, %ld with MISS, %ld restarts\n", live_sum.rx, live_sum.tx, live_sum.irqs, live_sum.misses, live_sum.restarts); }

static vector<std::pair<string, std::function<void()>>> &tests() {
	static vector<std::pair<string, std::function<void()>>> t = {
	{"autoconfig", [] {
		uae::power_on(); power_on();
		for (int a = 0; a < 0x4004; a++) { want(uae::r8(a) == card::r8(a), "byte $%04X: UAE %02X, contract %02X", a, uae::r8(a), card::r8(a)); if (!(a & 1) && a < 0x4000) want(uae::r16(a) == card::r16(a), "word $%04X", a); }
	}},
	{"stop-with-init", [] {                          // logic 5
		power_on();
		csr(0, STOP | INIT | STRT); rest(); want(csr0() == STOP, "STOP|INIT|STRT while stopped: CSR0 %04X", csr0());
		Drv d; d.start(); wr(RDP, STOP | INIT | STRT); rest(); want(csr0() == STOP, "STOP|INIT|STRT while running: CSR0 %04X", csr0());
	}},
	{"stop-cancels-init", [] {                       // the STOP bit is still 1 while the INIT waits for the firmware
		power_on(); Drv d; for (auto [a, v] : d.restart()) wr(a, v);
		wr(RDP, STOP); rest(); want(csr0() == STOP, "INIT, then STOP before the firmware looked: CSR0 %04X", csr0());
	}},
	{"card-reset", [] {
		power_on(); Drv d; d.start(); receive(in_frame(80, 1)); auto f = in_frame(80, 1);
		card::reset(); rest(); want(csr0() == STOP, "CSR0 %04X", csr0()); d.expect(0, f, "the RAM stays");
		receive(in_frame(80, 2)); want(rd(d.rdd(1) + 2) == 0x8000, "a frame was received after the reset"); 
		d.start(); d.put(0, out_frame(70, 3)); wr(RDP, 0x48); rest(); want(line.size() == 1, "does not send after a reset");
	}},
	{"loopback", [] {                                // firmware 3
		for (int m : { 0x04, 0x44 }) for (int who = 0; who < 3; who++) {
			power_on(); Drv d; d.mode = m; d.start();
			auto f = out_frame(100, 5, who == 0 ? OWN : who == 1 ? ALL : PEER); d.put(0, f); wr(RDP, 0x48); rest();
			want(line.empty(), "mode %04X: the frame went to the line", m);
			want(rd(d.td(0) + 2) == 0x300, "mode %04X: TMD1 %04X", m, rd(d.td(0) + 2));
			want((csr0() & TINT) && csr0() & TXON, "mode %04X: CSR0 %04X", m, csr0());
			if (who < 2) { d.expect(0, f, "looped back"); want(csr0() & RINT, "no RINT"); }
			else want(rd(d.rdd(0) + 2) == 0x8000 && !(csr0() & RINT), "a frame for another station came through the address filter");
			card::idle_check();
		}
	}},
	{"short-transmit", [] {                          // firmware 5
		for (int n = 14; n < 60; n++) {
			power_on(); Drv d; d.start(); auto f = out_frame(n, n); d.put(0, f); wr(RDP, 0x48); rest();
			want(rd(d.td(0) + 2) == 0x300 && csr0() == 0x02f3, "%d bytes: TMD1 %04X, CSR0 %04X", n, rd(d.td(0) + 2), csr0());
			want(line.size() == 1 && line[0].size() >= f.size() && !memcmp(line[0].data(), f.data(), n), "%d bytes: not on the line as given", n);
		}
	}},
	{"tiny-transmit", [] {                           // under 14 bytes: dropped, with TINT
		for (int n = 1; n < 14; n++) { power_on(); Drv d; d.start(); d.put(0, Frame(n, 1)); wr(RDP, 0x48); rest();
			want(line.empty() && !(rd(d.td(0) + 2) & 0x8000) && (csr0() & (TINT | TXON)) == (TINT | TXON), "%d bytes: TMD1 %04X, CSR0 %04X, %zu frames", n, rd(d.td(0) + 2), csr0(), line.size());
			auto f = out_frame(80, 1); d.put(1, f); wr(RDP, 0x48); rest(); want(line.size() == 1 && line[0] == f, "the next frame does not go"); }
	}},
	{"stale-status", [] {                            // status bits of the last use that the driver has left: written fresh
		power_on(); Drv d; d.start(); auto f = in_frame(80, 1); wr(d.rdd(0) + 2, 0xff00); receive(f); d.expect(0, f, "RMD1 was FF00");
		auto g = out_frame(80, 2); d.put(0, g, 0xdf00); wr(RDP, 0x48); rest(); want(line.size() == 1 && line[0] == g && rd(d.td(0) + 2) == 0x300, "TMD1 was DF00 and is %04X", rd(d.td(0) + 2));
	}},
	{"transmit-waits", [] {                          // firmware 6
		power_on(); Drv d; d.start(); auto a = out_frame(100, 1), b = out_frame(101, 2);
		d.put(1, b); wr(RDP, 0x48); rest(); want(line.empty(), "descriptor 1 was sent before 0");
		d.put(0, a); wr(RDP, 0x48); rest(); want(line.size() == 2 && line[0] == a && line[1] == b, "%zu frames, or in the wrong order", line.size());
	}},
	{"transmit-without-tdmd", [] {                   // firmware 6
		power_on(); Drv d; d.start(); for (int i = 0; i < 9; i++) { d.put(i, out_frame(100, i)); rest(); want(int(line.size()) == i + 1, "frame %d was not sent without TDMD", i); }
	}},
	{"init-and-strt", [] {                           // firmware 7
		for (int m = 0; m < 4; m++) {
			power_on(); Drv d; d.start();
			d.mode = m; auto v = d.restart(); v.back().second = INIT | STRT | INEA; for (auto [a, x] : v) wr(a, x); rest();
			int run = (m & 2 ? 0 : TXON) | (m & 1 ? 0 : RXON);
			want(csr0() == (IDON | INTR | INEA | INIT | STRT | run), "mode %d: CSR0 %04X", m, csr0());
		}
	}},
	{"multicast-hash", [] {                          // firmware 8: every bit of LADRF
		Rng r(1);
		for (int b = 0; b < 64; b++) for (int inv = 0; inv < 2; inv++) {
			power_on(); Drv d; d.ladrf = 1ull << b; if (inv) d.ladrf = ~d.ladrf; d.start();
			uint8_t m[6]; do { m[0] = r() | 1; for (int i = 1; i < 6; i++) m[i] = r(); } while (ladrf_bit(m) != b);
			auto f = in_frame(80, b, m); receive(f);
			if (!inv) d.expect(0, f, ("bit " + std::to_string(b)).c_str()); else want(rd(d.rdd(0) + 2) == 0x8000, "a multicast frame came although bit %d is 0", b);
		}
	}},
	{"multicast-filter-off", [] {
		power_on(); Drv d; d.start(); uint8_t m[6] = { 1, 0, 0x5e, 0, 0, 1 }; receive(in_frame(80, 1, m)); want(rd(d.rdd(0) + 2) == 0x8000, "multicast came with LADRF 0");
		auto f = in_frame(80, 2, ALL); receive(f); d.expect(0, f, "broadcast");
	}},
	{"promiscuous", [] {                             // firmware 8
		power_on(); Drv d; d.mode = 0x8000; d.start(); uint8_t m[6] = { 1, 0, 0x5e, 0, 0, 1 }, o[6] = { 2, 3, 4, 5, 6, 7 };
		auto f = in_frame(80, 1, m), g = in_frame(81, 2, o); receive(f); receive(g); d.expect(0, f, "multicast, LADRF 0"); d.expect(1, g, "another station's");
	}},
	{"address-of-init-block", [] {                   // firmware 9: PADR, not the MAC of the card, is the filter
		uint8_t m[6] = { 0x02, 0x34, 0x56, 0x78, 0x9a, 0xbc };
		power_on(); Drv d; d.mac = m; d.start(); auto f = in_frame(80, 1, m); receive(in_frame(80, 2, OWN)); want(rd(d.rdd(0) + 2) == 0x8000, "a frame for the old address came");
		receive(f); d.expect(0, f, "PADR's address");
		for (int b = 0; b < 48; b++) if (b != 40) { uint8_t x[6]; memcpy(x, m, 6); x[b / 8] ^= 1 << (b % 8); if (x[0] & 1) continue; receive(in_frame(80, 3, x)); want(rd(d.rdd(1) + 2) == 0x8000, "an address with bit %d wrong was taken", b); }
	}},
	{"receive-overrun", [] {                         // firmware 10
		for (int own = 1; own < 4; own++) {
			power_on(); Drv d; d.size = 200; d.start(); for (int i = own; i < 16; i++) wr(d.rdd(i) + 2, 0);
			auto f = in_frame(1000, 1); receive(f); card::idle_check();
			for (int i = 0; i < own; i++) {
				int s = rd(d.rdd(i) + 2), w = (i ? 0 : 0x200) | (i == own - 1 ? 0x4400 : 0);
				want((s & ~0x1100) == w, "%d own buffers: RMD1 of %d is %04X, %04X wanted (OFLO and ENP may be set)", own, i, s, w);
			}
			want(rd(d.rdd(own) + 2) == 0, "RMD1 of the first descriptor that is not the card's was changed to %04X", rd(d.rdd(own) + 2));
			want((csr0() & (RINT | RXON)) == (RINT | RXON), "CSR0 %04X: RINT and RXON wanted", csr0());
			for (int i = 0; i < 16; i++) wr(d.rdd(i) + 2, 0x8000); 
			auto g = in_frame(100, 2); receive(g); d.expect(own, g, "the frame after it");
		}
	}},
	{"missed-frame", [] {
		power_on(); Drv d; d.rlen = 1; d.start(); auto a = in_frame(80, 1), b = in_frame(81, 2), c = in_frame(82, 3);
		receive(a); receive(b); wr(RDP, 0x7f40); receive(c); want(csr0() == 0x90f3, "CSR0 %04X", csr0()); d.expect(0, a, "first"); d.expect(1, b, "second");
		wr(d.rdd(0) + 2, 0x8000); receive(c); d.expect(0, c, "after the miss");
	}},
	{"init-stop-init", [] {                          // logic 8: STOP, a new block and INIT between the firmware's read of INIT and its clear
		power_on(); Drv o, n; o.block = 0xc000; o.tdra = 0xc020; o.rdra = 0xc040; for (auto [a, v] : o.restart()) wr(a, v);
		rest(); wr(RDP, STOP); rest(); for (auto [a, v] : o.restart()) wr(a, v);
		static bool armed; static vector<std::pair<uint32_t, uint16_t>> ops; armed = false; ops = n.restart();
		card::on_event_clear = [](uint16_t v) { if (!armed && v & EV_INIT) { armed = true; for (auto [a, x] : ops) wr(a, x); } };
		rest(); card::on_event_clear = nullptr;
		want(armed, "the firmware never cleared INIT"); want(csr0() == 0x01c1, "CSR0 %04X", csr0());
		wr(RDP, 0x140); wr(RDP, 0x42); rest(); auto f = in_frame(80, 1); receive(f); n.expect(0, f, "the frame after it");
	}},
	{"own-without-stp", [] {                         // firmware 12; whether TINT comes for it is left open
		power_on(); Drv d; d.start(); card::watch = false; auto f = out_frame(80, 2);
		d.put(0, out_frame(80, 1), 0x8100); d.put(1, out_frame(80, 1), 0x8000); wr(RDP, 0x48); rest();
		want(line.empty(), "something was sent"); want(rd(d.td(0) + 2) == 0x100 && rd(d.td(1) + 2) == 0, "TMD1 %04X and %04X", rd(d.td(0) + 2), rd(d.td(1) + 2));
		want((csr0() & ~(TINT | INTR)) == 0x73, "CSR0 %04X", csr0());
		d.put(2, f); wr(RDP, 0x48); rest(); want(line.size() == 1 && line[0] == f, "the next frame does not go");
	}},
	{"line-full", [] {                               // net_eth_room() = 0
		power_on(); Drv d; d.start(); auto a = out_frame(100, 1); line_full = true; d.put(0, a); wr(RDP, 0x48); for (int i = 0; i < 5; i++) { lance_events(); lance_transmit(); }
		want(rd(d.td(0) + 2) == 0x8300 && !(csr0() & TINT), "given back although the line was full"); line_full = false; rest(); want(line.size() == 1 && line[0] == a, "lost");
	}},
	{"buffer-exactly-full", [] {
		for (int n : { 196, 197, 396, 397, 60, 1514 }) for (int s : { 64, 100, 200 }) { power_on(); Drv d; d.size = s; d.rlen = 5; d.rdra = 0x8038; d.tbuf = 0x8200; d.rbuf = 0x9000; d.start();
			auto f = in_frame(n, n); receive(f); card::idle_check(); int k = (n + 4 + s - 1) / s;
			want(rd(d.rdd(k - 1) + 2) == (k == 1 ? 0x300 : 0x100), "%d+4 bytes in buffers of %d: RMD1 of the last is %04X", n, s, rd(d.rdd(k - 1) + 2));
			want(rd(d.rdd(k) + 2) == 0x8000, "%d+4 bytes in buffers of %d: one descriptor too many", n, s); }
	}},
	{"transmit-too-long", [] {                       // not sent, BABL and TINT, the next frame goes
		for (int n : { 1515, 1536, 2000, 4095 }) { power_on(); Drv d; d.start(); d.put(0, out_frame(1500, 1)); wr(d.td(0) + 4, -n); wr(RDP, 0x48); rest();
			want(!(rd(d.td(0) + 2) & 0x8000) && (csr0() & (TINT | BABL | TXON)) == (TINT | BABL | TXON) && line.empty(), "%d bytes: TMD1 %04X, CSR0 %04X", n, rd(d.td(0) + 2), csr0());
			auto f = out_frame(80, 2); d.put(1, f); wr(RDP, 0x48); rest(); want(!line.empty() && line.back() == f, "%d bytes: the next frame does not go", n); }
	}},
	{"one-call-ends", [] {                           // the contract is silent about the ends of the ring; what the descriptors say then is printed
		struct { const char *what; std::function<void()> p; } stops[] = {
			{ "STOP at every access", [] { wr(RDP, STOP); } }, { "STOP and INIT at every access", [] { wr(RDP, STOP); wr(RDP, INIT); } }, { "reset at every access", [] { card::reset(); } } };
		for (auto &s : stops) { power_on(); Drv d; d.start(); wr(RDP, STOP); one_call(s.what, s.p, [] { lance_events(); });
			for (int i = 0; i < 20; i++) one_call(s.what, s.p, [] { lance_events(); lance_transmit(); });
			one_call(s.what, s.p, [] { receive(in_frame(300, 3)); }); works_after(s.what); }
		for (int first : { 0x8200, 0x8000 }) {         // a ring without ENP, without STP; every descriptor given back is the card's again at once
			const char *what = first & 0x200 ? "transmit ring without ENP" : "transmit ring without STP";
			power_on(); static Drv d; d = Drv(); d.start(); card::watch = false; for (int i = 0; i < 4; i++) d.put(i, out_frame(100, 1), i ? 0x8000 : first);
			wr(RDP, 0x48); lance_events(); static uint16_t seen; seen = 0;
			one_call(what, [] { for (int i = 0; i < 4; i++) { uint16_t s = rd(d.td(i) + 2); if (!(s & 0x8000)) { seen |= s; wr(d.td(i) + 2, 0x8000); } } }, [] { lance_transmit(); });
			printf("     note, %s: TMD1 %04X in all, CSR0 %04X, %zu frames sent\n", what, seen, csr0(), line.size());
			wr(RDP, STOP); rest(); works_after(what); }
		{ const char *what = "receive ring shorter than the frame";
			power_on(); static Drv d; d = Drv(); d.rlen = 2; d.size = 64; d.start(); card::watch = false; static uint16_t seen; seen = 0; static int given; given = 0;
			one_call(what, [] { for (int i = 0; i < 4; i++) { uint16_t s = rd(d.rdd(i) + 2); if (!(s & 0x8000)) { seen |= s; given++; wr(d.rdd(i) + 2, 0x8000); } } }, [] { receive(in_frame(1500, 4)); });
			printf("     note, %s: %d descriptors, RMD1 %04X in all, CSR0 %04X\n", what, given, seen, csr0());
			wr(RDP, STOP); rest(); works_after(what); }
	}},
	{"odd-shapes", [] {                              // the contract is silent: it must end; what happens is printed
		for (int k = 0; k < 2; k++) { power_on(); Drv d; d.start(); card::watch = false;
			if (k == 0) d.put(0, out_frame(100, 1), 0x8200);                     // no ENP, the next is not owned
			if (k == 1) for (int i = 0; i < 4; i++) d.put(i, out_frame(100, 1), i ? 0x8000 : 0x8200);   // never an ENP
			wr(RDP, 0x48); rest(); static const char *n[] = { "no ENP, next not owned", "a ring without ENP" };
			printf("     note, %s: TMD1 %04X TMD3 %04X, next TMD1 %04X, CSR0 %04X, next TMD3 %04X, %zu frames sent\n", n[k], rd(d.td(0) + 2), rd(d.td(0) + 6), rd(d.td(1) + 2), csr0(), rd(d.td(1) + 6), line.size()); }
	}},
	{"race-init", [] { race("INIT", SAME, [](Drv &d) { d.block = 0xc000; d.tdra = 0xc020; d.rdra = 0xc040; for (auto [a, v] : d.restart()) wr(a, v); }, [](Drv &) { rest(); }); }},
	{"race-strt", [] { race("STRT", SAME, [](Drv &d) { d.block = 0xc000; d.tdra = 0xc020; d.rdra = 0xc040; for (auto [a, v] : d.restart()) wr(a, v); rest(); wr(RAP, 0); wr(RDP, 0x140); wr(RDP, 0x42); }, [](Drv &) { rest(); }); }},
	{"race-transmit", [] { for (Shape s : { SAME, RINGS }) race("transmit", s, [](Drv &d) { d.start(); d.put(0, out_frame(64, 1)); d.put(1, out_frame(70, 2)); wr(RDP, 0x48); }, [](Drv &) { rest(); }); }},
	{"race-receive", [] { for (Shape s : { SAME, RINGS }) race("receive", s, [](Drv &d) { d.start(); receive(in_frame(70, 1)); }, [](Drv &) { receive(in_frame(64, 2)); }); }},
	{"race-receive-chained", [] { race("chained receive", RINGS, [](Drv &d) { d.size = 100; d.start(); }, [](Drv &) { receive(in_frame(400, 2)); }); }},
	{"race-new-layout", [] { race("receive, and the driver uses the old buffer for something else", MOVED, [](Drv &d) { d.start(); }, [](Drv &) { receive(in_frame(1000, 2)); }); }},
	{"driver", [] { live_sum = {}; for (uint32_t s = 0; s < 150; s++) try { live_run(s, false); } catch (Fault &f) { f.text += " (run " + std::to_string(s) + ")"; throw; } live_note(); }},
	{"driver-restarts", [] { live_sum = {}; for (uint32_t s = 0; s < 150; s++) try { live_run(s, true); } catch (Fault &f) { f.text += " (run " + std::to_string(s) + ")"; throw; } live_note(); }},
	};
	return t;
}

static int directed(const string &only, uint32_t) {
	int bad = 0, n = 0;
	for (auto &[name, f] : tests()) {
		if (!only.empty() && only != name) continue;
		test_name = name; n++;
		try { f(); if (name != "autoconfig") card::verify(); printf("ok   %s\n", name.c_str()); }
		catch (Fault &e) { card::between = nullptr; bad++; printf("FAIL %s: %s%s\n", name.c_str(), e.check == name ? "" : (e.check + ": ").c_str(), e.text.c_str()); }
		catch (Excluded &e) { if (e.name == "no-uae") { printf("left %s: built without UAE\n", name.c_str()); continue; } bad++; printf("FAIL %s: excluded %s\n", name.c_str(), e.name.c_str()); }
	}
	if (!n) { fprintf(stderr, "no test %s\n", only.c_str()); exit(2); }
	return bad;
}
