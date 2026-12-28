// Software model of the Maggie 3D span unit.  Every rule, and how sure we are of it: doc/maggie.md.
#ifndef MAGGIE_MODEL_H
#define MAGGIE_MODEL_H
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

// TEXMODE ($DFF262)
enum { MAG_BILINEAR = 0x001, MAG_ZTEST = 0x002, MAG_16BIT = 0x004, MAG_NOZWRITE = 0x008,
       MAG_ADD = 0x040, MAG_MUL = 0x080, MAG_CLAMP = 0x100 };
#define MAG_MIPMAP   0x0010   // TEXMIP ($DFF260)
#define MAG_CONTINUE 0x8000   // TEXSTRT ($DFF25E)

// One pixel as the span stepping hands it to the pixel pipeline (px_* in plan/maggie/README.md).
typedef struct {
    uint32_t u, v, zaddr, daddr;
    uint16_t z;               // integer part of the depth
    uint8_t  light;           // integer part of the light
    uint8_t  size;            // log2 of the size of the mip level
    uint8_t  first;           // first pixel of a job that does not continue another
} mag_pixel;

typedef struct mag {
    // the registers, as the CPU wrote them
    uint32_t tex, dst, zdst, ddu, ddv, u, v, du, dv, col, z, dz;
    uint16_t len, size, mode, dstep, light, dlight;
    // the job that runs: what a continued job goes on from
    struct { uint32_t u, v, z, dst, zdst; uint16_t light; int size; } run;
    // memory, big endian; outside it reads give 0 and writes are lost
    uint8_t *mem; uint32_t base, bytes;
    void (*pixel)(const mag_pixel *, void *); void *arg;     // called for every pixel, or 0
} mag;

void     mag_write(mag *m, uint32_t addr, uint32_t data, int bytes);   // a register write, 2 or 4 bytes
void     mag_job(mag *m);                                              // what writing TEXSTRT starts
int      mag_level(uint32_t du, uint32_t dv, int size, int mip);       // log2 of the size of the level used
uint32_t mag_mip_offset(int top, int size);                            // byte offset of a level
int      mag_texel(const uint8_t block[8], int x, int y, int c8[3]);   // colours times 8; 0 = see-through
uint32_t mag_shade(const mag *m, uint32_t u, uint32_t v, int size, int light, int *opaque);   // $RRGGBB
uint32_t mag_get(const mag *m, uint32_t addr, int bytes);
void     mag_put(mag *m, uint32_t addr, uint32_t data, int bytes);

// Random work, the same for the comparison with the library, the vector file and the benches.
#define MAG_TEX_AREA  0x000000
#define MAG_Z_AREA    0x100000
#define MAG_D_AREA    0x110000
#define MAG_MEM_BYTES 0x130000
extern uint32_t mag_seed;
uint32_t mag_rnd(void);
void     mag_rnd_mem(mag *m);                    // textures, depth values, a picture
void     mag_rnd_batch(mag *m, int maxsize);     // texture, mode, step, light colour (registers)
int      mag_rnd_span(mag *m);                   // the registers of one job but its length; returns pixels

#ifdef __cplusplus
}
#endif
#endif
