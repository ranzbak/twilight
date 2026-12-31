// pic.cpp - keeps Denise's dots (pic.sv) and writes whole frames to a file: for each {magic, width, lines, frame}, then width * lines dots {blank, r, g, b}.
#include <cstdint>
#include <cstdio>
#include <cstring>
#include "pic.h"
static uint32_t dot[PIC_H][PIC_W];
static int last = -1, frame = 0, lo = 0, hi = 0;
static FILE *f = nullptr;
void pic_open(const char *name, int from, int to) { f = fopen(name, "wb"); lo = from; hi = to; frame = 0; }
void pic_close() { if (f) fclose(f); f = nullptr; }
extern "C" void pic_dot(int line, int x, int d) {
	if (line != last) {
		if (line == 0) {
			if (f && frame >= lo && frame <= hi) {
				const int h[4] = {0x50494331, PIC_W, PIC_H, frame};
				fwrite(h, 4, 4, f); fwrite(dot, 4, PIC_W * PIC_H, f); fflush(f);
			}
			memset(dot, 0xFF, sizeof dot); frame++;
		}
		last = line;
	}
	if (line >= 0 && line < PIC_H && x >= 0 && x < PIC_W) dot[line][x] = d;
}
