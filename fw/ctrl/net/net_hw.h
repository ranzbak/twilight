/* The A2065 network card (plan/complete/net-contract.md): the registers, and
 * the seam between lance.c / link.c and everything around them.
 *
 * On the RISC-V the accesses are plain loads and stores.  Anywhere else (the
 * host tests, FS-UAE) and with -DNET_MODEL they are functions which the test
 * or the emulator supplies.
 *
 * lance.c needs from outside: net_rd, net_wr, net_ram_rd, net_ram_wr,
 * net_eth_room and net_eth_send.  Nothing else, no library.
 *
 * Calling lance.c: every function runs with the interrupts off (from the
 * interrupt handler, or from net_poll() between irq_save and irq_restore), so
 * they never interrupt each other.  What can happen in the middle of one is
 * an access by the Amiga: a STOP then shows as EVENT bit 2 (and CSR0 = 4),
 * and lance.c looks at EVENT right before every descriptor write.  A model
 * does this by changing EVENT inside one of its functions; it need not (and
 * must not) call lance.c from there.
 *
 * One service pass:
 *     lance_events();
 *     lance_receive(frame, len);      for a frame that came in
 *     while (lance_transmit()) ;      (the firmware: one per pass)
 * lance_events() can leave events behind (a STOP that came while it worked):
 * EVENT is not 0 then and it wants another call.
 */
#ifndef NET_HW_H
#define NET_HW_H

#include <stdint.h>

/* ---- registers, byte offsets */
#define NET_ID        0x00
#define NET_EVENT     0x04
#define NET_CSR0      0x08   /* write: set */
#define NET_CSR0C     0x0C   /* write: clear */
#define NET_CSR1      0x10
#define NET_CSR2      0x14
#define NET_CSR3      0x18
#define NET_MACLO     0x1C
#define NET_MACHI     0x20
#define NET_UDATA     0x24   /* read: bit 8 = valid */
#define NET_UDATA2    0x28   /* 15:8 is the first byte on the line */
#define NET_RXLVL     0x2C   /* write 1: empty the FIFO */
#define NET_TXFREE    0x30
#define NET_UCFG      0x34
#define NET_UERR      0x38
#define NET_IRQEN     0x3C
#define NET_IRQPEND   0x40
#define NET_RXMARK    0x44

#define NET_ID_VALUE  0xA265

#define EV_INIT       0x01
#define EV_STRT       0x02
#define EV_STOP       0x04
#define EV_TDMD       0x08
#define EV_RESET      0x10

#define TXFREE_MASK   0x0FFF
#define TXFREE_BUSY   0x8000

#define NIRQ_EVENT    0x1
#define NIRQ_RX       0x2
#define NIRQ_TX       0x4

/* ---- CSR0 */
#define CSR0_ERR      0x8000
#define CSR0_BABL     0x4000
#define CSR0_CERR     0x2000
#define CSR0_MISS     0x1000
#define CSR0_MERR     0x0800
#define CSR0_RINT     0x0400
#define CSR0_TINT     0x0200
#define CSR0_IDON     0x0100
#define CSR0_INTR     0x0080
#define CSR0_INEA     0x0040
#define CSR0_RXON     0x0020
#define CSR0_TXON     0x0010
#define CSR0_TDMD     0x0008
#define CSR0_STOP     0x0004
#define CSR0_STRT     0x0002
#define CSR0_INIT     0x0001

/* ---- accesses.  net_ram_*: 16-bit word n = 0..16383 of the card's RAM,
   big endian as the Amiga sees it (bits 15:8 = the byte at 2n) */
#if defined(__riscv) && !defined(NET_MODEL)
#define NET_RAM_BASE  0xFFEE0000u
#define NET_REG_BASE  0xFFEF0000u
static inline uint32_t net_rd(unsigned off)
{
	return *(volatile uint32_t *)(NET_REG_BASE + off);	/* the bridge reads bits 31:16 as 0 */
}
static inline void net_wr(unsigned off, uint32_t v)
{
	*(volatile uint32_t *)(NET_REG_BASE + off) = v;
}
static inline uint32_t net_ram_rd(unsigned n)
{
	return *(volatile uint32_t *)(NET_RAM_BASE + 4 * n);
}
static inline void net_ram_wr(unsigned n, uint32_t v)
{
	*(volatile uint32_t *)(NET_RAM_BASE + 4 * n) = v;	/* bits 31:16 are ignored */
}
#else
uint32_t net_rd(unsigned off);
void net_wr(unsigned off, uint32_t v);
uint32_t net_ram_rd(unsigned n);
void net_ram_wr(unsigned n, uint32_t v);
#endif

