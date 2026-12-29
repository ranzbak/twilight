// The picture and the tests: no OS, no floats, so that the PC, a 68k emulator and the Amiga run the same source.
typedef unsigned char u8; typedef unsigned short u16; typedef unsigned int u32; typedef int s32;
#ifdef HOST                                     // host.c: tools/maggie/model.c takes the unit's place
void ML(u32 reg, u32 v); void MW(u32 reg, u32 v); u32 rd(u32 a); void put(u32 a, u32 v);
#else
#define ML(reg, v) (*(volatile u32 *)(0xdff200 + (reg)) = (v))
#define MW(reg, v) (*(volatile u16 *)(0xdff200 + (reg)) = (v))
#define rd(a) (*(volatile u32 *)(a))
#define put(a, v) (*(volatile u32 *)(a) = (v))
#endif

struct pic { u32 dst; s32 bpr; s32 bits, sc; };  // address, bytes a row, 16 or 32, 1 = 640x360, 2 = 1280x720
extern u32 jobs, pixels;                        // since somebody set them to 0
#define TEX_BYTES 0x2b200                       // the flag's levels, and at TEX2 a small texture with see-through texels
#define TEX2      0x2b000
#define PHASES    1024                          // one wave
void flag_picture(const struct pic *p, u32 tex, u32 phase);

#define CASES     9
#define TEST_BYTES 0x6000                       // 64 x 64 pixels, 256 bytes a row, then the depth values
extern const char *const case_name[CASES];
void tex2_make(u32 tex);
void test_fill(int n, u32 area);
void test_draw(int n, u32 area, u32 tex);
u32  test_sum(u32 area);

#define FILLS 6
extern const char *const fill_name[FILLS];
void fill_draw(int n, const struct pic *p, u32 tex, u32 depth);   // 512 x 256 pixels
void job_setup(const struct pic *p, u32 tex);
void job_regs(int n);                           // n long writes that start nothing
void job_one(int n, u32 dst);                   // n jobs of 1 pixel: address, start
void job_run(int n, u32 dst);                   // n runs of 16 pixels that go on: dV, light, start
void job_store(int n, u32 dst);                 // the same with four stores before each start
