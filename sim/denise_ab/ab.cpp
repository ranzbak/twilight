// ab.cpp - random scenes for ab.sv.   ab <class> <first seed> <count> [-v]
//   0  ordinary pictures: every mode, DMA only, all registers set in the vertical blanking
//   1  the same, and the Copper changes registers inside the picture; the CPU writes and reads
//   3  as 0, but hires, FMODE 3, DDFSTRT 34, DDFSTOP D8 and BRDRBLNK: the last fetch of a line ends in the next one, just before the blanking
//   2  no seeds: a HAM picture while the CPU reads colours back (RDRAM)
// A differing dot must be explained by one of the repairs of G06; the rest is counted as "none" and the first ones are printed.
#include "Vab.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <string>
#include <vector>
typedef uint16_t u16; typedef uint32_t u32;
static u16 mem[1 << 20]; static Vab *t; static bool cck, taken, verbose;
static uint64_t rs; static u32 rnd() { rs = rs * 6364136223846793005ull + 1442695040888963407ull; return rs >> 33; }
static u32 rn(u32 n) { return rnd() % n; }
static std::map<std::string, long> cnt; static std::map<std::string, std::string> first;
static std::string scene; static bool watch = false; static long dots, seen;
static u32 d_flags; static std::vector<u32> *trace = nullptr;
static u16 pal[8][32][2]; static bool ram_l6; static bool l5, p_open; static long reads; static int who, wreg, resch;
static int l3 = 0;                                        // clocks for which a word written in the load pixel stays visible
static void note(const std::string &k) {
	if (!cnt[k]++) { char b[300]; snprintf(b, sizeof b, "line %d x %d xor %02x/%02x index %02x/%02x ham %d/%d rgb %06x was %06x | den %d/%d win %d/%d bpl %02x/%02x spr %02x/%02x bpu %d con0 %04x con2 %04x con3 %04x con4 %04x", (int)t->vpos, (int)t->dhpos, t->bxor, t->obxor, t->idx, t->oidx, t->hs, t->ohs,
		t->rgb, t->orgb, t->den, t->oden, t->win, t->owin, t->bpl, t->bplraw, t->nspr, t->onspr, t->bpu, t->con0, t->con2, t->con3, t->con4); first[k] = scene + "\n      " + b; }
}
static void look(int p) {                                 // after each 28 MHz clock
	if (!watch || t->vpos < 26) return;
	const bool aga = t->aga, dpf = t->con0 >> 10 & 1, ham = t->con0 >> 11 & 1, kill = t->con2 >> 9 & 1 && t->ecs;
	const bool p1 = t->bpl & 0x55, p2 = t->bpl & 0xAA;
	enum { L1 = 1, L4 = 2, L7 = 4, L8 = 8, L10 = 16, L15 = 32, L16 = 64, L3 = 128, L6 = 256, L5 = 512, RES = 1024 };
	u32 f = 0;
	if (dpf && p1 && p2 && (t->nspr | t->onspr)) f |= L1;
	if (!aga && ((t->att ^ t->att >> 1) & 0x55)) f |= L4;
	if (t->den != t->oden) f |= L7;
	if (aga && (t->con4 >> 8 || t->bxor || t->obxor)) f |= L8;
	if (aga && ham && (dpf || t->bpu < 6)) f |= L10;
	if (!aga && ((t->con2 & 7) > 4 || (t->con2 >> 3 & 7) > 4) && (dpf || t->bpl & 16)) f |= L15;
	if (!aga && t->bpl & 32 && !dpf && (ham || kill || t->a1k)) f |= L16;
	if (t->win != t->owin) f |= L5, l5 = ham;                  // HAM holds what it saw outside the other window
	if (l5) f |= L5; if (t->dhpos == 2) l5 = false;
	if (l3 > 0) f |= L3;
	if (resch > 0 && t->sprdata != t->osprdata) f |= RES;
	if ((t->con2 >> 8 & 1 && aga) || (ram_l6 && ham)) f |= L6;
	if (t->sprdata != t->osprdata && !(f & (L3 | L4 | L7))) note(resch > 0 ? "sprite data differs after a change of resolution inside the sprite" : "sprite data differs, not L3, L4, L7");
	if (t->bpl && t->win && !t->den) { note(std::string(t->oden ? "picture dot in the gap that L7 closes, " : "picture dot before BPL1DAT (left from the line before), ") + (t->con0 & 0x40 && t->ecs ? "shres" : t->con0 & 0x8000 ? "hires" : "lores")); }
	if (t->den && !t->oden && !p_open) note(std::string("the picture is open where it was closed before; BPL1DAT was written by ") + (who == 1 ? "DMA" : "the Copper or CPU") + (t->blank ? "" : " (blank low)"));
	if (trace && !t->blank && t->vpos >= 0x30 && t->vpos < 0x50) trace->push_back(t->rgb);
	if (!t->blank) {
		dots++; if (t->rgb != 0) seen++;
		if (t->rgb != t->orgb) {
			if (t->den && !t->oden) note("dot: L7 visible, the picture of this line is open since the line before");
			const u32 g = f | d_flags; std::string k = "dot:";      // the table is read one clock later
			const char *n[] = {"L1", "L4", "L7", "L8", "L10", "L15", "L16", "L3", "L6", "L5", "resolution-inside-a-sprite"};
			for (int i = 0; i < 11; i++) if (g >> i & 1) k += std::string(" ") + n[i];
			if (g == 0) k += " none";
			note(k);
		}
	}
	p_open = t->den && !t->oden; d_flags = f;
	if (l3 > 0) l3--;
	if (resch > 0) resch--;
	if (p == 3 && t->dhpos == 440) { const u32 a = t->clx & ~t->oclx, b = t->oclx & ~t->clx; if (a) note("CLXDAT: a new bit"); if (b) note("CLXDAT: a bit gone"); }
}
static void slot(int a, u16 d, bool rd) {
	t->cck = cck; t->aen = a >= 0; t->wr = a >= 0 && !rd; t->rd = a >= 0 && rd; t->address_in = a >= 0 ? a >> 1 : 0;
	for (int p = 0; p < 4; p++) {
		t->clk = 0; t->clk7_en = p == 3; t->c1 = p < 2; t->c3 = p == 1 || p == 2; t->eval();
		if (p == 3) {
			const u32 w = t->address_out, l = w & ~7u;
			t->data_in = t->dbr ? mem[w] : t->rd ? 0xFFFF : a >= 0 ? d : 0x5AA5;
			t->chip48 = (uint64_t)mem[l | ((w + 1) & 7)] << 32 | (uint64_t)mem[l | ((w + 2) & 7)] << 16 | mem[l | ((w + 3) & 7)];
			t->eval();
			if (t->dbwe) mem[w] = t->agnus_out;
			taken = a >= 0 && !t->dbr;
			const int r = t->reg_address * 2;                                     // a sprite word written in the pixel in which it is taken
			if (r >= 0x140 && r < 0x180 && (r & 4) && t->sload >> ((r >> 3) & 7) & 1) l3 = 64 * 4 + 24;
			if (r == 0x110) who = t->dbr && t->dma_bpl;
			if (r == 0x100 || r == 0x106) resch = 64 * 4 + 24;
			if (r >= 0x180 && r < 0x1C0) {
				const bool lock = t->aga && t->con2 >> 8 & 1, lo = t->aga && t->con3 >> 9 & 1; const int bk = t->aga ? t->con3 >> 13 : 0; u16 *c = pal[bk][(r >> 1) & 31];
				if (lock) { ram_l6 = true; reads++; if (t->q != c[lo]) note("a colour is read back wrong"); }
				else { c[1] = t->data_in & 0xFFF; if (!lo) c[0] = c[1]; }
			}
			if (taken && rd && watch && t->q != t->oq && r != 0x00E && !(r >= 0x180 && r < 0x1C0)) note("read of another register differs");
		}
		t->clk = 1; t->eval(); look(p);
	}
	cck = !cck;
}
static void poke(int a, u16 d) { do slot(cck ? a : -1, d, false); while (!taken); }
static void until(int v, int h) { while (t->vpos != v || t->hpos != h) slot(-1, 0, false); }
static u32 cp; static void cop(int a, u16 d) { mem[cp++] = a; mem[cp++] = d; }
static void copwait(int v, int h) { mem[cp++] = v << 8 | (h & 0xFE) | 1; mem[cp++] = 0xFFFE; }

