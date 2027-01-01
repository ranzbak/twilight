#include "pic.h"
/* Lists for a Copper that reaches the registers above $DFF1FE: bit 4 of FMODE, which every list sets at its top and clears at its end.  A first word with bit 15 is then a
   32-bit move of three words.  Only a list of cop_probe() may run on a chipset of which that is not known: elsewhere $DFF296 would be DMACON. */
static u16 *cl;
static void w16(u32 r, u32 v) { *cl++ = r; *cl++ = v; }
static void w32(u32 r, u32 v) { *cl++ = r | 0x8000; *cl++ = v >> 16; *cl++ = v; }
static void line(int y) { if (y == 256) { *cl++ = 0xffdf; *cl++ = 0xfffe; } *cl++ = (y & 255) << 8 | 1; *cl++ = 0xfffe; }

void cop_begin(u16 *list, u32 plane0, u32 plane1, s32 bpr, u32 nothing)
{
	cl = list;
	w16(0x1fc, 0x0010);                         /* first: sim/kick changes it there, for a machine without the bit */
	for (int i = 0; i < 8; i++) { w16(0x120 + 4 * i, nothing >> 16); w16(0x122 + 4 * i, nothing); }       /* sprites without a line */
	w16(0x100, plane0 ? 0x2201 : 0x0201); w16(0x102, 0); w16(0x104, 0x0024); w16(0x106, 0x0c00); w16(0x10c, 0x0011);
	w16(0x08e, 0x2c81); w16(0x090, 0x2cc1); w16(0x1e4, 0x2100); w16(0x092, 0x0038); w16(0x094, 0x00d0);
	w16(0x108, bpr - 40); w16(0x10a, bpr - 40);
	w16(0x0e0, plane0 >> 16); w16(0x0e2, plane0); w16(0x0e4, plane1 >> 16); w16(0x0e6, plane1);
}
void cop_end(void) { w16(0x1fc, 0); *cl++ = 0xffff; *cl++ = 0xfffe; }

/* ---- the chipset's 256 colours: written at $DFF380, read by RDRAM.  Read while no list writes BPLCON2 and 3, and with the interrupts off */
u32 table_get(int n)
{
	const int r = 0x180 + 2 * (n & 31), bank = n >> 5 << 13 | 0x0c00;
	SAGA_W(0x104) = 0x0124;
	SAGA_W(0x106) = bank; const u32 h = SAGA_W(r);
	SAGA_W(0x106) = bank | 0x0200; const u32 l = SAGA_W(r);
	SAGA_W(0x104) = 0x0024; SAGA_W(0x106) = 0x0c00;
	return (h & 0xf00) << 12 | (h & 0xf0) << 8 | (h & 15) << 4 | (l & 0xf00) << 8 | (l & 0xf0) << 4 | (l & 15);
}
void cop_probe(void) { w16(0x380, PROBE << 8 | PROBE_RGB >> 16); w16(0x382, PROBE_RGB & 0xffff); }     /* without bit 4: COLOR00 black and COLOR01 white, as they are */
u32 cop_shade(int n) { return n * 0x9e3779b1u >> 7 & 0xffffff; }
void cop_table(void) { for (int n = 240; n < 256; n++) if (n & 1) w32(0x380, n << 24 | cop_shade(n)); else { w16(0x380, n << 8 | cop_shade(n) >> 16); w16(0x382, cop_shade(n)); } }

/* ---- a rainbow over all lines of the raster, so that it has no seam wherever a picture begins: colour 0 of the chipset's, and the colour of the unit's table that box() takes for 0x202020 */
u32 cop_hue(int y)
{
	const int t = y * 1536 / 312, up = (t & 255) * 3 / 4, down = 191 - up;
	switch (t >> 8) {
	case 0:  return 191 << 16 | up << 8;
	case 1:  return down << 16 | 191 << 8;
	case 2:  return 191 << 8 | up;
	case 3:  return down << 8 | 191;
	case 4:  return up << 16 | 191;
	default: return 191 << 16 | down;
	}
}
void cop_bars(void) { for (int y = 4; y < 312; y++) { line(y); w32(0x380, cop_hue(y)); w32(0x388, 200u << 24 | cop_hue(y)); } }

/* ---- Natty (Arne): a tone of 440 Hz, 8 bit, over and over */
void tone_make(u8 *at) { for (int i = 0; i < TONE; i++) { const int q = i & 31, s = q * (32 - q) * 100 / 256; at[i] = i & 32 ? -s : s; } }
void cop_tone(int ch, u32 at, int on)
{
	const u32 r = 0x400 + 16 * ch;
	if (on) { w32(r, at); w32(r + 4, TONE / 2); w32(r + 8, 0x60600000); w16(r + 12, 126); }
	w16(0x296, (on ? 0x8000 : 0) | 1 << (ch - 4));
}

