/* The network card's firmware alone with a main loop: POLL=1 it calls net_poll() each pass as the real one does, POLL=0
   never, as while it is inside a disk block.  A pass is a piece of work of fixed length, in cached memory and registers. */
#include "irq.h"
#include "hardware.h"
#include "net/net.h"
#include "net/link.h"

#define MARK (*(volatile unsigned *)0xFFFFFF90)
#define LOOP (*(volatile unsigned *)0xFFFFFF94)	/* 1: the work begins, 2: it ends */

void WaitTimer(unsigned long t) { (void)t; }

static void handler(void)
{
	MARK = 1;
	net_irq();
	MARK = 0;
}

int main(void)
{
	const char *s = "boot log\n";
	net_init();
	IrqSetHandler(IRQ_NET, handler);
	while (*s)
		putchar(*s++);
	while (link_tx_busy())
		net_poll();
	while (!MARK)	/* the bench: the speed has changed */
		if (POLL)
			net_poll();
	for (;;) {
		if (POLL)
			net_poll();
		LOOP = 1;
		for (unsigned i = 0; i < 2000; i++)
			__asm__ volatile("" : : : "memory");
		LOOP = 2;
	}
}
