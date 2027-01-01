// Critic's bench of c3a419b6: pal_to_hd_upsample before and after in lock step on one raster (signal_generator), random pictures, random
// geometry and settings.  Every output in every clk_out.  Three kinds of difference are counted apart:
//   blank   o_vphase / o_lw / o_w in HD lines 0..13 after a restart (the first lines step another y, a changed 1 / b reaches the two
//           halves of a product in two pixels); the picture starts at line 15 (PAL_VT_TOP)
//   line 0  everything in HD line 0: the restart's line, in which a changed geometry is taken over (the second dx of a step comes a clock later)
//   trans   the frame in which a setting was changed, and the next one (+chg: settings change in the middle of frames)
`timescale 1ps/1ps
module scl_tb;
  logic ci = 0, co = 0; always #4407 ci = !ci; always #3367 co = !co;
  logic hs = 0, vs = 1, ps = 0, rtg = 0; logic [7:0] r = 0, g = 0, b = 0;
  logic hz60 = 0, area = 0, fill = 0, ef = 0; logic [7:0] ho = 0, hor = 0, vo = 0, vor = 0;
  logic ghs, gvs, gclk, gde, gf; logic [11:0] gx, gy; logic [7:0] q0, q1, q2;
  typedef struct packed { logic [71:0] cur, nxt; logic [15:0] w0, w2; logic v, fe, stb, ls; logic [7:0] vph; logic [15:0] l0, l1; } o_t;
  o_t o, n;
`define PORTS(s) .clk_in(ci), .clk_out(co), .i_pal_hsync(hs), .i_pal_vsync(vs), .i_pal_r(r), .i_pal_g(g), .i_pal_b(b), .i_hd_voffset(vo), .i_hd_voffset_rtg(vor), \
  .i_pix_stb(ps), .i_rtg(rtg), .i_hz60(hz60), .i_area(area), .i_fill(fill), .i_edge_full(ef), .i_hd_hsync(ghs), .i_hd_vsync(gvs), .i_hd_clk(gclk), \
  .i_hd_hoffset(ho), .i_hd_hoffset_rtg(hor), .o_cur(s.cur), .o_nxt(s.nxt), .o_w0(s.w0), .o_w2(s.w2), .o_hd_vsync(s.v), .o_frame_end(s.fe), \
  .o_pix_stb(s.stb), .o_line_start(s.ls), .o_vphase(s.vph), .o_lw0(s.l0), .o_lw1(s.l1)
  scl_old a (`PORTS(o));
  scl_new c (`PORTS(n));
  signal_generator #(.PAL_VT_TOP(15)) gen (.clk(co), .reset(1'b0), .i_hz60(hz60), .i_r(8'd0), .i_g(8'd0), .i_b(8'd0), .i_frame_end(o.fe), .o_hsync(ghs), .o_vsync(gvs),
    .o_x(gx), .o_y(gy), .o_frame(gf), .o_r(q0), .o_g(q1), .o_b(q2), .o_adv_clk(gclk), .o_adv_de(gde));
  // the input: lines of LT clk_in, N lines a field, NA of them with W pixels of PX clocks
  int LT = 7264, N = 312, W = 1400, PX = 4, NA = 288, seed = 1, frames = 8, chg = 0;
  int h = 0, l = 0, lace = 0, fld = 0, vph0 = 0;
  always @(posedge ci) begin
    h <= h == LT - 1 ? 0 : h + 1;
    if (h == LT - 1) begin if (l >= N - 1 + (lace & fld)) begin l <= 0; fld <= fld ^ 1; end else l <= l + 1; end
    hs <= h < 200;
    if (l == 0 && h == vph0) vs <= 0;
    if (l == N - 3 && h == vph0) vs <= 1;
    ps <= 0;
    if (h >= 300 && h < 300 + W * PX && l >= 15 && l < 15 + NA) begin
      if ((h - 300) % PX == 0) begin {r, g, b} <= $urandom_range(3) == 0 ? {24{1'($urandom)}} : 24'($urandom); ps <= rtg; end
    end else {r, g, b} <= 0;
  end
  int bad = 0, blank = 0, l0 = 0, tl = 0, trans = 0, line = 0, fr = 0, hold = 3, nz = 0, cmp = 0, neg = 0;
  o_t m; always_comb begin m = o ^ n; if (line == 0) m = 0; if (line <= 13) begin m.vph = 0; m.l0 = 0; m.l1 = 0; m.w0 = 0; m.w2 = 0; end end
  always @(negedge co) begin
    if (o.fe) begin line = 0; fr++; if (hold > 0) hold--; end else if (o.ls) line++;
    cmp++; if (o.cur != 0 && o.stb) nz++;
    if (m != 0) begin
      if (hold > 0) begin trans++; if (line > tl) tl = line; end
      else begin if (bad < 6) $display("frame %0d line %0d: %h, not %h", fr, line, n, o); bad++; end
    end else if (o != n) begin if (line == 0) l0++; else blank++; end
  end
  task settings; {area, fill, ef} = 3'($urandom); ho = 8'($urandom); hor = 8'($urandom);
    if ($urandom_range(2) == 0) begin ho = 8'h80; hor = 8'h80; end vo = 8'($signed(8'($urandom_range(16))) - 8); vor = 8'($signed(8'($urandom_range(16))) - 8); endtask
  initial begin
    void'($value$plusargs("s=%d", seed)); void'($urandom(seed)); void'($value$plusargs("frames=%d", frames)); chg = $test$plusargs("chg") ? 1 : 0;
    case (seed % 6)
      0: ;                                                                              // PAL
      1: begin N = 262; NA = 240; hz60 = 1; end                                         // NTSC
      2: begin rtg = 1; hz60 = 1; N = 525; NA = 480; LT = 3634; W = 640; PX = 4; end    // RTG 640 x 480
      3: begin rtg = 1; hz60 = 0; N = 806; NA = 768; LT = 2842; W = 1024; PX = 2; end   // RTG 1024 x 768
      4: begin rtg = 1; hz60 = 1; N = 750; NA = 720; LT = 2544; W = 1280; PX = 1; end   // RTG 1280 x 720
      5: begin hz60 = 0; N = 625; NA = 576; LT = 3632; W = 800; PX = 4; lace = 0; end   // the chipset at 31 kHz
    endcase
    if (seed % 6 < 2) lace = $urandom_range(1);
    vph0 = $urandom_range(LT - 300); settings;
    while (fr < frames) begin
      @(negedge co);
      if (chg != 0 && $urandom_range(2500000) == 0) begin settings; if ($urandom_range(3) == 0) rtg = !rtg && PX < 4; hold = 3; neg++; end
    end
    $display("%s scl seed %0d: %0d x %0d in %0d lines, hz60 %0d area %0d fill %0d edges %0d hoff %0d/%0d voff %0d/%0d: %0d clocks, %0d frames, %0d differences; line 0 %0d, before the picture %0d, around %0d changes %0d (last line %0d); pixels not black %0d",
      bad != 0 || nz < 100000 ? "FAIL" : "PASS", seed, W, NA, N, hz60, area, fill, ef, $signed(ho), $signed(hor), $signed(vo), $signed(vor), cmp, fr, bad, l0, blank, neg, trans, tl, nz);
    $finish;
  end
endmodule
