// ab.cpp - drives the two copies of Agnus in ab.sv: clocks, chip RAM, the CPU's register writes, Paula's DMA requests; directed tests, random tests
// from a seed, coverage.  Ends in "AGNUS_AB PASS" or "AGNUS_AB FAIL".  README.md says what is in it.
#include "Vab.h"
#include "verilated.h"
#if VM_COVERAGE
#include "verilated_cov.h"
#endif
#include <chrono>
#include <cstdarg>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <functional>
#include <string>
#include <vector>
typedef uint16_t u16;
typedef uint32_t u32;
typedef uint64_t u64;
using std::string;

// ---- random numbers: every test starts its own sequence from (seed, number of the test) --------------------------------------------------------
static u64 rs = 1;
static u64 r64() { rs ^= rs << 13; rs ^= rs >> 7; rs ^= rs << 17; return rs * 0x2545F4914F6CDD1Dull; }
static void sow(u64 a, u64 b) { rs = (a * 0x9E3779B97F4A7C15ull) ^ (b + 1) * 0xD1B54A32D192ED03ull; if (!rs) rs = 1; for (int i = 0; i < 8; i++) r64(); }
static u32 rnd(u32 n) { return (u32)((r64() >> 32) * n >> 32); }      // 0 .. n-1
static int in(int a, int b) { return a + (int)rnd(b - a + 1); }
static bool pct(int p) { return (int)rnd(100) < p; }
template <int N> static int pick(const int (&v)[N]) { return v[rnd(N)]; }

// ---- registers -----------------------------------------------------------------------------------------------------------------------------------
enum { DMACONR = 0x002, VPOSR = 0x004, VHPOSR = 0x006, DSKDATR = 0x008, DSKPTH = 0x020, DSKPTL = 0x022, VPOSW = 0x02A, VHPOSW = 0x02C, COPCON = 0x02E, BLTCON0 = 0x040,
	BLTCON1 = 0x042, BLTAFWM = 0x044, BLTALWM = 0x046, BLTCPTH = 0x048, BLTBPTH = 0x04C, BLTAPTH = 0x050, BLTDPTH = 0x054, BLTSIZE = 0x058, BLTCON0L = 0x05A,
	BLTSIZV = 0x05C, BLTSIZH = 0x05E, BLTCMOD = 0x060, BLTBMOD = 0x062, BLTAMOD = 0x064, BLTDMOD = 0x066, BLTCDAT = 0x070, BLTBDAT = 0x072, BLTADAT = 0x074,
	COP1LCH = 0x080, COP1LCL = 0x082, COP2LCH = 0x084, COP2LCL = 0x086, COPJMP1 = 0x088, COPJMP2 = 0x08A, DIWSTRT = 0x08E, DIWSTOP = 0x090, DDFSTRT = 0x092,
	DDFSTOP = 0x094, DMACON = 0x096, AUD0LCH = 0x0A0, BPL1PTH = 0x0E0, BPLCON0 = 0x100, BPL1MOD = 0x108, BPL2MOD = 0x10A, SPR0PTH = 0x120, SPR0POS = 0x140,
	HTOTAL = 0x1C0, HSSTOP = 0x1C2, HBSTRT = 0x1C4, HBSTOP = 0x1C6, VTOTAL = 0x1C8, VSSTOP = 0x1CA, VBSTRT = 0x1CC, VBSTOP = 0x1CE, BEAMCON0 = 0x1DC, HSSTRT = 0x1DE,
	VSSTRT = 0x1E0, HCENTER = 0x1E2, DIWHIGH = 0x1E4, FMODE = 0x1FC };
static std::vector<int> wregs;                       // the registers Agnus writes
static bool is_wreg[512];
static void make_wregs() {
	for (int a = 0x040; a <= 0x066; a += 2) wregs.push_back(a);
	for (int a : {0x020, 0x022, 0x02A, 0x02C, 0x02E, 0x070, 0x072, 0x074, 0x080, 0x082, 0x084, 0x086, 0x088, 0x08A, 0x08E, 0x090, 0x092, 0x094, 0x096, 0x100, 0x108, 0x10A,
		0x1DC, 0x1DE, 0x1E0, 0x1E2, 0x1E4, 0x1FC}) wregs.push_back(a);
	for (int c = 0; c < 4; c++) { wregs.push_back(0x0A0 + 16 * c); wregs.push_back(0x0A2 + 16 * c); }
	for (int a = 0x0E0; a <= 0x0FE; a += 2) wregs.push_back(a);
	for (int a = 0x120; a <= 0x13E; a += 2) wregs.push_back(a);
	for (int s = 0; s < 8; s++) { wregs.push_back(0x140 + 8 * s); wregs.push_back(0x142 + 8 * s); }
	for (int a = 0x1C0; a <= 0x1CE; a += 2) wregs.push_back(a);
	for (int a : wregs) is_wreg[a] = true;
}

// ---- coverage ------------------------------------------------------------------------------------------------------------------------------------
struct Grp { const char *name; std::vector<u32> n; std::function<string(int)> label; std::function<bool(int)> need; };
static std::vector<Grp *> grps;
static Grp *grp(const char *name, int size, std::function<string(int)> label, std::function<bool(int)> need = [](int) { return true; }) {
	Grp *g = new Grp{name, std::vector<u32>(size), label, need}; grps.push_back(g); return g;
}
static string S(const char *f, ...) { char b[200]; va_list a; va_start(a, f); vsnprintf(b, sizeof b, f, a); va_end(a); return b; }
static const char *eng[] = {"disk", "refresh", "audio", "bitplane", "sprite", "Copper", "blitter"};
static const char *resn[] = {"lores", "hires", "shres"};
static const char *chipn[] = {"OCS", "ECS", "AGA"};
static const char *sprw[] = {"POS", "CTL", "DATA", "DATB"};
static const char *filln[] = {"", "inclusive fill", "exclusive fill"};
static const char *ptrn[] = {" bit 16", " bit 17", " bit 18", " bit 19", " bit 20", " carry into bit 16", " wrap at 2 MB"};
static int maxplane(int res, int fm) { return res == 2 && fm == 0 ? 2 : (res == 1 && fm == 0) || (res == 2 && fm != 3) ? 4 : 8; }
static string channel(int c) { return c == 0 ? "disk" : c < 5 ? S("audio %d", c - 1) : c < 13 ? S("bitplane %d", c - 4) : c < 21 ? S("sprite %d", c - 13) : c == 21 ? "Copper"
	: S("blitter %c", "CBAD"[c - 22]); }
static const std::vector<const char *> cop_n = {"MOVE", "WAIT, position reached", "WAIT, held by the blitter", "WAIT, asleep", "SKIP taken", "SKIP not taken", "MOVE left out by SKIP",
	"stop: below $80 without the danger bit", "stop: below $40 on OCS with the danger bit", "MOVE below $80 with the danger bit", "MOVE below $40 on ECS", "start by the frame",
	"COPJMP1 by the CPU", "COPJMP2 by the CPU", "COPJMP1 by the Copper", "COPJMP2 by the Copper", "slot $E1 taken and not used", "delayed by bitplanes"};
static const std::vector<const char *> blt_n = {"BLTSIZE width 0 = 64", "BLTSIZE height 0 = 1024", "BLTSIZH width over 64", "BLTSIZV height over 1024", "one word wide, both masks",
	"done with BZERO set", "done with BZERO clear", "BLTCON0 written during a blit", "BLTSIZE written during a blit", "CPU missed 3 slots: blitter waits", "nasty with a waiting CPU",
	"fill carry in 1 at a line's start", "line, one dot, dot left out", "line, texture 0 and 1", "ends with D off", "blit with DMA off part of the time", "slot lost to a higher engine"};
static const std::vector<const char *> beam_n = {"end of a long frame", "end of a short frame", "interlace: LOF toggles", "NTSC long line", "end of line, VARBEAMEN", "end of frame, VARBEAMEN",
	"ERSY holds the counter", "VBL interrupt, line 0", "VBL interrupt, line 1 (A1000)", "BEAMCON0 DUAL (RTG)", "PAL", "NTSC", "hpos wraps past its end", "vpos over 255", "vpos over 511",
	"DIW opens", "DIW closed by its stop", "DIW closed by the frame", "DDF closed by $D8", "fetch outside $18-$D8 (harddis)", "DMA off in a fetch", "BSCAN2, odd line", "BSCAN2, even line",
	"SSCAN2 leaves a line out", "sprite pointers read in the last blank line", "DMA switched while a window is open"};
