// F01 critic: random modes, mode switches at any clock, VPOS changes and false vsyncs near a restart; old and new scaler side by side.
//   Vscl_top seed frames kind (+ 10: the write side only, faster; + 20: VPOS held; + 40: VPOS held and a mode switch often within 420 clocks of a restart)     kind 0: short frames, anything; 1: whole frames of 50 / 60 Hz; 2: 1 and no false vsync, hsync 300 .. 420 clk_in; 3: short, no false vsync
#include "Vscl_top.h"
#include <cstdio>
#include <cstdlib>
#include <cstdint>
#include <random>
static std::mt19937_64 R; static long r(long a, long b) { return a + (long)(R() % (uint64_t)(b - a + 1)); }
static bool pc(int p) { return r(0, 99) < p; }
struct M { bool rtg, hz, lace; int T, hsw, vph, vtot, vsl, top, H, x0, W, per; } m;
static int kind;
static M mk() { M n; bool full = kind == 1 || kind == 2;
  n.rtg = pc(70); n.hz = pc(50); n.lace = pc(n.rtg ? 2 : 30);
  n.T = pc(20) ? 7264 : pc(50) ? r(2300, 3700) : pc(kind == 0 ? 30 : 3) ? r(700, 2300) : r(2300, 8000);
  if (!n.rtg && pc(60)) n.T = pc(50) ? 7264 : r(3500, 3800);
  n.hsw = pc(50) || kind == 2 ? r(300, 420) : r(20, 600); if (n.hsw > n.T / 2) n.hsw = n.T / 2;
  n.vph = pc(70) ? n.T - n.hsw : r(1, n.T - 1);
  if (full) { double us = n.hz ? 1e6 / (59 + r(0, 200) / 100.) : 1e6 / (49 + r(0, 200) / 100.); n.vtot = us * 113.33 / n.T; } else n.vtot = r(25, pc(20) ? 500 : 140);
  if (!n.rtg && !full && pc(30)) n.vtot = r(401, 640);
  n.vsl = r(1, 6); n.top = r(0, pc(80) ? 40 : n.vtot - 1); if (n.top >= n.vtot) n.top = n.vtot / 2;
  n.H = pc(10) ? n.vtot : pc(70) ? n.vtot - n.top - r(0, 40) : r(1, n.vtot); if (n.H < 1) n.H = 1;
  n.x0 = pc(50) ? r(0, 400) : r(0, n.T / 2);
  n.per = 256 * r(100, 400) / 100; static const int w[] = {256, 320, 384, 385, 512, 513, 640, 720, 800, 816, 817, 1024, 1025, 1280, 1664, 1665, 1920, 2047, 2048, 2049, 1, 0};
  n.W = pc(70) ? w[r(0, 21)] : r(1, 2100); return n; }
