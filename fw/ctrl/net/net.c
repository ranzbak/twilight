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
static int more;	/* the transmit ring holds more: come back when the line has room */

static void service(void)
{
	link_time(TIMER);
	lance_events();
	link_rx();
	more = lance_transmit();
	link_tx(more);
}

void net_poll(void)
{
	uint32_t s;

	if (!net_on)
		return;
	s = irq_save();
	service();
	irq_restore(s);
}

int net_putc(int c)
{
	uint32_t s;

	if (!net_on)
		return 0;
	s = irq_save();
	link_time(TIMER);
	link_putc(c);
	link_tx(more);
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
	IrqSetHandler(IRQ_NET, service);
	IrqSetMode(IRQ_NET, 1);
	IrqEnable(IRQ_NET);
}
