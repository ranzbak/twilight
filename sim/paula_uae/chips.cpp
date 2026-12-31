// chips.cpp - chips.sv as a shared object for UAE
#include "Vchips.h"
#include "verilated.h"
#include "chips.h"
#include <cstdlib>

static Vchips *v;
static long half = 0;                  // halves of colour clocks done; an even number: the next one is the half with cck = 1
static int ephase = 0, pend = 0;
static struct { int addr = 0x1FE, data = 0; int cia = -1, reg = 0, wr = 0, drv = 15; } a;
static int q_reg, q_cia;

static void tick() {
	v->clk = 0; v->eval();
	v->cck = !(half & 1);
	v->eclk = v->cck && ((half / 2 - ephase) % 5 + 5) % 5 == 0;
	v->rga = a.addr >> 1; v->din = a.data;
	v->sel_a = a.cia == 0; v->sel_b = a.cia == 1; v->rd = a.cia >= 0 && !a.wr; v->wr = a.cia >= 0 && a.wr; v->rs = a.reg; v->cdin = a.data; v->drv = a.drv;
	v->blit = pend & 1; v->dskblk = pend >> 1 & 1; v->dsksyn = pend >> 2 & 1; v->index = pend >> 3 & 1; pend = 0;
	v->joy_fire = !v->reset && half < 4000;                       // as Paul's users do: fire was pressed once, so port 2 is a joystick
	if (a.addr != 0x1FE || a.cia >= 0) { v->eval(); q_reg = v->dout; q_cia = a.cia ? v->cdout_b : v->cdout_a; }       // what is read, before the edge
	v->clk = 1; v->eval();
	half++;
	a.addr = 0x1FE; a.cia = -1;
}
static int cia(int cck, int num, int r, int data, int write, int drv);
static void step(int cck) {
	static int first = cck;
	if (cck > first + 1) {                                        // UAE has put its CIAs' state into ours (cia_g05_replay): a clock written equal to its alarm there is no interrupt
		first = 0x7FFFFFF0;
		for (int n = 0; n < 2; n++) cia(cck - 1, n, 13, 0, 0, 15);
	}
	while (half < 2L * cck) tick();
}
static void start(int ecs, int cck) {
	v = new Vchips; v->ecs = ecs; v->reset = 1; v->rga = 0xFF; half = 2L * cck;
	for (int i = 0; i < 64; i++) tick();
	v->reset = 0; half -= 64;
}
static int reg(int cck, int addr, int data, int write, int dma) {
	step(cck);
	if (!dma && !(half & 1)) tick();                              // the CPU's half
	a.addr = addr & 0x1FE; a.data = data;
	tick();
	return q_reg;
}
static int cia(int cck, int num, int r, int data, int write, int drv) {
	step(cck);
	if (!(half & 1)) tick();
	a.cia = num; a.reg = r; a.data = data; a.wr = write; a.drv = drv;
	tick();
	return q_cia;
}
static void pulse(int w) { pend |= w; }
static void eclock(int cck) { ephase = cck % 5; }
static void get(chips_state *s) {
	*s = {v->ipl_n ^ 7, v->intreq, v->intena, v->dmal, v->dmas, v->vpos, v->hpos >> 1, v->smp, v->vol, (int16_t)v->left, (int16_t)v->right, v->tick_a, v->tick_b, v->vbl_o, v->txd};
}
extern "C" { __attribute__((visibility("default"))) chips_api chips = {start, step, reg, cia, pulse, eclock, get}; }
