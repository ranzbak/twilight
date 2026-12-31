/* The serial port's protocol, Amiga side: plan/complete/net-contract.md, section 8.
 * No Amiga calls and no library, so it runs on the PC too (test/).  The caller sees that nothing
 * in here runs twice at a time and brings the time, in milliseconds. */
#ifndef OA_PROTO_H
#define OA_PROTO_H

#include <stdint.h>

#define OA_TYPE   0x88B6
#define OA_HEAD   26
#define OA_DATA   1408			/* most data bytes in a frame */
#define OA_FRAME  (OA_HEAD + OA_DATA)

struct oa {
	uint32_t me, peer, left;	/* sessions: ours, the other side's (0: not heard yet), the one it had before */
	uint8_t *tx, *rx;		/* rings; an offset & (size - 1) is the place */
	uint32_t txsize, rxsize;	/* powers of 2, at least 2 * OA_DATA */
	/* sending: una <= nxt <= high <= end.  una: acknowledged, nxt: goes next, high: sent at least once */
	uint32_t una, nxt, high, end, limit, short_end;
	/* receiving: rd: the program has read up to here, got: expected next, told: the limit in our last frame */
	uint32_t rd, got, told;
	uint32_t t_sent, t_moved, t_heard, t_owed;
	uint32_t opened, base;		/* end when the device was opened; what to add to an offset for its place in tx */
	uint8_t probe, ack_now, owed;
	uint8_t fresh;			/* nothing written since then has been acknowledged */
};

void oa_init(struct oa *o, uint32_t session, uint8_t *tx, uint32_t txsize, uint8_t *rx, uint32_t rxsize, uint32_t now);
void oa_open(struct oa *o);	/* a new program begins to write */
int oa_in(struct oa *o, const uint8_t *f, uint32_t len, uint32_t now);	/* a frame without its Ethernet header; 0: not for us */
uint32_t oa_out(struct oa *o, uint8_t *f, uint32_t now);		/* the next frame to send and its length, 0: none now; call until 0 */
uint32_t oa_write(struct oa *o, const uint8_t *p, uint32_t n);		/* how many bytes found room */
uint32_t oa_read(struct oa *o, uint8_t *p, uint32_t n);			/* how many bytes there were; p 0: thrown away */
static inline uint32_t oa_waiting(const struct oa *o) { return o->got - o->rd; }

#endif
