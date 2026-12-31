#include "pic.h"

/* Apollo's way to know the screen: what is written up to $DFF1FE reads back at the same place in $DFE000.  On any other Amiga $DFE1E6 is the mirror of a
   register that nobody has.  Read twice with other words on the bus in between: the last word written can stand there. */
int saga_there(void)
{
	const u16 before = BACK_W(0x1e6);
	int ok = 1;
	for (u32 v = 0x1234; v != 0; v = v == 0x1234 ? 0xedca : 0) {
		SAGA_W(0x1e6) = v;
		(void)SAGA_W(0x006); (void)*(volatile u16 *)0xf80000;
		if (BACK_W(0x1e6) != v) ok = 0;
	}
	SAGA_W(0x1e6) = ok ? before : 0;
	return ok;
}
void saga_get(struct saga *s) { s->mode = BACK_W(0x1f4); s->at = BACK_L(0x1ec); s->modulo = BACK_W(0x1e6); s->pointer = BACK_L(0x1d0); }
static void screen(u16 mode, u32 at, u16 modulo) { SAGA_W(0x1e6) = modulo; SAGA_L(0x1ec) = at; SAGA_W(0x1f4) = mode; }   /* the mode last, as Apollo says */
void saga_put(const struct saga *s) { SAGA_L(0x1d0) = s->pointer; screen(s->mode, s->at, s->modulo); }
void saga_show(u16 mode, const struct pic *p) { screen(mode, (u32)p->at, pic_modulo(p)); }
void saga_palette(void) { for (int i = 0; i < 256; i++) SAGA_L(0x388) = i << 24 | pal(i); }

int saga_registers(u32 *reg, u32 *want, u32 *got)       /* with no mode on: nothing of this is shown */
{
	static const u16 word[4] = { 0x0000, 0xfffe, 0x3a5c, 0x6554 };
	struct saga was;
	int ok = 1;
	saga_get(&was);
	for (int i = 0; ok && i < 4; i++) {
		SAGA_W(0x1e6) = word[i]; SAGA_L(0x1ec) = word[i] << 16 | word[3 - i]; SAGA_W(0x1d0) = word[i] | 0x2000; SAGA_W(0x1d2) = word[3 - i] | 0x2000;
		(void)SAGA_W(0x006);
		const u32 w[4] = { word[i], word[i] << 16 | word[3 - i], word[i] | 0x2000, word[3 - i] | 0x2000 };
		const u32 g[4] = { BACK_W(0x1e6), BACK_L(0x1ec), BACK_W(0x1d0), BACK_W(0x1d2) };
		for (int k = 0; ok && k < 4; k++) if (w[k] != g[k]) { ok = 0; *want = w[k]; *got = g[k]; *reg = k == 0 ? 0x1e6 : k == 1 ? 0x1ec : k == 2 ? 0x1d0 : 0x1d2; }
	}
	saga_put(&was);
	return ok;
}
/* A raster in step with the chipset begins its blank twice, a few lines from each other: a picture counts when the line was high before */
int rate_look(struct rate *r)
{
	const int l = saga_line();
	if (l > r->top) r->top = l;
	if (l >= 64) r->high = 1;
	else if (l < 32 && r->high) { r->high = 0; r->frames++; return 1; }
	return 0;
}

/* ---- the old pointer: 16 x 16, a frame of colour 1, a cross of colour 2, colour 3 in its middle */
void pointer_image(void)
{
	for (int y = 0; y < 16; y++) {
		u32 p0 = 0, p1 = 0;
		for (int x = 0; x < 16; x++) {
			const int mid = x >= 6 && x < 10 && y >= 6 && y < 10, c = x == 0 || y == 0 || x == 15 || y == 15 ? 1 : mid ? 3 : x == y || x == 15 - y ? 2 : 0;
			p0 = p0 << 1 | (c & 1); p1 = p1 << 1 | c >> 1;
		}
		*(volatile u16 *)(0xdff800 + 4 * y) = p0; *(volatile u16 *)(0xdff802 + 4 * y) = p1;
	}
	SAGA_W(0x3a2) = 0xfff; SAGA_W(0x3a4) = 0xf00; SAGA_W(0x3a6) = 0x0f0;
}
void pointer_at(int x, int y) { SAGA_W(0x1d0) = x + 16; SAGA_W(0x1d2) = y + 8; }
void pointer_hide(void) { SAGA_W(0x1d0) = 16383; SAGA_W(0x1d2) = 16383; }
