/* See proto.h. */
#include "proto.h"

#ifndef OA_ACK_EVERY
#define OA_ACK_EVERY 4		/* data frames; test/speed.py */
#endif
#define T_ACK    100		/* ms: the longest an acknowledgement waits for company */
#define T_AGAIN  500		/* no progress for so long: send again */
#define T_ALIVE  1000
#define T_GONE   3000		/* not heard for so long: try once a second only */

#define AFTER(a, b) ((int32_t)((a) - (b)) > 0)

static uint32_t get32(const uint8_t *p)
{
	return (uint32_t)p[0] << 24 | (uint32_t)p[1] << 16 | (uint32_t)p[2] << 8 | p[3];
}

static void put32(uint8_t *p, uint32_t v)
{
	p[0] = v >> 24; p[1] = v >> 16; p[2] = v >> 8; p[3] = v;
}

static void copy(uint8_t *d, const uint8_t *s, uint32_t n)
{
	__builtin_memcpy(d, s, n);
}

/* n bytes at offset "at" of a ring, in two pieces round its end */
static void ring_put(uint8_t *ring, uint32_t size, uint32_t at, const uint8_t *p, uint32_t n)
{
	uint32_t i = at & (size - 1), k = size - i < n ? size - i : n;
	copy(ring + i, p, k);
	copy(ring, p + k, n - k);
}

static void ring_get(const uint8_t *ring, uint32_t size, uint32_t at, uint8_t *p, uint32_t n)
{
	uint32_t i = at & (size - 1), k = size - i < n ? size - i : n;
	copy(p, ring + i, k);
	copy(p + k, ring, n - k);
}

void oa_init(struct oa *o, uint32_t session, uint8_t *tx, uint32_t txsize, uint8_t *rx, uint32_t rxsize, uint32_t now)
{
	*o = (struct oa){ .me = session, .tx = tx, .rx = rx, .txsize = txsize, .rxsize = rxsize,
		.t_sent = now - T_ALIVE, .t_moved = now, .t_heard = now - T_GONE, .ack_now = 1, .fresh = 1 };
}

void oa_open(struct oa *o)
{
	o->opened = o->end;
	o->fresh = 1;
}

static void heard_new(struct oa *o, uint32_t from)
{
	if (o->peer)
		o->left = o->peer;
	if (o->fresh) {		/* what the program has written waits for just this moment */
		o->base += o->opened;
		o->end -= o->opened;
	} else {		/* some of it may have arrived already */
		o->end = 0;
	}
	o->opened = 0;
	o->peer = from;
	o->una = o->nxt = o->high = o->short_end = o->limit = 0;
	o->rd = o->got = o->told = 0;
	o->probe = o->owed = 0;
	o->ack_now = 1;
}

static void acked(struct oa *o, uint32_t a, uint32_t now)
{
	if (!AFTER(a, o->una) || AFTER(a, o->high))
		return;
	/* One frame was sent again.  An ack for more than that one: the others had arrived, or are
	   on their way, and only the answer was late.  Otherwise they are lost too. */
	if (o->probe)
		o->nxt = AFTER(a, o->nxt) ? o->high : a;
	else if (AFTER(a, o->nxt))
		o->nxt = a;
	o->una = a;
	if (AFTER(a, o->opened))
		o->fresh = 0;
	o->probe = 0;
	o->t_moved = now;
}

int oa_in(struct oa *o, const uint8_t *f, uint32_t len, uint32_t now)
{
	uint32_t from, at, n;

	if (len < OA_HEAD || f[0] != 0x4F || f[1] != 0x41 || f[2] != 1 || f[3])
		return 0;
	from = get32(f + 4);
	at = get32(f + 12);
	n = (uint32_t)f[24] << 8 | f[25];
	if (n > OA_DATA || OA_HEAD + n > len || !from || from == o->left)
		return 0;
	if (from != o->peer)
		heard_new(o, from);
	o->t_heard = now;
	if (get32(f + 8) != o->me) {	/* it does not know us yet */
		o->ack_now = 1;
		return 1;
	}
	acked(o, get32(f + 16), now);
	if (AFTER(get32(f + 20), o->limit))
		o->limit = get32(f + 20);
	if (n) {
		if (at != o->got || n > o->rxsize - oa_waiting(o)) {
			o->ack_now = 1;
			return 1;
		}
		ring_put(o->rx, o->rxsize, at, f + OA_HEAD, n);
		o->got += n;
		if (!o->owed++)
			o->t_owed = now;
		if (n < OA_DATA || o->owed >= OA_ACK_EVERY)
			o->ack_now = 1;
	}
	return 1;
}

uint32_t oa_out(struct oa *o, uint8_t *f, uint32_t now)
{
	uint32_t n = 0, more = 0;

	if (o->nxt != o->una && now - o->t_moved >= (now - o->t_heard > T_GONE ? T_ALIVE : T_AGAIN)) {
		o->nxt = o->una;
		o->probe = 1;
		o->t_moved = now;
	}
	if (AFTER(o->limit, o->nxt) && !(o->probe && o->nxt != o->una)) {
		more = o->end - o->nxt;
		n = o->limit - o->nxt;
		if (n > more)
			n = more;
		if (n > OA_DATA)
			n = OA_DATA;
		/* small frames: not while the window is nearly closed, and one at a time */
		if (n < OA_DATA && o->nxt != o->una && (n < more || AFTER(o->short_end, o->una)))
			n = 0;
	}
	if (!n && !o->ack_now && !(o->owed && now - o->t_owed >= T_ACK) && now - o->t_sent < T_ALIVE)
		return 0;
	o->told = o->rd + o->rxsize;
	o->owed = o->ack_now = 0;
	o->t_sent = now;
	f[0] = 0x4F; f[1] = 0x41; f[2] = 1; f[3] = 0;
	put32(f + 4, o->me);
	put32(f + 8, o->peer);
	put32(f + 12, o->nxt);
	put32(f + 16, o->got);
	put32(f + 20, o->told);
	f[24] = n >> 8; f[25] = n;
	if (n) {
		ring_get(o->tx, o->txsize, o->base + o->nxt, f + OA_HEAD, n);
		if (o->nxt == o->una)
			o->t_moved = now;
		o->nxt += n;
		if (AFTER(o->nxt, o->high))
			o->high = o->nxt;
		if (n < OA_DATA)
			o->short_end = o->nxt;
	}
	return OA_HEAD + n;
}

uint32_t oa_write(struct oa *o, const uint8_t *p, uint32_t n)
{
	uint32_t room = o->txsize - (o->end - o->una);

	if (n > room)
		n = room;
	ring_put(o->tx, o->txsize, o->base + o->end, p, n);
	o->end += n;
	return n;
}

uint32_t oa_read(struct oa *o, uint8_t *p, uint32_t n)
{
	if (n > oa_waiting(o))
		n = oa_waiting(o);
	if (p)
		ring_get(o->rx, o->rxsize, o->rd, p, n);
	o->rd += n;
	/* the other side had to stop and can go on */
	if ((int32_t)(o->told - o->got) < OA_DATA && o->rd + o->rxsize - o->told >= OA_DATA)
		o->ack_now = 1;
	return n;
}
