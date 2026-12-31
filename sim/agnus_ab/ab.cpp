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
static bool s09 = true;                               // +s09=0: FMODE bit 4 never set without one of bits 13 to 5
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
	"fill carry in 1 at a line's start", "line, one dot, dot left out", "line, texture 0 and 1", "ends with D off", "blit with DMA off part of the time", "slot lost to a higher engine",
	"BLTSIZH 0 = 2048 words", "BLTSIZV 0 = 32768 lines", "line of 1024 dots", "BZERO, fill carry in over an empty source"};
static const std::vector<const char *> beam_n = {"end of a long frame", "end of a short frame", "interlace: LOF toggles", "NTSC long line", "end of line, VARBEAMEN", "end of frame, VARBEAMEN",
	"ERSY holds the counter", "VBL interrupt, line 0", "VBL interrupt, line 1 (A1000)", "BEAMCON0 DUAL (RTG)", "PAL", "NTSC", "hpos wraps past its end", "vpos over 255", "vpos over 511",
	"DIW opens", "DIW closed by its stop", "DIW closed by the frame", "DDF closed by $D8", "fetch outside $18-$D8 (harddis)", "DMA off in a fetch", "BSCAN2, odd line", "BSCAN2, even line",
	"SSCAN2 leaves a line out", "sprite pointers read in the last blank line", "DMA switched while a window is open"};
static const std::vector<const char *> in_n = {"address of a register without an access", "disk request comes between its slots", "disk request goes between its slots", "disk direction changes between its slots",
	"VPOSR while it does not show line 256 yet", "VPOSR while it does not show line 0 yet"};
static const std::vector<const char *> rst_n = {"FMODE", "BLTCON0", "BLTCON1", "BEAMCON0", "ERSY", "LACE", "danger bit", "DMACON", "short frame", "blit running", "Copper running", "planes on"};
static Grp *G_cfg = grp("configuration", 24, [](int i) { return S("%s %s%s%s", i / 12 ? "NTSC" : "PAL", chipn[i / 4 % 3], i & 2 ? " A1000" : "", i & 1 ? " fast floppy" : ""); });
static Grp *G_wcpu = grp("register written by the CPU", 256, [](int i) { return S("$%03x", 2 * i); });
static Grp *G_wcop = grp("register written by the Copper", 256, [](int i) { return S("$%03x", 2 * i); }, [](int i) { return i != 0x08C / 2 && i != 255; });      // these two are the Copper's own fetches
static Grp *G_rcpu = grp("register read by the CPU", 256, [](int i) { return S("$%03x", 2 * i); });
static Grp *G_byte = grp("byte written by the CPU", 512, [](int i) { return S("$%03x %s", i & ~1, i & 1 ? "low" : "high"); }, [](int i) { return is_wreg[i & ~1]; });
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
static Grp *G_in = grp("CPU, disk", in_n.size(), [](int i) { return string(in_n[i]); });
static Grp *G_rst = grp("reset while set", rst_n.size(), [](int i) { return string(rst_n[i]); });
static const std::vector<const char *> g03_n = {"D1: more than 4 planes in hires (or shres, FMODE 1 and 2)", "D1: more than 2 planes in shres",
	"D4: BLTCON1 changed since BLTBDAT was written", "D4: LINE set and no line drawn since then",
	"D5: DDFSTRT = DDFSTOP", "D6: DDFSTRT while a stopped fetch still runs"};
static Grp *G_g03 = grp("place where a repair of G03 counts", g03_n.size(), [](int i) { return string(g03_n[i]); });
static const std::vector<const char *> s09_n = {"$200-$2FE", "$300-$3FE", "$400-$4FE", "$500-$5FE", "$600-$6FE", "$700-$7FE", "$800 and above: nowhere", "a word of 16 bits", "32 bits, high word", "32 bits, low word",
	"32 bits below $200", "$1FE and $200 in one", "$7FE and $800 in one", "$7FFE: the carry", "left out by SKIP, 16 bits", "left out by SKIP, third word", "third word delayed by bitplanes", "slot $E1 before a third word",
	"the CPU clears the bit before the third word", "COPJMP before the third word", "a new frame before the third word", "reset before the third word", "FMODE bit 4 with bits 13 to 5: does not count",
	"FMODE bit 4 on OCS", "FMODE bit 4 on ECS", "a stop by a MOVE of 32 bits", "without the danger bit", "the blitter writes in the chipset's cycle before", "the CPU reads in the cycle before", "the CPU reads in its next cycle",
	"the CPU writes in the cycle before", "the CPU writes in its next cycle", "the blitter reads or writes in the chipset's cycle after"};
static Grp *G_s09 = grp("Copper with FMODE bit 4 (S09)", s09_n.size(), [](int i) { return string(s09_n[i]); }, [](int) { return s09 && !(getenv("EAGA") && *getenv("EAGA") == '0'); });
static Grp *G_vcop = grp("line with a Copper slot", 313, [](int i) { return S("%d", i); });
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
static u64 nclk = 0, g03_first = 0;                   // g03_first: the first clock in this test at which a repair of G03 makes a difference
static bool cck = false, failed = false, chip8m = false;
static u64 seed = 1; static string testname; static int testno = 0;
static struct Acc { bool on, wr, reg, granted; int a; u16 d; int lane; } acc;     // lane: 3 a word, 2 the high byte, 1 the low byte
static u16 rdata;                                     // what the last register read returned
static int cpu_load = 0, aud_p = 0, audr_p = 0, dsk_p = 0, dskw_p = 0;    // percent: chip RAM accesses of the CPU, audio and disk requests
static int gap = 0;
static u32 hiu = 0, hid = 0;                          // over all machines: pointers seen to cross a 2 MB border by stepping
static const u32 HID = 0x3C01FE0;                     // the blitter's four and the bitplanes' eight
static bool aen = false;                              // the CPU's address is a register's; stays after the access, as the address does (gary.v, sel_reg)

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
	if (g03_first) printf("  a repair of G03 counts in this test since clock %llu, %llu before\n", (unsigned long long)g03_first, (unsigned long long)(nclk - g03_first));
	else printf("  no repair of G03 counts in this test before this\n");
}

