#include "pic.h"

const struct size size[SIZES + 1] = { {0, 0, 0, 0},
	{320, 200, 222, 60}, {320, 240, 258, 60}, {320, 256, 281, 60}, {640, 400, 419, 60}, {640, 480, 504, 60}, {640, 512, 549, 50}, {960, 540, 562, 60},
	{480, 270, 289, 60}, {304, 224, 258, 60}, {1280, 720, 753, 50}, {640, 360, 387, 50}, {800, 600, 624, 60}, {1024, 768, 800, 60}, {720, 576, 600, 50},
	{848, 480, 504, 60}, {640, 200, 419, 60}, {1920, 1080, 1106, 24}, {1280, 1024, 1065, 50}, {1280, 800, 833, 60}, {1440, 900, 938, 50}, {720, 405, 424, 50} };
const u8 kind_fmt[KINDS + 1] = { 0, 1, 2, 3, 4, 5, 6, 2, 2 }, fmt_bytes[7] = { 0, 1, 2, 2, 3, 4, 2 };
const char *const kind_name[KINDS + 1] = { "", "8 BIT", "16 BIT", "15 BIT", "24 BIT", "32 BIT", "YUV", "16 BIT +MOD", "16 BIT -MOD" };

u32 pic_bytes(int nr)
{
	const struct size *s = &size[nr / 10];
	return (s->w * fmt_bytes[kind_fmt[nr % 10]] + (nr % 10 == 7 ? GAP : 0)) * s->h;
}
/* Every picture is made here and every dot is drawn inside it (box, and loops up to its width and height): no drawing leaves its memory */
int pic_make(struct pic *p, int nr, u8 *mem, s32 bytes)
{
	static const struct size none = { 0, 0, 0, 0 };
	const int ok = pic_ok(nr) && bytes >= (s32)pic_bytes(nr);
	const struct size *s = ok ? &size[nr / 10] : &none;
	p->w = s->w; p->h = s->h; p->fmt = kind_fmt[nr % 10];
	p->bpr = p->w * fmt_bytes[p->fmt] + (nr % 10 == 7 ? GAP : 0);
	p->at = mem;
	if (nr % 10 == 8) { p->at = mem + (p->h - 1) * p->bpr; p->bpr = -p->bpr; }
	return ok;
}

// ---- pixels, big endian; a row's others are copies of the first
u32 pal(int i) { const u32 v = (i & 63) * 255 / 63; return i < 64 ? v << 16 : i < 128 ? v << 8 : i < 192 ? v : v * 0x10101; }

static u32 enc(int fmt, u32 c)                   // as px() wants it
{
	const s32 r = c >> 16 & 255, g = c >> 8 & 255, b = c & 255;
	switch (fmt) {
	case 1:  return r == g && g == b ? 192 + (r >> 2) : r ? r >> 2 : g ? 64 + (g >> 2) : 128 + (b >> 2);
	case 2:  return (r >> 3) << 11 | (g >> 2) << 5 | b >> 3;
	case 3:  return (r >> 3) << 10 | (g >> 3) << 5 | b >> 3;
	case 6:  return (((66 * r + 129 * g + 25 * b + 128) >> 8) + 16) << 16 | (((-38 * r - 74 * g + 112 * b + 128) >> 8) + 128) << 8   // BT.601, 16 to 235
		      | (((112 * r - 94 * g - 18 * b + 128) >> 8) + 128);
	default: return c;
	}
}
static inline void px(const struct pic *p, int x, int y, u32 v)
{
	volatile u8 *d = p->at + y * p->bpr + x * fmt_bytes[p->fmt];
	switch (p->fmt) {
	case 1:  d[0] = v; break;
	case 4:  d[0] = v >> 16; d[1] = v >> 8; d[2] = v; break;
	case 5:  d[0] = 0; d[1] = v >> 16; d[2] = v >> 8; d[3] = v; break;
	case 6:  d[0] = v >> 16; d[1] = x & 1 ? v : v >> 8; break;               // Y0 U Y1 V
	default: d[0] = v >> 8; d[1] = v; break;
	}
}
static void copy(const struct pic *p, int x, int w, int from, int to, int rows)  // rows of w pixels
{
	const int b = fmt_bytes[p->fmt], n = w * b;
	for (; rows > 0; rows--, to++) {
		const u8 *s = p->at + from * p->bpr + x * b; volatile u8 *d = p->at + to * p->bpr + x * b;
		int k = 0;
		while (k < n && (u32)(unsigned long)(d + k) & 3) { d[k] = s[k]; k++; }
		for (; k + 4 <= n; k += 4) *(volatile u32 *)(d + k) = *(const u32 *)(s + k);
		for (; k < n; k++) d[k] = s[k];
	}
}
void box(const struct pic *p, int x, int y, int w, int h, u32 rgb)
{
	const u32 v = enc(p->fmt, rgb);
	if (w <= 0 || h <= 0 || x < 0 || y < 0 || x + w > p->w || y + h > p->h) return;
	for (int i = 0; i < w; i++) px(p, x + i, y, v);
	copy(p, x, w, y, y + 1, h - 1);
}