// class 2: a HAM6 picture of hold-and-modify dots with RDRAM set; the CPU reads one colour in each line, or none.  How many dots does one read spoil?
static bool ham(bool ham8) {
	std::vector<u32> a, b, c; int nr = 0;
	for (int r = 0; r < 3; r++) {
		delete t; t = new Vab; cck = false; t->aga = t->ecs = 1; t->a1k = 0; t->reset = 1; for (int i = 0; i < 16; i++) slot(-1, 0, false); t->reset = 0;
		memset(mem, 0, sizeof mem); cp = 0x800; rs = 5;
		cop(0x1FC, 3); cop(0x100, ham8 ? 0x0A11 : 0x6A01); cop(0x102, 0); cop(0x104, r == 2 ? 0x0024 : 0x0124); cop(0x106, 0x0C00); cop(0x10C, 0x0011); cop(0x08E, 0x2C81); cop(0x090, 0x50C1); cop(0x092, 0x38); cop(0x094, 0xD0); cop(0x108, 0); cop(0x10A, 0);
		for (int i = 0; i < 8; i++) { const u32 w = 0x10000 + i * 0x1000; cop(0x0E0 + 4 * i, w * 2 >> 16); cop(0x0E2 + 4 * i, w * 2); for (int k = 0; k < 0x1000; k++) mem[w + k] = i == (ham8 ? 0 : 4) || i == (ham8 ? 1 : 5) ? rnd() | rnd() : rnd(); }
		mem[cp++] = 0xFFFF; mem[cp++] = 0xFFFE;
		poke(0x02A, 0x8001); poke(0x02C, 0x2C00); until(301, 20);
		for (int bk = 0; bk < 8; bk++) { poke(0x106, bk << 13); for (int i = 0; i < 32; i++) poke(0x180 + 2 * i, rnd() & 0xFFF); }
		poke(0x080, 0); poke(0x082, 0x1000); poke(0x02A, 0x8001); until(311, 400); poke(0x096, 0x8380); until(26, 10);
		trace = r == 0 ? &a : r == 1 ? &b : &c; watch = true; int line = 0;
		while (t->vpos < 0x52) {
			if (r == 1 && t->vpos != line && t->hpos > 150 + 7 * (t->vpos & 31) && t->vpos >= 0x30 && t->vpos < 0x50) { line = t->vpos; do slot(cck ? 0x18A : -1, 0, true); while (!taken); nr++; }
			else slot(-1, 0, false);
		}
		trace = nullptr; watch = false;
	}
	size_t n = 0, run = 0, best = 0; for (size_t i = 0; i < a.size() && i < b.size(); i++) if (a[i] != b[i]) { n++; if (++run > best) best = run; } else run = 0;
	printf("HAM%d with RDRAM set: %d reads of a colour spoil %zu dots of 35 ns; the longest piece %zu dots = %zu lores pixels\n", ham8 ? 8 : 6, nr, n, best, best / 4);
	printf("HAM%d: the picture with RDRAM set and nothing read is %s\n", ham8 ? 8 : 6, a == c ? "the one without RDRAM" : "WRONG");
	return a == c && !a.empty();
}