static Grp *G_cfg = grp("configuration", 24, [](int i) { return S("%s %s%s%s", i / 12 ? "NTSC" : "PAL", chipn[i / 4 % 3], i & 2 ? " A1000" : "", i & 1 ? " fast floppy" : ""); });
static Grp *G_wcpu = grp("register written by the CPU", 256, [](int i) { return S("$%03x", 2 * i); }, [](int i) { return is_wreg[2 * i]; });
static Grp *G_wcop = grp("register written by the Copper", 256, [](int i) { return S("$%03x", 2 * i); }, [](int i) { return is_wreg[2 * i]; });
static Grp *G_rcpu = grp("register read by the CPU", 256, [](int i) { return S("$%03x", 2 * i); }, [](int i) { return i > 0 && i < 4; });
static Grp *G_ref = grp("refresh slot", 4, [](int i) { return S("%d", i); });
static Grp *G_dsk = grp("disk slot", 14, [](int i) { return S("$%02x %s", 4 + i / 2 * 2, i & 1 ? "write to RAM" : "read from RAM"); });
static Grp *G_aud = grp("audio slot", 8, [](int i) { return S("channel %d %s", i / 2, i & 1 ? "restart" : "next"); });
static Grp *G_spr = grp("sprite slot, by FMODE", 128, [](int i) { return S("sprite %d %s FMODE[3:2]=%d", i >> 4, sprw[i >> 2 & 3], i & 3); });
static Grp *G_bpl = grp("bitplane slot, by resolution and FMODE", 192, [](int i) { return S("plane %d %s FMODE[1:0]=%d%s", i % 8 + 1, resn[i / 64], i >> 4 & 3, i & 8 ? " last, with modulo" : ""); },
	[](int i) { return i % 8 < maxplane(i / 64, i >> 4 & 3); });
static Grp *G_bpu = grp("number of planes, by resolution", 27, [](int i) { return S("%s %d", resn[i / 9], i % 9); });
static Grp *G_cop = grp("Copper", cop_n.size(), [](int i) { return string(cop_n[i]); });
static Grp *G_lf = grp("minterm", 256, [](int i) { return S("$%02x", i); });
static Grp *G_ash = grp("shift of A", 32, [](int i) { return S("%d%s", i & 15, i & 16 ? " descending" : ""); });
static Grp *G_bsh = grp("shift of B", 32, [](int i) { return S("%d%s", i & 15, i & 16 ? " descending" : ""); });
static Grp *G_chan = grp("blitter channels, fill, direction", 96, [](int i) { return S("%s%s%s%s %s%s", i & 8 ? "A" : "", i & 4 ? "B" : "", i & 2 ? "C" : "", i & 1 ? "D" : "",
	filln[i / 16 % 3], i / 48 ? " descending" : ""); });
static Grp *G_line = grp("line", 32, [](int i) { return S("octant %d%s%s", i & 7, i & 8 ? " one dot" : "", i & 16 ? " sign" : ""); });
static Grp *G_blt = grp("blitter", blt_n.size(), [](int i) { return string(blt_n[i]); });
static Grp *G_beam = grp("beam, windows", beam_n.size(), [](int i) { return string(beam_n[i]); });
static Grp *G_bcon = grp("BEAMCON0 bit", 16, [](int i) { return S("%d", i); });
static Grp *G_ptr = grp("pointer", 26 * 7, [](int i) { return channel(i / 7) + ptrn[i % 7]; });
static Grp *G_pri = grp("slot wanted by two", 49, [](int i) { return S("%s before %s", eng[i / 7], eng[i % 7]); },
	[](int i) { static const char *want[] = {"disk/refresh", "disk/bitplane", "disk/blitter", "refresh/bitplane", "refresh/blitter", "audio/bitplane", "audio/blitter", "bitplane/sprite",
			"bitplane/Copper", "bitplane/blitter", "sprite/blitter", "Copper/blitter", "refresh/Copper", "disk/Copper"};
		for (auto x : want) if (x == string(eng[i / 7]) + "/" + eng[i % 7]) return true;
		return false; });
#define HIT(g, i) (g->n[i]++)

// ---- the machine ---------------------------------------------------------------------------------------------------------------------------------
static VerilatedContext *ctx;
static Vab *t;
static u16 mem[1 << 20];                              // 2 MB of chip RAM
static u64 nclk = 0;
static bool cck = false, failed = false, chip8m = false;
static u64 seed = 1; static string testname; static int testno = 0;
static struct Acc { bool on, wr, reg, granted; int a; u16 d; } acc;
static u16 rdata;                                     // what the last register read returned
static int cpu_load = 0, aud_p = 0, audr_p = 0, dsk_p = 0, dskw_p = 0;    // percent: chip RAM accesses of the CPU, audio and disk requests
static int gap = 0;

struct Fld { const char *n; int w; };                 // as packed in ab.sv, from bit 0 up
static const Fld OUT[] = {{"hblank_out", 1}, {"rtg_ena", 1}, {"int3", 1}, {"varbeamen", 1}, {"harddis", 1}, {"strhor_paula", 1}, {"strhor_denise", 1}, {"vbl_int", 1}, {"sof", 1}, {"sol", 1},
	{"blank", 1}, {"_csync", 1}, {"vsyncpol", 1}, {"_vsync", 1}, {"hsyncpol", 1}, {"_hsync", 1}, {"dbwe", 1}, {"dbr", 1}, {"cpu_custom", 1}, {"htotal", 9}, {"reg_address_out", 8},
	{"address_out", 22}, {"data_out", 16}};
template <class W> static u32 bits(const W &v, int lo, int w) { u32 r = 0; for (int i = 0; i < w; i++) r |= (v[(lo + i) / 32] >> ((lo + i) % 32) & 1) << i; return r; }
static void report() {
	if (failed) return;
	failed = true;
	printf("DIFFERENCE in test %d (%s), seed %llu, clock %llu, vpos %d hpos $%03x (colour clock $%02x)\n", testno, testname.c_str(), (unsigned long long)seed, (unsigned long long)nclk,
	       (int)t->t_vpos, (int)t->t_hpos, (int)t->t_hpos >> 1);
	int lo = 0;
	for (const Fld &f : OUT) {
		const u32 a = bits(t->ro, lo, f.w), b = bits(t->no, lo, f.w);
		if (a != b) printf("  %-16s reference %0*x, new %0*x\n", f.n, (f.w + 3) / 4, a, (f.w + 3) / 4, b);
		lo += f.w;
	}
}

