/* The A2065 network card and its link to the PC (plan/complete/net-contract.md):
 * lance.c the Am7990, link.c the line, net.c the interrupt and the main loop. */
#ifndef NET_H
#define NET_H

void net_init(void);	/* first thing in main(); does nothing on a core without the card */
void net_poll(void);	/* every pass of a main loop */
void net_irq(void);	/* the interrupt handler */
int net_putc(int c);	/* uart.c's putchar(): 0 = no card, the debug UART has the pin */

#endif
