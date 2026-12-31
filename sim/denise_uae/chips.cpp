// chips.cpp - goes on with a frame where UAE stood: <in>.reg, <in>.ram (the state of UAE at the start of a frame, uae_pic.patch), and the CPU's writes from
// UAE's record <in>.uae, each in the same colour clock.  chips <in> <out> <A500|A500+|A1200> [frames]: writes <out>.pic (pic.cpp) and <out>.our (the slots, for
// ../agnus_uae/compare.py), and prints what the CPU reads from CLXDAT on UAE and here.
#include "Vchips.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>
#include "pic.h"
typedef uint16_t u16;
typedef uint32_t u32;
static u16 mem[1 << 20], ram[1 << 20];
static u32 mask;                                     // of a word address
static Vchips *t;
static FILE *slots;
static int frame = 0, uline = -1;                    // frames counted as pic.cpp does; the line as UAE counts it (tap.sv)
static bool cck = false;
struct Wr { int a; u16 d; };
struct Ev { int f, v, h, size; bool wr; u32 a, d; };
static bool taken;                                   // the last slot's register access was the CPU's
static u16 got;                                      // and what it read
static int uclock() { const int c = t->hpos >> 1; return c >= 5 ? c - 5 : 222 + c; }      // Agnus's counter is 5 colour clocks ahead of UAE's

static void slot(int a, u16 d, bool rd) {            // one 7 MHz cycle; a: register or -1
	t->cck = cck; t->aen = a >= 0; t->wr = a >= 0 && !rd; t->rd = a >= 0 && rd; t->address_in = a >= 0 ? a >> 1 : 0;
	for (int p = 0; p < 4; p++) {
		t->clk = 0; t->clk7_en = p == 3; t->c1 = p < 2; t->c3 = p == 1 || p == 2;      // amiga_clk.v
		t->eval();
		if (p == 3) {
			const u32 w = t->address_out, l = w & ~7u;                     // sdram_ctrl's burst of 8 goes round inside its eight words
			t->data_in = t->dbr ? mem[w & mask] : t->rd ? 0xFFFF : a >= 0 ? d : 0x5AA5;
			t->chip48 = (uint64_t)mem[(l | ((w + 1) & 7)) & mask] << 32 | (uint64_t)mem[(l | ((w + 2) & 7)) & mask] << 16 | mem[(l | ((w + 3) & 7)) & mask];
			t->eval();
			if (t->dbwe) mem[w & mask] = t->agnus_out;
			taken = a >= 0 && !t->dbr;
			got = t->denise_out | t->agnus_out;
			if (t->hpos == 10) { uline = t->vpos; if (uline == 0) frame++; }
			else if (t->dbr && slots && frame > 0) {
				const int k = t->who;
				const char *n = k & 1 ? "dsk" : k & 2 ? "ref" : k & 4 ? "aud" : k & 8 ? "bpl" : k & 16 ? "spr" : k & 32 ? "cop" : "blt";
				fprintf(slots, "%d %d %d %s %03x %06x %04x\n", frame, uline, uclock(), n, t->reg_address * 2, w * 2, t->dbwe ? t->agnus_out : t->data_in);
			}
		}
		t->clk = 1; t->eval();
	}
	cck = !cck;
}
static void poke(int a, u16 d) { do slot(cck ? a : -1, d, false); while (!taken); }
static void until(int v, int h) { while (t->vpos != v || t->hpos != h) slot(-1, 0, false); }