/* ---- the line, as lance.c uses it (link.c; the tester's model) */
#define ETH_MIN 14	/* without FCS */
#define ETH_MAX 1514
int net_eth_room(void);		/* 1: net_eth_send() takes a frame of ETH_MAX now */
void net_eth_send(const uint8_t *frame, unsigned len);	/* ETH_MIN..ETH_MAX, copied before it returns */

/* ---- lance.c */
void lance_init(void);		/* once, before anything else */
void lance_events(void);	/* takes what is in EVENT and acts on it */
/* Sends at most one frame of the transmit ring.  1: did something, call again
   (now or later); 0: nothing to do, or no room on the line. */
int lance_transmit(void);
/* A frame from the line, without FCS, ETH_MIN..ETH_MAX (others are dropped).
   lance.c pads it and appends the FCS in place: the buffer has room for
   max(len, 60) + 4 bytes. */
void lance_receive(uint8_t *frame, unsigned len);
/* The same with the FCS known already (used from 60 bytes on); frame word aligned. */
void lance_receive_fcs(uint8_t *frame, unsigned len, uint32_t fcs);

/* CRC-32 (IEEE 802.3, reflected): start with 0xFFFFFFFF, the FCS is the
   complement, low byte first.  The table is lance_init()'s. */
extern uint32_t net_crctab[256];
uint32_t net_crc(uint32_t crc, const uint8_t *p, unsigned len);

/* Every load and store costs the RISC-V a trip to the SDRAM, so the loops
   move words.  p is a multiple of 4. */
static inline uint32_t net_ld32(const void *p)
{
	uint32_t v;
	__builtin_memcpy(&v, __builtin_assume_aligned(p, 4), 4);
	return v;
}
static inline void net_st32(void *p, uint32_t v)
{
	__builtin_memcpy(__builtin_assume_aligned(p, 4), &v, 4);
}
#define NET_ALIGNED(p) (((uintptr_t)(p) & 3) == 0)

/* The core shifts one bit a clock and multiplies in one instruction, so the
   loops shift by 8 and more with a multiplication.  n: a constant, 1..31. */
static inline uint32_t net_shl(uint32_t v, unsigned n)
{
#ifdef __riscv
	uint32_t r;
	__asm__("mul %0, %1, %2" : "=r"(r) : "r"(v), "r"(1u << n));
	return r;
#else
	return v << n;
#endif
}
static inline uint32_t net_shr(uint32_t v, unsigned n)
{
#ifdef __riscv
	uint32_t r;
	__asm__("mulhu %0, %1, %2" : "=r"(r) : "r"(v), "r"(1u << (32 - n)));
	return r;
#else
	return v >> n;
#endif
}
/* one byte of the CRC; c may have more than 8 bits */
static inline uint32_t net_crc1(uint32_t crc, uint32_t c)
{
	return net_crctab[(crc ^ c) & 0xFF] ^ net_shr(crc, 8);
}
/* four, the first in bits 7:0 */
static inline uint32_t net_crc4(uint32_t crc, uint32_t w)
{
	return net_crc1(net_crc1(net_crc1(net_crc1(crc ^ w, 0), 0), 0), 0);
}
/* two big endian halves as one word of memory */
static inline uint32_t net_le32(uint32_t a, uint32_t b)
{
	return net_shr(a, 8) | net_shl((a & 0xFF) | (b & 0xFF00), 8) | net_shl(b, 24);
}

/* ---- counters (the ALIVE text shows them) */
enum {
	NC_TX, NC_RX,		/* Ethernet frames sent, delivered to the Amiga */
	NC_MISS, NC_FILTER,	/* received: no descriptor; not for this address or receiver off */
	NC_TXERR,		/* transmit: too long, too short, broken chain */
	NC_BAD,			/* link: frames dropped (CRC, length, type) */
	NC_LOG,			/* link: log characters lost */
	NC_N
};
extern uint32_t net_count[NC_N];

/* What the work has cost, for net.c's time budget: the CPU has no clock finer
   than TIMER's 5.8 ms (mcycle reads 0).  One unit is about 64 clocks, a byte
   received or sent; the rest measured with sim/net_fw. */
#define WORK_PASS     28	/* a call of the handler */
#define WORK_FRAME    60	/* an Ethernet frame, besides its bytes */
#define WORK_DESC     8		/* a descriptor */
extern uint32_t net_work;

#endif