static struct { bool lof, diw, eof; int hp, cop, bpu, tex; } q;      // the cycle before
static void cover() {                                  // once in a 7 MHz cycle, before its last edge
	const int hp = t->t_hpos, req = t->t_req, ack = t->t_ack, ra = t->reg_address_out * 2, fm = t->t_fmode, c0 = t->t_bltcon0, c1 = t->t_bltcon1, bc = t->t_beamcon0;
	const int res = t->t_res & 2 ? 2 : t->t_res & 1, vp = t->t_vpos;
	const bool cpu_w = t->aen && (t->hwr || t->lwr) && !t->dbr, cop_w = (ack & 32) && ra != 0x08C && ra != 0x1FE;
	if (cpu_w) HIT(G_wcpu, ra >> 1);
	if (cop_w) HIT(G_wcop, ra >> 1);
	if (t->aen && t->rd && !t->dbr) HIT(G_rcpu, ra >> 1);
	int win = 0;
	while (win < 7 && !(ack >> win & 1)) win++;
	for (int i = win + 1; i < 7; i++) if (req >> i & 1) HIT(G_pri, win * 7 + i);
	// slots and pointers
	int ch = -1;
	if (ack & 1) { ch = 0; if (hp >> 1 >= 4 && hp >> 1 <= 16) HIT(G_dsk, ((hp >> 1) - 4) / 2 * 2 + (int)t->dbwe); }
	else if (ack & 2) HIT(G_ref, (hp >> 2) - 1 & 3);
	else if (ack & 4) { const int c = (hp >> 2) - 1 & 3; ch = 1 + c; HIT(G_aud, c * 2 + (t->audio_dmas >> c & 1)); }
	else if (ack & 8) {
		const int p = t->t_plane & 7; ch = 5 + p;
		HIT(G_bpl, res * 64 + (fm & 3) * 16 + (t->t_mod ? 8 : 0) + p);
		if (t->t_mod && (fm & 0x4000)) HIT(G_beam, t->t_bscanodd ? 21 : 22);
		if (!t->t_hardena) HIT(G_beam, 19);
	}
	else if (ack & 16) { const int s = ra >> 3 & 7; ch = 13 + s; HIT(G_spr, s * 16 + (ra >> 1 & 3) * 4 + (fm >> 2 & 3)); if (t->t_vblend) HIT(G_beam, 24); }
	else if (ack & 32) { if (t->t_copen && t->t_copstate != 0) ch = 21; }
	else if (ack & 64) ch = 22 + t->t_ptrsel;
	if (ch >= 0) {
		const u32 a = t->address_out, b = t->t_ptr;           // word addresses: bit 15 is address bit 16
		for (int i = 0; i < 5; i++) if (a >> (15 + i) & 1) HIT(G_ptr, ch * 7 + i);
		if ((a ^ b) & 0x8000 && ((a ^ b) & 0x7F00) == 0x7F00) HIT(G_ptr, ch * 7 + 5);
		if ((a > 0xFFF00 && b < 0x100) || (b > 0xFFF00 && a < 0x100)) HIT(G_ptr, ch * 7 + 6);
	}
	// blitter; states: 9 A, 24 L4
	const int st = t->t_bltstate;
	const bool line = c1 & 1;
	if ((ack & 64) && t->dbwe) {
		if (!line) {
			HIT(G_lf, c0 & 255); HIT(G_ash, c0 >> 12 | (c1 & 2) << 3); HIT(G_bsh, c1 >> 12 | (c1 & 2) << 3);
			if ((c1 & 0x18) && (c1 & 4) && t->t_first) HIT(G_blt, 11);
		} else {
			HIT(G_line, (c1 >> 2 & 7) | (c1 & 2) << 2 | (c1 & 0x40) >> 2);
			q.tex |= t->data_out ? 1 : 2; if (q.tex == 3) HIT(G_blt, 13);
		}
	}
	if (st == 24 && line && (c1 & 2) && !(req & 64) && t->cck && (t->t_dmacon & 0x240) == 0x240 && !t->t_firstpix) HIT(G_blt, 12);
	if (t->t_bltdone) {
		if (!line) HIT(G_chan, (c0 >> 8 & 15) + 16 * (c1 & 16 ? 2 : c1 & 8 ? 1 : 0) + 48 * (c1 >> 1 & 1));
		HIT(G_blt, t->t_bltzero ? 5 : 6);
		if (!(c0 & 0x100)) HIT(G_blt, 14);
		if (t->t_width > 64) HIT(G_blt, 2);
	}
	if (t->t_width == 1 && st == 9) HIT(G_blt, 4);
	if (cpu_w || cop_w) {
		const int d = t->data_in;
		if (ra == BLTSIZE && !(d & 63)) HIT(G_blt, 0);
		if (ra == BLTSIZE && !(d >> 6)) HIT(G_blt, 1);
		if (t->t_bltbusy && ra == BLTCON0) HIT(G_blt, 7);
		if (t->t_bltbusy && ra == BLTSIZE) HIT(G_blt, 8);
		if (ra == BEAMCON0 && t->ecs) for (int i = 0; i < 16; i++) if (d >> i & 1) HIT(G_bcon, i);
		if (ra == DMACON && t->t_diwena) HIT(G_beam, 25);
		if (ra == COPJMP1) HIT(G_cop, cpu_w ? 12 : 14);
		if (ra == COPJMP2) HIT(G_cop, cpu_w ? 13 : 15);
		if (ra == BPLCON0) { q.bpu = d >> 12 & 7; if (t->aga) { if (d & 0x10) q.bpu = 8; } else if (q.bpu == 7) q.bpu = 4; }
	}
	if (t->t_bltbusy) {
		if (t->t_heightcnt > 1024) HIT(G_blt, 3);
		if (t->t_blscnt == 3) HIT(G_blt, 9);
		if ((t->t_dmacon & 0x400) && t->bls) HIT(G_blt, 10);
		if (!(t->t_dmacon & 0x40)) HIT(G_blt, 15);
		if ((ack & 63) && st) HIT(G_blt, 16);
	}
	// Copper; states: 0 start, 4 first word, 5 second word, 7 and 6 WAIT or SKIP
	const int cs = t->t_copstate, ir = t->t_ir2;
	if (cs == 5 && (ack & 32) && t->t_copen && !(ir & 1)) {
		if (t->t_skip) HIT(G_cop, 6);
		else { HIT(G_cop, 0); if ((ir & 0x1FE) < 0x80) HIT(G_cop, 9); if ((ir & 0x1FE) < 0x40) HIT(G_cop, 10); }
	}
	if (cs == 5 && q.cop != 5 && !(ir & 1) && t->t_illegal) HIT(G_cop, t->t_cdang ? 8 : 7);
	if (cs == 6 && !(ir & 1)) HIT(G_cop, !t->t_beammatch ? 3 : !(ir & 0x8000) && t->t_bltbusy ? 2 : 1);
	if (cs == 4 && q.cop == 6 && (ir & 1)) HIT(G_cop, t->t_skip ? 4 : 5);
	if (q.eof && cs == 0) HIT(G_cop, 11);
	if ((req & 32) && t->t_busblk) HIT(G_cop, 16);
	if ((req & 32) && (ack & 8)) HIT(G_cop, 17);
	// beam and windows
	if (t->sof) { HIT(G_beam, t->t_lof ? 0 : 1); if (bc & 0x80) HIT(G_beam, 5); }
	if (t->t_lof != q.lof && q.eof && t->t_lace) HIT(G_beam, 2);
	if (t->t_longline) HIT(G_beam, 3);
	if (t->t_eol && (bc & 0x80)) HIT(G_beam, 4);
	if (t->t_ersy && hp == 0 && q.hp == 1) HIT(G_beam, 6);
	if (t->vbl_int) HIT(G_beam, vp ? 8 : 7);
	if (bc & 0x40) HIT(G_beam, 9);
	HIT(G_beam, bc & 0x20 ? 10 : 11);
	if (hp == 0 && q.hp == 511) HIT(G_beam, 12);
	if (vp > 255) HIT(G_beam, 13);
	if (vp > 511) HIT(G_beam, 14);
	if (t->t_diwena && !q.diw) HIT(G_beam, 15);
	if (!t->t_diwena && q.diw) HIT(G_beam, q.eof ? 17 : 16);
	if (t->t_softena && !t->t_hardena && t->t_ddfrun && hp >> 1 > 0xD8) HIT(G_beam, 18);
	if (t->t_ddfrun && !(t->t_dmacon & 0x100)) HIT(G_beam, 20);
	if (t->t_ddfrun && hp > 200) HIT(G_bpu, res * 9 + q.bpu);
	if (t->t_sprscan && (fm & 0x8000)) HIT(G_beam, 23);
	q.lof = t->t_lof; q.diw = t->t_diwena; q.eof = t->sof; q.hp = hp; q.cop = cs;
}

