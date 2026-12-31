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
