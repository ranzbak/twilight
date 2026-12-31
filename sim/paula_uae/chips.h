// chips.h - between UAE (uae.patch) and our chips (chips.cpp, a shared object; the environment variable CHIPS names it). Times are colour clocks since power on.
#pragma once
#include <stdint.h>
struct chips_state { int ipl, intreq, intena, dmal, dmas, line, cck; uint32_t smp; uint32_t vol; int left, right, tick_a, tick_b, vbl, txd; };
struct chips_api {
	void (*start)(int ecs, int cck);
	void (*step)(int cck);                                                  // everything before colour clock cck is done
	int  (*reg)(int cck, int addr, int data, int write, int dma);           // dma: Copper or DMA, not the CPU; returns what is read
	int  (*cia)(int cck, int num, int reg, int data, int write, int drv);   // drv: BFE001 bits 5:2
	void (*pulse)(int what);                                                // 1 blitter ready, 2 disk block, 4 disk sync, 8 disk index
	void (*eclock)(int cck);                                                // the CIA timers count at this colour clock and every fifth one from there
	void (*get)(struct chips_state *);
};
