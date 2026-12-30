/* The serial link to the PC (net-contract.md section 3): frames, speed, log.
 * Like lance.c it runs with the interrupts off and reaches the hardware
 * through net_hw.h only.  "ticks" is hardware.h's TIMER (5.805 ms). */
#ifndef NET_LINK_H
#define NET_LINK_H

#include <stdint.h>

void link_init(const uint8_t mac[6]);
void link_rx(void);		/* takes received bytes, at most LINK_RX_MAX */
void link_tx(int more);		/* fills the send FIFO and sets IRQEN; more: call back as soon as the line has room */
int link_tx_busy(void);		/* 1: bytes wait in memory */
void link_time(uint16_t ticks);	/* ALIVE, time-out */
void link_putc(int c);		/* text: to the terminal as it is, or as LOG frames */

#define LINK_RX_MAX 512
#define LINK_FEED   40	/* line feeds before the text after a change of speed or a reset */

#endif
