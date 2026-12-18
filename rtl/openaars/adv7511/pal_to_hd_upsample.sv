`timescale 1ns / 1ps
// pal_to_hd_upsample: the line-buffer ring between the Amiga picture (clk_in,
// clk_114, 15 / 31 kHz lines, or RTG) and the 720p raster (clk_out,
// clk_148): the native-pixel scaler (findings/hdmi/native-scaler-plan.md,
// stages S1 + S2; constant geometry until the sequencer, S3).
//
// The write side stores the input's own samples, two to a ring word: the
// chipset one per CLK_28 (4 clk_in, phase-locked to the hsync), RTG one per
// pixel strobe; every input line advances the ring.  It measures each
// frame's W (samples of the widest line), and RTG's first line and lines.
// The read side steps a fractional source x per HD pixel (dx samples) and a
// fractional source y per HD line (dy lines), and hands crt_post the three
// samples around x on the two lines around y with the horizontal box
// weights; crt_post blends them in linear light.  Both sides restart at the
// input vsync, or at the virtual one VPOS moves; o_frame_end restarts the
// HD raster with them.  Benches: sim/hdmi_upsample (scaler_run.sh,
// crt_run.sh, run.sh; nat_model.py is the reference).
module pal_to_hd_upsample #(
  // The chipset's vertical (findings/scaler/plan.md step 4): source lines
  // per HD line and the y of HD line 0 (YB, see "Vertical stepping"), in
  // 1/2^20 line, and the restart's move (VPOS units, input lines; negative =
  // later).  YB and VB put the whole window, lines 24..311 (PAL) / 22..261
  // (NTSC) with the overscan, on the 720 rows that DE shows (frame lines
  // 15.., signal_generator PAL_VT_TOP), every line its full 2.5 / 3 rows:
  // row 0's centre at source line 24.2 / 22.1667 (nat_model.py; Paul
  // 2026-12-18).  YB is set inside the phase bucket nat_model.py's y falls
  // in (scaler_run.sh nat*: the RTL = the model), the lag kept 2..15.
  parameter [29:0] RATIO_STEP50 = 30'd419430,   // 2/5: 288 -> 720 (2.5x)
  parameter [29:0] RATIO_STEP60 = 30'd349525,   // 1/3: 240 -> 720 (3x)
  parameter signed [29:0] RATIO_YB50 = -30'sd1811793,   // -1.7279 lines
  parameter signed [29:0] RATIO_YB60 = -30'sd2894938,   // -2.7608
  parameter signed [7:0]  RATIO_VB50 = -8'sd14,
  parameter signed [7:0]  RATIO_VB60 = -8'sd14,
  // clk_out per input line, as 2^24 / T_line: T = 7264 clk_in (227 CCK,
  // PAL and NTSC alike on this core) = 9509.3 clk_out
  parameter [23:0] RATIO_TPH = 24'd1764,
  // The X origin: HD pixel ticks from the HD hsync's end to the one whose
  // read becomes the window's first pixel at the pins (crt_post's latency
  // and the generator's window in it; 60 Hz: adv_ddr's hsync).  Calibrated
  // by scaler_run.sh rtg720 (50 Hz) / rtg720c (60 Hz): RTG 1:1, pixel-exact.
  parameter int XP50 = 200,
  parameter int XP60 = 200,
  // the write's tap: clk_in from the RTG pixel strobe to the clock that
  // samples the pixel.  1: the 16-bit modes' pixel is on i_pal_r/g/b in its
  // strobe's clock and the next (VideoStream.vhd's word is out ahead of the
  // fetch strobe; VGA_PIXEL = rtg_pixel_d, minimig_virtual_top.v; red_reg),
  // a line's first pixel only in the next.  The CLUT modes' pixel arrives
  // one clock later (akiko.vhd's CLUT register), 2 after its strobe: at the
  // tap of 1 the CLUT modes land one HD pixel right (the first column black,
  // the line's last pixel lost; scaler_run.sh rtg720c pins it)
  parameter int unsigned RTG_STB_LAT = 1,
  // RTG's restart move, in input lines (negative: later, the picture up),
  // so the ring's lag stays 2.. at the picture's first row for the
  // 720-line modes (vsync 12 lines after the last active line, Picasso96
  // vert. sync position 12).  The sequencer (S3) computes it per frame.
  parameter signed [7:0] RTG_VB50 = 8'sd0,
  parameter signed [7:0] RTG_VB60 = 8'sd0
)(
  // clocks
  input  logic        clk_in,        // the input picture (clk_114)
  input  logic        clk_out,       // the HD raster (clk_148)

  // clk_in domain: the input picture
  input  logic        i_pal_hsync,
  input  logic        i_pal_vsync,
  input  logic [7:0]  i_pal_r,
  input  logic [7:0]  i_pal_g,
  input  logic [7:0]  i_pal_b,
  // OSD Video Pos VPOS, signed: 64 us steps (one 15 kHz input line),
  // positive moves the picture down (see "Video Pos VPOS")
  input  logic [7:0]  i_hd_voffset,
  // ... the RTG picture's own VPOS (same encoding), instead of i_hd_voffset there
  input  logic [7:0]  i_hd_voffset_rtg,
  // the RTG pixel strobe (minimig_virtual_top.v VGA_PIXEL, one clock per
  // pixel, blank-gated) and RTG on, synchronised
  input  logic        i_pix_stb,
  input  logic        i_rtg,

  // clk_out domain, inputs (static; i_hz60 synchronised into clk_in)
  input  logic        i_hz60,        // 60 Hz HD timing (and the chipset's NTSC geometry)
  input  logic        i_area,        // horizontal box one HD pixel wide (Area), else half (Sharp)
  input  logic        i_hd_hsync,
  input  logic        i_hd_vsync,
  input  logic        i_hd_clk,      // the HD pixel clock (one pixel = two clk_out)
  // OSD Video Pos HPOS, signed HD pixels: positive moves the picture right
  input  logic [7:0]  i_hd_hoffset,
  // ... the RTG picture's own HPOS, instead of i_hd_hoffset there
  input  logic [7:0]  i_hd_hoffset_rtg,

  // clk_out domain, outputs: per HD pixel the samples i0, i0 + 1, i0 + 2
  // ({b,g,r} each, i0 in [23:0]) of the row's line a (o_cur) and a + 1
  // (o_nxt), black outside the picture, and the box weights of i0 and
  // i0 + 2 (Q15, 32768 = 1.0; i0 + 1 gets the rest)
  output logic [71:0] o_cur,
  output logic [71:0] o_nxt,
  output logic [15:0] o_w0,
  output logic [15:0] o_w2,
  output logic        o_hd_vsync,
  output logic        o_frame_end,   // restart the HD raster (signal_generator)
  output logic        o_pix_stb,     // o_cur .. o_w2 hold a new pixel this clock
  output logic        o_line_start,  // one clock at the start of each HD line
  // the HD line's centre below the centre of line a, in 1/256 line
  output logic [7:0]  o_vphase
);

// ---------------------------------------------------------------------------
// The ring (bram_tdp, 16k words of two 24-bit samples: 24 RAMB36, as the old
// 32k x 24).  A line takes a stride of 256 << r_ws words, the smallest that
// holds the last frame's W (1684 chipset samples at 15 kHz: 1024, D = 16
// lines); line k after the restart is at (4 + k) strides, mod the ring.
// Writer and reader switch the stride at the restart.
// ---------------------------------------------------------------------------
logic        r_wea = 1'b0;
// (2026-10-09) The write address drives all ring BRAMs; in stage_combo1 that
// was one register with 8.1 ns of pure routing to a far BRAM (clk_114
// -0.147 ns).  max_fanout lets Vivado copy it next to each BRAM group
// (Quartus ignores the attribute).
(* max_fanout = 4 *) logic [13:0] r_addra = 14'd0;
logic [47:0] r_dina = 48'd0;
logic [13:0] w_addrb;
logic [47:0] w_doutb;
logic [47:0] w_douta_unused;
bram_tdp #(
  .DATA(48),
  .ADDR(14)
) upsample_blk_ram (
  .a_clk(clk_in),
  .a_wr(r_wea),
  .a_addr(r_addra),
  .a_din(r_dina),
  .a_dout(w_douta_unused),
  .b_clk(clk_out),
  .b_wr(1'b0),
  .b_addr(w_addrb),
  .b_din(48'd0),
  .b_dout(w_doutb)
);

// the stride code of a line of w samples: ceil(w / 2) words in 256 << code
function automatic logic [1:0] stride_of(logic [11:0] w);
  stride_of = (w > 12'd1024) ? 2'd2 : (w > 12'd512) ? 2'd1 : 2'd0;
endfunction

// ---------------------------------------------------------------------------
// Write side (clk_in)
// ---------------------------------------------------------------------------
// input sync edges
logic [1:0] s_pal_hsync_in = 2'd0;
logic [1:0] s_pal_vsync_in = 2'd0;
// (2026-10-29) r_pal_hneg_in reloads every copy of r_addra at the line end:
// with one flop a re-placed build (osd-int 402ea88f, ExtraTimingOpt) missed
// clk_114 by 0.139 ns on three r_addra replicas.
(* max_fanout = 16 *)
logic       r_pal_hneg_in  = 1'b0;   // input hsync falling edge: a line ends
logic       r_pal_hpos_in  = 1'b0;   // ... rising edge
logic       r_pal_vneg_in  = 1'b0;   // input vsync falling edge
always_ff @(posedge clk_in) begin
  s_pal_hsync_in <= {s_pal_hsync_in[0], i_pal_hsync};
  s_pal_vsync_in <= {s_pal_vsync_in[0], i_pal_vsync};
  r_pal_hneg_in  <= (s_pal_hsync_in == 2'b10);
  r_pal_hpos_in  <= (s_pal_hsync_in == 2'b01);
  r_pal_vneg_in  <= (s_pal_vsync_in == 2'b10);
end
// i_hz60 into clk_in (VPOS's chipset move)
(* ASYNC_REG = "TRUE" *) logic [1:0] s_hz60_in = 2'b00;
logic w_hz60_in;
assign w_hz60_in = s_hz60_in[1];
always_ff @(posedge clk_in) s_hz60_in <= {s_hz60_in[0], i_hz60};

// The chipset sample: one per CLK_28, in the clock CHIP_PH after the
// hsync's rising edge (r_ph 0 the clock after r_pal_hpos_in), from the
// hsync's end to its next start.  The bench's RGB holds each sample for
// clocks 1..4 of r_ph (crt_beamh.v's PH0, the same lock); 2 is the middle
// of that window, so the board's RGB may sit one clk_in either way
// (native-scaler-plan.md risk 1).  The hsync's end lands on r_ph 3, never a
// sample clock.
localparam logic [1:0] CHIP_PH = 2'd2;
logic [1:0] r_ph   = 2'd0;
logic       r_lact = 1'b0;   // between the hsync's end and its next start
always_ff @(posedge clk_in) begin
  r_ph <= r_pal_hpos_in ? 2'd0 : r_ph + 2'd1;
  if (r_pal_hneg_in) r_lact <= 1'b1;
  if (r_pal_hpos_in) r_lact <= 1'b0;
end

// RTG: one sample per i_pix_stb, RTG_STB_LAT clk_in later (see the parameter)
generate
// $error in a generate block is not portable (Quartus 20.1 rejects it as a
// syntax error, 10170): an instance of a module that does not exist stops
// the elaboration of a bad parameter in every tool, its name the rule
if (RTG_STB_LAT < 1) begin : g_chk_rtg_stb_lat
  PARAM_ERROR_rtg_stb_lat_must_be_ge_1 u_param_error ();
end
endgenerate
logic [RTG_STB_LAT-1:0] r_stb_d = '0;
always_ff @(posedge clk_in)
  r_stb_d <= RTG_STB_LAT'({r_stb_d, i_pix_stb});

logic w_vp_wr_reset;   // the write side's restart (Video Pos VPOS, below)
logic w_line_end;      // an input line ends: every hsync, vsync lines too
assign w_line_end = r_pal_hneg_in;

// The writer.  Sample n of a line goes to word n / 2 of its stride, even n
// in [23:0], odd in [47:24]; a pair is written at its odd sample, a lone
// last sample at the line's end.  Words past the stride are not written
// (the picture is then cropped).  Measured per frame (all latched at the
// restart, no switch inside a frame): W = r_n's largest line end (cleared
// at every hsync, so it never saturates: old fault A2), and RTG's first
// line with samples (r_top, counted from the restart's line 0) and how many
// (r_hn): the reader blacks the rest, and its rows start there (old fault
// A3: no back porch assumed).
logic        r_rtg_on = 1'b0;            // this frame is RTG
logic [1:0]  r_ws     = 2'd2;            // this frame's stride code
logic [11:0] r_n      = 12'd0;           // samples so far in this line
logic [23:0] r_even   = 24'd0;           // the pending even sample
logic [13:0] r_wbase  = 14'd0;           // this line's stride
logic [13:0] r_wnext  = 14'd0;           // the next line's
logic [11:0] r_lno    = 12'hFFF;         // this line, from the restart's line 0 (-1: the line it fell in)
logic [11:0] r_lmax   = 12'd0, r_wm  = 12'd0;   // widest line so far / the last frame's W
logic [11:0] r_top    = 12'd0, r_topm = 12'd0;  // first line with samples / the last frame's
logic [11:0] r_hn     = 12'd0, r_hm  = 12'd0;   // lines with samples / the last frame's
logic        r_seen   = 1'b0;
logic        r_nb_tgl = 1'b0;            // toggles at each line end, to clk_out (r_tph)
logic        w_smp, w_fits;
assign w_smp  = r_rtg_on ? r_stb_d[RTG_STB_LAT-1] : (r_lact && r_ph == CHIP_PH);
assign w_fits = (r_n[11:1] >> (8 + r_ws)) == 11'd0;
always_ff @(posedge clk_in) begin
  r_wea <= 1'b0;
  if (w_line_end) begin
    if (r_n[0] && w_fits) begin
      r_wea   <= 1'b1;
      r_addra <= r_wbase | 14'(r_n[11:1]);
      r_dina  <= {24'd0, r_even};
    end
    if (r_n > r_lmax) r_lmax <= r_n;
    if (r_n != 12'd0 && !r_lno[11]) begin
      if (!r_seen) r_top <= r_lno;
      r_seen <= 1'b1;
      r_hn   <= r_hn + 12'd1;
    end
    r_n      <= 12'd0;
    r_wbase  <= r_wnext;
    r_wnext  <= r_wnext + (14'd256 << r_ws);
    r_lno    <= r_lno + 12'd1;
    r_nb_tgl <= ~r_nb_tgl;
  end else if (w_smp) begin
    if (r_n[0] && w_fits) begin
      r_wea   <= 1'b1;
      r_addra <= r_wbase | 14'(r_n[11:1]);
      r_dina  <= {i_pal_b, i_pal_g, i_pal_r, r_even};
    end
    r_even <= {i_pal_b, i_pal_g, i_pal_r};
    if (r_n != 12'hFFF) r_n <= r_n + 12'd1;
  end
  if (w_vp_wr_reset) begin
    r_rtg_on <= i_rtg;
    r_ws     <= stride_of(r_lmax);
    r_wnext  <= 14'd4 << (8 + stride_of(r_lmax));
    r_lno    <= 12'hFFF;
    r_wm     <= r_lmax;
    r_topm   <= r_top;
    r_hm     <= r_hn;
    r_lmax   <= 12'd0;
    r_hn     <= 12'd0;
    r_seen   <= 1'b0;
  end
end

// ---------------------------------------------------------------------------
// Video Pos VPOS (bench crt_run.sh legs vpos*; golden.sh vp*, vm*, vchg).
// VPOS s moves the restart by s input lines (2s at 31 kHz): s < 0 |s| lines
// after the real negedge at its offset in the line (r_vp_p0), s > 0 s lines
// before the next one, predicted from two fields back (r_vp_n2, r_vp_p1), so
// interlaced fields still interleave.  The HD frame (~749 lines) must still
// hold its vsync: a restart under N - M input lines after the last one is
// deferred there, none waits past N + M, and one under N / 2 is ignored (N:
// the last field's lines, M = VP_M, 2M at 31 kHz); bigger moves glide M
// lines a frame.  VPOS 0 is the real negedge (r_vp_real) unless the last
// restart was virtual; the first three fields use it (nothing measured).
// Decisions are taken at input hsyncs, never near a vsync edge, so clk_out
// sees a settled r_vp_real; other restarts toggle r_vp_tgl into clk_out.
// ---------------------------------------------------------------------------
localparam signed [11:0] VP_M = 12'sd5;
// the chipset adds its centring move to VPOS (RATIO_VB*)
logic [7:0]  r_vp_bias  = 8'd0;
always_ff @(posedge clk_in)
  r_vp_bias <= r_rtg_on ? 8'd0 : w_hz60_in ? RATIO_VB60 : RATIO_VB50;
// RTG adds its move in input lines, after VPOS's 31 kHz doubling
logic [7:0]  r_vp_lb    = 8'd0;
always_ff @(posedge clk_in)
  r_vp_lb <= !r_rtg_on ? 8'd0 : w_hz60_in ? RTG_VB60 : RTG_VB50;
logic [7:0]  r_vp_s     = 8'd0;     // VPOS, taken at each input hsync
logic [1:0]  r_vp_seen  = 2'd0;     // real vsync negedges seen (to 3)
logic [1:0]  r_vp_seenl = 2'd0;     // ... taken at each input hsync
logic [10:0] r_vp_cnt   = 11'd0;    // input hsyncs since the real negedge
logic [12:0] r_vp_cyc   = 13'h1FFF; // clk_in since the last input hsync
logic [10:0] r_vp_n1    = 11'd0;    // input hsyncs in the last field
logic [10:0] r_vp_n2    = 11'd0;    // ... in the one before
logic [12:0] r_vp_p0    = 13'd0;    // this field's negedge, clk_in after its line's hsync
logic [12:0] r_vp_p1    = 13'd0;    // ... the last field's
logic [10:0] r_vp_n     = 11'd0;    // r_vp_n1 taken at each input hsync
logic        r_vp_dbl   = 1'b0;     // 31 kHz input (> 400 lines a field)
logic [10:0] r_vp_since = 11'h7FF;  // input hsyncs since the restart's line
logic        r_vp_fline = 1'b0;     // a restart happened in this input line
logic        r_vp_pend  = 1'b0;     // a restart deferred (frame too short)
logic        r_vp_hsd   = 1'b0;     // the clock after an input hsync
logic        r_vp_real  = 1'b1;     // the next restart is the real negedge
logic        r_vp_vlast = 1'b0;     // the last restart was a virtual one
logic signed [11:0] r_vp_tgt = 12'sd0;  // target: input hsyncs since the negedge
logic [12:0] r_vp_ph    = 13'd0;    // ... and clk_in after that hsync
logic        r_vp_lvl   = 1'b0;     // at or past the target
logic        r_vp_fire  = 1'b0;     // a restart other than the real negedge
logic        r_vp_tgl   = 1'b0;     // toggles with r_vp_fire, to clk_out
logic signed [11:0] r_vp_lo = 12'sd0, r_vp_hi = 12'sd0, r_vp_half = 12'sd0;

logic signed [10:0] w_vp_su;   // the move in input lines
logic               w_vp_zero, w_vp_free, w_vp_ok, w_vp_wd, w_vp_lvl, w_vp_x, w_vp_realf;
logic signed [11:0] w_vp_g;
assign w_vp_su    = (r_vp_dbl ? {{2{r_vp_s[7]}}, r_vp_s, 1'b0} : {{3{r_vp_s[7]}}, r_vp_s}) +
                    {{3{r_vp_lb[7]}}, r_vp_lb};
assign w_vp_zero  = (w_vp_su == 11'sd0) || (r_vp_seenl != 2'd3);
assign w_vp_free  = w_vp_zero && !r_vp_vlast;   // the real negedge, no rules
assign w_vp_g     = {1'b0, r_vp_since};
assign w_vp_ok    = w_vp_g >= r_vp_lo;                                          // late enough
assign w_vp_wd    = (w_vp_g >= r_vp_hi) && (r_vp_seenl >= 2'd2) && !w_vp_free;  // waited too long
assign w_vp_lvl   = ($signed({1'b0, r_vp_cnt}) > r_vp_tgt) ||
                    ($signed({1'b0, r_vp_cnt}) == r_vp_tgt && r_vp_cyc >= r_vp_ph);
// this field's target: the real negedge (VPOS 0), or the virtual one
assign w_vp_x     = w_vp_zero ? r_pal_vneg_in : (w_vp_lvl && !r_vp_lvl);
assign w_vp_realf = r_pal_vneg_in && r_vp_real;
assign w_vp_wr_reset = w_vp_realf || r_vp_fire;

// A mode change (RTG on / off, 15 <-> 31 kHz) jumps (Paul 2026-12-18, Q6):
// the window rules would still use the old field length (PAL -> RTG 720p:
// 314-line HD frames, then a 9-line-a-frame glide, ~15 frames the monitor
// drops), so the next fields restart at the real negedge, no rules, as at
// power-up (r_vp_seen 0, r_vp_vlast 0), and VPOS / RTG_VB move from there.
logic r_vp_rtgd = 1'b0, r_vp_dbld = 1'b0;
wire  w_vp_mchg = (i_rtg != r_vp_rtgd) || (r_vp_dbl != r_vp_dbld);
always_ff @(posedge clk_in) begin
  r_vp_rtgd <= i_rtg;
  r_vp_dbld <= r_vp_dbl;
end

// Measure: where the input is (hsyncs since the real negedge, clk_in since
// the hsync), and at each real negedge the last two fields
always_ff @(posedge clk_in) begin
  r_vp_cyc <= (r_vp_cyc != 13'h1FFF) ? r_vp_cyc + 13'd1 : r_vp_cyc;
  if (r_pal_hneg_in) begin
    r_vp_cyc <= 13'd0;
    if (r_vp_cnt != 11'h7FF) r_vp_cnt <= r_vp_cnt + 11'd1;
  end
  if (r_pal_vneg_in) begin
    r_vp_cnt  <= 11'd0;
    r_vp_n1   <= r_vp_cnt;
    r_vp_n2   <= r_vp_n1;
    r_vp_p0   <= r_vp_cyc;
    r_vp_p1   <= r_vp_p0;
    if (r_vp_seen != 2'd3) r_vp_seen <= r_vp_seen + 2'd1;
  end
  if (w_vp_mchg) r_vp_seen <= 2'd0;
end

// Decide: the decision inputs, taken at each input hsync; the window, the
// choice of the real negedge (r_vp_real), the target
always_ff @(posedge clk_in) begin
  r_vp_hsd <= r_pal_hneg_in;
  if (r_pal_hneg_in) begin
    r_vp_s     <= (i_rtg ? i_hd_voffset_rtg : i_hd_voffset) + r_vp_bias;
    r_vp_seenl <= r_vp_seen;
    r_vp_n     <= r_vp_n1;
    r_vp_dbl   <= (r_vp_n1 > 11'd400);
    r_vp_fline <= 1'b0;
    r_vp_since <= r_vp_fline ? 11'd0 : (r_vp_since != 11'h7FF) ? r_vp_since + 11'd1 : r_vp_since;
  end
  // r_vp_since counts from the line after the restart's: a restart in the
  // line where it reaches X is X + 1 lines after the last one
  r_vp_lo   <= $signed({1'b0, r_vp_n}) - (r_vp_dbl ? 2 * VP_M + 1 : VP_M + 1);   // N - M - 1
  r_vp_hi   <= $signed({1'b0, r_vp_n}) + (r_vp_dbl ? 2 * VP_M - 1 : VP_M - 1);   // N + M - 1
  r_vp_half <= $signed({2'b0, r_vp_n[10:1]});
  if (r_vp_hsd)
    r_vp_real <= w_vp_free || (w_vp_zero && w_vp_ok && !w_vp_wd);

  // the target
  if (w_vp_su[10]) begin
    r_vp_tgt <= -$signed({w_vp_su[10], w_vp_su});
    r_vp_ph  <= r_vp_p0;
  end else begin
    r_vp_tgt <= $signed({1'b0, r_vp_n2}) - $signed({w_vp_su[10], w_vp_su});
    r_vp_ph  <= r_vp_p1;
  end
  r_vp_lvl <= w_vp_lvl;

  // a restart in this line (after the hsync's clear above: it wins)
  if (w_vp_realf || r_vp_fire)
    r_vp_fline <= 1'b1;
end

// Fire: the restarts other than the real negedge
always_ff @(posedge clk_in) begin
  r_vp_fire <= 1'b0;
  // a deferred or replaced restart keeps the target's place in the line
  // (r_vp_ph), so every frame sits a whole number of lines from it (and
  // interlaced fields keep their half-line offset while gliding)
  if (!r_vp_fline && !r_vp_fire && !w_vp_realf &&
      ((w_vp_x && !w_vp_zero && w_vp_ok) ||
       ((r_vp_pend && w_vp_ok || w_vp_wd) && r_vp_cyc >= r_vp_ph)))
    r_vp_fire <= 1'b1;
  if (w_vp_x && !w_vp_ok && w_vp_g >= r_vp_half && !w_vp_free)
    r_vp_pend <= 1'b1;
  if (w_vp_realf || r_vp_fire) begin
    r_vp_pend  <= 1'b0;
    r_vp_vlast <= r_vp_fire;
  end
  if (w_vp_mchg) begin
    r_vp_pend  <= 1'b0;
    r_vp_vlast <= 1'b0;
  end
  if (r_vp_fire) r_vp_tgl <= ~r_vp_tgl;
end


// ---------------------------------------------------------------------------
// Read side (clk_out)
// ---------------------------------------------------------------------------
// the input vsync's falling edge (the read side's restart, r_vp_real)
(* ASYNC_REG = "TRUE" *) logic [2:0] s_pal_vsync;
logic r_pal_vneg = 1'b0;
always_ff @(posedge clk_out) begin
  s_pal_vsync <= {s_pal_vsync[1:0], i_pal_vsync};
  r_pal_vneg  <= (s_pal_vsync[2:1] == 2'b10);
end

// the restart: the real negedge while r_vp_real, or a toggle of r_vp_tgl
(* ASYNC_REG = "TRUE" *) logic [1:0] s_vp_real_o = 2'b11;
(* ASYNC_REG = "TRUE" *) logic [2:0] s_vp_tgl_o  = 3'b000;
logic w_vp_virt_o, w_vp_ev_o;
logic r_frame_end = 1'b0;
always_ff @(posedge clk_out) begin
  s_vp_real_o <= {s_vp_real_o[0], r_vp_real};
  s_vp_tgl_o  <= {s_vp_tgl_o[1:0], r_vp_tgl};
  r_frame_end <= w_vp_ev_o;
end
assign w_vp_virt_o = (s_vp_tgl_o[2] != s_vp_tgl_o[1]);
assign w_vp_ev_o   = (r_pal_vneg && s_vp_real_o[1]) || w_vp_virt_o;
assign o_frame_end = r_frame_end;

// HD hsync's falling edge (the next line)
(* ASYNC_REG = "TRUE" *) logic [1:0] s_hd_hsync;
logic hd_hsync_negedge = 1'b0;
always_ff @(posedge clk_out) begin
  s_hd_hsync       <= {s_hd_hsync[0], i_hd_hsync};
  hd_hsync_negedge <= (s_hd_hsync == 2'b10);
end

// the writer's line-end toggle (r_nb_tgl) into clk_out: w_toggle, an input
// line ended
(* ASYNC_REG = "TRUE" *) logic [2:0] s_nb_o = 3'd0;
logic w_toggle;
assign w_toggle = (s_nb_o[2] != s_nb_o[1]);
always_ff @(posedge clk_out) s_nb_o <= {s_nb_o[1:0], r_nb_tgl};

// The frame's measurements and stride, read as they are at the HD line
// starts: they change only at the write side's restart, which the read side
// sees a synchroniser later (in the HD vertical blank), so wherever they are
// shown they have long settled (wizard.xdc bounds the clk_114 -> clk_148
// path).  RTG on through a synchroniser.
(* ASYNC_REG = "TRUE" *) logic [1:0] s_rtg_o = 2'b00;
logic        r_rtg_o = 1'b0;
logic [1:0]  r_ws_o  = 2'd2;
logic [11:0] r_w_o = 12'd0, r_top_o = 12'd0, r_h_o = 12'd0;
always_ff @(posedge clk_out) begin
  s_rtg_o <= {s_rtg_o[0], r_rtg_on};
  r_rtg_o <= s_rtg_o[1];
  if (hd_hsync_negedge) begin
    r_ws_o  <= r_ws;
    r_w_o   <= r_wm;
    r_top_o <= r_topm;
    r_h_o   <= r_hm;
  end
end

// ---------------------------------------------------------------------------
// Vertical stepping (findings/scaler/plan.md step 4).  y, in input lines
// since the restart's first written line, steps dy per HD line (chipset
// 2/5 PAL, 1/3 NTSC; RTG 1); the line shows a = floor(y) (o_cur) and a + 1
// (o_nxt) at phase frac(y) (o_vphase).  Down a frame the chipset reader
// falls ~12 lines behind (60 Hz ~10) and must keep 2 <= lag <= 15: y0 = YB
// - p, p = 1 - r_tph the restart's time to the next line, keeps the lag the
// same in every field and interleaves them.  RTG: row 0 of the window (frame
// line VT_TOP) shows the frame's first line with samples (r_top_o), and only
// its r_h_o lines are shown.
// ---------------------------------------------------------------------------
localparam int VT_TOP = 15;   // pal_to_ddr's PAL_VT_TOP: the window's first frame line
logic [23:0]        r_tph = 24'd0;    // input-line fraction since the last toggle
logic signed [31:0] r_y0  = 32'sd0;   // y of HD line 0 if the restart were now
logic signed [31:0] r_yn  = 32'sd0;   // y of the next HD line
logic [4:0]         r_ryg = 5'd0;     // clocks since a restart, to 31
logic [7:0]         r_vph = 8'd0;     // this HD line's phase
`ifndef SYNTHESIS
// this HD line's y, for sim/hdmi_upsample/tb_crt_frame only (a = r_yl[31:20])
/* verilator lint_off UNUSEDSIGNAL */
logic [31:0]        r_yl  = 32'd0;
/* verilator lint_on UNUSEDSIGNAL */
`endif
always_ff @(posedge clk_out) begin
  r_tph <= w_toggle ? 24'd0 : r_tph + RATIO_TPH;
  r_y0  <= r_rtg_o ? -(32'sd1 <<< 20) * VT_TOP
                   : 32'((i_hz60 ? RATIO_YB60 : RATIO_YB50) - (30'sd1 <<< 20)) + $signed({12'd0, r_tph[23:4]});
  if (r_ryg != 5'd31) r_ryg <= r_ryg + 5'd1;
  // The restart's first HD hsync falling edge belongs to line 0 -- except a
  // spurious one a few clocks after the restart (the generator restarts mid
  // hsync), which must not use up line 0's y: none counts within 31 clocks.
  if (w_vp_ev_o) begin
    r_yn  <= r_y0;
    r_ryg <= 5'd0;
  end else if (hd_hsync_negedge && r_ryg == 5'd31)
    r_yn  <= r_yn + (r_rtg_o ? 32'sd1 <<< 20 : 32'(i_hz60 ? RATIO_STEP60 : RATIO_STEP50));
end
assign o_vphase = r_vph;

// The row's two lines: their strides (line k after the restart at 4 + k)
// and whether the picture has them (chipset: a >= 0; RTG: 0 <= a < H).
// r_lc .. r_nv follow r_yn (the next HD line's y) and are taken at the HD
// line's start.
logic signed [11:0] w_a;
assign w_a = r_yn[31:20];
logic signed [12:0] r_lc   = 13'sd0;
logic [13:0]        r_cb   = 14'd0;
logic               r_cv   = 1'b0, r_nv = 1'b0;
logic [13:0]        r_bcur = 14'd0, r_bnxt = 14'd0;   // this HD line's strides, a and a + 1
logic               r_rowc = 1'b0, r_rown = 1'b0;     // ... shown
logic               r_line_start = 1'b0;
always_ff @(posedge clk_out) begin
  r_lc <= w_a + (r_rtg_o ? $signed({1'b0, r_top_o}) : 13'sd0);
  r_cb <= 14'(r_lc + 13'sd4) << (8 + r_ws_o);
  r_cv <= (w_a >= 0) && (!r_rtg_o || w_a < $signed({1'b0, r_h_o}));
  r_nv <= (w_a >= -1) && (!r_rtg_o || w_a + 12'sd1 < $signed({1'b0, r_h_o}));
  r_line_start <= hd_hsync_negedge;
  if (hd_hsync_negedge) begin
    r_bcur <= r_cb;
    r_bnxt <= r_cb + (14'd256 << r_ws_o);
    r_rowc <= r_cv;
    r_rown <= r_nv;
    r_vph  <= r_yn[19:12];
`ifndef SYNTHESIS
    r_yl   <= r_yn;
