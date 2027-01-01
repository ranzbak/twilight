// The test pictures and Apollo's screen registers: no OS, so that the PC (host.c), a ROM in sim/kick and the Amiga run the same source.
typedef unsigned char u8; typedef unsigned short u16; typedef unsigned int u32; typedef int s32;

#define SIZES 21
struct size { u16 w, h, lines; u8 hz; };        // lines: of our raster (eaga_raster.v); hz: on Apollo's cards
extern const struct size size[SIZES + 1];

// A picture's number: size x 10 + a digit.  1 to 6: Apollo's formats.  7, 8: 16 bit with GAP bytes between the rows, and with the rows stored from the last to the first
enum { GAP = 64, KINDS = 8 };
extern const u8 kind_fmt[KINDS + 1], fmt_bytes[7];
extern const char *const kind_name[KINDS + 1];

struct pic { u8 *at; s32 bpr; s32 w, h, fmt; };  // at: the first pixel shown
static inline u16 pic_mode(int nr) { return nr / 10 << 8 | kind_fmt[nr % 10]; }
static inline int pic_ok(int nr) { return nr > 10 && nr / 10 <= SIZES && nr % 10 && nr % 10 <= KINDS && nr != 174 && nr != 175; }   // (1920x1080: 16 bit at most)
u32  pic_bytes(int nr);                          // memory it needs
int  pic_make(struct pic *p, int nr, u8 *mem, s32 bytes);      // in this memory; 0: too small, and p is a picture without pixels, in which nothing can be drawn
// in a raster of so many lines, as the RTG driver's may be: that much memory, and black in the picture's own format beneath it (bytes of 0 are green in YUV)
int  pic_rows(struct pic *p, int nr, u8 *mem, s32 bytes, int rows);
static inline s32 pic_modulo(const struct pic *p) { return p->bpr - p->w * fmt_bytes[p->fmt]; }
u32  pal(int i);                                 // the 256 colours: 64 each of red, green, blue, grey

void box(const struct pic *p, int x, int y, int w, int h, u32 rgb);     // red, green, blue or grey only, because of the 256 colours
int  text(const struct pic *p, int x, int y, int s, const char *t, u32 rgb);
void test_picture(const struct pic *p, const char *name, const char *line3);

// two buffers and a bar that moves 4 pixels a picture
void flip_start(const struct pic *p, const char *what);
void flip_draw(const struct pic *p, int n);      // picture n, over picture n - 2

// saga.c
#define SAGA_W(r) (*(volatile u16 *)(0xdff000 + (r)))
#define SAGA_L(r) (*(volatile u32 *)(0xdff000 + (r)))
#define BACK_W(r) (*(volatile u16 *)(0xdfe000 + (r)))    // Apollo's: a register up to $1FE reads back here
#define BACK_L(r) (*(volatile u32 *)(0xdfe000 + (r)))
struct saga { u32 at, pointer; u16 mode, modulo; };
int  saga_there(void);
void saga_get(struct saga *s);
void saga_put(const struct saga *s);              // all of it back
void saga_show(u16 mode, const struct pic *p);
void saga_palette(void);
int  saga_registers(u32 *reg, u32 *want, u32 *got);      // 1: they read back; else the first that does not
static inline int saga_line(void) { return SAGA_L(0x204) >> 8 & 0xfff; }
struct rate { int high, top, frames; };         // the raster's: all 0 to begin
int  rate_look(struct rate *r);                 // often: 1 when a new picture has begun
void pointer_image(void);
void pointer_at(int x, int y);
void pointer_hide(void);

// cop.c: lists for the Copper that reaches the registers above $DFF1FE (bit 4 of FMODE), and what they are compared with
enum { COP_LIST = 8192, TONE = 64, SQUARE = 64, TEX = 512, PROBE = 16, PROBE_RGB = 0x005fff, POINT_X = 300, POINT_Y = 220, LEFT_X = 200, RIGHT_X = 376, SQUARE_Y = 200,
	COP_ROOM = 640 * 360 * 2 + SQUARE * 128 + TEX };  // picture 112, the CPU's square, the texture
void cop_begin(u16 *list, u32 plane0, u32 plane1, s32 bpr, u32 nothing);     // two bitplanes of 320 x 256, or none; nothing: 16 bytes of 0 in chip RAM for the sprites
void cop_end(void);
u32  table_get(int n);
void cop_probe(void);                            // harmless on any chipset: colour PROBE of the table becomes PROBE_RGB, or nothing does
u32  cop_shade(int n);
void cop_table(void);                            // colours 240 to 255 become their cop_shade()
u32  cop_hue(int y);
void cop_bars(void);
void tone_make(u8 *at);                          // TONE bytes
void cop_tone(int ch, u32 at, int on);           // channel 4 to 15
void tex_make(u8 *at);                           // TEX bytes
void square_draw(u32 tex, u32 dst, s32 bpr, int by_list);
int  square_same(u32 a, s32 abpr, u32 b, s32 bbpr);
void cop_place(int x, int y);
void cop_pointer(void);
void cop_new_pointer(void);                      // 32 x 32
void cop_rainbow_picture(const struct pic *p);
void cop_picture(const struct pic *p, const char *what, const char *right, const char *more);
void cop_boxes(const struct pic *p, int side);
