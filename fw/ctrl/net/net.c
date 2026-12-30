/* See net.h.  The interrupt handler does the whole job, the longest single
 * piece being one frame in and one frame out: the main loop can be inside a
 * disk block for tens of ms.  net_poll() is the same with the interrupts off,
 * for what comes without an interrupt: the time, the change of speed, and
 * drivers that set OWN without TDMD. */
#include "net.h"
#include "net_hw.h"
#include "link.h"
#include "hardware.h"
#include "irq.h"

/* shortcut: every board has this address, give each its own (the SD card's
   serial number) before two of them share one network */
static const uint8_t mac[6] = { 0x00, 0x80, 0x10, 0x4F, 0x41, 0x01 };
static uint8_t net_on;
static uint32_t irqs;	/* what lance.c wants to be called for */

/* The Amiga can write CSR0 without end and the PC can send without end; the
   main loop has the disk to serve.  So after BUDGET of work the card's events
   lose their interrupt until net_poll() comes, in the next step of TIMER: a
   third of the time.  Bytes from the line are still taken, the FIFO holds
   20 ms of them.  A main loop that stays away (a long disk block) gets
   one whole step of TIMER, then an interrupt of the line goes on. */
#define BUDGET 3000u	/* net_work: up to 2 ms */

static void service(int polled)
{
	static uint16_t since;
	static uint8_t tired;
	uint16_t t = TIMER;
	int more;

	link_time(t);
	if (!polled)
		net_work += WORK_PASS;
	if (polled ? t != since : tired && (uint16_t)(t - since) > 1) {
		/* what was too much counts for this step, but not all of it */
		net_work = net_work < BUDGET ? 0 : net_work < BUDGET * 3 / 2 ? net_work - BUDGET : BUDGET / 2;
		since = t;
		tired = 0;
	}
	if (!tired)
		lance_events();
	link_rx();
	more = !tired && lance_transmit();
	if (!tired && net_work > BUDGET) {
		since = t;
		tired = 1;
	}
	irqs = tired ? 0 : NIRQ_EVENT | (more ? NIRQ_TX : 0);
	link_tx(irqs);
}

void net_irq(void)
{
	service(0);
}

void net_poll(void)
{
	uint32_t s;

	if (!net_on)
		return;
	s = irq_save();
	service(1);
	irq_restore(s);
}

int net_putc(int c)
{
	uint32_t s;

	if (!net_on)
		return 0;
	s = irq_save();
	while (link_full() && (s & 8)) {	/* a plain terminal: as slow as the debug UART was */
		irq_restore(s);
		net_poll();
		s = irq_save();
	}
	link_time(TIMER);
	link_putc(c);
	link_tx(irqs);
	irq_restore(s);
	return 1;
}

static void drain(void)
{
	while (link_tx_busy()) {
		link_time(TIMER);	/* a PC that is gone ends the waiting */
		link_tx(0);
	}
}

/* trap.c's crash message: interrupts are off for good, so it waits for the line */
void rv_putc(int c)
{
	if (!net_on) {
		RS232(c);
		return;
	}
	drain();
	link_putc(c);
	link_tx(0);
	if (c == '\n')
		drain();
}

void net_init(void)
{
	/* A core without the card has the SD engine here: this one read asks its
	   empty FIFO for two bytes, which sets its error bit; sdc.c's start
	   clears that.  So once, before the SD card is used, and nothing else. */
	if (net_rd(NET_ID) != NET_ID_VALUE)
		return;
	net_wr(NET_MACHI, mac[3]);
	net_wr(NET_MACLO, mac[4] << 8 | mac[5]);
	lance_init();
	WaitTimer(1);	/* 5.8 ms or more: the debug UART's last byte is out before the pin changes hands */
	link_init(mac);	/* sends line feeds; the PC then has 50 ms to change its speed */
	WaitTimer(10);
	net_on = 1;
	IrqSetHandler(IRQ_NET, net_irq);
	IrqSetMode(IRQ_NET, 1);
	IrqEnable(IRQ_NET);
	net_poll();	/* sets IRQEN */
}
