// Between FS-UAE's a2065.cpp (a2065.patch) and the OpenAARS card: ../card.cpp for the logic, lance.c for the Am7990.
#pragma once
#include <cstdint>
extern bool glue_on;                              // A2065_CARD=lance in the environment; else UAE's own card
uint8_t *glue_ram();
void glue_reset(uint32_t mac_low);
uint16_t glue_r(uint32_t a);
void glue_w(uint32_t a, uint16_t v);
void glue_poll();                                 // once a line
bool glue_irq();
void glue_rx(const uint8_t *f, int len);          // may come from another thread
void glue_trace(const char *what, uint32_t a, uint32_t v);   // A2065_TRACE=<file>: accesses and frames as a script for bench --play
void glue_trace_rx(const uint8_t *f, int len);
// line.cpp: the Ethernet line, the same for both cards
void line_tx(const uint8_t *f, int len);          // from the card
bool line_room();
void line_got(const uint8_t *f, int len);         // from slirp, in its thread
void line_before();                               // once a line, before the card's work
void line_look(bool after);                       // before and behind everything in which the card may give a descriptor back
void line_w(uint32_t a, uint16_t v);              // the driver's accesses to the chip
void line_r(uint32_t a, uint16_t v);
void line_out(const uint8_t *f, int len);         // supplied by a2065.cpp: to slirp
void line_in(const uint8_t *f, int len);          // supplied by a2065.cpp: into the card