int pic_rows(struct pic *p, int nr, u8 *mem, s32 bytes, int rows)
{
	if (!pic_make(p, nr, mem, bytes)) return 0;
	if (p->bpr < 0 || rows < p->h || bytes < rows * p->bpr) return pic_make(p, nr, mem, 0);
	struct pic all = *p;
	all.h = rows;
	box(&all, 0, p->h, p->w, rows - p->h, 0);
	return 1;
}

// ---- text: 5 x 7 dots, a byte a column, bit 0 on top
static const u8 font[][5] = {
	{0x08, 0x08, 0x3e, 0x08, 0x08}, {0, 0, 0, 0, 0}, {0x08, 0x08, 0x08, 0x08, 0x08}, {0x00, 0x60, 0x60, 0x00, 0x00}, {0x20, 0x10, 0x08, 0x04, 0x02},  // + , - . /
	{0x3e, 0x51, 0x49, 0x45, 0x3e}, {0x00, 0x42, 0x7f, 0x40, 0x00}, {0x42, 0x61, 0x51, 0x49, 0x46}, {0x21, 0x41, 0x45, 0x4b, 0x31}, {0x18, 0x14, 0x12, 0x7f, 0x10},
	{0x27, 0x45, 0x45, 0x45, 0x39}, {0x3c, 0x4a, 0x49, 0x49, 0x30}, {0x01, 0x71, 0x09, 0x05, 0x03}, {0x36, 0x49, 0x49, 0x49, 0x36}, {0x06, 0x49, 0x49, 0x29, 0x1e},
	{0x00, 0x36, 0x36, 0x00, 0x00}, {0}, {0}, {0}, {0}, {0}, {0},
	{0x7e, 0x11, 0x11, 0x11, 0x7e}, {0x7f, 0x49, 0x49, 0x49, 0x36}, {0x3e, 0x41, 0x41, 0x41, 0x22}, {0x7f, 0x41, 0x41, 0x22, 0x1c}, {0x7f, 0x49, 0x49, 0x49, 0x41},
	{0x7f, 0x09, 0x09, 0x09, 0x01}, {0x3e, 0x41, 0x49, 0x49, 0x7a}, {0x7f, 0x08, 0x08, 0x08, 0x7f}, {0x00, 0x41, 0x7f, 0x41, 0x00}, {0x20, 0x40, 0x41, 0x3f, 0x01},
	{0x7f, 0x08, 0x14, 0x22, 0x41}, {0x7f, 0x40, 0x40, 0x40, 0x40}, {0x7f, 0x02, 0x0c, 0x02, 0x7f}, {0x7f, 0x04, 0x08, 0x10, 0x7f}, {0x3e, 0x41, 0x41, 0x41, 0x3e},
	{0x7f, 0x09, 0x09, 0x09, 0x06}, {0x3e, 0x41, 0x51, 0x21, 0x5e}, {0x7f, 0x09, 0x19, 0x29, 0x46}, {0x46, 0x49, 0x49, 0x49, 0x31}, {0x01, 0x01, 0x7f, 0x01, 0x01},
	{0x3f, 0x40, 0x40, 0x40, 0x3f}, {0x1f, 0x20, 0x40, 0x20, 0x1f}, {0x3f, 0x40, 0x38, 0x40, 0x3f}, {0x63, 0x14, 0x08, 0x14, 0x63}, {0x07, 0x08, 0x70, 0x08, 0x07},
	{0x61, 0x51, 0x49, 0x45, 0x43} };