int main(int argc, char **argv) {
	if (argc > 1 && atoi(argv[1]) == 2) { const bool o = ham(false), p = ham(true); return !(o && p); }
	const int cls = atoi(argv[1]), s0 = atoi(argv[2]), n = atoi(argv[3]);
	setvbuf(stdout, 0, _IOLBF, 0);
	for (int s = s0; s < s0 + n; s++) {
		rs = s * 7919 + 13; rnd(); rnd(); watch = false; l3 = resch = 0; d_flags = 0; ram_l6 = false;
		delete t; t = new Vab; cck = false;
		const int chip = cls == 3 ? 0 : rn(4);                           // 0 1: AGA, 2: ECS, 3: OCS
		t->aga = chip < 2; t->ecs = chip < 3; t->a1k = chip == 3 && rn(4) == 0; t->reset = 1;
		const bool aga = t->aga, ecs = t->ecs;
		for (int i = 0; i < 16; i++) slot(-1, 0, false);
		t->reset = 0;
		// the picture's settings
		const int res = cls == 3 ? 1 : rn(ecs ? 3 : 2);                       // lores, hires, shres
		const int fm = cls == 3 ? 3 : aga ? rn(4) : 0, sfm = aga ? rn(4) : 0;
		const int maxp = aga ? 8 : res == 0 ? 6 : res == 1 ? 4 : 2; int pl = 1 + rn(maxp);
		int dpf = rn(3) == 0, ham = !dpf && rn(4) == 0;
		if (ham) pl = aga && rn(2) ? 8 : 6;
		if (ham && pl > maxp) ham = 0, pl = maxp;
		u16 c0 = (res == 1 ? 0x8000 : res == 2 ? 0x0040 : 0) | (pl & 7) << 12 | (pl >> 3) << 4 | ham << 11 | dpf << 10 | 0x200 | rn(2);
		const bool killehb = pl == 6 && !ham && !dpf && rn(2) && aga;
		const u16 c2 = rn(5) | rn(5) << 3 | rn(2) << 6 | killehb << 9;
		const u16 c1 = aga ? (rn(2) ? 0 : rnd()) : rn(2) ? 0 : rnd() & 0xFF;
		u16 c3 = 0x0C00; if (aga) c3 = rn(8) << 10 | rn(4) << 6; if (ecs) c3 |= (rn(3) == 0) << 5 | (rn(3) == 0) << 1;
		if (cls == 3) c0 |= 1, c3 |= 0x20;
		const u16 c4 = aga ? 0x0011 + (rn(3) == 0) * (rnd() & 0xFF) : 0x0011;        // BPLAM only in class 1
		static const int fs[] = {0x38, 0x3C, 0x30, 0x28, 0x40, 0x18, 0x50, 0x34};
		const int ddf = cls == 3 ? 0x34 : rn(2) ? fs[res == 1 ? rn(2) : 0] : fs[rn(8)], ddfe = cls == 3 ? 0xD8 : rn(2) ? 0xD0 : 0xD8 - 8 * rn(6);
		const int x0 = rn(3) ? 0x81 : 0x50 + rn(0x90), x1 = rn(3) ? 0xC1 : 0x100 + rn(0xE0) & 0xFF;
		char b[240]; snprintf(b, sizeof b, "seed %d %s res %d planes %d ham %d dpf %d fmode %d/%d con1 %04x con2 %04x con3 %04x con4 %04x ddf %02x-%02x diw %02x-%02x", s, chip < 2 ? "AGA" : chip == 2 ? "ECS" : "OCS", res, pl, ham, dpf, fm, sfm, c1, c2, c3, c4, ddf, ddfe, x0, x1);
		scene = b;
		for (u32 i = 0; i < 1u << 20; i++) mem[i] = 0;
		const int dens = rn(4);
		for (u32 i = 0x10000; i < 0x30000; i++) mem[i] = dens == 0 ? rnd() : dens == 1 ? (rn(4) ? 0 : rnd()) : dens == 2 ? rnd() & rnd() & rnd() : (i / 7 % 3 ? 0xFFFF : 0);
		// sprites: one or two below each other
		const int sw = sfm == 0 ? 1 : sfm == 3 ? 4 : 2;
		cp = 0x800;
		cop(0x1FC, sfm << 2 | fm); cop(0x100, c0); cop(0x102, c1); cop(0x104, c2); cop(0x106, c3); cop(0x10C, c4);
		cop(0x08E, 0x2C00 | x0); cop(0x090, 0x5000 | x1); if (ecs && rn(2)) cop(0x1E4, 0x2100 & ~(rn(4) == 0 ? 0x2000 : 0)); 
		cop(0x092, ddf); cop(0x094, ddfe); cop(0x108, 0); cop(0x10A, 0);
		for (int i = 0; i < 8; i++) { const u32 a = (0x10000 + rn(0x18000)) * 2 & ~7u; cop(0x0E0 + 4 * i, a >> 16); cop(0x0E2 + 4 * i, a); }
		for (int i = 0; i < 8; i++) {
			u32 w = 0x4000 + i * 0x400; cop(0x120 + 4 * i, w * 2 >> 16); cop(0x122 + 4 * i, w * 2);
			int v = 0x2A + rn(10);
			for (int k = 0; k < 2; k++) {
				const int h = 1 + rn(12), x = rn(3) ? 0x70 + rn(0x100) : rn(0x1C8), at = rn(4) == 0;
				mem[w] = v << 8 | (x >> 1 & 0xFF); mem[w + sw] = (v + h & 0xFF) << 8 | (at && i & 1) << 7 | (x & 1); w += 2 * sw;
				for (int j = 0; j < 2 * sw * h; j++) mem[w++] = rnd();
				v += h + 1 + rn(6);
			}
		}
		if (cls == 1) {                                          // changes inside the picture
			static const int ra[] = {0x100, 0x102, 0x104, 0x106, 0x10C, 0x08E, 0x090, 0x1E4, 0x098, 0x10E, 0x110, 0x112, 0x140, 0x142, 0x144, 0x146, 0x180, 0x092, 0x094};
			int v = 0x2C;
			while (v < 0x58) { copwait(v, rn(0xE0)); for (int k = 1 + rn(8); k; k--) { int a = ra[rn(19)]; if (a >= 0x140 && a < 0x148) a += 8 * rn(8); if (a == 0x180) a += 2 * rn(32); u16 d = rnd();
				if (a == 0x100 && !ecs) d &= 0xFFBF; if (a == 0x100 && rn(3)) d = c0 ^ (rnd() & rnd() & rnd()); if (a == 0x104 && rn(3)) d &= 0x7F; if (a == 0x092 || a == 0x094) d &= 0xFC; if (a == 0x100) d &= 0xFFFD; cop(a, d); } v += rn(3); }
		}
		mem[cp++] = 0xFFFF; mem[cp++] = 0xFFFE;
		poke(0x02A, 0x8001); poke(0x02C, 0x2C00); until(301, 20);
		for (int bk = 0; bk < (aga ? 8 : 1); bk++) for (int lo = 0; lo < (aga ? 2 : 1); lo++) { poke(0x106, bk << 13 | lo << 9); for (int i = 0; i < 32; i++) poke(0x180 + 2 * i, bk + lo + i ? rnd() & 0xFFF : 0x123); }
		poke(0x106, c3); poke(0x098, rn(3) ? 0xFFFF & ~(rn(4) << 6 & 0xFC0) : rnd()); poke(0x080, 0); poke(0x082, 0x1000); poke(0x02A, 0x8001); until(311, 400);
		poke(0x096, 0x83A0); until(26, 10);
		watch = true; int line = 0;
		while (t->vpos < 0x5C) {
			slot(-1, 0, false);
			if (t->vpos != line) { line = t->vpos; do slot(cck ? 0x00E : -1, 0, true); while (!taken); }
			if (cls == 1 && cck && rn(60) == 0) {
				const int q = rn(4); const int a = 0x180 + 2 * rn(32);
				if (q == 0) { do slot(cck ? a : -1, 0, true); while (!taken); } else if (q == 1) poke(a, rnd()); else if (q == 2) poke(0x104, c2 | rn(2) << 8); else poke(0x106, c3 | (aga ? rn(8) << 13 | rn(2) << 9 : 0));
			}
		}
		watch = false;
	}
	printf("%ld dots, %ld of them not black, %ld colours read back\n", dots, seen, reads);
	int bad = 0;
	for (auto &k : cnt) { printf("%9ld  %s\n", k.second, k.first.c_str()); printf("   first: %s\n", first[k.first].c_str()); if (k.first.find("none") != std::string::npos || k.first.find("not L3") != std::string::npos || k.first.find("wrong") != std::string::npos) bad = 1; }
	return bad;
}
