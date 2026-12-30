#pragma once
#include <cstdint>
namespace rtl {
	void power_on(uint32_t mac_low, const uint8_t *ram);                     // ram: what is in its RAM now; it is cleared
	void reset();
	uint16_t host(bool wr, uint32_t a, uint16_t v);                          // a: byte offset, bit 16 = registers
	uint16_t amiga(bool wr, uint32_t a, uint16_t v, bool hi, bool lo);
	bool irq();
}
