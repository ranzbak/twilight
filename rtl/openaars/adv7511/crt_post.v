`timescale 1ns / 1ps
// crt_post -- the native-pixel scaler's 2-D blend in linear light and the
// CRT look (study 2026-10-08, in the design 2026-10-09; linear light
// 2026-10-13, findings/scaler/plan.md step 5; 2-D 2026-12-18,
// findings/hdmi/native-scaler-plan.md 2.5).  One instance after
// pal_to_hd_upsample; clk_148, one pixel per i_stb (every other clock).
// Every pixel takes the linear path: at weight 1.0 it returns the input
// code exactly (ENC(DEC(c)) = c for all 256 codes), so RTG 1:1 stays
// pixel-exact.  Per channel:
//
//   L1  decode  SDEC: 8-bit code -> 18-bit linear (2.4), the three taps of
//       the cur line and of the next (three dual-port copies)
//   H   horizontal: h = s1 + (w0 (s0 - s1) + w2 (s2 - s1) + 16384) >> 15,
//       clipped to 18 bits (pal_to_hd_upsample's box weights, 32768 = 1.0)
//   L2  vertical: multiply by the line's linear weights lw0 / lw1 (kernels
//       0 / 1: i_lw0 / i_lw1, pal_to_hd_upsample's box weights; the beams:
//       SWROM {kernel[0], phase}), + 16384 (rounding)
//   L3  y = (sum) >> 15, saturated to 18 bits
//   L4  encode index: y < 2048 ? y : 2032 + (y >> 7)
//   L5  SENC[index] -> 8-bit code
// kernel (i_kern): 0 sharp-bilinear 0.5, 1 area, 2 / 3 the two-line beam
// for scanlines dim / black; phase (i_vphase): the HD line's centre below
// the cur line's, 1/256 line.  Tables: sim/hdmi_upsample/scl_mkroms.py.
// nat_model.py render is the bit-exact model of L1..L5.
//
//   stage F  bloom (2026-10-09): BTAB {level, Wq, v} -> v', per channel.  A
//            bright beam is wider, so its scanline gap fills in: Wq is the
//            line's total beam weight (SWROM's wq, static per HD line), v / W
//            the pixel's own brightness; the table lifts v toward the
//            no-gap value by an amount that grows with that brightness
//   stage D  horizontal 3-tap on v: v0 + (v-1 + v+1 - 2 v0) >>> s
//            s = 3 ([1 6 1]/8) or 2 ([1 2 1]/4); two registers (the
//            laplacian, then add + saturate) to keep clk_148 slack
//   stage E  mask state per channel and column, then LUT
//            {page, mask state, value} -> out: brightness / gamma
//            compensation and the mask's dimming (each mode's mean light
//            divided back out) in one block-RAM read
//
// Latency: LAT pixels from i_stb to o_rgb (pal_to_hd_upsample's XP holds
// it).  LUT entry: 8 bits.  BTAB entry: 8 bits.  Both made by
// sim/hdmi_upsample/crt_mkroms.py; the files (crt_lut.mem, crt_bloom.mem)
// are design sources next to this file.
module crt_post #(
  parameter HAS_HBLUR  = 1,
  parameter HAS_MASK   = 1,          // phosphor mask (needs HAS_LUT)
  parameter HAS_BLOOM  = 1,
  parameter HAS_LUT    = 1,
  parameter LUT_FILE   = "crt_lut.mem",
  parameter BLOOM_FILE = "crt_bloom.mem",
  parameter SDEC_FILE  = "crt_sdec.mem",
  parameter SENC_FILE  = "crt_senc.mem",
  parameter SWROM_FILE = "crt_swrom.mem"
)(
  input             clk,
  input             i_stb,          // new pixel on i_cur .. i_w2 this clock
  input             i_line_start,   // start of an HD line (mask column reset)
  input      [71:0] i_cur,          // taps i0, i0+1, i0+2 ({b,g,r}, i0 in [23:0]), this line
  input      [71:0] i_nxt,          // ... the next line, same x
  input      [15:0] i_w0,           // horizontal weights of taps i0 and i0+2 (32768 = 1.0)
  input      [15:0] i_w2,
  // controls (OSD), static
  input      [1:0]  i_hblur,        // 0 off, 1 [1 6 1]/8, 2/3 [1 2 1]/4
  input      [1:0]  i_mask,         // 0 off, 1 grille (R G B stripes, 3 px), 2 grille strong,
                                    // 3 shadow (magenta / green, 2 px)
  input      [1:0]  i_bloom,        // 0 off, 1 low, 2/3 high (needs a beam kernel)
  input      [1:0]  i_lut,          // LUT page: 0 identity, 1..3 compensation
  // the vertical blend (static per HD line)
  input      [1:0]  i_kern,         // 0 sharp, 1 area, 2 beam dim, 3 beam black
  input      [7:0]  i_vphase,       // the line's phase, 1/256 line (the beams)
  input      [15:0] i_lw0,          // kernels 0 / 1: the line's weights of cur / next (32768 = 1.0)
  input      [15:0] i_lw1,
  output     [23:0] o_rgb
);

// ---- A: input registers ----------------------------------------------------
reg [71:0] a_cur = 0, a_nxt = 0;
reg [15:0] a_w0 = 0, a_w2 = 0;
always @(posedge clk) if (i_stb) begin
  a_cur <= i_cur;
  a_nxt <= i_nxt;
  a_w0  <= i_w0;
  a_w2  <= i_w2;
end

// ---- the beams' linear weights table, block RAM 512 x 36 -------------------------
// address {kernel[0], phase} (kernels 2 / 3: the beam does not depend on the
// ratio), entry {wq[3:0], lw1[15:0], lw0[15:0]}; static per HD line (two
// registers, the second kept apart from the DSPs so Vivado cannot fold the
// BRAM's output register into them, and the BRAM -> DSP route gets a whole
// clock).  Kernels 0 / 1 take i_lw0 / i_lw1 there.
(* ram_style = "block" *) reg [35:0] swrom [0:511];
initial $readmemh(SWROM_FILE, swrom);
reg [35:0] s_b = 0, s_q = 0;
(* keep = "true" *) reg [35:0] s_r = 0;
always @(posedge clk) begin
  s_b <= swrom[{i_kern[0], i_vphase}];
  s_q <= i_kern[1] ? s_b : {4'd0, i_lw1, i_lw0};
  s_r <= s_q;
end
wire [15:0] lw0 = s_r[15:0];
wire [15:0] lw1 = s_r[31:16];
wire [3:0]  lwq = s_r[35:32];

// the horizontal weights, aligned with H1 (the decoded taps' differences)
reg [15:0] h_w0 = 0, h_w2 = 0;
always @(posedge clk) if (i_stb) begin
  h_w0 <= a_w0;
  h_w2 <= a_w2;
end

// ---- L1 .. L5, per channel ------------------------------------------------------
wire [7:0] c_v [0:2];
genvar ch, k;
generate for (ch = 0; ch < 3; ch = ch + 1) begin : g_v
  // L1: decode, block RAM reads every clock (a_* move on i_stb), taken at
  // the next i_stb; copy k reads tap k of both lines
  wire [17:0] l_qc [0:2];
  wire [17:0] l_qn [0:2];
  for (k = 0; k < 3; k = k + 1) begin : g_dec
    (* ram_style = "block" *) reg [17:0] sdec [0:255];
    initial $readmemh(SDEC_FILE, sdec);
    reg [17:0] qc = 0, qn = 0;
    always @(posedge clk) begin
      qc <= sdec[a_cur[24*k + 8*ch +: 8]];
      qn <= sdec[a_nxt[24*k + 8*ch +: 8]];
    end
    assign l_qc[k] = qc;
    assign l_qn[k] = qn;
  end
  // H1 the taps' differences to the middle one, H2 their products, H3 the
  // sum with the middle tap itself and the rounding, H4 h; for the cur and
  // the next line.  All of H1..H3 is inside two DSPs a line: the difference
  // is the pre-adder, {h_sc2, rounding} the C port of the first, whose sum
  // goes to the second over the cascade
  reg  signed [18:0] h_dc0 = 0, h_dc2 = 0, h_dn0 = 0, h_dn2 = 0;
  reg  [17:0]        h_sc  = 0, h_sn  = 0, h_sc2 = 0, h_sn2 = 0;
  (* use_dsp = "yes" *) reg signed [35:0] h_mc0 = 0, h_mc2 = 0, h_mn0 = 0, h_mn2 = 0;
  (* use_dsp = "yes" *) wire signed [36:0] h_pc = h_mc0 + $signed({4'd0, h_sc2, 15'd16384});
  (* use_dsp = "yes" *) wire signed [36:0] h_pn = h_mn0 + $signed({4'd0, h_sn2, 15'd16384});
  (* use_dsp = "yes" *) reg  signed [36:0] h_tc = 0, h_tn = 0;
  reg  [17:0]        l_c = 0, l_n = 0;
  wire signed [21:0] h_yc = h_tc[36:15];
  wire signed [21:0] h_yn = h_tn[36:15];
  // L2, L3: the vertical weighted sum
  (* use_dsp = "yes" *) reg [33:0] l_m0 = 0;
  (* use_dsp = "yes" *) reg [33:0] l_m1 = 0;
  reg [17:0] l_y = 0;
  wire [34:0] l_sum = {1'b0, l_m0} + {1'b0, l_m1};
  // L4, L5: encode
  reg [11:0] l_i = 0;
  (* ram_style = "block" *) reg [7:0] senc [0:4095];
  initial $readmemh(SENC_FILE, senc);
  reg [7:0]  l_eq = 0, l_e = 0;
  always @(posedge clk) begin
    l_eq <= senc[l_i];
    if (i_stb) begin
      h_dc0 <= $signed({1'b0, l_qc[0]}) - $signed({1'b0, l_qc[1]});
      h_dc2 <= $signed({1'b0, l_qc[2]}) - $signed({1'b0, l_qc[1]});
      h_dn0 <= $signed({1'b0, l_qn[0]}) - $signed({1'b0, l_qn[1]});
      h_dn2 <= $signed({1'b0, l_qn[2]}) - $signed({1'b0, l_qn[1]});
      h_sc  <= l_qc[1];
      h_sn  <= l_qn[1];
      h_mc0 <= h_dc0 * $signed({1'b0, h_w0});
      h_mc2 <= h_dc2 * $signed({1'b0, h_w2});
      h_mn0 <= h_dn0 * $signed({1'b0, h_w0});
      h_mn2 <= h_dn2 * $signed({1'b0, h_w2});
      h_sc2 <= h_sc;
      h_sn2 <= h_sn;
      h_tc  <= h_mc2 + h_pc;
      h_tn  <= h_mn2 + h_pn;
      l_c   <= h_yc[21] ? 18'd0 : (h_yc[20:18] != 3'd0) ? 18'h3FFFF : h_yc[17:0];
      l_n   <= h_yn[21] ? 18'd0 : (h_yn[20:18] != 3'd0) ? 18'h3FFFF : h_yn[17:0];
      l_m0  <= l_c * lw0 + 34'd16384;
      l_m1  <= l_n * lw1;
      l_y   <= (l_sum[34:33] != 2'b00) ? 18'h3FFFF : l_sum[32:15];
      l_i   <= (l_y[17:11] == 7'd0) ? {1'b0, l_y[10:0]} : 12'd2032 + {1'b0, l_y[17:7]};
      l_e   <= l_eq;
    end
  end
  assign c_v[ch] = l_e;
end endgenerate

// ---- F: bloom ------------------------------------------------------------------------
// Wq from SWROM, static per HD line.  Only with a beam kernel (scanlines):
// otherwise there is no gap to fill and v passes, not the table -- the
// plain picture never depends on a table it does not need.
reg  [3:0] f_wq = 4'd15;
reg        f_en = 1'b0;
always @(posedge clk) begin
  f_wq <= lwq;
  f_en <= HAS_BLOOM && (i_bloom != 2'd0) && i_kern[1];
end
wire [7:0] f_v [0:2];
generate for (ch = 0; ch < 3; ch = ch + 1) begin : g_f
  if (HAS_BLOOM) begin : g_on
    (* ram_style = "block" *) reg [7:0] btab [0:8191];
    initial $readmemh(BLOOM_FILE, btab);
    reg [7:0] f_q = 0, f_r = 0;
    always @(posedge clk) begin
      f_q <= btab[{i_bloom[1], f_wq, c_v[ch]}];   // block RAM read every clock
      // c_v moved on the last i_stb; f_q is its entry now
      if (i_stb) f_r <= f_en ? f_q : c_v[ch];
    end
    assign f_v[ch] = f_r;
  end else begin : g_off
    reg [7:0] f_r = 0;
    always @(posedge clk) if (i_stb) f_r <= c_v[ch];
    assign f_v[ch] = f_r;
  end
end endgenerate

// ---- D: horizontal 3-tap ---------------------------------------------------------
// the window: f_v = v[n+1], d_1 = v[n], d_2 = v[n-1]; output v[n] filtered
wire [7:0] d_out [0:2];
generate for (ch = 0; ch < 3; ch = ch + 1) begin : g_h
  reg [7:0] d_1 = 0, d_2 = 0, d_r = 0, d_c = 0;
  reg signed [10:0] d_adj = 0;
  wire signed [10:0] lap = $signed({3'b000, d_2}) + $signed({3'b000, f_v[ch]})
                         - $signed({2'b00, d_1, 1'b0});
  wire signed [10:0] res = $signed({3'b000, d_c}) + d_adj;
  always @(posedge clk) if (i_stb) begin
    d_1 <= f_v[ch];
    d_2 <= d_1;
    d_c <= d_1;                                   // the centre pixel, aligned with d_adj
    d_adj <= (HAS_HBLUR && i_hblur != 2'd0) ? ((i_hblur == 2'd1) ? (lap >>> 3) : (lap >>> 2)) : 11'sd0;
    d_r <= res[10] ? 8'd0 : (res[9:8] != 2'b00) ? 8'hFF : res[7:0];
  end
  assign d_out[ch] = d_r;
end endgenerate

// ---- E: mask state, LUT -------------------------------------------------------------
// column counters, reset at each line start; the mask sits at fixed screen x
reg [1:0] col3 = 0;
reg       col2 = 0;
always @(posedge clk) begin
  if (i_line_start) begin col3 <= 2'd0; col2 <= 1'b0; end
  else if (i_stb) begin
    col3 <= (col3 == 2'd2) ? 2'd0 : col3 + 2'd1;
    col2 <= ~col2;
  end
end
// mask state (the LUT's, see crt_mkroms.py): 0 off; this channel lit /
// dimmed: 1 / 2 grille, 3 / 4 grille strong, 1 / 5 shadow
function [2:0] mstate(input [1:0] mode, input [1:0] c3, input c2, input [1:0] chn);
  begin
    case (mode)
      2'd1: mstate = (c3 == chn) ? 3'd1 : 3'd2;                // R G B stripes
      2'd2: mstate = (c3 == chn) ? 3'd3 : 3'd4;                // the same, deeper
      2'd3: mstate = ((chn == 1) ^ c2) ? 3'd5 : 3'd1;          // even: R+B, odd: G
      default: mstate = 3'd0;
    endcase
  end
endfunction

wire [7:0] e_out [0:2];
generate for (ch = 0; ch < 3; ch = ch + 1) begin : g_lut
  localparam [1:0] CH = ch;
  if (HAS_LUT) begin : g_on
    (* rom_style = "block" *) reg [7:0] lut [0:8191];
    initial $readmemh(LUT_FILE, lut);
    wire [2:0] ms = HAS_MASK ? mstate(i_mask, col3, col2, CH) : 3'd0;
    reg [12:0] e_a = 0;
    reg [7:0]  e_q = 0, e_r = 0;
    // page 0 without mask is the identity: take the value itself (e_b,
    // aligned with e_a), not the table -- as for the bloom above
    reg [7:0]  e_b = 0;
    reg        e_id = 1'b1;
    always @(posedge clk) begin
      if (i_stb) begin
        e_a  <= {i_lut, ms, d_out[ch]};
        e_b  <= d_out[ch];
        e_id <= (i_lut == 2'd0) && (ms == 3'd0);
      end
      e_q <= lut[e_a];                 // block RAM read every clock
      if (i_stb) e_r <= e_id ? e_b : e_q;
    end
    assign e_out[ch] = e_r;
  end else begin : g_off
    reg [7:0] e_r = 0;
    always @(posedge clk) if (i_stb) e_r <= d_out[ch];
    assign e_out[ch] = e_r;
  end
end endgenerate

assign o_rgb = {e_out[2], e_out[1], e_out[0]};
endmodule