static void clk28(int ph) {                            // one period of clk_28, phase ph of 4; the edge of phase 3 is the one with clk7_en
	t->clk = 0; t->clk7_en = ph == 3;
	t->eval();
	if (ph == 3) {
		t->data_in = t->dbr ? mem[t->address_out] : t->rd ? 0xFFFF : acc.on ? acc.d : 0x5AA5;      // gary.v, custom_data_in
		t->eval();
		if (t->dbwe) mem[t->address_out] = t->reg_address_out * 2 == DSKDATR ? (u16)r64() : t->data_out;
		if (t->rd && t->aen) rdata = t->data_out;
		if (!t->reset) cover();
	}
	if (t->bad) report();
	t->clk = 1; t->eval();
	nclk++;
	if (ph != 3) t->data_in = (u16)(nclk * 0x9E37);     // the RAM's answer comes only at the end of the cycle
}
static void slot() {                                   // one 7 MHz cycle; odd ones (cck high) are the chipset's, the CPU has the even ones (minimig_m68k_bridge.v, turbo 0)
	t->cck = cck;
	t->aen = t->rd = t->hwr = t->lwr = 0;
	if (!cck) {
		if (acc.on && acc.granted) { t->aen = acc.reg; t->rd = !acc.wr; t->hwr = t->lwr = acc.wr; t->address_in = acc.a >> 1 & 255; }
		t->bls = acc.on && !acc.granted;
	} else {
		if (gap) gap--;
		else if (!acc.on && cpu_load && pct(cpu_load)) acc = {true, pct(40), false, false, (int)rnd(512), (u16)r64()};
		t->bls = acc.on;
	}
	if (t->strhor_paula) {                               // Paula settles its requests once a line
		int l = 0, s = 0; for (int i = 0; i < 4; i++) { l |= pct(aud_p) << i; s |= pct(audr_p) << i; }
		t->audio_dmal = l; t->audio_dmas = s; t->disk_dmal = pct(dsk_p); t->disk_dmas = pct(dskw_p);
	}
	for (int p = 0; p < 4; p++) {
		clk28(p);
		if (p == 2 && cck && acc.on) acc.granted = !t->dbr;   // DTACK comes with clk7n_en in the odd cycle
	}
	if (!cck && acc.on && acc.granted) { acc.on = acc.granted = false; gap = 1; }
	cck = !cck;
}
static void run(int n) { while (n-- > 0 && !failed) slot(); }
static void access(int a, bool wr, u16 d) {
	for (int i = 0; acc.on && i < 20000 && !failed; i++) slot();
	acc = {true, wr, true, false, a, d};
	for (int i = 0; acc.on && i < 20000 && !failed; i++) slot();
	acc.on = false;                                      // behind a nasty blit that never ends the CPU gives up
}
static void poke(int a, int d) { access(a, true, d); }
static int peek(int a) { access(a, false, 0); return rdata; }
static void pokel(int a, u32 d) { poke(a, d >> 16); poke(a + 2, d & 0xFFFF); }
static void lines(int n) {
	for (int i = 0; n > 0 && i < 200000 && !failed; i++) { const bool s = t->sol; slot(); if (t->sol && !s) n--; }
}
static void beam(int v, int cc) { poke(VPOSW, (t->t_lof ? 0x8000 : 0) | v >> 8); poke(VHPOSW, (v & 255) << 8 | cc); }
static void to_line(int v) { beam(v - 1, 0xD0); lines(1); }   // the start of line v, by moving the beam

enum { OCS, ECS, AGA };
static void power(int ntsc, int cs, int a1k, int fs) {      // a new machine: nothing left from the test before, so each test can be run alone
	if (t) t->final();
#if !VM_COVERAGE                                      // the coverage counters live in the model, and are written at the end
	delete t;
#endif
	t = new Vab(ctx);
	cck = false; acc = {}; cpu_load = aud_p = audr_p = dsk_p = dskw_p = gap = 0; q = {};
	t->ntsc = ntsc; t->ecs = cs >= ECS; t->aga = cs == AGA; t->a1k = a1k; t->floppy_speed = fs; t->chip8m = chip8m;
	t->reset = 1; run(20); t->reset = 0;
	HIT(G_cfg, ntsc * 12 + cs * 4 + a1k * 2 + fs);
}

// ---- Copper lists --------------------------------------------------------------------------------------------------------------------------------
struct Cop {
	u32 a; explicit Cop(u32 a) : a(a >> 1) {}
	void w(int x) { mem[a++ & 0xFFFFF] = x; }
	void move(int r, int d) { w(r); w(d); }
	void movel(int r, u32 d) { move(r, d >> 16); move(r + 2, d & 0xFFFF); }
	void wait(int v, int h, int mask = 0xFFFE) { w((v & 255) << 8 | (h & 0xFE) | 1); w(mask); }
	void skip(int v, int h, int mask = 0xFFFE) { w((v & 255) << 8 | (h & 0xFE) | 1); w(mask | 1); }
	void end() { w(0xFFFF); w(0xFFFE); }
};

// ---- directed tests ------------------------------------------------------------------------------------------------------------------------------
static void fill_mem() { for (u32 i = 0; i < 1 << 20; i += 4) { u64 x = r64(); memcpy(mem + i, &x, 8); } }
static u32 edge(int k) { static const u32 e[] = {0x00FFF0, 0x1FFFF0, 0x0FFFF0, 0x07FFF0, 0x17FFF0, 0x02FFF0, 0x050000, 0x1A8000}; return e[k & 7]; }     // carries and the end of 2 MB
static u32 high() { return r64() & 0xFFE00000; }       // the bits above 2 MB, which a 21 bit pointer must not take

