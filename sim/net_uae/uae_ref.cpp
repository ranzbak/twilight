// UAE's a2065.cpp, unchanged, as the reference.  UAE_CPP is its path.  Its statics are reached from here.
#include "card.h"
std::vector<Frame> uae::tx;
#ifdef NO_UAE
static void none() { throw Excluded{"no-uae"}; }
void uae::power_on() { none(); } void uae::w16(uint32_t, uint16_t) { none(); } void uae::w8(uint32_t, uint8_t) { none(); }
uint16_t uae::r16(uint32_t) { return 0; } uint8_t uae::r8(uint32_t) { return 0; } void uae::reset() { none(); } void uae::rx(const Frame &) { none(); }
void uae::settle() { none(); } bool uae::irq() { return false; } uint8_t *uae::ram() { return nullptr; }
#else
#include "uae_stub.h"
#include UAE_CPP
#undef RAP
#undef RDP

void ethernet_trigger(netdriverdata *, void *) {
	Frame f(4000); int n = f.size();
	if (getfunc(nullptr, f.data(), &n)) { f.resize(n); uae::tx.push_back(f); }
}

static uae_u8 *txd(int i) { return boardram + ((am_tdr_tdra + (i % am_tdr_tlen) * 8) & RAM_MASK); }
static uae_u8 *rxd(int i) { return boardram + ((am_rdr_rdra + (i % am_rdr_rlen) * 8) & RAM_MASK); }
static bool bad_count(uae_u8 *d) { return (d[4] & 0xf0) != 0xf0; }

// One look at the transmit ring.  UAE walks past a descriptor that it does not own, the contract's pointer waits: not looked at then.
static bool transmit() {
	if (!(csr[0] & CSR0_TXON)) return false;
	int at = tdr_offset % am_tdr_tlen, total = 0;
	uae_u16 s = gword(txd(at) + 2);
	if (!(s & TX_OWN)) return false;
	if (!(s & TX_STP)) throw Excluded{"tx-own-without-stp"};
	for (int i = 0;; i++) {
		uae_u8 *d = txd(at + i);
		if (i == am_tdr_tlen) throw Excluded{"tx-chain-round-the-ring"};
		if (!(gword(d + 2) & TX_OWN)) {          // a chain that breaks off: as UAE
			if (total < 60) throw Excluded{"tx-under-60"};
			check_transmit();
			return true;
		}
		if (bad_count(d)) throw Excluded{"byte-count-without-ones"};
		total += 65536 - gword(d + 4);
		if (gword(d + 2) & TX_ENP) break;
	}
	bool own_fcs = (am_mode & MODE_DTCR) && !(s & TX_ADD_FCS);
	if (total < (own_fcs ? 64 : 60)) throw Excluded{"tx-under-60"};
	if (total > (own_fcs ? 1518 : 1514)) throw Excluded{"tx-too-long"};
	check_transmit();
	return true;
}

void uae::settle() { while (transmit()) {} }

void uae::power_on() {
	a2065_init(0); configured = 0xe9;
	a2065_reset();
	td = &stub_td;
	memset(boardram, 0, sizeof boardram);
	am_mode = 0; am_ladrf = 0; am_rdr_rlen = am_tdr_tlen = 0; tdr_offset = rdr_offset = 0; transmitlen = 0; uae_int_requested = 0;
	tx.clear();
}
void uae::reset() { a2065_reset(); td = &stub_td; rethink_a2065(); }

void uae::w16(uint32_t a, uint16_t v) {
	if (a != RDP || rap) { a2065_wput(a, v); return; }
	bool stopped = csr[0] & CSR0_STOP, inited = csr[0] & CSR0_INIT, demand = (v & CSR0_TDMD) && !(v & CSR0_STOP);
	if (stopped && (v & CSR0_STOP) && (v & (CSR0_INIT | CSR0_STRT))) throw Excluded{"stop-with-init-or-strt"};
	if (stopped && (v & CSR0_STRT) && !(v & CSR0_INIT) && !am_initialized) throw Excluded{"strt-before-init"};
	if (!stopped && !inited && (v & CSR0_INIT) && !(v & CSR0_STOP)) throw Excluded{"init-while-running"};
	if (stopped && (v & CSR0_INIT)) {
		if ((csr[1] & RAM_MASK) > RAM_SIZE - 24) throw Excluded{"init-block-over-the-end"};    // UAE reads behind its RAM
		int mode = gword(boardram + (csr[1] & RAM_MASK));
		if (mode & MODE_LOOP) throw Excluded{"loopback"};
		if ((v & CSR0_STRT) && ((mode ^ am_mode) & (MODE_DTX | MODE_DRX))) throw Excluded{"init-and-strt-new-mode"};
	}
	uae_u16 c3 = csr[3];
	a2065_wput(a, demand ? v & ~CSR0_TDMD : v);
	if (v & CSR0_INIT && !(v & CSR0_STOP)) csr[3] = c3;     // contract 6, logic 2: INIT leaves CSR3
	memcpy(realmac, fakemac, 6);                     // the card's address is the init block's: nothing to translate
	if (demand) settle();
}
void uae::w8(uint32_t a, uint8_t v) { a2065_bput(a, v); }
uint16_t uae::r16(uint32_t a) { return a2065_wget(a); }
uint8_t uae::r8(uint32_t a) { return a2065_bget(a); }
bool uae::irq() { return uae_int_requested & 4; }
uint8_t *uae::ram() { return boardram; }

void uae::rx(const Frame &in) {
	if (!(csr[0] & CSR0_RXON)) return;
	Frame f = in;
	if (f.size() < 60) f.resize(60);                 // contract, section 3: the receiver pads
	bool own = !memcmp(&f[6], realmac, 6), group = f[0] & 1, all = !memcmp(&f[0], broadcast, 6);
	if (own) throw Excluded{"rx-from-own-address"};
	if (group && !all) {
		bool hash = am_ladrf >> ladrf_bit(&f[0]) & 1;
		if ((prom || hash) != (am_ladrf != 0)) throw Excluded{"multicast-hash"};
	}
	bool take = (group && !all) ? am_ladrf != 0 : prom || all || !memcmp(&f[0], realmac, 6);
	if (take && gword(rxd(rdr_offset) + 2) & RX_OWN) {
		int left = f.size() + 4;
		for (int i = 0; left > 0; i++) {
			uae_u8 *d = rxd(rdr_offset + i);
			if (i == am_rdr_rlen || !(gword(d + 2) & RX_OWN)) throw Excluded{"rx-out-of-buffers-in-frame"};
			if (bad_count(d)) throw Excluded{"byte-count-without-ones"};
			left -= 65536 - gword(d + 4);
		}
	}
	gotfunc(nullptr, f.data(), f.size());
}
#endif