static int length(const char *t) { int n = 0; while (t[n]) n++; return n; }
int text(const struct pic *p, int x, int y, int s, const char *t, u32 rgb)      // dots of s x s; returns where it ends
{
	for (; *t; t++, x += 6 * s) {
		if (*t < '+' || *t > 'Z') continue;
		for (int c = 0; c < 5; c++) for (int r = 0; r < 7; r++) if (font[*t - '+'][c] >> r & 1) box(p, x + c * s, y + r * s, s, s, rgb);
	}
	return x;
}
static int fit(int room, int most, const char *t) { int s = room / (6 * length(t)); if (s > most) s = most; return s < 1 ? 1 : s; }

static void frame(const struct pic *p)           // one pixel at each edge; the first pixel red, the last green, each at the end of a diagonal
{
	box(p, 0, 0, p->w, 1, 0xffffff); box(p, 0, p->h - 1, p->w, 1, 0xffffff);
	box(p, 0, 0, 1, p->h, 0xffffff); box(p, p->w - 1, 0, 1, p->h, 0xffffff);
	for (int i = 0; i < 16; i++) { box(p, i, i, 1, 1, 0xff0000); box(p, p->w - 1 - i, p->h - 1 - i, 1, 1, 0xff00); }
}
void test_picture(const struct pic *p, const char *name, const char *line3)
{
	const int w = p->w, h = p->h, left = w / 20;
	int y = h / 12, s = fit(w * 6 / 10, h * 42 / 100 / 21, name);
	if (p->bpr > w * fmt_bytes[p->fmt])              // the gap: red, to be seen if the modulo is not counted
		for (int i = 0; i < h; i++) for (int k = w * fmt_bytes[p->fmt]; k < p->bpr; k += 2) { p->at[i * p->bpr + k] = 0xf8; p->at[i * p->bpr + k + 1] = 0; }
	box(p, 0, 0, w, h, 0x202020);
	frame(p);
	text(p, left, y, s, name, 0xffffff); y += 9 * s;
	s = s * 3 / 4 ? s * 3 / 4 : 1;
	text(p, left, y, s, kind_name[p->bpr < 0 ? 8 : p->bpr > w * fmt_bytes[p->fmt] ? 7 : p->fmt], 0xffffff);
	text(p, left, y + 9 * s, s, line3, 0xffffff);
	// one pixel wide: upright lines, level lines, a chess board
	const int y0 = h * 53 / 100, n = h * 11 / 100, wide = w * 28 / 100;
	for (int b = 0; b < 3; b++) {
		const int x = left + b * (w * 31 / 100);
		for (int k = 0; k < 2; k++) for (int i = 0; i < wide; i++) px(p, x + i, y0 + k, enc(p->fmt, (b == 0 ? i : b == 1 ? k : i + k) & 1 ? 0 : 0xffffff));
		for (int k = 2; k < n; k++) copy(p, x, wide, y0 + (k & 1), y0 + k, 1);
	}
	// ramps from black
	const int band = h * 7 / 100, x0 = w / 8, len = w - left - x0;
	for (int c = 0; c < 4; c++) {
		static const char *const letter[4] = { "R", "G", "B", "W" };
		static const u32 one[4] = { 0x10000, 0x100, 1, 0x10101 };
		const int yb = h * 67 / 100 + c * band;
		for (int i = 0; i < len; i++) px(p, x0 + i, yb, enc(p->fmt, i * 255 / (len - 1) * one[c]));
		copy(p, x0, len, yb, yb + 1, band - 3);
		text(p, left, yb, band / 9 ? band / 9 : 1, letter[c], 0xffffff);
	}
}

// ---- the flip
enum { BAR = 16 };
static int bar_x(const struct pic *p, int n) { return 2 + 4 * (n % ((p->w - BAR - 4) / 4)); }
void flip_start(const struct pic *p, const char *what)
{
	box(p, 0, 0, p->w, p->h, 0x202020);
	frame(p);
	text(p, p->w / 20, p->h / 12, fit(p->w * 7 / 10, p->h / 30, what), what, 0xffffff);
	text(p, p->w / 20, p->h / 12 + p->h / 3 - p->h / 12 - 24, 2, "THE BAR: STRAIGHT, WHOLE, ONLY ONE", 0xffffff);
}
void flip_draw(const struct pic *p, int n)
{
	const int y = p->h / 3 + 8, h = p->h - y - 20, q = p->h / 8;
	if (n >= 2) box(p, bar_x(p, n - 2), y, BAR, h, 0x202020);
	box(p, bar_x(p, n), y, BAR, h, 0xffffff);
	box(p, p->w - p->w / 20 - q, p->h / 12, q, q, n & 1 ? 0xffffff : 0);         // the square: grey flicker when every picture is shown
}