static void d_frames() {                               // whole frames: every kind of chip, long and short, interlaced, NTSC
	for (int n = 0; n < 2; n++) for (int cs = 0; cs < 3; cs++) {
		power(n, cs, cs == OCS && !n, 0);
		poke(DMACON, 0x8380); poke(BPLCON0, 0x1000 | (cs == ECS) << 2);
		poke(DIWSTRT, 0x2C81); poke(DIWSTOP, 0x2CC1); poke(DDFSTRT, 0x38); poke(DDFSTOP, 0xD0);
		cpu_load = 5;
		const int e = n ? 250 : 300;
		to_line(e); lines(30);
		beam(0, 0); poke(VPOSW, 0); beam(e, 0); lines(30);     // a short frame
		if (cs == ECS) for (int f = 0; f < 4; f++) { to_line(e + 5); lines(20); for (int i = 0; i < 5; i++) { peek(VPOSR); peek(VHPOSR); } }
		lines(cs == AGA ? 313 : 40);
	}
}
static void d_beam() {                                 // programmable beam modes, every BEAMCON0 bit
	static const int modes[][6] = {{0x1B80, 113, 100, 20, 0, 4}, {0x0BA0, 226, 60, 26, 2, 5}, {0x1F9F, 130, 70, 28, 3, 6}, {0x9BB8, 56, 40, 20, 1, 3}, {0x7F80, 100, 520, 28, 511, 516}};
	power(0, AGA, 0, 0);
	for (auto &m : modes) {
		poke(HTOTAL, m[1]); poke(VTOTAL, m[2]); poke(VBSTRT, 0); poke(VBSTOP, m[3]); poke(VSSTRT, m[4]); poke(VSSTOP, m[5]);
		poke(HSSTRT, 12); poke(HSSTOP, 24); poke(HCENTER, m[1] / 2); poke(HBSTRT, 4); poke(HBSTOP, 40);
		poke(DDFSTRT, 0x20); poke(DDFSTOP, 0x60); poke(DIWSTRT, 0x1E81); poke(DIWSTOP, 0x38C1); poke(DMACON, 0x8380);
		poke(BEAMCON0, m[0]);
		for (int l = 0; l < 2; l++) { poke(BPLCON0, 0x9000 | l << 2); beam(m[2] - 3, 0); lines(70); }
		peek(VPOSR); peek(VHPOSR);
	}
	for (int s = 0; s < 2; s++) {                        // high bits of the programmable positions, each on and off
		const int x = s ? 0x55 : 0xAA, y = s ? 0x555 : 0x2AA;
		poke(BEAMCON0, 0); poke(HTOTAL, 0xE2); poke(VTOTAL, 0x7FE); poke(HSSTRT, x); poke(HSSTOP, x ^ 0xFF); poke(HBSTRT, x ^ 0xFF); poke(HBSTOP, 0x700 | x); poke(HCENTER, x);
		poke(VSSTRT, y); poke(VSSTOP, y ^ 0x7FF); poke(VBSTRT, y ^ 0x7FF); poke(VBSTOP, y); poke(BEAMCON0, 0x1F80); lines(6);
		poke(HTOTAL, 40); poke(HSSTRT, 5); poke(HSSTOP, 9); lines(2100);
	}
	for (int n = 0; n < 2; n++) {
		power(n, ECS, 0, 0);
		for (int b = 0; b < 16; b++) { poke(BEAMCON0, 1 << b); beam(261, 0); lines(4); poke(VTOTAL, 100 + b); beam(1, 0); lines(3); peek(VPOSR); }
		poke(HTOTAL, 0xE2); poke(VTOTAL, 120); poke(BEAMCON0, 0x40); poke(VTOTAL, 60); poke(BEAMCON0, 0x80); beam(1, 0); lines(125);     // DUAL holds VTOTAL
		poke(BEAMCON0, n ? 0 : 0x20);
		poke(BPLCON0, 2); lines(1); run(600); peek(VHPOSR); poke(VHPOSW, 0x1005); lines(1); run(300); poke(BPLCON0, 0); lines(2);  // ERSY holds
		beam(40, 0xF0); lines(2);                            // past the end of the line: the counter wraps
		beam(600, 0x10); lines(3);
	}
}
static void d_copper() {
	for (int cs = 0; cs < 3; cs++) for (int bpu = 0; bpu < 7; bpu += 2) {
		power(0, cs, 0, 0);
		const u32 L1 = 0x3FF0, L2 = 0x5000, L3 = 0x6000;
		Cop a(L1), b(L2), c(L3);
		// list 1: moves, waits for every kind of position, masks, skips; then list 2 by COPJMP2
		a.movel(COP2LCH, L2);
		for (int i = 0; i < 6; i++) a.move(BPL1MOD, i);
		for (int h = 0; h < 0xE4; h += 0x12) { a.wait(0x31 + h / 0x12, h); a.move(BPL2MOD, h); }
		a.wait(0x40, 0x07, 0x00FE); a.wait(0x40, 0x41, 0x80FE); a.move(BPL2MOD, 1); a.wait(0x42, 0x00, 0xFF00);
		for (int i = 0; i < 24; i++) { a.skip(0x40 + i / 4, (i & 3) * 0x38, i & 4 ? 0xFFFE : 0x80FE); a.move(BPL1MOD, 0x100 + i); a.move(BPL2MOD, i); }
		a.skip(0, 0); a.wait(0xFF, 0xDE);                    // a WAIT after a taken SKIP is not left out: it sleeps until line $FF
		a.move(BPL1MOD, 3); a.move(COPJMP2, 0);
		b.move(BPL2MOD, 9); b.wait(0, 0, 0x7FFE);             // waits for the blitter
		b.move(COPCON, 2); b.move(DSKPTH, 1); b.movel(COP1LCH, L3); b.move(BLTCON1, 0); b.move(COPJMP1, 0);
		c.move(BPL1MOD, 5); c.move(BLTCON0L, 0x33); c.move(DSKPTL, 0); c.wait(0x60, 0); c.move(BPL2MOD, 7); c.end();
		pokel(COP1LCH, L1); poke(COPJMP1, 0);
		poke(BPLCON0, bpu << 12 | (cs && bpu == 4) << 15); poke(DDFSTRT, 0x18); poke(DDFSTOP, 0xD8); poke(DIWSTRT, 0x3081); poke(DIWSTOP, 0x60C1);
		for (int lf : {0, 1, 2}) {
			poke(COPCON, lf);
			beam(311, 0xD0); poke(DMACON, 0x87C0); pokel(COP1LCH, L1);
			lines(3); to_line(0x2F);
			lines(12); poke(BLTCON0, 0x0100); poke(BLTCON1, 0); pokel(BLTDPTH, 0x80000); poke(BLTSIZE, 40 << 6 | 20);
			lines(20); poke(COPCON, lf); beam(0xFE, 0); lines(4); poke(COPCON, lf); beam(0x5E, 0); lines(4);
			poke(COPJMP2, 0); lines(1); poke(COPJMP1, 0); lines(1); poke(COPCON, 2); poke(COPJMP2, 0); lines(8);
		}
		Cop s(0x7000);                                       // the stops: a register below $40 with and without the danger bit, below $80 without it
		s.move(BPL1MOD, 1); s.move(DSKPTH, 0); s.move(BPL2MOD, 0);
		Cop s2(0x7100);
		s2.move(BPL1MOD, 1); s2.move(BLTCON0, 0x100); s2.move(BPL2MOD, 0); s2.end();
		for (u32 l : {0x7000, 0x7100}) { pokel(COP1LCH, l); for (int d = 0; d < 2; d++) { poke(COPCON, d * 2); poke(COPJMP1, 0); lines(1); } }
		for (int k = 0; k < 2; k++) {                        // the pointer's carry and its wrap at 2 MB
			Cop e(edge(k)); for (int i = 0; i < 12; i++) e.move(BPL1MOD, i); e.end();
			pokel(COP2LCH, high() | edge(k)); poke(COPJMP2, 0); lines(1);
		}
	}
	// the Copper writes every register once
	for (int cs = 1; cs < 3; cs++) {
		power(0, cs, 0, 0);
		Cop a(0x10000);
		for (int r : wregs) if (r != COPJMP1 && r != COPJMP2 && r != COP2LCH && r != COP2LCL && r != COPCON && r != DMACON && r != BEAMCON0) a.move(r, r * 0x357 & 0x7F7F);
		a.move(DMACON, 0x0100); a.move(BEAMCON0, 0x20); a.move(COPCON, 2); a.movel(COP2LCH, 0x20000); a.move(COPJMP2, 0);
		Cop b(0x20000); b.movel(COP1LCH, 0x30000); b.move(COPJMP1, 0);
		Cop c(0x30000); c.end();
		poke(COPCON, 2); pokel(COP1LCH, 0x10000); poke(COPJMP1, 0); poke(DMACON, 0x8280); lines(6);
		poke(DMACON, 0x8160); aud_p = 100; dsk_p = 100; lines(6);
	}
}

