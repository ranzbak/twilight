// Interfaces of the bench: the reference (UAE), the model of the FPGA logic and the firmware's side of it.
#pragma once
#include <cstdint>
#include <stdexcept>
#include <string>
#include <vector>
typedef std::vector<uint8_t> Frame;
enum { ERR = 0x8000, BABL = 0x4000, CERR = 0x2000, MISS = 0x1000, MERR = 0x800, RINT = 0x400, TINT = 0x200, IDON = 0x100, INTR = 0x80,
       INEA = 0x40, RXON = 0x20, TXON = 0x10, TDMD = 8, STOP = 4, STRT = 2, INIT = 1 };
enum { EV_INIT = 1, EV_STRT = 2, EV_STOP = 4, EV_TDMD = 8, EV_RESET = 16 };
enum { RDP = 0x4000, RAP = 0x4002, RAM = 0x8000 };

uint32_t crc32_le(const uint8_t *p, int n);             // reflected, start ~0, not inverted at the end
int ladrf_bit(const uint8_t *mac);

// A case in which section 6 of the contract does not follow UAE, or in which UAE cannot be asked.
struct Excluded { std::string name; };
struct Fault { std::string check, text; };

namespace uae {
	void power_on();
	void w16(uint32_t a, uint16_t v); void w8(uint32_t a, uint8_t v);
	uint16_t r16(uint32_t a); uint8_t r8(uint32_t a);
	void reset();
	void rx(const Frame &);
	void settle();
	bool irq();
	uint8_t *ram();
	extern std::vector<Frame> tx;
}

namespace card {                                         // the logic after the contract, sections 1, 2 and 6
	void power_on(uint32_t mac_low);
	void w16(uint32_t a, uint16_t v); void w8(uint32_t a, uint8_t v);
	uint16_t r16(uint32_t a); uint8_t r8(uint32_t a);
	void reset();
	bool irq();
	bool event_pending();
	uint8_t *ram();
	uint16_t fw_reg_r(int off); void fw_reg_w(int off, uint16_t v);
	uint16_t fw_ram_r(int word); void fw_ram_w(int word, uint16_t v);
	uint16_t fw_csr0();                              // CSR0 as it reads, without an access
	extern unsigned long misses, taken;              // frames: MISS set; receive descriptors given back
	void verify();                                   // with the RTL: its RAM is the model's
	void idle_check();                               // at rest: every released descriptor has had its interrupt
	extern unsigned long activity, accesses;         // fw writes that changed something; all fw accesses
	extern bool watch;                               // the firmware may write only what it owns
	extern void (*on_event_clear)(uint16_t v);       // the Amiga between the firmware's read of EVENT and its clear
	extern void (*between)();                        // called before every access of the firmware: the Amiga's chance
	extern std::string bug;                          // planted errors of the logic
}