/* ---- Honig (Maggie): 64 x 64 pixels of 16 bit out of a texture of 32 x 32, a job a row, by the CPU or by the list */
void tex_make(u8 *at)                            /* DXT1: two colours, little endian, and two bits a texel */
{
	for (int i = 0; i < 64; i++, at += 8) {
		const u32 c = 0x8000 | (i & 7) << 8 | (i >> 3) << 2 | ((i ^ i >> 3) & 1 ? 0x001f : 0x7800), half = c >> 1 & 0x7bef;     /* (no black: square_same() counts it as not drawn) */
		const u8 b[8] = { c, c >> 8, half, half >> 8, 0x54, 0x51, 0x45, 0x15 };
		for (int k = 0; k < 8; k++) ((volatile u8 *)at)[k] = b[k];
	}
}
static int listed;
static void l(u32 r, u32 v) { if (listed) w32(r, v); else SAGA_L(r) = v; }
static void w(u32 r, u32 v) { if (listed) w16(r, v); else SAGA_W(r) = v; }
void square_draw(u32 tex, u32 dst, s32 bpr, int by_list)
{
	listed = by_list;
	if (listed) line(20);
	l(0x250, tex); w(0x260, 5); w(0x262, 4); w(0x266, 2); l(0x268, 0); l(0x26c, 0); l(0x278, 0x1000000 / SQUARE); l(0x27c, 0);
	l(0x280, 0xff000000); l(0x284, 0xffffff); l(0x288, 0); l(0x28c, 0);
	for (int y = 0; y < SQUARE; y++) {
		if (listed) line(21 + y);
		l(0x254, dst + y * bpr); l(0x270, 0); l(0x274, y * (0x1000000 / SQUARE)); w(0x25e, SQUARE);
	}
}
int square_same(u32 a, s32 abpr, u32 b, s32 bbpr)        /* and it is a picture, not the black that was there */
{
	int bad = 0, drawn = 0;
	for (int y = 0; y < SQUARE; y++) for (int x = 0; x < SQUARE; x++) {
		const u16 p = *(volatile u16 *)(a + y * abpr + 2 * x);
		bad += p != *(volatile u16 *)(b + y * bbpr + 2 * x); drawn += p != 0;
	}
	return !bad && drawn > SQUARE * SQUARE * 3 / 4;
}

/* ---- the pointers.  The old one's image can only be written by the CPU (pointer_image(): white, red, green); its colours come from the list: yellow, cyan, magenta */
void cop_place(int x, int y) { w32(0x1d0, (x + 16) << 16 | (y + 8)); }
void cop_pointer(void) { w16(0x3a2, 0xff0); w32(0x3a4, 0x00ff0f0f); }
static u32 dot(int x, int y)                     /* colour, transparency: a green frame, a red field that lets half of the picture through, a hole */
{
	if (x < 3 || y < 3 || x > 28 || y > 28) return 0x02ff;
	return x >= 12 && x < 20 && y >= 12 && y < 20 ? 0x00ff : 0x0300;
}
void cop_new_pointer(void)
{
	w16(0x3a8, 2); w32(0x3aa, 0x00e020); w16(0x3a8, 3); w32(0x3aa, 0xff0000);
	w16(0x390, 0);
	for (int i = 0; i < 512; i++) { const int x = 2 * (i & 15), y = i >> 4; w32(0x394, dot(x, y) << 16 | dot(x + 1, y)); }
}

/* ---- what they are drawn over: 640x360, 8 bit under the rainbow, 16 bit under the others */
void cop_rainbow_picture(const struct pic *p)
{
	box(p, 0, 0, p->w, p->h, 0x202020);
	text(p, 40, 60, 5, "24 BIT COPPER BARS", 0xffffff); text(p, 40, 140, 3, "RIGHT: A SMOOTH RAINBOW OVER ALL", 0xffffff); text(p, 40, 180, 3, "OF THE PICTURE. NO HARD STEPS", 0xffffff);
}
void cop_picture(const struct pic *p, const char *what, const char *right, const char *more)
{
	box(p, 0, 0, p->w, p->h, 0x202020);
	text(p, 40, 40, 4, what, 0xffffff); text(p, 40, 90, 3, right, 0xffffff); text(p, 40, 120, 3, more, 0xffffff);
}
void cop_boxes(const struct pic *p, int side)    /* white, two pixels wide, around a black field for a pointer of that size at POINT_X, POINT_Y */
{
	box(p, POINT_X - 3, POINT_Y - 3, side + 6, side + 6, 0xffffff); box(p, POINT_X - 1, POINT_Y - 1, side + 2, side + 2, 0);
	box(p, POINT_X, POINT_Y + side / 2, side, side / 2, 0x0000ff);
}