struct Blit { int c0, c1, fwm, lwm; u32 p[4]; int m[4]; int size, sv, sh; };   // p, m: A B C D; size < 0: BLTSIZV and BLTSIZH
static void blit(const Blit &b, bool wait = true) {
	poke(BLTCON0, b.c0); poke(BLTCON1, b.c1); poke(BLTAFWM, b.fwm); poke(BLTALWM, b.lwm);
	static const int pr[] = {BLTAPTH, BLTBPTH, BLTCPTH, BLTDPTH}, mr[] = {BLTAMOD, BLTBMOD, BLTCMOD, BLTDMOD};
	for (int i = 0; i < 4; i++) { pokel(pr[i], b.p[i]); poke(mr[i], b.m[i]); }
	if (b.size >= 0) poke(BLTSIZE, b.size); else { poke(BLTSIZV, b.sv); poke(BLTSIZH, b.sh); }
	if (!wait) return;
	for (int i = 0; t->t_bltbusy && i < 400000 && !failed; i++) slot();
	run(12);
}
static Blit rblit() {
	Blit b; b.c0 = rnd(65536); b.c1 = rnd(65536) & 0xF01E; b.fwm = rnd(65536); b.lwm = rnd(65536);
	for (int i = 0; i < 4; i++) { b.p[i] = r64(); b.m[i] = (pct(80) ? in(-20, 20) * 2 : (int)rnd(65536)) & 0xFFFF; }
	b.size = in(1, 4) << 6 | in(1, 5); b.sv = b.sh = 0;
	return b;
}
static void d_blitter() {
	static const int fillbits[] = {0, 8, 16};
	power(0, AGA, 0, 0);
	poke(DMACON, 0x8240);
	for (int i = 0; i < 256; i++) { Blit b = rblit(); b.c0 = (b.c0 & 0xF000) | 0xF00 | i; b.c1 &= 0xF002; b.size = 2 << 6 | 3; blit(b); }
	for (int i = 0; i < 64; i++) { Blit b = rblit(); b.c0 = (i & 15) << 12 | 0xFCA; b.c1 = (i * 7 + 3 & 15) << 12 | (i >> 4 & 1) << 1; b.size = 3 << 6 | (i >> 5 ? 1 : 4); blit(b); }
	for (int i = 0; i < 192; i++) {
		Blit b = rblit(); b.c0 = (b.c0 & 0xF0FF) | (i & 15) << 8; b.c1 = (b.c1 & 0xF000) | fillbits[i / 16 % 3] | (i / 48 & 1) << 1 | (i / 96) << 2;
		b.size = 3 << 6 | in(1, 4); poke(BLTADAT, rnd(65536)); poke(BLTBDAT, rnd(65536)); poke(BLTCDAT, rnd(65536)); blit(b);
	}
	// lines: every octant, with and without one dot, both signs, solid and textured
	for (int i = 0; i < 64; i++) {
		const int dx = in(4, 40), dy = in(0, dx); Blit b = rblit();
		b.c0 = rnd(16) << 12 | 0xB00 | (i & 1 ? 0x4A : 0xCA); b.c1 = rnd(16) << 12 | (i & 7) << 2 | (i >> 3 & 1) << 1 | (i >> 4 & 1) << 6 | 1;
		b.p[0] = (u16)(4 * dy - 2 * dx); b.m[0] = 4 * (dy - dx) & 0xFFFF; b.m[1] = 4 * dy; b.m[2] = b.m[3] = 40; b.p[2] = b.p[3] = 0x40000 + rnd(4096) * 2; b.fwm = b.lwm = 0xFFFF;
		b.size = (dx + 1) << 6 | 2;
		poke(BLTADAT, 0x8000); poke(BLTBDAT, i & 32 ? 0xFFFF : (int)rnd(65536)); blit(b);
	}
	// pointers over 64 KB and over 2 MB, up and down
	for (int k = 0; k < 8; k++) for (int d = 0; d < 2; d++) for (int c = 0; c < 4; c++) {
		Blit b = rblit(); b.c0 |= 0xF00; b.c1 = (b.c1 & 0xF000) | d << 1; b.p[c] = high() | (edge(k) + (d ? 0x20 : 0) & 0x1FFFFE); b.m[c] = 0; b.size = 2 << 6 | 12; blit(b);
	}
	// sizes: 0 = 64 words and 1024 lines, the large blits of ECS
	Blit b = rblit(); b.c0 = 0x9F0; b.c1 = 0; b.size = 2 << 6; blit(b); b.size = 1; blit(b); b.c0 = 0x100; b.size = 2; blit(b);
	b.fwm = b.lwm = 0xFFFF; for (int i = 0; i < 16; i++) { poke(BLTADAT, 1 << i); b.c0 = 0x1F0; b.size = 1 << 6 | 1; blit(b); peek(DMACONR); }     // BZERO: each bit alone
	b.size = -1; b.sv = 2; b.sh = 2047; b.c0 = 0x1F0; blit(b); b.sv = 1; b.sh = 1500; b.c0 = 0xDFC; blit(b); b.sv = 5000; b.sh = 1; b.c0 = 0x1AA; blit(b); b.sv = 3; b.sh = 0x807; blit(b); b.sv = 0x4001; b.sh = 1; b.c0 = 0x100; blit(b);
	for (int i = 0; i < 5; i++) { poke(BLTCON0L, 0x5A + i); poke(BLTSIZH, 3); lines(3); }  // BLTSIZV keeps its value
	// the CPU next to the blitter, nasty or not; DMA off and on; writes during a blit
	for (int i = 0; i < 24; i++) {
		poke(DMACON, i & 1 ? 0x8640 : 0x0400); cpu_load = i & 2 ? 100 : 20;
		b = rblit(); b.c0 |= 0x100 | (i & 4) << 9; b.size = 12 << 6 | 12; blit(b, false);
		run(60);
		switch (i % 6) {
			case 0: poke(BLTCON0, rnd(65536)); break;
			case 1: poke(DMACON, 0x0040); run(50); poke(DMACON, 0x8040); break;
			case 2: poke(BLTSIZE, 3 << 6 | 3); break;
			case 3: poke(BLTCON1, rnd(65536) & 0xF01E); break;
			case 4: poke(BLTBDAT, rnd(65536)); poke(BLTADAT, rnd(65536)); pokel(BLTAPTH, r64()); poke(BLTDMOD, 40); break;
			case 5: for (int j = 0; j < 4; j++) { peek(DMACONR); run(10); } break;
		}
		lines(3);
	}
	for (int cs = 0; cs < 2; cs++) {                      // OCS has no BLTSIZH and no BLTCON0L
		power(0, cs, 0, 0); poke(DMACON, 0x8240);
		b = rblit(); b.c0 |= 0xF00; b.c1 &= 0xF002; blit(b); poke(BLTCON0L, 0x0F); poke(BLTSIZV, 2); poke(BLTSIZH, 3); run(200); peek(DMACONR); b.c1 = 8; blit(b);
	}
}

static const int ddf[][2] = {{0x38, 0xD0}, {0x3C, 0xD4}, {0x30, 0xD8}, {0x18, 0xD8}, {0x28, 0xC8}, {0x38, 0x38}, {0x38, 0x3C}, {0x10, 0xD8}, {0x40, 0x30}, {0xD8, 0xE2}, {0x60, 0xA0},
	{0x3A, 0xCE}, {0x18, 0x18}, {0x34, 0xFF}, {0x08, 0x20}, {0xD0, 0xD8}};