static struct { bool lof, diw, eof, third; int hp, cop, bpu, tex, dsk, far, who, who2, sof; } q;     // far: a bit for each cycle ago; sof: cycles since      // the cycle before
static void cover() {                                  // once in a 7 MHz cycle, before its last edge
	const int hp = t->t_hpos, req = t->t_req, ack = t->t_ack, ra = t->reg_address_out * 2, fm = t->t_fmode, c0 = t->t_bltcon0, c1 = t->t_bltcon1, bc = t->t_beamcon0;
	const int res = t->t_res & 2 ? 2 : t->t_res & 1, vp = t->t_vpos;
	const bool cpu_w = t->aen && (t->hwr || t->lwr) && !t->dbr, cop_w = (ack & 32) && ra != 0x08C && ra != 0x1FE;
	if (cpu_w) { HIT(G_wcpu, ra >> 1); if (t->hwr != t->lwr) HIT(G_byte, ra | (int)t->lwr); }
	if (cop_w) HIT(G_wcop, ra >> 1);
	if (t->aen && t->rd && !t->dbr) {
		HIT(G_rcpu, ra >> 1);
		if (ra == VPOSR && hp == 4 && !(vp & 255) && vp < 257) HIT(G_in, vp ? 4 : 5);
	}
	if (t->aen && !t->rd && !t->hwr && !t->lwr) HIT(G_in, 0);
	const int dsk = t->disk_dmal | t->disk_dmas << 1;
	if (hp > 9 && hp < 30) { if ((dsk ^ q.dsk) & 1) HIT(G_in, dsk & 1 ? 1 : 2); if ((dsk ^ q.dsk) & 2) HIT(G_in, 3); }
	q.dsk = dsk;
	if ((ack & 32) && vp < 313) HIT(G_vcop, vp);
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
		if (!line && (c1 & 0x18) && (c1 & 4) && t->t_bltzero) HIT(G_blt, 20);
		if (t->t_width > 64) HIT(G_blt, 2);
	}
	if (t->t_width == 1 && st == 9) HIT(G_blt, 4);
	if (cpu_w || cop_w) {
		const int d = t->data_in;
		if (ra == BLTSIZE && !(d & 63)) HIT(G_blt, 0);
		if (ra == BLTSIZE && !(d >> 6)) { HIT(G_blt, 1); if (line) HIT(G_blt, 19); }
		if (ra == BLTSIZH && !(d & 0x7FF)) HIT(G_blt, 17);
		if (ra == BLTSIZV && !(d & 0x7FFF)) HIT(G_blt, 18);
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
	// S09.  who: what this cycle is: 1 the blitter writes, 2 it reads, 3 the CPU reads, 4 it writes
	const int who = (ack & 64) ? (t->dbwe ? 1 : 2) : t->aen && !t->dbr ? (t->rd ? 3 : t->hwr || t->lwr ? 4 : 0) : 0, to = t->t_to;
	const bool far = t->t_write && t->t_far;
	if (far) {
		HIT(G_s09, to >= 0x800 ? 6 : (to >> 8) - 2); HIT(G_s09, t->t_third ? 9 : ir & 0x8000 ? 8 : 7);
		if (t->t_third && to == 0x200) HIT(G_s09, 11);
		if (t->t_third && to == 0x800) HIT(G_s09, 12);
		if (t->t_third && to == 0x8000) HIT(G_s09, 13);
		if (!t->t_cdang && (to & 0x1FE) < 0x40) HIT(G_s09, 26);
		if (q.who2 == 1) HIT(G_s09, 27);
		if (q.who == 3) HIT(G_s09, 28);
		if (q.who == 4) HIT(G_s09, 30);
	}
	if (q.far & 4) { if (who == 3) HIT(G_s09, 29); if (who == 4) HIT(G_s09, 31); }
	if ((q.far & 2) && (who == 1 || who == 2)) HIT(G_s09, 32);
	if (t->t_write && t->t_third && to < 0x200) HIT(G_s09, 10);
	if (t->t_saga && cs == 5 && (ack & 32) && t->t_copen && !(ir & 1) && t->t_skip) HIT(G_s09, 14);
	if (t->t_third && t->t_left) HIT(G_s09, 15);
	if (t->t_third && (req & 32) && (ack & 8)) HIT(G_s09, 16);
	if (t->t_third && t->t_busblk) HIT(G_s09, 17);
	if (t->t_third && !t->t_saga) HIT(G_s09, 18);
	if (q.third && cs == 0) HIT(G_s09, q.sof < 8 ? 20 : 19);
	if (cs == 5 && q.cop != 5 && !(ir & 1) && t->t_saga && (ir & 0x8000) && t->t_illegal) HIT(G_s09, 25);
	if ((cpu_w || cop_w) && ra == FMODE && (t->data_in & 0x10)) { if ((t->data_in & 0x3FE0) && t->aga) HIT(G_s09, 22); else if (!t->aga && !(t->data_in & 0x3FE0)) HIT(G_s09, t->ecs ? 24 : 23); }
	q.far = q.far << 1 | far; q.who2 = q.who; q.who = who; q.third = t->t_third; q.sof = t->sof ? 0 : q.sof + 1;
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
		if (!s09 && t->reg_address_out * 2 == FMODE && (t->data_in & 0x3FF0) == 0x10) t->data_in |= 0x20;
		t->eval();
		if (t->dbwe) mem[t->address_out] = t->reg_address_out * 2 == DSKDATR ? (u16)r64() : t->data_out;
		if (t->rd && t->aen) rdata = t->data_out;
		if (!t->reset) cover();
	}
	if (t->g03_hit && !g03_first) g03_first = nclk;
	if (ph == 3 && t->g03_hit) for (size_t i = 0; i < g03_n.size(); i++) if (t->g03_hit >> i & 1) HIT(G_g03, i);
	if (t->bad) report();
	hiu |= t->hi_up; hid |= t->hi_down;
	t->clk = 1; t->eval();
	nclk++;
	if (ph != 3) t->data_in = (u16)(nclk * 0x9E37);     // the RAM's answer comes only at the end of the cycle
}
static void slot() {                                   // one 7 MHz cycle; odd ones (cck high) are the chipset's, the CPU has the even ones (minimig_m68k_bridge.v, turbo 0)
	t->cck = cck;
	t->rd = t->hwr = t->lwr = 0;
	if (!cck) {
		if (acc.on && acc.granted) { t->rd = !acc.wr; t->hwr = acc.wr && (acc.lane & 2); t->lwr = acc.wr && (acc.lane & 1); }
		t->bls = acc.on && !acc.granted;
	} else {
		if (gap) gap--;
		else if (!acc.on && cpu_load && pct(cpu_load)) acc = {true, pct(40), false, false, (int)rnd(512), (u16)r64(), 3};
		t->bls = acc.on;
	}
	if (acc.on) { aen = acc.reg; t->address_in = acc.a >> 1 & 255; }
	t->aen = aen;
	if (dsk_p && !rnd(48)) { t->disk_dmal = pct(dsk_p); t->disk_dmas = pct(dskw_p); }      // these follow the disk FIFO at once (paula_floppy.v)
	if (t->strhor_paula) {                               // Paula settles the audio requests once a line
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
static void access(int a, bool wr, u16 d, int lane) {
	for (int i = 0; acc.on && i < 20000 && !failed; i++) slot();
	acc = {true, wr, true, false, a, d, lane};
	for (int i = 0; acc.on && i < 20000 && !failed; i++) slot();
	acc.on = false;                                      // behind a nasty blit that never ends the CPU gives up
}
static void poke(int a, int d, int lane = 3) { access(a, true, d, lane); }
static int peek(int a) { access(a, false, 0, 3); return rdata; }
static void pokel(int a, u32 d) { poke(a, d >> 16); poke(a + 2, d & 0xFFFF); }
static void lines(int n) {
	for (int i = 0; n > 0 && i < 200000 && !failed; i++) { const bool s = t->sol; slot(); if (t->sol && !s) n--; }
}
static void beam(int v, int cc) { poke(VPOSW, (t->t_lof ? 0x8000 : 0) | v >> 8); poke(VHPOSW, (v & 255) << 8 | cc); }
static void to_line(int v) { beam(v - 1, 0xD0); lines(1); }   // the start of line v, by moving the beam

static void reset(int n) {                             // the CPU's RESET, in the middle of work; most registers of Agnus keep their value
	const bool set[] = {t->t_fmode != 0, t->t_bltcon0 != 0, t->t_bltcon1 != 0, t->t_beamcon0 != (t->ntsc ? 0 : 0x20), (bool)t->t_ersy, (bool)t->t_lace, (bool)t->t_cdang, t->t_dmacon != 0,
		!t->t_lof, (bool)t->t_bltbusy, t->t_copen && t->t_copstate, t->t_ddfrun && (t->t_ack & 8)};
	for (int i = 0; i < 12; i++) if (set[i]) HIT(G_rst, i);
	if (t->t_third) HIT(G_s09, 21);
	acc.on = false; t->reset = 1; run(n); t->reset = 0;
}

enum { OCS, ECS, AGA };
static void power(int ntsc, int cs, int a1k, int fs) {      // a new machine: nothing left from the test before, so each test can be run alone
	if (t) t->final();
#if !VM_COVERAGE                                      // the coverage counters live in the model, and are written at the end
	delete t;
#endif
	t = new Vab(ctx);
	cck = aen = false; acc = {}; cpu_load = aud_p = audr_p = dsk_p = dskw_p = gap = 0; q = {};
	t->ntsc = ntsc; t->ecs = cs >= ECS; t->aga = cs == AGA; t->a1k = a1k; t->floppy_speed = fs; t->chip8m = chip8m;
	t->eval(); if (t->bad_width) { printf("AGNUS_AB FAIL: the new address_out is not [22:1] with G02=1, or not [20:1] without\n"); exit(3); }
	t->reset = 1; run(20); t->reset = 0;
	HIT(G_cfg, ntsc * 12 + cs * 4 + a1k * 2 + fs);
}

// ---- Copper lists --------------------------------------------------------------------------------------------------------------------------------
struct Cop {
	u32 a; explicit Cop(u32 a) : a(a >> 1) {}
	void w(int x) { mem[a++ & 0xFFFFF] = x; }
	bool junk = true;                                    // bits 15 to 9 of a MOVE's first word count only with FMODE bit 4
	void move(int r, int d) { w(r | (junk ? (int)(a * 0x9E3779B1u >> 16) & 0xFE00 : 0)); w(d); }
	void move32(int r, u32 d) { w(r | 0x8000); w(d >> 16); w(d & 0xFFFF); }     // S09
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
	power(0, AGA, 0, 0);                                 // a whole frame in which the Copper never waits
	Cop a(0x4000); for (int i = 0; i < 60; i++) a.move(i & 1 ? BPL1MOD : BPL2MOD, i); a.move(COPJMP2, 0);
	pokel(COP1LCH, 0x4000); pokel(COP2LCH, 0x4000); poke(DMACON, 0x83A0); poke(BPLCON0, 0x1000); poke(DIWSTRT, 0x2C81); poke(DIWSTOP, 0x2CC1); poke(DDFSTRT, 0x38); poke(DDFSTOP, 0xD0);
	poke(COPJMP1, 0); lines(314);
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
		poke(HTOTAL, 40); poke(HSSTRT, 5); poke(HSSTOP, 9);
		poke(DIWSTRT, 0xE881); poke(DIWSTOP, 0x10C1); poke(DIWHIGH, 3); poke(DDFSTRT, 0x18); poke(DDFSTOP, 0x18); poke(BPLCON0, 0x1000); poke(DMACON, 0x8300);      // lines 1000 to 16: open in 1040
		lines(2100);
	}
	for (int n = 0; n < 2; n++) {
		power(n, ECS, 0, 0); poke(VSSTRT, 1); poke(VSSTOP, 3);
		for (int b = 0; b < 16; b++) { poke(BEAMCON0, 1 << b); beam(261, 0); lines(4); poke(VTOTAL, 100 + b); beam(1, 0); lines(8); peek(VPOSR); }
		poke(HTOTAL, 0xE2); poke(VTOTAL, 120); poke(BEAMCON0, 0x40); poke(VTOTAL, 60); poke(BEAMCON0, 0x80); beam(1, 0); lines(125);     // DUAL holds VTOTAL
		poke(BEAMCON0, n ? 0 : 0x20);
		poke(BPLCON0, 2); lines(1); run(600); peek(VHPOSR); poke(VHPOSW, 0x1005); lines(1); run(300); poke(BPLCON0, 0); lines(2);  // ERSY holds
		beam(40, 0xF0); lines(2);                            // past the end of the line: the counter wraps
		beam(600, 0x10); lines(3);
	}
	for (int ht : {226, 113, 111}) {                     // the Copper moves the beam in each of its slots around the end of a line
		power(0, AGA, 0, 0); poke(COPCON, 2); poke(DMACON, 0x8280);
		if (ht != 226) { poke(HTOTAL, ht); poke(VTOTAL, 311); poke(BEAMCON0, 0xA0); }
		for (int r : {VHPOSW, VPOSW}) for (int k = 0; k < 16; k++) {
			Cop c(0x4000); c.wait(0x50, ht == 226 ? 0xC8 : 0x50); for (int i = 0; i < k; i++) c.move(BPL1MOD, i); c.move(r, r == VPOSW ? 0x8000 : 0x5020); c.end();
			beam(0x4F, 0x30); pokel(COP1LCH, 0x4000); poke(COPJMP1, 0); lines(3);
		}
	}
}
static void d_vposr() {                                // the beam read around the end of a line, where the readback lags the counter
	power(0, AGA, 0, 0);
	for (int v : {100, 255, 312, 511}) for (int i = 0; i < 16; i++) for (int r : {VPOSR, VHPOSR}) { beam(v, 0xE0); lines(1); run(i); peek(r); }
	poke(VPOSW, 0);                                      // a short frame: line 0 follows 311
	for (int v : {255, 311}) for (int i = 0; i < 24; i++) { beam(v, 0xE0); run(i); peek(VPOSR); }
}
static void d_access() {                               // every register address by the CPU: words, bytes and reads.  A read is a write of $FFFF to Agnus's registers, and starts what they start
	for (int cs : {AGA, ECS}) for (int k = 0; k < 4; k++) {
		power(0, cs, 0, 0); poke(DMACON, 0x83E0);
		for (int a = 0; a < 0x200; a += 2) {
			if (k) poke(a, a == COPCON ? 2 : (int)rnd(65536), k); else peek(a);
			run(10);
			if (a == BLTSIZE || a == BLTSIZH || a == VPOSW || a == VHPOSW || a == BPLCON0 || a == BEAMCON0) { run(300); reset(8); poke(DMACON, 0x83E0); }
		}
		peek(DMACONR); peek(VPOSR); lines(4);
	}
	power(0, AGA, 0, 0);                                 // what a program does with them: BLTCON0L and DMACON by bytes, the Copper started by a read
	Cop a(0x4000); a.move(BPL1MOD, 2); a.end(); pokel(COP1LCH, 0x4000); pokel(COP2LCH, 0x4000);
	poke(DMACON, 0x8280, 2); poke(DMACON, 0x8240, 1); peek(COPJMP1); lines(1); peek(COPJMP2); lines(1);
	poke(BLTCON0, 0x0F00); poke(BLTCON1, 0); poke(BLTCON0L, 0xF0F0, 1); poke(BLTSIZE, 0x83); lines(2);
	poke(DMACON, 0x4040, 2); poke(BLTSIZE, 0x83); lines(1); peek(DMACONR);
}
static void d_reset() {                                // everything set, a reset, then programs that count on the values after it
	for (int i = 0; i < 24; i++) {
		const int n = i >> 2 & 1, cs = i % 3 ? AGA : ECS, v0 = n ? 21 : 26;
		power(n, cs, 0, 0);
		for (int p = 0; p < 8; p++) { pokel(SPR0PTH + 4 * p, 0x8000); pokel(BPL1PTH + 4 * p, 0x9000); }
		mem[0x4000] = (v0 + 1) << 8; mem[0x4001] = (v0 + 3) << 8;
		Cop a(0xA000); for (int j = 0; j < 400; j++) a.move(BPL1MOD, j); a.end();
		Cop b(0xB000); b.move(BPL1MOD, 1); b.move(BLTCON0, 0x100); b.move(DSKPTH, 0); b.move(BPL2MOD, 0); b.end();
		for (int r : wregs) if (r > BLTDMOD && (r < BPL1PTH || r > SPR0POS) && r != DMACON && r != BPLCON0 && r != BEAMCON0) poke(r, rnd(65536));
		poke(FMODE, 0xC00F); poke(HTOTAL, 113); poke(VTOTAL, 200); poke(COPCON, 2); poke(DIWSTRT, 0x1E81); poke(DIWSTOP, 0xF0C1); poke(DIWHIGH, 0); poke(DDFSTRT, 0x18); poke(DDFSTOP, 0xD8); poke(VPOSW, 0);
		beam(30, 0); pokel(COP1LCH, 0xA000); poke(COPJMP1, 0); poke(DMACON, 0x83E0); poke(BLTCON0, 0xFFFF); poke(BLTCON1, 0xF01E); poke(BLTSIZE, 100 << 6 | 30);
		poke(BEAMCON0, i & 1 ? 0x1B80 : i & 2 ? 0x20 : 0); poke(BPLCON0, 0x4000 | (i & 2) | (i & 4) | (cs == AGA) << 4);
		if (!(i & 2)) lines(2); run(rnd(1800)); reset(in(1, 60));
		poke(DIWSTRT, v0 << 8 | 0x81); poke(DIWSTOP, 0xF0C1); poke(DDFSTRT, 0x38); poke(DDFSTOP, 0xD0);
		poke(DMACON, 0x83A0); lines(2); peek(VPOSR); peek(VHPOSR);      // neither a Copper start nor planes yet
		if (n) { poke(BEAMCON0, 0x80); to_line(260); lines(4); poke(BEAMCON0, 0); }      // VARBEAMEN with the VTOTAL of the reset
		poke(DMACON, 0x8040); poke(BLTSIZE, 0x83); lines(1);
		pokel(COP1LCH, 0xB000); poke(COPJMP1, 0); poke(BPLCON0, 0x1000); to_line(v0 - 1); lines(6);
		for (int j = 0; j < 2; j++) { to_line(n ? 261 : 311); lines(3); }    // LACE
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
		for (int r = 0; r < 0x1FE; r += 2) if (!is_wreg[r] && r != 0x08C) a.move(r, r * 0x357 & 0x7F7F);      // and those of the other chips
		a.move(DMACON, 0x0100); a.move(BEAMCON0, 0x20); a.move(COPCON, 2); a.movel(COP2LCH, 0x20000); a.move(COPJMP2, 0);
		Cop b(0x20000); b.movel(COP1LCH, 0x30000); b.move(COPJMP1, 0);
		Cop c(0x30000); c.end();
		poke(COPCON, 2); pokel(COP1LCH, 0x10000); poke(COPJMP1, 0); poke(DMACON, 0x8280); lines(9);
		poke(DMACON, 0x8160); aud_p = 100; dsk_p = 100; lines(6);
	}
	power(0, ECS, 0, 0);                                  // a SKIP in the colour clock after a write of BLTSIZE: the blitter is busy at once
	Cop c(0x30000); for (int i = 0; i < 80; i++) { c.skip(0, 0, 0x7FFE); c.move(BPL1MOD, i); } c.end();
	pokel(COP1LCH, 0x30000); poke(BLTCON0, 0x100); poke(DMACON, 0x82C0); beam(0x2E, 0);
	for (int i = 0; i < 16; i++) { poke(COPJMP1, 0); for (int k = 0; k < 8; k++) { run(20 + (i + k) % 11); poke(BLTSIZE, 1 << 6 | 1); } }
}

// S09: FMODE bit 4.  What must come out is the rule in ab.sv; here only the places
static void bpl_ptrs(int k);
static void d_far() {
	const auto start = [](u32 l) { pokel(COP1LCH, l); poke(COPJMP1, 0); };
	const auto quiet = [](int r) { return r != 0x08C && r != 0x08E - 4 && !(r >= COP1LCH && r <= COPJMP2) && r != DMACON && r != COPCON && r != FMODE && r != BEAMCON0 && r != VPOSW && r != VHPOSW && r != BPLCON0; };
	for (int cs = 0; cs < 3; cs++) {                      // each address by 16 and by 32 bits, with and without the danger bit
		power(0, cs, 0, 0); poke(DMACON, 0x8280);
		Cop a(0x4000); a.junk = false; a.move(FMODE, 0x0010);
		for (int r = 0x080; r < 0x7FE; r += 2) if (quiet(r)) a.move(r, r * 0x357 & 0x7F7F);
		for (int r = 0x080; r < 0x7FE; r += 2) if (quiet(r) && quiet(r + 2)) a.move32(r, r * 0x12357);
		for (int r : {0x800, 0xFFE, 0x1000, 0x1180, 0x2088, 0x4096, 0x7800, 0x7FFC}) { a.move(r, 0x1234); if (r != 0x4096 && r != 0x2088) a.move32(r, 0x23456789); }
		for (int r : {0x1FE, 0x7FE, 0x7FFE}) a.move32(r, 0x3456789A);
		a.move(COPCON, 0); for (int r = 0x200; r < 0x300; r += 6) { a.move(r, 0x4567); a.move32(r | 0x400, 0x56789ABC); }
		a.end(); poke(COPCON, 2); start(0x4000); lines(cs == AGA ? 90 : 20);
	}
	power(0, AGA, 0, 0); poke(DMACON, 0x8280);            // left out by SKIP: all three words, whatever is in them; then a WAIT, a MOVE, a stop
	{
		Cop a(0x4000); a.junk = false; a.move(FMODE, 0x10);
		for (int i = 0; i < 24; i++) {
			const int to = i & 1 ? 0x380 : BPL1MOD;
			a.skip(0, 0, i & 2 ? 0x7FFE : 0x00FE); if (i & 4) a.move32(to, i & 8 ? 0x03840180 : 0xFFFF0181); else a.move(to, i);
			if (i & 16) a.wait(0, 0, 0x00FE);
			a.move32(to, 0xABCD0000 + i); a.move(BPL2MOD, i);
		}
		a.skip(0xFF, 0xDE); a.move32(0x388, 0x12345678); a.move32(BLTCON0, 1); a.move(BPL2MOD, 3); a.end();
		for (int cd : {2, 0}) { poke(COPCON, cd); start(0x4000); lines(4); }
		poke(BPLCON0, 0x6000); poke(DDFSTRT, 0x38); poke(DDFSTOP, 0xD0); poke(DIWSTRT, 0x5081); poke(DIWSTOP, 0xF0C1); poke(DMACON, 0x8380);      // ... and has to wait for the third one
		for (int k = 0; k < 8; k++) { beam(0x4F, 0x80); lines(1); run(60 + 8 * k); start(0x4000); lines(5); }
	}
	power(0, AGA, 0, 0); poke(DMACON, 0x8280); poke(FMODE, 0x10);          // the CPU writes COPINS in the middle of a long
	{
		Cop a(0x4000); a.junk = false; for (int i = 0; i < 8; i++) a.move32(0x380, i << 24); a.end();
		for (int k = 0; k < 160; k++) { beam(0x50, 0x80); start(0x4000); run(2 * k); poke(0x08C, k & 1 ? 0x0384 : 0x05FE); lines(1); }
	}
	for (int v = 0; v < 0x4000; v = v < 0x20 ? v + 1 : v * 2) for (int by = 0; by < 2; by++) {      // which FMODE switches it on, by the Copper and by the CPU
		power(0, AGA, 0, 0); poke(DMACON, 0x8280);
		Cop a(0x4000); a.junk = false; if (by) a.move(FMODE, v | (v > 0x1F) << 4); a.move(0x380, 1); a.move32(0x388, 0x01000180); a.move(BPL1MOD, 2); a.end();
		if (!by) poke(FMODE, v | (v > 0x1F) << 4 | (v & 0x10) << 11);
		start(0x4000); lines(1); peek(FMODE); start(0x4000); lines(1);
	}
	for (int what = 0; what < 5; what++) for (int i = 0; i < 40; i++) for (int to : {0x380, 0x1FE, 0x084}) {      // in each cycle of a MOVE of 32 bits: the bit goes off, COPJMP, a new frame, reset, DMA off
		power(0, AGA, 0, 0); poke(DMACON, 0x8280); poke(FMODE, 0x10);
		Cop a(0x4000); a.junk = false; for (int k = 0; k < (what == 2 ? 80 : 6); k++) a.move32(to, 0x00050000 | k); a.move(BPL1MOD, 1); a.end();
		Cop b(0x5000); b.junk = false; b.move(BPL2MOD, 7); b.move32(0x408, 0x01000102); b.move32(0x0E0, 0x00012340); b.end();
		pokel(COP2LCH, 0x5000);
		if (what == 2) { beam(311, 0xE0); run(i); } else beam(0x40, 0x20);      // (the list is still at work when line 312 ends)
		start(0x4000); run(20 + i);
		switch (what) { case 0: poke(FMODE, i & 1 ? 0 : 0x0110); break; case 1: poke(COPJMP2, 0); break; case 3: reset(1 + i % 5); poke(DMACON, 0x8280); start(0x5000); break; case 4: poke(DMACON, 0x80); run(i); poke(DMACON, 0x8080); break; }
		lines(2);
	}
	for (int k = 0; k < 64; k++) for (int r : {0x086, 0x088, 0x08A, 0x08C, 0x08E - 4, 0x1FA, 0x1FC, 0x096, 0x094, 0x02C, 0x02E, 0x07E, 0x080, 0x082, 0x084}) {
		power(k & 1, AGA, 0, 0); poke(DMACON, 0x8280); poke(FMODE, 0x10); poke(COPCON, k & 32 ? 0 : 2);
		Cop a(0x4000); a.junk = false; a.move32(r, r == 0x096 ? 0x02800000 : r == 0x084 || r == 0x080 ? 0x5000 : r == 0x082 ? 0x50000000 : r == 0x086 ? 0x50000000 : 0x00100010); a.move32(0x380, 0x01020304); a.move(BPL1MOD, 1); a.end();
		Cop b(0x5000); b.junk = false; b.move(BPL2MOD, 7); b.move32(0x408, 0x01000102); b.end();
		pokel(COP2LCH, 0x5000); pokel(COP1LCH, 0x4000);
		poke(BPLCON0, k & 2 ? 0x6000 : 0x0010); poke(DDFSTRT, 0x38); poke(DDFSTOP, 0xD0); poke(DIWSTRT, 0x3081); poke(DIWSTOP, 0xF0C1); if (k & 4) poke(DMACON, 0x8100);
		beam(0x50, 0x30); poke(COPJMP1, 0); run(k); if (k & 8) poke(DMACON, 0x8280); lines(1); poke(DMACON, 0x8280); lines(1);
	}
	for (int k = 0; k < 24; k++) {                        // beside bitplanes, sprites, a blit and the CPU
		power(k >> 3 & 1, AGA, 0, 0); cpu_load = k & 1 ? 100 : 30;
		Cop a(0x4000); a.junk = false; a.move(FMODE, 0x10 | (k % 4 == 3 ? 3 : 0));
		for (int i = 0; i < 700; i++) { const int r = pick({0x380, 0x388, 0x400, 0x250, 0x1C0, 0x1EC, 0x7FC}); if (i % 3) a.move32(r, r64()); else a.move(r, i); if (i % 50 == 49) a.wait(0x40 + i / 50, i & 0x7F); }
		a.end();
		poke(BPLCON0, k % 4 == 0 ? 0x0010 : k % 4 == 1 ? 0xC000 : 0x6000); poke(DDFSTRT, 0x38); poke(DDFSTOP, 0xD0); poke(DIWSTRT, 0x3081); poke(DIWSTOP, 0xF0C1); bpl_ptrs(k);
		poke(DMACON, k & 2 ? 0x87E0 : 0x83E0); poke(BLTCON0, 0x09F0 | (k & 4) << 8); poke(BLTCON1, 0); pokel(BLTAPTH, 0x20000); pokel(BLTDPTH, 0x80000); poke(BLTAFWM, 0xFFFF); poke(BLTALWM, 0xFFFF);
		beam(0x3F, 0x20); start(0x4000); poke(BLTSIZE, 200 << 6 | 30);
		for (int i = 0; i < 60; i++) { peek(i & 1 ? VHPOSR : DMACONR); run(rnd(40)); if (i % 8 == 7) poke(BPL1MOD, i); }
		lines(20);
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
	b.sv = 1; b.sh = 0; blit(b); b.sv = 0; b.sh = 1; blit(b);                        // 0 = 2048 words, 32768 lines
	b.sv = 0x4001; b.sh = 65; blit(b, false); lines(3); reset(8); poke(DMACON, 0x8240);      // every bit of the height counts with every width; not to its end
	{ Blit l = rblit(); l.c0 = 0x0BCA; l.c1 = 1; l.fwm = l.lwm = 0xFFFF; l.size = 2; poke(BLTADAT, 0x8000); poke(BLTBDAT, 0xFFFF); blit(l); }     // a line of 1024 dots
	for (int i = 0; i < 1024; i++) mem[0x10000 + i] = 0;
	for (int c1 : {0x0C, 0x14, 0x0E, 0x16}) for (int w = 1; w < 4; w++) {                 // BZERO looks at the filled word, not at the empty source
		Blit z = rblit(); z.c0 = 0x9F0; z.c1 = c1; z.fwm = z.lwm = 0xFFFF; z.p[0] = 0x20000 + 0x100; z.p[3] = 0x40000; z.m[0] = 0; z.size = 2 << 6 | w; blit(z); peek(DMACONR);
		z.c0 = 0x5F0; z.c1 = c1; poke(BLTADAT, 0); z.c0 = 0x1F0; blit(z); peek(DMACONR);
		poke(BLTADAT, 1); blit(z); peek(DMACONR);          // one word, exclusive, carry in: zero after the fill
	}
	for (int c = 0; c < 8; c++) for (int k = 1; k < 16; k++) { Blit m = rblit(); m.c0 |= 0xF00; m.c1 = (m.c1 & 0xF000) | (c & 4) >> 1; m.m[c & 3] = 1 << k; m.size = 3 << 6 | 1; blit(m); }     // each modulo bit alone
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
	for (int i = 0; i < 32; i++) {                        // B from the CPU, shifted when it is written: with the bits of the word before it
		b = rblit(); b.c0 = b.c0 & 0xF000 | 0x1CC; b.c1 = (i & 15) << 12 | (i >> 4) << 1; b.size = 1 << 6 | 2;
		poke(BLTCON1, b.c1); poke(BLTBDAT, rnd(65536)); poke(BLTBDAT, rnd(65536)); blit(b);
	}
}

static const int ddf[][2] = {{0x38, 0xD0}, {0x3C, 0xD4}, {0x30, 0xD8}, {0x18, 0xD8}, {0x28, 0xC8}, {0x38, 0x38}, {0x38, 0x3C}, {0x10, 0xD8}, {0x40, 0x30}, {0xD8, 0xE2}, {0x60, 0xA0},
	{0x3A, 0xCE}, {0x18, 0x18}, {0x34, 0xFF}, {0x08, 0x20}, {0xD0, 0xD8}, {0x20, 0x18},
	{0x2A, 0x1A}, {0x84, 0x7A}, {0x54, 0x48}, {0x60, 0x58}, {0x22, 0x1A}, {0x82, 0x78}, {0xA2, 0x94}};          // from 17 on: at the end of d_bitplanes
static void bpl_ptrs(int k) { for (int p = 0; p < 8; p++) pokel(BPL1PTH + 4 * p, k < 0 ? (u32)r64() : high() | (edge(k + p) - (k & 1 ? 0x40 : 0))); }
static void d_bitplanes() {
	for (int cs = 0; cs < 3; cs++) for (int fm = 0; fm < (cs == AGA ? 4 : 1); fm++) {
		power(0, cs, 0, 0);
		cpu_load = 10;
		poke(DMACON, 0x83E0); poke(FMODE, fm | rnd(4) << 2);
		pokel(BLTDPTH, 0x100000);
		for (int res = 0; res < 3; res++) for (int k = 0; k < 9 + 17; k++) {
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
		if (cs) for (int k = 0; k < 8; k++) {        // DIWHIGH counts only until DIWSTRT or DIWSTOP is written (L5): the window is lines $40 to $C3, not $140 or to $1C3
			poke(BPLCON0, 0x1000); poke(DDFSTRT, 0x38); poke(DDFSTOP, 0xD0); poke(DIWSTRT, 0x4081); poke(DIWSTOP, 0xC3C1); poke(DIWHIGH, k & 4 ? 1 : 0x0100);
			if (k & 1) poke(DIWSTRT, 0x4081); if (k & 2) poke(DIWSTOP, 0xC3C1);
			to_line(0x3F); lines(3); to_line(0xC1); lines(5);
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
	power(0, AGA, 0, 0);                                 // the fetch window's registers written in every cycle around the place where they count
	poke(DMACON, 0x8300); poke(DIWSTRT, 0x3F81); poke(DIWSTOP, 0xF0C1); to_line(0x3F); lines(1);
	static const int w[][3] = {{DDFSTOP, 0x78, 0xC0}, {DDFSTOP, 0x78, 0x40}, {DDFSTRT, 0x30, 0x90}, {DDFSTRT, 0x30, 0x18}, {BPLCON0, 0x34, 0x4000}, {FMODE, 0x34, 1}, {BPL1MOD, 0x7C, 0x22}, {BPL1MOD, 0x84, 0x22}};
	for (auto &x : w) for (int i = 0; i < 24; i++) {
		poke(BPLCON0, 0x1000); poke(FMODE, 0); poke(DDFSTRT, 0x38); poke(DDFSTOP, 0x80); poke(BPL1MOD, 2);
		beam(0x40, x[1]); if (x[1] > 0x40) { beam(0x40, 0x30); while ((t->t_hpos >> 1) < x[1] && !failed) slot(); }
		run(i); poke(x[0], x[2]); lines(2);
	}
	poke(FMODE, 0); to_line(0x3F);                       // a start in or just after the last unit of a stopped fetch
	for (int res = 0; res < 3; res++) for (int d = 17; d < 24; d++) { poke(BPLCON0, 0x1000 | (res == 1) << 15 | (res == 2) << 6); poke(DDFSTRT, ddf[d][0]); poke(DDFSTOP, ddf[d][1]); lines(3); }
	poke(DDFSTRT, 0x38); poke(DDFSTOP, 0xD0); to_line(0x3F);     // 9 to 15 planes
	for (int fm = 0; fm < 4; fm++) for (int res = 0; res < 3; res++) for (int x = 1; x < 8; x++) { poke(FMODE, fm); poke(BPLCON0, x << 12 | 0x10 | (res == 1) << 15 | (res == 2) << 6); lines(2); }
	poke(FMODE, 0); poke(BPLCON0, 0x10); poke(BPL1MOD, 0xFF00); poke(BPL2MOD, 0xFF00); to_line(0x3F); lines(1);           // back over a 2 MB border by the modulo
	for (int p = 0; p < 8; p++) pokel(BPL1PTH + 4 * p, (1 + p % 3) << 21 | 0x10);
	lines(3);
	beam(0x42, 0x40); run(40); while (!(t->t_ddfrun && t->t_ack & 8) && !failed) slot(); reset(8);     // a reset in a bitplane slot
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
				mem[p & 0xFFFFF] = im < 2 ? (v & 255) << 8 | (int)rnd(256) : 0; mem[p + step & 0xFFFFF] = im < 2 ? (v + h & 255) << 8 | (im && s == 5 ? 0x60 : 0) : 0;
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
	power(0, AGA, 0, 0);                                 // a programmed vertical blank in lines 6 to 26: sprites go on through line 0
	poke(HTOTAL, 226); poke(VTOTAL, 311); poke(VBSTRT, 6); poke(VBSTOP, 26); poke(HSSTRT, 12); poke(HSSTOP, 24); poke(HBSTRT, 4); poke(HBSTOP, 40); poke(VSSTRT, 2); poke(VSSTOP, 5); poke(BEAMCON0, 0x1FA0);
	poke(DMACON, 0x8220); to_line(305);
	for (int s = 0; s < 8; s++) { pokel(SPR0PTH + 4 * s, 0x8000 + 0x100 * s); poke(SPR0POS + 8 * s, 0x3600); poke(SPR0POS + 2 + 8 * s, (s ? 4 : 9) << 8 | 4); }      // lines 310 to 4
	lines(20);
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
	power(0, AGA, 0, 0); dsk_p = 100;                    // the beam moved past the place where the Copper gets its cycles right: it wants those of refresh and disk
	Cop c(0x8000); for (int i = 0; i < 2000; i++) c.move(BPL1MOD, i); c.end();
	pokel(COP1LCH, 0x8000); poke(DMACON, 0x8290); poke(COPJMP1, 0);
	for (int i = 0; i < 12; i++) { run(20 + i); poke(VHPOSW, 0x4000 | (i & 3) + 2); run(40); }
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
	Cop c(0x4000); c.move(BPL1MOD, 1); c.end();          // each DMA bit without the others, all engines ready to go
	for (int m : {0x100, 0x080, 0x040, 0x020, 0x200, 0x300, 0x280, 0x240, 0x220}) {
		poke(DMACON, 0x7FFF); reset(8); poke(DIWSTRT, 0x1881); poke(DIWSTOP, 0xF0C1); poke(DDFSTRT, 0x38); poke(DDFSTOP, 0xD0); poke(BPLCON0, 0x1000); pokel(COP1LCH, 0x4000);
		for (int i = 0; i < 8; i++) { pokel(SPR0PTH + 4 * i, 0x8000); poke(SPR0POS + 8 * i, 0x1900); poke(SPR0POS + 2 + 8 * i, 0x2000); }
		poke(BLTCON0, 0x1FF); poke(BLTSIZE, 0x83); poke(COPJMP1, 0); poke(DMACON, 0x8000 | m); beam(24, 0); lines(4); peek(DMACONR);
	}
}

// ---- random tests --------------------------------------------------------------------------------------------------------------------------------
static u32 lists[6];
static bool far_on = false;                            // S09: this test sets FMODE bit 4 alone now and then
static int rreg() {
	static const int often[] = {DMACON, BPLCON0, DDFSTRT, DDFSTOP, DIWSTRT, DIWSTOP, FMODE, BLTSIZE, COPJMP2, DIWHIGH, BPL1MOD, BLTCON1};
	return pct(30) ? pick(often) : wregs[rnd(wregs.size())];
}
static int rval1(int r);
static int rval(int r) {
	const int x = rval1(r);
	if (r != FMODE) return x;
	return far_on && pct(75) ? (x & 0xC00F) | 0x10 : pct(50) ? x | 0x10 | 0x20 << rnd(9) : x & ~0x10;
}
static int rval1(int r) {                               // mostly a value a program would write, sometimes any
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
	c.junk = !far_on;
	for (int i = 0; i < n; i++) {
		const int k = rnd(100);
		if (far_on && pct(35)) { const int r = pct(70) ? 0x200 + 2 * (int)rnd(0x300) : pct(70) ? rreg() : 2 * (int)rnd(0x4000); if (pct(60)) c.move32(r, r64()); else c.move(r, rnd(65536)); }
		else if (k < 65) { int r = rreg(); if (r == COPJMP1 && pct(80)) r = BPL1MOD; c.move(r, rval(r)); }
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
	far_on = s09 && testno % 2 == 0;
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
		if (k < 60) for (int n = in(1, 6); n--;) { const int r = rreg(); poke(r, rval(r), pct(95) ? 3 : in(1, 2)); }
		else if (k < 65) { if (far_on) for (int n = in(1, 12); n--;) { const int w = rnd(6); poke(w == 0 ? COPJMP1 : w == 1 ? COPJMP2 : w == 2 ? 0x08C : FMODE, w > 2 ? (int)(rnd(2) << 4) : (int)rnd(65536)); run(rnd(9)); } else peek(pick(reads)); }
		else if (k < 67) peek(pick(reads));
		else if (k < 69) peek(rnd(256) * 2);
		else if (k < 70) poke(rnd(256) * 2, rnd(65536), in(1, 3));
		else if (k < 76) beam(pick(places), rnd(0xE3));
		else if (k < 80) cpu_load = pct(40) ? 0 : pct(50) ? 100 : rnd(100);
		else if (k < 84) { aud_p = rnd(101); audr_p = rnd(60); dsk_p = pct(50) ? 0 : rnd(101); dskw_p = rnd(101); }
		else if (k < 90) for (int i = 0; i < 8; i++) pokel((pct(50) ? BPL1PTH : SPR0PTH) + 4 * i, pct(30) ? edge(rnd(8)) | high() : (u32)r64());
		else if (k < 93) { rlist(lists[rnd(6)]); pokel(COP2LCH, lists[rnd(6)]); poke(COPJMP2, 0); }
		else if (k < 95) blit(rblit(), false);
		else if (k < 96) { poke(DMACON, 0x7FFF); poke(DMACON, 0x83E0); poke(BPLCON0, 0x3000); poke(BEAMCON0, 0x20); }
		else if (k == 96) { reset(in(1, 60)); for (int r : wregs) if (pct(30)) poke(r, rval(r)); }
	}
}

// ---- main ----------------------------------------------------------------------------------------------------------------------------------------
static long num(const char *name, long def) {
	const string m = ctx->commandArgsPlusMatch((string(name) + "=").c_str());
	return m.empty() ? def : strtol(m.c_str() + strlen(name) + 2, nullptr, 0);
}
int main(int argc, char **argv) {
	ctx = new VerilatedContext; ctx->commandArgs(argc, argv);
	seed = num("seed", 1); chip8m = num("chip8m", 0); s09 = num("s09", 1);
	const long nrandom = num("random", 45), only = num("only", -1);
	const bool show = num("cover", 0);
	make_wregs();
	const auto t0 = std::chrono::steady_clock::now();
	static const struct { const char *n; void (*f)(); } dir[] = {{"frames", d_frames}, {"beam", d_beam}, {"beam read", d_vposr}, {"register access", d_access}, {"reset", d_reset}, {"copper", d_copper}, {"blitter", d_blitter}, {"bitplanes", d_bitplanes}, {"sprites", d_sprites},
		{"disk, audio, refresh", d_io}, {"pointers", d_pointers}, {"copper, FMODE bit 4", d_far}};
	const int ND = sizeof dir / sizeof *dir;
	printf("agnus_ab: seed %llu, %d directed tests, %ld random tests%s\n", (unsigned long long)seed, ND, nrandom, chip8m ? ", 8 MB option on" : "");
	for (testno = only >= 0 ? only : 0; testno < (only >= 0 ? only + 1 : ND + nrandom) && !failed; testno++) {
		sow(seed, testno);
		const u64 c0 = nclk; g03_first = 0;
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
	// every pointer must have stepped over a 2 MB border, and those with a modulo or a descending mode back over one
	if (only < 0) printf("  pointers over a 2 MB border: up %d of 26, down %d of 12\n", __builtin_popcount(hiu), __builtin_popcount(hid & HID));
	if (only < 0 && (hiu != 0x3FFFFFF || (hid & HID) != HID)) { printf("AGNUS_AB FAIL: no difference, but not every pointer went over a 2 MB border\n"); return 2; }
	if (only < 0 && miss) { printf("AGNUS_AB FAIL: no difference, but %d of %d coverage points not reached\n", miss, want); return 2; }
	printf("AGNUS_AB PASS: no difference%s\n", only < 0 ? S(", all %d coverage points reached", want).c_str() : "");
	return 0;
}