`endif
  end
end
assign o_line_start = r_line_start;

// ---------------------------------------------------------------------------
// Horizontal (native-scaler-plan.md 2.4; nat_model.py hweights is the
// definition).  Per HD pixel n the left edge of its box, lo = c0 + n dx -
// b / 2 in Q24 samples (b = dx / 2 Sharp, dx Area), taps i0 = floor(lo),
// i0 + 1, i0 + 2, weights w0 = min(1, (i0 + 1 - lo) G), w2 = min(1 - w0,
// max(0, lo + b - (i0 + 2)) G), G = 1 / b in Q16, Q15 out.  Constant
// geometry (S2): the chipset at the true PAR, dx 20/13 PAL (2.6 HD px per
// lowres pixel) and 14/9 NTSC (2.571), its standard window (DIW lowres
// 129..448) centred; RTG 1:1, W centred.
// ---------------------------------------------------------------------------
localparam logic [63:0] Q = 64'd1 << 24;
localparam logic [25:0] DX50 = 26'((40 * Q + 13) / 26);
localparam logic [25:0] DX60 = 26'((28 * Q + 9) / 18);
localparam logic [25:0] DXR  = 26'(Q);
// G = 1 / b, Q16, rounded: chipset {PAL, NTSC} x {Sharp, Area}; RTG
// Sharp 2^17, Area 2^16
localparam logic [19:0] G50S = 20'(((64'd1 << 41) + (DX50 >> 1)) / (2 * (DX50 >> 1)));
localparam logic [19:0] G50A = 20'(((64'd1 << 41) + DX50) / (2 * DX50));
localparam logic [19:0] G60S = 20'(((64'd1 << 41) + (DX60 >> 1)) / (2 * (DX60 >> 1)));
localparam logic [19:0] G60A = 20'(((64'd1 << 41) + DX60) / (2 * DX60));
// The chipset's c0, HD pixel 0's centre in samples: nat_model.py's (PAL
// 2238/13, NTSC 1451/9 in the bench line's samples), less the 282 samples
// from the bench line's start to this writer's sample 0 (the hsync's end,
// sim/hdmi_upsample/tb_crt_frame.v: hsync hpos 37..69, the syncs 6 clk_in
// behind the RGB here).  The accumulator starts at the HD hsync's end, XP
// pixels before HD pixel 0: V = c0 - b / 2 - XP dx.
localparam logic [63:0] C050 = (2238 * 2 * Q + 13) / 26 - 282 * Q;
localparam logic [63:0] C060 = (1451 * 2 * Q + 9) / 18 - 282 * Q;
localparam logic [63:0] V50S = C050 - 64'(DX50 >> 2) - 64'(XP50) * 64'(DX50);
localparam logic [63:0] V50A = C050 - 64'(DX50 >> 1) - 64'(XP50) * 64'(DX50);
localparam logic [63:0] V60S = C060 - 64'(DX60 >> 2) - 64'(XP60) * 64'(DX60);
localparam logic [63:0] V60A = C060 - 64'(DX60 >> 1) - 64'(XP60) * 64'(DX60);

// the geometry registers (static per frame)
logic [25:0]        r_dx = DX50;   // dx, Q24
logic [25:0]        r_bq = DX50;   // b, Q24
logic [19:0]        r_g  = G50S;
logic signed [37:0] r_v  = 38'sd0; // lo at the HD hsync's end
logic [13:0]        r_mask = 14'h3FF;   // a word's bits in the stride
logic signed [12:0] w_rx0;   // RTG: x0 = (1280 - W) / 2, the picture's first HD pixel
logic signed [13:0] w_rxs;   // ... -(x0 + XP): the sample at the HD hsync's end
assign w_rx0 = $signed(13'd1280 - {1'b0, r_w_o}) >>> 1;
assign w_rxs = -($signed({w_rx0[12], w_rx0}) + 14'(i_hz60 ? XP60 : XP50));
always_ff @(posedge clk_out) begin
  r_dx   <= r_rtg_o ? DXR : i_hz60 ? DX60 : DX50;
  r_bq   <= i_area ? r_dx : r_dx >> 1;
  r_g    <= r_rtg_o ? (i_area ? 20'd65536 : 20'd131072) :
            i_hz60  ? (i_area ? G60A : G60S) : (i_area ? G50A : G50S);
  // RTG: c0 = 0.5 - x0, b / 2 = 1/4 (Sharp) or 1/2 (Area)
  r_v    <= r_rtg_o ? {w_rxs, 24'd0} + (i_area ? 38'd0 : 38'd4194304) :
            38'(i_hz60 ? (i_area ? V60A : V60S) : (i_area ? V50A : V50S));
  r_mask <= (14'd256 << r_ws_o) - 14'd1;
end

// The pixel pipeline, one step per HD pixel (w_upd, the update clock outside
// the HD hsync).  The ring's port B serves two reads per HD pixel: line a's
// word in the update clock (w_hdfall), line a + 1's in the other.  Each line
// keeps a window of two words (4 samples) holding the taps, i0 / 2 and
// i0 / 2 + 1; dx <= 2 moves it at most one word a pixel, so each pixel
// reads i0 / 2 + 1 and shifts it in when i0 / 2 moved.  The first pixel
// after a jump (the line's start, an HPOS catch-up) leaves the window stale
// until i0 / 2 moves once; that is ~150 pixels before the window.
//   E0  lo (HPOS: held |HPOS| pixels at the line's start, or stepped twice)
//   E1  read addresses, taps' validity, the overlaps
//   E2  products (overlap x G)            the reads
//   E3  rounded                           the windows
//   E4  w0, w2 clamped to 1               the taps (gamma), black outside
//   E5  w2 <= 1 - w0                      outputs
logic        r_hd_clk_ = 1'b0;
logic        w_hdfall, w_upd;
assign w_hdfall = (r_hd_clk_ == 1'b1 && i_hd_clk == 1'b0);   // the update clock, sync or not
assign w_upd    = w_hdfall && ~i_hd_hsync;

// E0
logic signed [7:0]  w_hoff;
assign w_hoff = r_rtg_o ? i_hd_hoffset_rtg : i_hd_hoffset;
logic signed [37:0] r_lo   = 38'sd0;
logic [7:0]         r_hk   = 8'd0;    // pixels of HPOS left to apply
logic               r_hdbl = 1'b0;    // ... by double steps (HPOS < 0)
always_ff @(posedge clk_out) begin
  r_hd_clk_ <= i_hd_clk;
  if (hd_hsync_negedge) begin
    r_lo   <= r_v;
    r_hk   <= w_hoff[7] ? 8'(-w_hoff) : w_hoff;
    r_hdbl <= w_hoff[7];
  end else if (w_upd) begin
    if (r_hk != 8'd0) begin
      r_hk <= r_hk - 8'd1;
      if (r_hdbl) r_lo <= r_lo + $signed({11'd0, r_dx, 1'b0});
    end else
      r_lo <= r_lo + $signed({12'd0, r_dx});
  end
end

// E1
logic signed [13:0] w_i0;
logic signed [12:0] w_wd;
logic [13:0]        w_rw;
logic signed [26:0] w_ov2;
assign w_i0  = r_lo[37:24];
assign w_wd  = w_i0[13:1];
assign w_rw  = 14'(w_wd + 13'sd1) & r_mask;
assign w_ov2 = $signed({3'd0, r_lo[23:0]}) + $signed({1'b0, r_bq}) - 27'sd33554432;
logic [13:0]        r_acur = 14'd0, r_anxt = 14'd0;
logic signed [12:0] r_wl   = 13'sd0;
logic               r_adv1 = 1'b0, r_adv2 = 1'b0;
logic               r_i0b1 = 1'b0, r_i0b2 = 1'b0, r_i0b3 = 1'b0;
logic [2:0]         r_tv1  = 3'd0, r_tv2  = 3'd0, r_tv3  = 3'd0;   // taps inside [0, W)
logic [24:0]        r_ov0  = 25'd0;
logic [23:0]        r_ov2  = 24'd0;
// E2, E3, E4
(* use_dsp = "yes" *) logic [44:0] r_m0 = 45'd0;
(* use_dsp = "yes" *) logic [43:0] r_m2 = 44'd0;
logic [44:0]        r_p0  = 45'd0, r_p2 = 45'd0;
logic [15:0]        r_w04 = 16'd0, r_w24 = 16'd0;
logic [47:0]        r_dcur = 48'd0, r_dnxt = 48'd0;   // port B's words, line a / a + 1
logic [47:0]        r_c0 = 48'd0, r_c1 = 48'd0, r_n0 = 48'd0, r_n1 = 48'd0;   // the windows
logic [71:0]        r_cur4 = 72'd0, r_nxt4 = 72'd0;
logic               r_hdf_q = 1'b0;
assign w_addrb = w_hdfall ? r_acur : r_anxt;

// the taps of a window (i0 even: word 0 low, high, word 1 low; odd: one up)
function automatic logic [71:0] taps(logic [47:0] w0, logic [47:0] w1, logic odd,
                                     logic [2:0] ok, logic row);
  logic [71:0] t;
  t = odd ? {w1, w0[47:24]} : {w1[23:0], w0};
  taps = {(ok[2] && row) ? t[71:48] : 24'd0, (ok[1] && row) ? t[47:24] : 24'd0,
          (ok[0] && row) ? t[23:0] : 24'd0};
endfunction

always_ff @(posedge clk_out) begin
  r_hdf_q <= w_hdfall;
  if (w_hdfall) r_dnxt <= w_doutb;   // read in the clock before (r_anxt)
  if (r_hdf_q)  r_dcur <= w_doutb;   // read in the update clock (r_acur)
  if (w_upd) begin
    // E1
    r_acur <= r_bcur | w_rw;
    r_anxt <= r_bnxt | w_rw;
    r_wl   <= w_wd;
    r_adv1 <= (w_wd != r_wl);
    r_i0b1 <= w_i0[0];
    // the taps inside the line's samples, [0, W) (S5 adds the chipset's
    // side window here: Edges CRT / Full, two sample constants)
    r_tv1  <= {w_i0 >= -14'sd2 && w_i0 + 14'sd2 < $signed({2'b0, r_w_o}),
               w_i0 >= -14'sd1 && w_i0 + 14'sd1 < $signed({2'b0, r_w_o}),
               w_i0 >=  14'sd0 && w_i0          < $signed({2'b0, r_w_o})};
    r_ov0  <= 25'h1000000 - {1'b0, r_lo[23:0]};
    r_ov2  <= w_ov2[26] ? 24'd0 : w_ov2[23:0];
    // E2
    r_m0   <= r_ov0 * r_g;
    r_m2   <= r_ov2 * r_g;
    r_adv2 <= r_adv1;
    r_i0b2 <= r_i0b1;
    r_tv2  <= r_tv1;
    // E3
    r_p0   <= r_m0 + 45'd16777216;
    r_p2   <= {1'b0, r_m2} + 45'd16777216;
    if (r_adv2) begin
      r_c0 <= r_c1;
      r_n0 <= r_n1;
    end
    r_c1   <= r_dcur;
    r_n1   <= r_dnxt;
    r_i0b3 <= r_i0b2;
    r_tv3  <= r_tv2;
    // E4
    r_w04  <= (r_p0[44:25] >= 20'd32768) ? 16'd32768 : r_p0[40:25];
    r_w24  <= (r_p2[44:25] >= 20'd32768) ? 16'd32768 : r_p2[40:25];
    r_cur4 <= taps(r_c0, r_c1, r_i0b3, r_tv3, r_rowc);
    r_nxt4 <= taps(r_n0, r_n1, r_i0b3, r_tv3, r_rown);
    // E5
    o_w0   <= r_w04;
    o_w2   <= (r_w24 > 16'd32768 - r_w04) ? 16'd32768 - r_w04 : r_w24;
    o_cur  <= r_cur4;
    o_nxt  <= r_nxt4;
  end
end
// crt_post samples o_cur .. o_w2 in the update clock (they hold the pixel
// made one update earlier)
assign o_pix_stb = w_upd;

// ---------------------------------------------------------------------------
// o_hd_vsync: the HD vsync, two clk_out later (the generator's vsync lines sit
// against its active window as the display needs them; until 2026-10-27 this
// delayed it 10 HD lines to suit adv_ddr's own regenerated DE)
// ---------------------------------------------------------------------------
(* ASYNC_REG = "TRUE" *) logic [1:0] s_hd_vsync;
always_ff @(posedge clk_out)
  s_hd_vsync <= {s_hd_vsync[0], i_hd_vsync};
assign o_hd_vsync = s_hd_vsync[1];

endmodule