static void bpl_ptrs(int k) { for (int p = 0; p < 8; p++) pokel(BPL1PTH + 4 * p, k < 0 ? (u32)r64() : high() | (edge(k + p) - (k & 1 ? 0x40 : 0))); }
static void d_bitplanes() {
	for (int cs = 0; cs < 3; cs++) for (int fm = 0; fm < (cs == AGA ? 4 : 1); fm++) {
		power(0, cs, 0, 0);
		cpu_load = 10;
		poke(DMACON, 0x83E0); poke(FMODE, fm | rnd(4) << 2);
		pokel(BLTDPTH, 0x100000);
		for (int res = 0; res < 3; res++) for (int k = 0; k < 9 + 16; k++) {
			const int bpu = k < 9 ? k : maxplane(res, fm), d = k < 9 ? 0 : k - 9;
			poke(BPLCON0, (bpu & 7) << 12 | (bpu & 8) << 1 | (res == 1) << 15 | (res == 2) << 6);
			poke(DDFSTRT, ddf[d][0]); poke(DDFSTOP, ddf[d][1]); poke(BPL1MOD, in(-20, 20) * 2 & 0xFFFF); poke(BPL2MOD, in(-20, 20) * 2 & 0xFFFF);
			bpl_ptrs(k);
			poke(DIWSTRT, 0x4081); poke(DIWSTOP, 0x43C1 | (k & 1) << 15); if (k & 2) poke(DIWHIGH, 0x2000 | (k & 4) << 6);
			to_line(0x3F);
			if (k == 20) { poke(BLTCON0, 0x1FF); poke(BLTCON1, 0); poke(BLTSIZE, 60 << 6 | 30); }
			lines(k & 8 ? 3 : 5);
		}
		if (cs) { // outside the hard limits, over the disk, audio, refresh and sprite slots
			poke(BEAMCON0, 0x4020); poke(DDFSTRT, 0x04); poke(DDFSTOP, 0xDC); poke(BPLCON0, cs == AGA ? 0x0010 : 0x7000); aud_p = 100; dsk_p = 100; dskw_p = 50; to_line(0x3F); lines(6);
			poke(BPLCON0, cs == AGA ? 0x8010 : 0xC000); lines(4); poke(BEAMCON0, 0x20);
		}
		if (cs == AGA) for (int l = 0; l < 2; l++) { poke(FMODE, 0x4000 | fm); poke(DIWSTRT, 0x4081 + l * 0x100); poke(BPLCON0, 0x4000); poke(DDFSTRT, 0x38); poke(DDFSTOP, 0xD0); to_line(0x40); lines(4); }
		// changes in the middle of a line, by the Copper
		Cop a(0x8000);
		static const int v[][2] = {{BPLCON0, 0x6000}, {DDFSTOP, 0x80}, {BPLCON0, 0xC000}, {DMACON, 0x100}, {DMACON, 0x8100}, {BPL1MOD, 0x20}, {FMODE, 1}, {DDFSTRT, 0x90}, {DIWSTRT, 0x4481}, {DIWSTOP, 0x45C1},
			{BPLCON0, 0x0050}, {FMODE, 3}, {DDFSTOP, 0xD0}, {DDFSTRT, 0x38}, {DIWSTRT, 0x4981}, {DIWSTOP, 0xF0C1}, {BPL2MOD, 0xFFF0}, {FMODE, 0}, {BPLCON0, 0x2000}};
		for (int i = 0; i < 57; i++) { a.wait(0x40 + i / 2, i & 1 ? 0xA0 + (i & 7) * 2 : 0x36 + (i & 15) * 2); a.move(v[i % 19][0], v[i % 19][1]); }
		a.end();
		pokel(COP1LCH, 0x8000); poke(COPJMP1, 0); poke(DIWSTOP, 0xF0C1); poke(DIWSTRT, 0x4081); poke(DMACON, 0x8080); to_line(0x3F); lines(32);
	}
}
static void d_sprites() {
	static const int stepn[] = {1, 2, 2, 4};
	for (int cs = 0; cs < 3; cs++) for (int n = 0; n < 2; n++) for (int fm = 0; fm < (cs == AGA ? 8 : 1); fm++) {
		power(n, cs, 0, 0);
		const int v0 = n ? 21 : 26, step = cs == AGA ? stepn[fm & 3] : 1;
		if (cs == AGA) poke(FMODE, (fm & 3) << 2 | (fm & 4) << 13);
		for (int s = 0; s < 8; s++) {                        // two images below each other, then the end; across 64 KB and 2 MB
			const u32 at = edge(s + fm);
			u32 p = at >> 1;
			int v = v0 + s % 3 + (s == 6 ? -3 : 0); const int h = in(2, 6);
			for (int im = 0; im < 3; im++) {
				mem[p & 0xFFFFF] = im < 2 ? (v & 255) << 8 | (int)rnd(256) : 0; mem[p + step & 0xFFFFF] = im < 2 ? (v + h & 255) << 8 | (cs && im && s == 5 ? 0x60 : 0) : 0;
				p += 2 * step * (h + 1); v += h + 1 + (s & 1);
			}
			pokel(SPR0PTH + 4 * s, high() | at);
		}
		poke(DMACON, 0x8220); cpu_load = 10;
		if (fm == 1 || cs == ECS) { poke(DMACON, 0x8100); poke(BPLCON0, 0x4000); poke(DDFSTRT, 0x18); poke(DDFSTOP, 0xD8); poke(DIWSTRT, v0 + 3 << 8 | 0x81); poke(DIWSTOP, 0x30C1); }
		beam(v0 - 3, 0); lines(3);
		if (cs == ECS) { poke(DMACON, 0x8240); poke(BLTCON0, 0x1FF); poke(BLTCON1, 0); poke(BLTSIZE, 40 << 6 | 30); }
		lines(8); poke(DMACON, 0x20); lines(1); poke(DMACON, 0x8020);
		for (int s = 0; s < 8; s++) { poke(SPR0POS + 8 * s, (v0 + 14) << 8 | s * 0x90); poke(SPR0POS + 2 + 8 * s, (v0 + 16) << 8 | (cs && s == 3 ? 6 : 0)); }
		lines(8); beam(256 + 20, 0); poke(SPR0POS, 0x1640); poke(SPR0POS + 2, 0x1906); lines(8);
	}
}
static void d_io() {                                   // disk, audio, refresh, with bitplanes, sprites and the blitter beside them
	for (int fs = 0; fs < 2; fs++) for (int k = 0; k < 8; k++) {
		power(0, k % 3, 0, fs);
		for (int c = 0; c < 4; c++) pokel(AUD0LCH + 16 * c, high() | edge(k + c));
		pokel(DSKPTH, high() | edge(k));
		poke(DMACON, 0x87FF); poke(BLTCON0, 0x100 | k); poke(BLTCON1, 0); pokel(BLTDPTH, 0x90000); poke(BLTSIZE, 100 << 6 | 30);
		if (k & 1) { poke(BPLCON0, 0x4000); poke(DDFSTRT, 0x18); poke(DDFSTOP, 0xD8); poke(DIWSTRT, 0x5081); poke(DIWSTOP, 0xF0C1); beam(0x50, 0); }
		aud_p = 100; audr_p = 100; dsk_p = 100; dskw_p = k & 2 ? 100 : 0; lines(2);
		audr_p = 0; lines(8); aud_p = 60; audr_p = 20; dsk_p = 60; dskw_p = 50; lines(8);
		pokel(DSKPTH, r64()); lines(3);
	}
}
static void d_pointers() {                             // every configuration, every pointer bit in every engine
	for (int c = 0; c < 24; c++) {
		const int cs = c / 4 % 3;
		power(c / 12, cs, c >> 1 & 1, c & 1);
		aud_p = 100; dsk_p = 100; poke(DMACON, 0x87FF);
		poke(BPLCON0, 0x6000 | (cs == ECS) << 2); poke(DDFSTRT, 0x30); poke(DDFSTOP, 0x60); poke(DIWSTOP, 0xF0C1);
		for (int b = 0; b < 5; b++) {
			const u32 p = 0x10000 << (b + c) % 5 | 0x10 << b | high();
			const int v = c / 12 ? 20 : 25;
			poke(DIWSTRT, v << 8 | 0x81); beam(v - 2, 0);
			if (cs == AGA) { poke(BPLCON0, b & 1 ? 0x8010 : 0x0010); poke(FMODE, 3); }
			for (int i = 0; i < 8; i++) { pokel(BPL1PTH + 4 * i, p + 0x20 * i); pokel(SPR0PTH + 4 * i, p + 0x400 + 0x20 * i); }
			for (int i = 0; i < 4; i++) pokel(AUD0LCH + 16 * i, p + 0x800 + 0x100 * i);
			audr_p = 100; pokel(DSKPTH, p + 0x1000); pokel(BLTAPTH, p); pokel(BLTBPTH, p + 8); pokel(BLTCPTH, p + 16); pokel(BLTDPTH, p + 24); poke(BLTCON0, 0xFE2); poke(BLTSIZE, 4 << 6 | 4);
			pokel(COP2LCH, p + 0x2000); poke(COPJMP2, 0);
			lines(1); audr_p = 0; lines(4);
		}
	}
	power(0, AGA, 0, 0);                                 // every register by the CPU
	for (int r : wregs) if (r != BEAMCON0) { poke(r, r * 0x357 & 0x7F7F); run(6); }
	poke(BEAMCON0, 0x20); poke(DMACON, 0x7FFF);
	for (int set : {0x8000, 0}) for (int b = 0; b < 15; b++) { poke(DMACON, set | 1 << b); peek(DMACONR); }
	poke(DMACON, 0x83E0); lines(8);
}