int main(int argc, char **argv) {
	if (argc < 4) return 2;
	const std::string in = argv[1], out = argv[2], m = argv[3];
	const int n = argc > 4 ? atoi(argv[4]) : 2;
	FILE *f = fopen((in + ".ram").c_str(), "rb");
	if (!f) { perror(in.c_str()); return 1; }
	mask = fread(ram, 2, 1 << 20, f) - 1; fclose(f);
	for (u16 &x : ram) x = x >> 8 | x << 8;
	std::vector<Wr> regs, cols; int lof = 1, bplcon0 = 0, bplcon3 = 0x0C00; u16 dmacon = 0;
	f = fopen((in + ".reg").c_str(), "r"); char l[200];
	const bool aga = m == "A1200";
	while (fgets(l, sizeof l, f)) {
		unsigned a, d;
		if (sscanf(l, "L %x", &a) == 1) lof = a;
		else if (sscanf(l, "C %x %x", &a, &d) == 2) {
			if (!aga && a >= 32) continue;
			const int hi = aga ? (d >> 12 & 0xF00) | (d >> 8 & 0xF0) | (d >> 4 & 0xF) : d, lo = (d >> 8 & 0xF00) | (d >> 4 & 0xF0) | (d & 0xF);
			if (aga && a % 32 == 0) cols.push_back({0x106, u16(a / 32 << 13)});
			cols.push_back({int(0x180 + 2 * (a % 32)), u16(hi)});
			if (aga) cols.push_back({-int(0x180 + 2 * (a % 32)), u16(lo)});
		}
		else if (sscanf(l, "R %x %x", &a, &d) == 2) {
			if (a == 0x096) dmacon = d;
			if (a == 0x100) bplcon0 = d;
			if (a == 0x106) bplcon3 = d;
			// not again: colours, the beam, strobes, the start of a blit, disk and audio
			if ((a >= 0x180 && a < 0x1C0) || a < 0x02E || (a >= 0x030 && a <= 0x03E) || (a >= 0x058 && a <= 0x05E) || a == 0x07E || (a >= 0x088 && a <= 0x08C)
				|| (a >= 0x096 && a <= 0x0DE && a != 0x098) || a == 0x106) continue;
			regs.push_back({int(a), u16(d)});
		}
	}
	fclose(f);
	// the CPU: its writes to registers and chip RAM, and its reads of CLXDAT
	std::vector<Ev> ev; int f0 = -1;
	f = fopen((in + ".uae").c_str(), "r");
	while (fgets(l, sizeof l, f)) {
		int fr, v, h; char k[8]; unsigned r, a, d;
		if (sscanf(l, "%d %d %d %7s %x %x %x", &fr, &v, &h, k, &r, &a, &d) != 7 || !strcmp(k, "BLT")) continue;
		if (f0 < 0) f0 = fr;
		if (strcmp(k, "cpu")) continue;
		const bool wr = r & 0x100; const int size = r & 7;
		if (a >= 0xDFF000 && a < 0xDFF200 ? wr || (a & 0x1FE) == 0x00E : wr && a < 0x200000) ev.push_back({fr - f0 + 1, v, h, size, wr, a, d});
	}
	fclose(f);
	t = new Vchips;
	t->aga = aga; t->ecs = m != "A500"; t->a1k = 0; t->reset = 1;
	for (int i = 0; i < 16; i++) slot(-1, 0, false);
	t->reset = 0;
	poke(0x02A, 0x8001); poke(0x02C, 0x2C00);            // the beam to line 300
	until(301, 20);
	int bank = 0;
	for (const Wr &w : cols) {
		if (w.a == 0x106) poke(0x106, bank = w.d);
		else if (w.a > 0) poke(w.a, w.d);
		else { poke(0x106, bank | 0x200); poke(-w.a, w.d); poke(0x106, bank); }
	}
	poke(0x106, bplcon3);
	for (const Wr &w : regs) poke(w.a, w.d);
	const int now = lof ^ (bplcon0 >> 2 & 1);          // interlace: the field changes at the end of this frame
	poke(0x02A, 0x8000 * now | 1);                     // (writes line 256 and up again)
	until(now ? 312 : 311, 400);
	memcpy(mem, ram, sizeof mem);
	poke(0x096, dmacon);
	pic_open((out + ".pic").c_str(), n - 1, n);
	slots = fopen((out + ".our").c_str(), "w");
	frame = 0;
	size_t e = 0;
	std::vector<Wr> todo; std::vector<int> want;       // register accesses that wait for a slot, one word each
	while (frame <= n) {
		while (e < ev.size() && t->hpos != 10) {
			const Ev &x = ev[e];
			if (x.f > frame || (x.f == frame && (x.v > uline || (x.v == uline && x.h > uclock())))) break;
			if (x.a < 0x200000) {
				const u32 w = x.a >> 1 & mask;
				if (x.size == 4) { mem[w] = x.d >> 16; mem[(w + 1) & mask] = x.d; }
				else if (x.size == 2) mem[w] = x.d;
				else mem[w] = x.a & 1 ? (mem[w] & 0xFF00) | (x.d & 0xFF) : (mem[w] & 0xFF) | (x.d & 0xFF) << 8;
			}
			else if (!x.wr) { todo.push_back({0x00E, 0}); want.push_back(x.size == 4 ? x.d >> 16 : x.d); }
			else if (x.size == 4) { todo.push_back({int(x.a & 0x1FE), u16(x.d >> 16)}); todo.push_back({int((x.a + 2) & 0x1FE), u16(x.d)}); }
			else todo.push_back({int(x.a & 0x1FE), u16(x.size == 2 ? x.d : (x.d & 0xFF) * 0x101)});
			e++;
		}
		if (todo.empty() || !cck) { slot(-1, 0, false); continue; }
		const Wr w = todo.front(); const bool rd = w.a == 0x00E;
		slot(w.a, w.d, rd);
		if (!taken) continue;
		todo.erase(todo.begin());
		if (rd) { printf("CLXDAT frame %d line %d: UAE %04x here %04x%s\n", frame, uline, want[0], got, want[0] == got ? "" : "  <--"); want.erase(want.begin()); }
	}
	for (int i = 0; i < 16; i++) slot(-1, 0, false);    // Denise's line 0 begins a little later
	fprintf(slots, "end %d\n", n);
	fclose(slots); pic_close();
	return 0;
}