int main(int c, char **v) {
  long seed = atol(v[1]), frames = atol(v[2]); kind = atoi(v[3]); bool wr = kind / 10 % 2, calm = kind >= 20; int kk = kind; kind %= 10; R.seed(seed * 1000003 + kind); auto *t = new Vscl_top;
  const double pin = 6734. * 3960 / 3022.12 * (1 + r(-100, 100) * 1e-6), pout = 6734; double ti = 0, to = r(0, 6000);
  m = mk(); int cyc = 0, line = 0, px = 0, acc = 0, odd = 0, vsn = 0, hzt = -1, gl = -1, glu = 0, rtgt = -1; bool vsp = false, vr = false;
  long n = 0, f = 0, last = -100000, sw = 0, npix = 0, nras = 0, ngeo = 0, nmove = 0, near[4] = {0}, nval = 0, lastsw = 0, lastgl = -1, shown = 0, vis = 0, visv = 0; int vat = -1; long lv = -1000000, prev = -1000000, chain = 0, longest = 0, why[4] = {0}; bool twins = false; long fsw = -1; bool seen = false, bad_p = false, bad_r = false; M old = m;
  t->rtg = m.rtg; t->hz60 = m.hz;
  while (f < frames) {
    if (wr || ti <= to) {              // clk_in
      t->clk_in = 0; t->eval();
      // the input of this clock
      cyc++; if (cyc >= m.T) { cyc = 0; line++; px = 0; acc = 0; }
      int vp = m.lace && odd ? (m.vph + m.T / 2) % m.T : m.vph, vt = m.vtot + (m.lace ? odd : 0);
      if (line >= vt - 1 && cyc == vp) { vr = false; line = -1; odd ^= 1; f++; if (pc(calm ? 20 : 9)) sw = r(1, (long)m.T * m.vtot); }
      if (line == vt - 1 - m.vsl && cyc == vp) { vr = true; if (t->hz60 != m.hz && pc(80)) hzt = r(5, 9); }
      bool vs = vr; if (glu > 0) { vs = true; glu--; }
      if (gl > 0 && --gl == 0) { glu = r(3, 40); lastgl = n; }
      t->hs = cyc >= m.T - m.hsw; t->vs = vs;
      t->stb = 0;
      if (line >= m.top && line < m.top + m.H && cyc >= m.x0 && cyc < m.T - m.hsw && px < m.W) { acc -= 256; if (acc <= 0) { acc += m.per; t->stb = m.rtg; px++; } }
      t->rgb = (uint32_t)(n * 2654435761u) >> 8;
      if (sw > 0 && --sw == 0) { old = m; M k = mk(); if (pc(30)) { k.T = m.T; k.hsw = m.hsw; k.vph = pc(70) ? k.T - k.hsw : r(1, k.T - 1); if (k.x0 > k.T / 2) k.x0 = 0; } if (pc(50)) { k.rtg = m.rtg; } m = k; fsw = f; lastsw = n; cyc = pc(50) ? cyc % m.T : r(0, m.T - 1); line = pc(50) ? line % m.vtot : r(-1, m.vtot - 1); rtgt = pc(60) ? 1 : r(1, 20000); if (pc(50)) vr = false; t->area = pc(50); }
      if (rtgt > 0 && --rtgt == 0) t->rtg = m.rtg;
      if (hzt > 0 && --hzt == 0) t->hz60 = m.hz;
      if (vat > 0 && --vat == 0) { lv = n; t->voff = r(-40, 40); t->voffr = r(-40, 40); }
      t->clk_in = 1; t->eval(); n++; ti += pin;
      if (t->restart) { long g = n - last; near[g < 320 ? 0 : g < 330 ? 1 : g < 380 ? 2 : 3]++; twins = g < 1200; last = n; nval += t->val;
        if (!calm && pc(8)) vat = r(1, 420); if (kk >= 40 && pc(10)) sw = r(1, 420); if (kind == 0 && pc(5)) gl = r(250, 420); }
      // after both are done: is anything left different?
      if (n - last == 1200) {
        // why: VPOS changed in the run; two restarts close together; a mode switch in the run; else the input moved on in the run (after a switch)
        if (!(t->d_geo || t->d_move)) chain = 0; else { if (!chain++) why[lv >= last ? 0 : twins ? 1 : lastsw >= last ? 2 : 3]++; if (chain > longest) longest = chain; }
        if (t->d_geo) { ngeo++; } if (t->d_move) nmove++;
        if ((t->d_geo || t->d_move) && shown++ < 6) printf("  STATE seed %ld frame %ld: geometry %d move %d, %ld clk after a switch, glitch %ld ago, L %d val %d d %x/%x y %lx/%lx top %x/%x rtg %d T %d hsw %d vph %d\n", seed, f, t->d_geo, t->d_move, last - lastsw, lastgl < 0 ? -1 : last - lastgl, t->o_l, t->val, t->o_d, t->n_d, (long)t->o_y, (long)t->n_y, t->o_t, t->n_t, t->rtg, m.T, m.hsw, m.vph); }
    } else {
      t->clk_out = 0; t->eval(); t->clk_out = 1; t->eval(); to += pout; vis += t->vis; visv += t->vis && t->val;
      if (t->d_pix) { if (!bad_p) { npix++; if (shown++ < 6) printf("  PIXELS seed %ld frame %ld line %d: %ld clk_in after the restart, %ld after a switch\n", seed, f, t->line, n - last, n - lastsw); } bad_p = true; } else if (!t->vis) bad_p = false;
      if (t->d_raster) { if (!bad_r && shown++ < 6) printf("  RASTER seed %ld frame %ld line %d: %ld clk_in after the restart\n", seed, f, t->line, n - last); nras += !bad_r; bad_r = true; } else bad_r = false;
    }
  }
  printf("seed %ld kind %d: %ld frames, restarts after < 320: %ld, 320-329: %ld, 330-379: %ld, more: %ld; valid at %ld; visible %ld (valid %ld) | geometry left different %ld, move %ld, raster %ld, lines with other pixels %ld; began with VPOS %ld, twin restarts %ld, switch %ld, else %ld; longest %ld restarts\n", seed, kk, f, near[0], near[1], near[2], near[3], nval, vis, visv, ngeo, nmove, nras, npix, why[0], why[1], why[2], why[3], longest);
  return 0; }