// ---- random tests --------------------------------------------------------------------------------------------------------------------------------
static u32 lists[6];
static int rreg() {
	static const int often[] = {DMACON, BPLCON0, DDFSTRT, DDFSTOP, DIWSTRT, DIWSTOP, FMODE, BLTSIZE, COPJMP2, DIWHIGH, BPL1MOD, BLTCON1};
	return pct(30) ? pick(often) : wregs[rnd(wregs.size())];
}
static int rval(int r) {                                // mostly a value a program would write, sometimes any
	const int v = t->t_vpos, x = rnd(65536);
	switch (r) {
		case BEAMCON0: return pct(85) ? 0x20 : pct(50) ? 0 : x & (pct(90) ? ~0x40 : ~0);
		case BPLCON0: return (rnd(9) & 7) << 12 | (pct(30) ? 0x8000 : 0) | (pct(15) ? 0x40 : 0) | (pct(20) ? 0x10 : 0) | (pct(10) ? 4 : 0) | (pct(1) ? 2 : 0);
		case VPOSW: return (x & 0x8000) | (pct(97) ? v >> 8 & 1 : x & 7);
		case VHPOSW: return pct(70) ? (v & 255) << 8 | (int)rnd(0xE3) : x;
		case DMACON: return pct(80) ? 0x8200 | (0x7FF & x) : pct(95) ? 1 << rnd(9) : x & 0x7FFF;
		case BLTSIZE: return pct(90) ? in(1, 20) << 6 | in(1, 20) : x;
		case BLTSIZH: case BLTSIZV: return pct(95) ? in(1, 30) : x;
		case COPCON: return pct(70) ? 2 : x;
	}
	if (pct(15)) return x;
	switch (r) {
		case HTOTAL: return in(0x60, 0xE8); case VTOTAL: return in(30, 320); case HSSTOP: case HBSTOP: case HSSTRT: case HBSTRT: case HCENTER: return rnd(0xE3);
		case VSSTOP: case VSSTRT: case VBSTRT: case VBSTOP: return pct(50) ? in(0, 30) : v + in(0, 5);
		case FMODE: return rnd(16) | (pct(20) ? 0x4000 : 0) | (pct(20) ? 0x8000 : 0);
		case DDFSTRT: return in(0x18, 0x60); case DDFSTOP: return in(0x40, 0xDC);
		case DIWSTRT: return (v + in(0, 8) & 255) << 8 | 0x81; case DIWSTOP: return (v + in(2, 60) & 255) << 8 | 0xC1;
		case DIWHIGH: return (v >> 8 & 1) * 0x101; case BPL1MOD: case BPL2MOD: case BLTAMOD: case BLTBMOD: case BLTCMOD: case BLTDMOD: return in(-60, 60) * 2 & 0xFFFF;
		case COP1LCH: case COP2LCH: return lists[rnd(6)] >> 16; case COP1LCL: case COP2LCL: return lists[rnd(6)] & 0xFFFF;
	}
	if (r >= SPR0POS && r < 0x180) return (v + in(0, 12) & 255) << 8 | (r & 2 ? (pct(20) ? rnd(256) : 0) : rnd(256));
	return x;
}
static void rlist(u32 at) {
	Cop c(at); const int n = in(20, 200); int v = rnd(240), h = 0;
	for (int i = 0; i < n; i++) {
		const int k = rnd(100);
		if (k < 65) { int r = rreg(); if (r == COPJMP1 && pct(80)) r = BPL1MOD; c.move(r, rval(r)); }
		else if (k < 90) { h += in(4, 0x80); if (h > 0xE2) { h -= 0xE2; v++; } c.wait(v, h, pct(85) ? 0xFFFE : pct(50) ? 0x7FFE : (int)rnd(65536) & ~1); }
		else if (k < 97) c.skip(v, h + in(-20, 40), pct(85) ? 0xFFFE : (int)rnd(65536));
		else c.move(rnd(256) * 2, rnd(65536));
	}
	if (pct(80)) c.end(); else c.move(COPJMP2, 0);
}
static void random_test() {
	const u64 slots = in(30000, 200000);
	static const int reads[] = {DMACONR, VPOSR, VHPOSR, VHPOSR}, places[] = {23, 18, 310, 260, 0x2B, 255, 100};
	power(rnd(2), pct(60) ? AGA : rnd(2), pct(15), rnd(2));
	fill_mem();
	for (int i = 0; i < 6; i++) lists[i] = pct(20) ? edge(rnd(8)) - 0x40 : (u32)(r64() & 0x1FFFFE);
	for (int i = 0; i < 6; i++) rlist(lists[i]);
	beam(in(0, 300), rnd(0xE3));
	for (int r : wregs) if (pct(80)) poke(r, rval(r));
	pokel(COP1LCH, lists[0]); pokel(COP2LCH, lists[1]); poke(DMACON, 0x83E0 | rnd(0x800));
	const u64 end = nclk + 4 * slots;
	while (nclk < end && !failed) {
		run(pct(70) ? in(1, 60) : in(60, 3000));
		const int k = rnd(100);
		if (k < 60) for (int n = in(1, 6); n--;) { const int r = rreg(); poke(r, rval(r)); }
		else if (k < 70) peek(pick(reads));
		else if (k < 76) beam(pick(places), rnd(0xE3));
		else if (k < 80) cpu_load = pct(40) ? 0 : pct(50) ? 100 : rnd(100);
		else if (k < 84) { aud_p = rnd(101); audr_p = rnd(60); dsk_p = pct(50) ? 0 : rnd(101); dskw_p = rnd(101); }
		else if (k < 90) for (int i = 0; i < 8; i++) pokel((pct(50) ? BPL1PTH : SPR0PTH) + 4 * i, pct(30) ? edge(rnd(8)) | high() : (u32)r64());
		else if (k < 93) { rlist(lists[rnd(6)]); pokel(COP2LCH, lists[rnd(6)]); poke(COPJMP2, 0); }
		else if (k < 95) blit(rblit(), false);
		else if (k < 96) { poke(DMACON, 0x7FFF); poke(DMACON, 0x83E0); poke(BPLCON0, 0x3000); poke(BEAMCON0, 0x20); }
		else if (k == 96 && pct(20)) { t->reset = 1; run(5); t->reset = 0; }
	}
}

// ---- main ----------------------------------------------------------------------------------------------------------------------------------------
static long num(const char *name, long def) {
	const string m = ctx->commandArgsPlusMatch((string(name) + "=").c_str());
	return m.empty() ? def : strtol(m.c_str() + strlen(name) + 2, nullptr, 0);
}
int main(int argc, char **argv) {
	ctx = new VerilatedContext; ctx->commandArgs(argc, argv);
	seed = num("seed", 1); chip8m = num("chip8m", 0);
	const long nrandom = num("random", 45), only = num("only", -1);
	const bool show = num("cover", 0);
	make_wregs();
	const auto t0 = std::chrono::steady_clock::now();
	static const struct { const char *n; void (*f)(); } dir[] = {{"frames", d_frames}, {"beam", d_beam}, {"copper", d_copper}, {"blitter", d_blitter}, {"bitplanes", d_bitplanes}, {"sprites", d_sprites},
		{"disk, audio, refresh", d_io}, {"pointers", d_pointers}};
	const int ND = sizeof dir / sizeof *dir;
	printf("agnus_ab: seed %llu, %d directed tests, %ld random tests%s\n", (unsigned long long)seed, ND, nrandom, chip8m ? ", 8 MB option on" : "");
	for (testno = only >= 0 ? only : 0; testno < (only >= 0 ? only + 1 : ND + nrandom) && !failed; testno++) {
		sow(seed, testno);
		const u64 c0 = nclk;
		testname = testno < ND ? dir[testno].n : "random";
		if (testno < ND) { fill_mem(); dir[testno].f(); printf("  %-22s %9llu clocks\n", dir[testno].n, (unsigned long long)(nclk - c0)); fflush(stdout); }
		else random_test();
	}
	// coverage
	int miss = 0, want = 0;
	for (Grp *g : grps) {
		int have = 0, need = 0;
		for (size_t i = 0; i < g->n.size(); i++) {
			if (g->need(i)) { need++; if (g->n[i]) have++; else if (only < 0 && !failed) printf("  NOT REACHED: %s: %s\n", g->name, g->label(i).c_str()); }
			if (show && g->n[i]) printf("  %-40s %-50s %9u%s\n", g->name, g->label(i).c_str(), g->n[i], g->need(i) ? "" : "  (extra)");
		}
		if (!failed && only < 0) printf("  %-42s %3d of %3d\n", g->name, have, need);
		miss += need - have; want += need;
	}
	const double s = std::chrono::duration<double>(std::chrono::steady_clock::now() - t0).count();
	printf("%llu clocks of clk_28 (%.0f frames), %.0f s, %.2f MHz\n", (unsigned long long)nclk, nclk / 568408.0, s, nclk / s / 1e6);
#if VM_COVERAGE
	ctx->coveragep()->write("coverage.dat");
#endif
	if (failed) { printf("AGNUS_AB FAIL: a difference\n"); return 1; }
	if (only < 0 && miss) { printf("AGNUS_AB FAIL: no difference, but %d of %d coverage points not reached\n", miss, want); return 2; }
	printf("AGNUS_AB PASS: no difference%s\n", only < 0 ? S(", all %d coverage points reached", want).c_str() : "");
	return 0;
}
