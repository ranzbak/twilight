/* The network card's firmware alone: the interrupt does everything, as while the main loop is inside a disk block. */
#include "irq.h"
#include "hardware.h"
#include "net/net.h"

#define MARK (*(volatile unsigned *)0xFFFFFF90)

void WaitTimer(unsigned long t) { (void)t; }

static void handler(void)
{
	MARK = 1;
	net_poll();	/* net.c's handler is this without the irq_save */
	MARK = 0;
}

int main(void)
{
	const char *s = "boot log\n";
	net_init();
	IrqSetHandler(IRQ_NET, handler);
	while (*s)
		putchar(*s++);
	while (!MARK)	/* the bench: the speed has changed */
		net_poll();
	for (;;)
		__asm__ volatile("" : : : "memory");
}
