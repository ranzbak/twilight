`timescale 1ns / 1ps
// pal_to_hd_upsample: the line-buffer ring between the Amiga picture (clk_in,
// clk_114, 15 / 31 kHz lines, or RTG) and the 720p raster (clk_out,
// clk_148): the native-pixel scaler (findings/hdmi/native-scaler-plan.md,
// stages S1..S5).
//
// The write side stores the input's own samples, two to a ring word: the
// chipset one per CLK_28 (4 clk_in, phase-locked to the hsync), RTG one per
// pixel strobe; every input line advances the ring.  It measures each
// frame's W (samples of the widest line), and RTG's first line and lines.
// The sequencer turns RTG's measurements into the next frame's geometry
// (square pixels filling the height, centred, inside the genlock band) and
// the restart move that keeps the ring's lag 2..; so it does for the
// chipset's native 31 kHz modes (dy = q: the whole field, no drift; on
// openaars the scandoubler is always off, minimig.v); the chipset at 15 kHz
// has constants: Aspect 4:3 (true PAR) or Fill (the old width), Edges CRT
// (352 lowres pixels around the standard window) or Full.  Use Area for
// superhires (Sharp's box is narrower than its sample; see "Horizontal").
// The read side steps a fractional source x per HD pixel (dx samples) and a
// fractional source y per HD line (dy lines), and hands crt_post the three
// samples around x on the two lines around y with the horizontal box
// weights and the vertical ones; crt_post blends them in linear light.
// Both sides restart at the input vsync, or at the virtual one VPOS (and
// the geometry's move) sets; o_frame_end restarts the HD raster with them.
// Benches: sim/hdmi_upsample (scaler_run.sh, crt_run.sh, run.sh;
// nat_model.py / nat_seq.py are the reference).
module pal_to_hd_upsample #(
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
  // one clock later (akiko.vhd's CLUT register), and so does their strobe
  parameter int unsigned RTG_STB_LAT = 1,
  // the ring's words (two samples each): 12288 (18 RAMB36) or 16384 (24, the
  // genlock bands as before 2026-12-30).  See "The ring"
  parameter int unsigned RING_WORDS = 12288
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
  // OSD Aspect Fill: the chipset's 15 kHz picture at the old width (3.2 /
  // 3.56 HD px per lowres pixel), else 4:3 (its true PAR, 2.6 / 2.571)
  input  logic        i_fill,
  // OSD Edges Full: the chipset's 15 kHz line shown whole, else CRT (the
  // 352 lowres pixels around the standard window, black outside)
  input  logic        i_edge_full,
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
  // the HD line's centre below the centre of line a, in 1/256 line (the
  // beam kernels' SWROM address)
  output logic [7:0]  o_vphase,
  // the HD line's vertical box weights of lines a and a + 1 (kernels 0 / 1,
  // Q15, 32768 = 1.0; static per HD line)
  output logic [15:0] o_lw0,
  output logic [15:0] o_lw1
);

// The chipset's vertical (findings/scaler/plan.md step 4): source lines per
// HD line and the y of HD line 0 (YB, see "Vertical stepping"), in 1/2^20
// line, and the restart's move (VPOS units, input lines; negative = later).
// YB and VB put the whole window, lines 24..311 (PAL) / 22..261 (NTSC) with
// the overscan, on the 720 rows that DE shows (frame lines 15..,
// signal_generator PAL_VT_TOP), every line its full 2.5 / 3 rows: row 0's
// centre at source line 24.2 / 22.1667 (nat_model.py; Paul 2026-12-18).  YB
// is set inside the phase bucket nat_model.py's y falls in (scaler_run.sh
// nat*: the RTL = the model).  The sequencer's formulas give the same VB
// and YB on the chipset's inputs (nat_seq.py consistency).  RTG takes all
// of it from the sequencer.
localparam logic [29:0] RATIO_STEP50 = 30'd419430;   // 2/5: 288 -> 720 (2.5x)
localparam logic [29:0] RATIO_STEP60 = 30'd349525;   // 1/3: 240 -> 720 (3x)
localparam logic signed [29:0] RATIO_YB50 = -30'sd1811793;   // -1.7279 lines
localparam logic signed [29:0] RATIO_YB60 = -30'sd1846362;   // -1.7608
localparam logic signed [7:0]  RATIO_VB50 = -8'sd14;
// NTSC: -14 / YB -2.7608 until S3; the sequencer's rule (the lag's minimum
// 2..3 lines) takes the restart a line earlier, YB a line on: the same
// lines and phases, the lag 2..12 (was 3..13)
localparam logic signed [7:0]  RATIO_VB60 = -8'sd13;
// clk_out per input line, as 2^24 / T_line: T = 7264 clk_in (227 CCK, PAL
// and NTSC alike on this core) = 9509.3 clk_out (the chipset's y only)
localparam logic [23:0] RATIO_TPH = 24'd1764;
// the chipset's vertical box gains Gy = 1 / (k dy), Q16 (sharp k 1/2, area 1)
localparam logic [19:0] GY50S = 20'd327680, GY50A = 20'd163840;   // 5, 2.5
localparam logic [19:0] GY60S = 20'd393216, GY60A = 20'd196608;   // 6, 3

// ---------------------------------------------------------------------------
// The ring: RING_WORDS words of two 24-bit samples.  The lines lie one after
// another without gaps, each exactly as long as it is (PAL and NTSC at 15
// kHz: 842 words, 14.6 lines in 12288 words where the reader needs 14.4; RTG
// blank lines take none), and wrap at the end of the ring.  Where a line
// starts is in a table of 64, by its number after the restart (r_lno).
// 12288 words are two memories, 8192 and 4096 deep, both a power of two so
// that every tool maps them without spare block RAM.
// ---------------------------------------------------------------------------
generate
if (RING_WORDS != 12288 && RING_WORDS != 16384) begin : g_chk_ring_words
  PARAM_ERROR_ring_words_must_be_12288_or_16384 u_param_error ();
end
endgenerate
logic        r_wea = 1'b0;
// (2026-10-09) The write address drives all ring BRAMs; in stage_combo1 that
// was one register with 8.1 ns of pure routing to a far BRAM (clk_114
// -0.147 ns).  max_fanout lets Vivado copy it next to each BRAM group
// (Quartus ignores the attribute).
(* max_fanout = 4 *) logic [13:0] r_addra = 14'd0;   // the word written last
logic [47:0] r_dina = 48'd0;
logic [13:0] w_addrb;
logic [47:0] w_doutb, w_doutb_lo, w_doutb_hi;
logic [47:0] w_douta_lo_unused, w_douta_hi_unused;
logic        r_ring_hi = 1'b0; // port B's last read was in the upper memory
always_ff @(posedge clk_out) r_ring_hi <= w_addrb[13];
assign w_doutb = r_ring_hi ? w_doutb_hi : w_doutb_lo;
bram_tdp #(
  .DATA(48),
  .ADDR(13)
) upsample_blk_ram (
  .a_clk(clk_in),
  .a_wr(r_wea && !r_addra[13]),
  .a_addr(r_addra[12:0]),
  .a_din(r_dina),
  .a_dout(w_douta_lo_unused),
  .b_clk(clk_out),
  .b_wr(1'b0),
  .b_addr(w_addrb[12:0]),
  .b_din(48'd0),
  .b_dout(w_doutb_lo)
);
localparam int unsigned HI_AW = (RING_WORDS == 16384) ? 13 : 12;
bram_tdp #(
  .DATA(48),
  .ADDR(HI_AW)
) upsample_blk_ram_hi (
  .a_clk(clk_in),
  .a_wr(r_wea && r_addra[13]),
  .a_addr(r_addra[HI_AW-1:0]),
  .a_din(r_dina),
  .a_dout(w_douta_hi_unused),
  .b_clk(clk_out),
  .b_wr(1'b0),
  .b_addr(w_addrb[HI_AW-1:0]),
  .b_din(48'd0),
  .b_dout(w_doutb_hi)
);

// a ring address plus -1 .. 1024 back into the ring: past its end (12288 ..
// 13311, a[11] 0) to its start, -1 (16383, a[11] 1) to its last word
function automatic logic [13:0] wrap(logic [13:0] a);
  wrap = {(RING_WORDS == 12288 && a[13:12] == 2'd3) ? {a[11], 1'b0} : a[13:12], a[11:0]};
endfunction

// The genlock band of a frame whose widest line has w samples (see "The
// sequencer"): how many lines the reader may gain or lose on the writer in a
// frame, so that the lines between them (the band + 4 at most) fit the ring.  A
// mode that needs more is shown with fewer rows, never torn.
// 16384 words: the three bands of the old ring (its strides of 256 / 512 /
// 1024 words); 12288 differs above 384, 816 and 1664 samples.  The words at
// each band's widest line, (band + 4) x W / 2, under 12288 (with more than 750
// lines a frame the writer gains up to 0.2 line more during an HD line):
//   W  384: 62 x  192 = 11904        W 1024: 24 x  512 = 12288, see below
//   W  512: 48 x  256 = 12288 (*)    W 1664: 14 x  832 = 11648
//   W  816: 30 x  408 = 12240 (*)    W 2048: 11 x 1024 = 11264
// (832 would be 30 x 416 = 12480: torn, scaler_run.sh ringw832)
// (*) not reached: a reader slower than the writer by the whole band has its
// full distance at the last row, where the writer is past the picture's end
// (1 to 2 lines less; measured 11840 and 12157), and faster by 44 lines at
// 512 samples takes more than 1240 lines a frame.
// 817 .. 1024 samples: a reader slower than the writer has the 20 lines, a
// faster one 19 (code 6): 23 x 512 = 11776.
function automatic logic [2:0] band_of(logic [11:0] w);
  if (RING_WORDS == 16384)
    band_of = (w > 12'd1024) ? 3'd4 : (w > 12'd512) ? 3'd2 : 3'd0;
  else
    band_of = (w > 12'd1664) ? 3'd5 : (w > 12'd1024) ? 3'd4 : (w > 12'd816) ? 3'd3 :
              (w > 12'd512)  ? 3'd2 : (w > 12'd384)  ? 3'd1 : 3'd0;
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
logic r_vp_dbl = 1'b0; // the chipset at 31 kHz (> 400 lines a field; ibid.)
logic w_line_end;      // an input line ends: every hsync, vsync lines too
assign w_line_end = r_pal_hneg_in;

// The writer.  Sample n of a line goes to its word n / 2, even n in [23:0],
// odd in [47:24]; a pair is written at its odd sample, a lone last sample at
// the line's end.  A line longer than 2048 samples is cut there: r_n stops,
// so W is 2048 and the picture its first 2048 columns.  Measured per frame
// (latched at the restart, no switch inside a frame): W = r_n's largest
// line end (cleared at every hsync, so no sum over lines: old fault A2).  RTG's
// first line with samples and how many there are, see "The picture's place":
// the reader blacks the rest, and its rows start there (old fault A3: no back
// porch assumed).
logic        r_rtg_on = 1'b0;            // this frame is RTG
logic        r_c31_on = 1'b0;            // ... the chipset at 31 kHz (S4: its geometry from the sequencer)
logic        r_seq_on = 1'b0;            // ... either: the sequencer's geometry
logic [2:0]  r_ws     = 3'd0;            // this frame's genlock band (band_of)
logic [11:0] r_n      = 12'd0;           // samples so far in this line
logic [23:0] r_even   = 24'd0;           // the pending even sample
logic [11:0] r_lno    = 12'hFFF;         // this line, from the restart's line 0 (-1: the line it fell in)
logic [11:0] r_lmax   = 12'd0, r_wm  = 12'd0;   // widest line so far / the last frame's W
logic        r_nb_tgl = 1'b0;            // toggles at each line end, to clk_out (r_tph)
logic        w_smp;
logic        w_skip;                      // a line that is never shown, below the picture
logic [13:0] w_wnext;                     // the next word to write
assign w_smp  = r_rtg_on ? r_stb_d[RTG_STB_LAT-1] : (r_lact && r_ph == CHIP_PH);
// The chipset at 15 kHz: the last row shows lines up to 292 after the restart
// (YB - 1 + p + 734 dy, PAL).  Lines 296 .. are the next field's blanking and
// are not stored: at the bottom of the picture they would overwrite, in PAL
// interlace, words the last rows still read (12288 words)
assign w_skip = !r_seq_on && !r_lno[11] && r_lno >= 12'd296;
assign w_wnext = wrap(r_addra + 14'd1);
// where the lines start: entry r_lno holds the line's word 1 (the reader
// wants i0 / 2 + 1, its first read), taken while r_addra is on word 0
(* ram_style = "block" *) logic [13:0] r_ltab [0:63];
always_ff @(posedge clk_in)
  if (r_n[11:1] == 11'd1) r_ltab[r_lno[5:0]] <= w_wnext;
always_ff @(posedge clk_in) begin
  r_wea <= 1'b0;
  if (w_line_end) begin
    if (r_n[0] && !w_skip) begin
      r_wea   <= 1'b1;
      r_addra <= w_wnext;
      r_dina  <= {24'd0, r_even};
    end
    if (r_n > r_lmax) r_lmax <= r_n;
    r_n      <= 12'd0;
    r_lno    <= r_lno + 12'd1;
    r_nb_tgl <= ~r_nb_tgl;
  end else if (w_smp) begin
    if (r_n[0] && !w_skip) begin
      r_wea   <= 1'b1;
      r_addra <= w_wnext;
      r_dina  <= {i_pal_b, i_pal_g, i_pal_r, r_even};
    end
    r_even <= {i_pal_b, i_pal_g, i_pal_r};
    if (!r_n[11]) r_n <= r_n + 12'd1;
  end
  if (w_vp_wr_reset) begin
    // the restart's line (-1, never shown) starts its count again: at a
    // switch to RTG the chipset samples counted so far would be flushed as
    // an RTG word at the line's end (S2's "wr check: 1 bad")
    r_n      <= 12'd0;
    r_rtg_on <= i_rtg;
    r_c31_on <= r_vp_dbl;
    r_seq_on <= i_rtg || r_vp_dbl;
    r_ws     <= band_of(r_lmax);
    r_lno    <= 12'hFFF;
    r_wm     <= r_lmax;
    r_lmax   <= 12'd0;
  end
end

// ---------------------------------------------------------------------------
// The picture's place (RTG): the lines with samples between two blank ones, H
// of them, the first one TOP lines after the line of the real vsync's end
// (negative if that falls in the picture).  Not counted from the restart:
// until 2026-12-30 it was, and a restart inside the picture (a mode change)
// measured TOP 0 and an H of its own making, the next move followed from that,
// and the restart ran away to the end of its range or for ever back and forth
// (scaler_run.sh rtgsw320).  A picture without any blank line is the whole
// field.  The chipset at 31 kHz has samples on every line: H the lines between
// two restarts, TOP not used.
// They change at the picture's end, in a steady picture never.
// ---------------------------------------------------------------------------
logic signed [11:0] r_top = 12'sd0, r_topm = 12'sd0;   // this picture's TOP / the last one's
logic [11:0] r_hn     = 12'd0, r_hm   = 12'd0;   // lines with samples so far / the last picture's H
logic        r_has    = 1'b0;            // this line has samples (the restart clears r_n)
logic        r_seen   = 1'b0;            // the line before had
logic        r_nobl   = 1'b0;            // no blank line since the last vsync
logic [10:0] r_vp_cnt = 11'd0;           // input hsyncs since the real vsync negedge
logic        w_blank, w_picend, w_vsin, w_nobl, w_chrst;
assign w_blank  = w_line_end && !r_has;
assign w_picend = w_blank && r_seen;
assign w_vsin   = r_pal_vneg_in && r_has && r_rtg_on;   // vsync edges are at an hsync's start
assign w_nobl   = w_vsin && r_nobl;
assign w_chrst  = w_vp_wr_reset && !r_rtg_on;
always_ff @(posedge clk_in) begin
  r_has <= !w_line_end && (r_has || w_smp);
  if (w_line_end) r_seen <= r_has;
  if (w_blank) r_top <= {1'b0, r_vp_cnt};   // the next line's number
  else if (w_vsin) r_top <= r_top - {1'b0, r_vp_cnt};   // the count starts again
  if (w_blank) r_nobl <= 1'b0;
  else if (w_vsin) r_nobl <= 1'b1;
  if (w_blank || w_nobl || w_chrst) r_hn <= 12'd0;
  else if (w_line_end && (r_rtg_on || !r_lno[11])) r_hn <= r_hn + 12'd1;
  if (w_picend || w_nobl || w_chrst) r_hm <= r_hn;
  if (w_nobl) r_topm <= 12'sd0;
  else if (w_picend) r_topm <= r_top;
end

// ---------------------------------------------------------------------------
// Video Pos VPOS (bench crt_run.sh legs vpos*; golden.sh vp*, vm*, vchg).
// VPOS s moves the restart by s input lines: s < 0 |s| lines
// after the real negedge at its offset in the line (r_vp_p0), s > 0 s lines
// before the next one, predicted from two fields back (r_vp_n2, r_vp_p1), so
// interlaced fields still interleave.  The HD frame (~749 lines) must still
// hold its vsync: a restart under N - M input lines after the last one is
// deferred there, none waits past N + M, and one under N / 2 is ignored (N:
// the last field's lines, M = VP_M, 2M at 31 kHz); bigger moves glide M
// lines a frame.  VPOS 0 is the real negedge (r_vp_real) unless the last
// restart was virtual; the first three fields use it (nothing measured; RTG
// two, its moves predicted from the last field, not interlaced).
// Decisions are taken at input hsyncs, never near a vsync edge, so clk_out
// sees a settled r_vp_real; other restarts toggle r_vp_tgl into clk_out.
// The chipset at 31 kHz (S4) is placed like RTG: the sequencer's move, its
// VPOS moving y by s 31 kHz lines (half the 15 kHz step), not the
// restart; it keeps the chipset's window rules (2M) and predicts from two
// fields back.
// A geometry move (the chipset's RATIO_VB, the sequencer's move) jumps
// (Paul's Q6): when it changes, at a mode change and from power-up, the
// next restart ignores the window rules (r_vp_jump; only one under N / 2
// lines is still ignored), so the HD raster has one frame of another
// length, not a glide.  VPOS changes still glide.
// ---------------------------------------------------------------------------
localparam signed [11:0] VP_M = 12'sd5;
// the chipset at 15 kHz adds its centring move to VPOS (RATIO_VB*)
logic [7:0]  r_vp_bias  = 8'd0;
always_ff @(posedge clk_in)
  r_vp_bias <= r_seq_on ? 8'd0 : w_hz60_in ? RATIO_VB60 : RATIO_VB50;
// RTG and the chipset at 31 kHz add the sequencer's move in input lines
// (their VPOS moves y instead, see the sequencer)
logic [10:0] r_sl;                  // the sequencer's move
logic [10:0] r_vp_lb    = 11'd0;
always_ff @(posedge clk_in)
  r_vp_lb <= !r_seq_on ? 11'd0 : r_sl;
logic [7:0]  r_vp_s     = 8'd0;     // VPOS, taken at each input hsync
logic [1:0]  r_vp_seen  = 2'd0;     // real vsync negedges seen (to 3)
logic [1:0]  r_vp_seenl = 2'd0;     // ... taken at each input hsync
logic [13:0] r_vp_cyc   = 14'h3FFF; // clk_in since the last input hsync
logic [10:0] r_vp_n1    = 11'd0;    // input hsyncs in the last field
logic [10:0] r_vp_n2    = 11'd0;    // ... in the one before
logic [13:0] r_vp_p0    = 14'd0;    // this field's negedge, clk_in after its line's hsync
logic [13:0] r_vp_p1    = 14'd0;    // ... the last field's
logic [10:0] r_vp_n     = 11'd0;    // r_vp_n1 taken at each input hsync
logic [10:0] r_vp_since = 11'h7FF;  // input hsyncs since the restart's line
logic        r_vp_fline = 1'b0;     // a restart happened in this input line
logic        r_vp_pend  = 1'b0;     // a restart deferred (frame too short)
logic        r_vp_hsd   = 1'b0;     // the clock after an input hsync
logic        r_vp_real  = 1'b1;     // the next restart is the real negedge
logic        r_vp_vlast = 1'b0;     // the last restart was a virtual one
logic signed [11:0] r_vp_tgt = 12'sd0;  // target: input hsyncs since the negedge
logic [13:0] r_vp_ph    = 14'd0;    // ... and clk_in after that hsync
logic        r_vp_lvl   = 1'b0;     // at or past the target
logic        r_vp_fire  = 1'b0;     // a restart other than the real negedge
logic        r_vp_nf    = 1'b0;     // ... at an RTG field-length change's negedge (move 0)
logic        r_vp_tgl   = 1'b0;     // toggles with r_vp_fire, to clk_out
logic signed [11:0] r_vp_lo = 12'sd0, r_vp_hi = 12'sd0, r_vp_half = 12'sd0;

logic signed [10:0] w_vp_su;   // the move in input lines
logic               w_vp_zero, w_vp_free, w_vp_ok, w_vp_wd, w_vp_lvl, w_vp_x, w_vp_realf;
logic signed [11:0] w_vp_g;
logic               r_vp_jump = 1'b1;   // the next restart jumps (above)
logic [18:0]        r_vp_gq   = 19'd0;  // the geometry moves, a clock ago
assign w_vp_su    = {{3{r_vp_s[7]}}, r_vp_s} + r_vp_lb;
assign w_vp_zero  = (w_vp_su == 11'sd0) || (r_vp_seenl < (r_rtg_on ? 2'd2 : 2'd3));
assign w_vp_free  = w_vp_zero && !r_vp_vlast;   // the real negedge, no rules
assign w_vp_g     = {1'b0, r_vp_since};
assign w_vp_ok    = (w_vp_g >= r_vp_lo) || (r_vp_jump && w_vp_g >= r_vp_half);   // late enough
assign w_vp_wd    = (w_vp_g >= r_vp_hi) && (r_vp_seenl >= 2'd2) && !w_vp_free && !r_vp_jump;  // waited too long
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
// power-up (r_vp_seen 0, r_vp_vlast 0), and VPOS / the geometry move from
// there (one jump, r_vp_jump).  RTG has no 31 kHz rules (r_vp_dbl 0).
// An RTG mode switch keeps i_rtg: there a field more than VP_M lines off the
// last one (w_vp_nchg, at its negedge) is a mode change too: it restarts
// there and counts as the first field seen.  Else the cut field's N drives
// the watchdog (a restart every N + M lines) and the sequencer's first move
// comes from a frame spanning the switch (two pictures, a move to the clamp,
// then a slow swing).  RTG only: the chipset's
// interlaced fields differ by one line and stay as in S2.
logic r_vp_rtgd = 1'b0, r_vp_dbld = 1'b0;
wire  w_vp_mchg = (i_rtg != r_vp_rtgd) || (r_vp_dbl != r_vp_dbld);
wire  [10:0] w_vp_dn = (r_vp_cnt > r_vp_n1) ? r_vp_cnt - r_vp_n1 : r_vp_n1 - r_vp_cnt;
wire  w_vp_nchg = r_pal_vneg_in && r_rtg_on && (r_vp_seen >= 2'd2) && (w_vp_dn > 11'(VP_M));   // n1 a whole field
always_ff @(posedge clk_in) begin
  r_vp_rtgd <= i_rtg;
  r_vp_dbld <= r_vp_dbl;
  // the jump: armed by a geometry move's change or a mode change, used by
  // the first restart decided with the fields measured
  r_vp_gq   <= {r_vp_bias, r_vp_lb};
  if (w_vp_mchg || w_vp_nchg || r_vp_gq != {r_vp_bias, r_vp_lb})
    r_vp_jump <= 1'b1;
  else if (w_vp_wr_reset && r_vp_seenl >= (r_rtg_on ? 2'd2 : 2'd3))
    r_vp_jump <= 1'b0;
end

// Measure: where the input is (hsyncs since the real negedge, clk_in since
// the hsync), and at each real negedge the last two fields
always_ff @(posedge clk_in) begin
  r_vp_cyc <= (r_vp_cyc != 14'h3FFF) ? r_vp_cyc + 14'd1 : r_vp_cyc;
  if (r_pal_hneg_in) begin
    r_vp_cyc <= 14'd0;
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
  else if (w_vp_nchg) r_vp_seen <= 2'd1;   // it restarts here (Fire): the next frame is a whole field
end

// Decide: the decision inputs, taken at each input hsync; the window, the
// choice of the real negedge (r_vp_real), the target
always_ff @(posedge clk_in) begin
  r_vp_hsd <= r_pal_hneg_in;
  if (r_pal_hneg_in) begin
    r_vp_s     <= ((i_rtg || r_vp_dbl) ? 8'd0 : i_hd_voffset) + r_vp_bias;
    r_vp_seenl <= r_vp_seen;
    r_vp_n     <= r_vp_n1;
    r_vp_dbl   <= (r_vp_n1 > 11'd400) && !i_rtg;   // RTG: no 31 kHz rules (its long fields are no mode change)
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

  // the target (RTG, never interlaced: the next field is the last one's
  // length, so a move needs two fields, not three)
  if (w_vp_su[10]) begin
    r_vp_tgt <= -$signed({w_vp_su[10], w_vp_su});
    r_vp_ph  <= r_vp_p0;
  end else begin
    r_vp_tgt <= $signed({1'b0, r_rtg_on ? r_vp_n1 : r_vp_n2}) - $signed({w_vp_su[10], w_vp_su});
    r_vp_ph  <= r_rtg_on ? r_vp_p0 : r_vp_p1;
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
  // an RTG field-length change restarts at its negedge (the window would
  // ignore a cut field under N / 2: two HD frames without a restart); a
  // virtual one, so clk_out gets it by r_vp_tgl
  r_vp_nf <= w_vp_nchg && !w_vp_realf;
  if (w_vp_nchg && !w_vp_realf)
    r_vp_fire <= 1'b1;
  if (w_vp_x && !w_vp_ok && w_vp_g >= r_vp_half && !w_vp_free)
    r_vp_pend <= 1'b1;
  if (w_vp_realf || r_vp_fire) begin
    r_vp_pend  <= 1'b0;
    r_vp_vlast <= r_vp_fire;
  end
  if (w_vp_mchg || w_vp_nchg) begin
    r_vp_pend  <= 1'b0;
    r_vp_vlast <= 1'b0;
  end
  if (r_vp_fire) r_vp_tgl <= ~r_vp_tgl;
end

// ---------------------------------------------------------------------------
// The sequencer (native-scaler-plan.md 2.3; sim/hdmi_upsample/nat_seq.py
// rtg() is the definition, bit for bit).  At each write-side restart it
// takes the last picture -- W, H, its first line TOP (from the real vsync's
// line), the line time T, the restart's place in its line P0 -- and
// gives RTG's geometry, and the chipset's at 31 kHz (S4), Q24 (2^24 = one
// sample / line):
//   q  = T_HD / T, input lines per HD line; p = 1 - P0 / T, the restart's
//        time to its line's end
//   d  = max(W / 1280, H / 720) (square pixels, the picture fills the
//        height or the width; the chipset at 31 kHz: d = q, the whole field
//        on the HD frame without drift, square samples -- productivity
//        640x480 914x686, DblPAL 640x512 768x614), kept in the genlock band q -+ BAND / 720
//        (the ring's lag drifts 720 (q - d) lines down a frame and must stay
//        inside the ring; band_of) and in 0.25 .. 2 (G's range; the reader's
//        window); dx = dy = d
//   G  = 1 / b, b = d / 2 (Sharp) or d (Area), Q16: horizontal and vertical
//   V  = c0 - b / 2 - XP d, c0 = floor(W / 2) - 639.5 d: lo at the HD
//        hsync's end (the picture centred on whole samples)
//   y  of row 0 = floor(H / 2) - 359.5 d - 1/2 - VPOS (lines of the
//        picture, centred; its Video Pos moves it -- the chipset's at 31
//        kHz: its lines are all the field's, every line has samples, so the
//        field is centred: H / 2 = (N1 + N2) / 4, the last two fields'
//        lines); of HD line 0: - 15 d
//   L  the restart move (input lines, earlier > 0): the largest that keeps
//        the lag >= 2 at rows 0 and 719, lag(r) = (15 + r) q + LAGC - p -
//        (y_r + the picture's line after the restart)
//   the picture's first line after this frame's restart: TOP + L of this
//        restart (the chipset at 31 kHz: the field from the vsync's line, L)
// It runs ~375 clk_in (six divisions) from the restart (scl_seq, at the end of
// this file), about 3.3 us; the reader takes y and dy at HD line 1, at least 22 us after the restart (the r_rtg_w pattern: static
// registers, wizard.xdc's clk_114 -> clk_148 bound).  Until a whole RTG
// frame is measured and the restart sits at its move (r_sval) the RTG
// picture is black: one or two black frames at a mode change.
// ---------------------------------------------------------------------------
localparam logic [10:0] KM50 = 11'(1279 + 2 * XP50);
localparam logic [10:0] KM60 = 11'(1279 + 2 * XP60);

// T: clk_in per input line, the last one
logic [13:0] r_tlen = 14'd0;
always_ff @(posedge clk_in)
  if (r_pal_hneg_in) r_tlen <= (r_vp_cyc == 14'h3FFF) ? r_vp_cyc : r_vp_cyc + 14'd1;

// outputs (static between restarts)
logic [25:0]        r_sd;           // d
logic signed [37:0] r_svs, r_sva;   // V, Sharp / Area
logic [19:0]        r_sgs, r_sga;   // G, Sharp / Area
logic signed [35:0] r_sy;           // y of HD line 0, lines of the picture
logic signed [12:0] r_stop;         // the picture's first line after the restart
logic               r_sval;         // the RTG geometry holds for this frame

logic [1:0]         r_sgo  = 2'd0;           // the restart, two clocks on (P0 taken)
logic               r_qmrtg = 1'b0;          // the measured frame was RTG
logic               r_qm31  = 1'b0;          // ... the chipset at 31 kHz
logic signed [10:0] r_qlc  = 11'sd0;     // this restart's move
// floor(H / 2), the picture's centre line; the chipset at 31 kHz: its
// field's, (N1 + N2) / 4 -- the measured H counts the lines between
// restarts, which a move of the restart changes (and with it the move)
logic [10:0]        w_hh;
assign w_hh = r_qm31 ? 11'(({1'b0, r_vp_n1} + {1'b0, r_vp_n2}) >> 2) : 11'(r_hm >> 1);

always_ff @(posedge clk_in) begin
  r_sgo <= {r_sgo[0], w_vp_wr_reset};
  if (w_vp_wr_reset) begin
    r_qmrtg <= r_rtg_on && !r_vp_nf;   // (a mode change cut that frame)
    r_qm31  <= r_c31_on;
    r_qlc   <= (r_vp_fire && !r_vp_nf) ? w_vp_su : 11'sd0;   // a field-length restart is at the negedge
  end
end

scl_seq #(.KM50(KM50), .KM60(KM60)) seq (
  .clk(clk_in),
  .start(r_sgo[1]),
  .hz60(w_hz60_in),
  .m31(r_qm31),
  .valid(r_qmrtg || r_qm31),
  .tlen(r_tlen),
  .p0(r_vp_p0),
  .wm(r_wm),
  .hm(r_hm),
  .hh(w_hh),
  .voff(r_qm31 ? i_hd_voffset : i_hd_voffset_rtg),
  .topm(r_topm),
  .lc(r_qlc),
  .ws(r_ws),
  .o_d(r_sd),
  .o_vs(r_svs),
  .o_va(r_sva),
  .o_gs(r_sgs),
  .o_ga(r_sga),
  .o_y(r_sy),
  .o_top(r_stop),
  .o_l(r_sl),
  .o_val(r_sval)
);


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

// The frame's measurements, and the sequencer's geometry, read
// as they are at the HD line starts: they change only at the write side's
// restart (the sequencer ~375 clk_in later), in the first HD lines, so
// wherever they are shown they have long settled (wizard.xdc bounds the
// clk_114 -> clk_148 path).  RTG on, and the sequencer's geometry on (RTG
// or the chipset at 31 kHz), through synchronisers.
(* ASYNC_REG = "TRUE" *) logic [1:0] s_rtg_o = 2'b00;
(* ASYNC_REG = "TRUE" *) logic [1:0] s_seq_o = 2'b00;
logic        r_rtg_o = 1'b0;
logic        r_seq_o = 1'b0;
logic [11:0] r_w_o = 12'd0, r_h_o = 12'd0;
logic signed [12:0] r_top_o = 13'sd0;
logic        r_val_o = 1'b0;
always_ff @(posedge clk_out) begin
  s_rtg_o <= {s_rtg_o[0], r_rtg_on};
  r_rtg_o <= s_rtg_o[1];
  s_seq_o <= {s_seq_o[0], r_seq_on};
  r_seq_o <= s_seq_o[1];
  if (hd_hsync_negedge) begin
    r_w_o   <= r_wm;
    r_top_o <= r_stop;
    r_h_o   <= r_hm;
    r_val_o <= !r_seq_o || r_sval;
  end
end

// ---------------------------------------------------------------------------
// Vertical stepping (findings/scaler/plan.md step 4).  y (Q24) steps dy per
// HD line; the line shows a = floor(y) (o_cur) and a + 1 (o_nxt) at phase
// frac(y).  The chipset: y in input lines since the restart's first written
// line, dy 2/5 PAL, 1/3 NTSC.  Down a frame its reader falls ~12 lines
// behind (60 Hz ~10) and must keep 2 <= lag <= 15: y0 = YB - p, p = 1 - r_tph
// the restart's time to the next line, keeps the lag the same in every
// field and interleaves them; its y keeps 2^-20 steps and an 8-bit phase
// (today's weights, bit for bit).  RTG and the chipset at 31 kHz (the
// sequencer's geometry, r_seq_o): y in lines of the picture (line 0 is
// r_top_o lines after the restart's), dy = d from the sequencer, only its
// r_h_o lines are shown, a 16-bit phase.  y of HD line 0 is loaded at the
// start of line 1, once the sequencer is done, and y steps on from there,
// twice in two of the lines: it holds from line 8 on (rows start at line
// VT_TOP).
// ---------------------------------------------------------------------------
localparam int VT_TOP = 15;   // pal_to_ddr's PAL_VT_TOP: the window's first frame line
logic [23:0]        r_tph = 24'd0;    // input-line fraction since the last toggle
logic [19:0]        r_y0  = 20'd0;    // r_tph a clock ago
logic [19:0]        r_y0l = 20'd0;    // ... at the restart
logic signed [35:0] w_yb;             // y of HD line 0
logic signed [35:0] r_yn  = 36'sd0;   // y of the next HD line
logic [25:0]        r_dy  = 26'd0;    // dy
logic [4:0]         r_ryg = 5'd0;     // clocks since a restart, to 31
logic [3:0]         r_hdl  = 4'd0;     // HD lines since a restart, to 15
logic [7:0]         r_vph = 8'd0;     // this HD line's phase (8 bits)
logic [15:0]        r_vp16 = 16'd0;   // ... 16 bits
logic               r_line_start = 1'b0;
assign w_yb = r_seq_o ? r_sy :
              $signed({32'((i_hz60 ? RATIO_YB60 : RATIO_YB50) - (30'sd1 <<< 20)) + $signed({12'd0, r_y0l}), 4'd0});
`ifndef SYNTHESIS
// this HD line's y, for sim/hdmi_upsample/tb_crt_frame only (a = r_yl[35:24])
/* verilator lint_off UNUSEDSIGNAL */
logic [35:0]        r_yl  = 36'd0;
/* verilator lint_on UNUSEDSIGNAL */
`endif
always_ff @(posedge clk_out) begin
  r_tph <= w_toggle ? 24'd0 : r_tph + RATIO_TPH;
  r_y0  <= r_tph[23:4];
  r_dy  <= r_seq_o ? r_sd : {(i_hz60 ? RATIO_STEP60[21:0] : RATIO_STEP50[21:0]), 4'd0};
  if (r_ryg != 5'd31) r_ryg <= r_ryg + 5'd1;
  // The restart's first HD hsync falling edge belongs to line 0 -- except a
  // spurious one a few clocks after the restart (the generator restarts mid
  // hsync), which must not use up line 0's y: none counts within 31 clocks.
  if (w_vp_ev_o) begin
    r_y0l <= r_y0;
    r_ryg <= 5'd0;
    r_hdl  <= 4'd0;
  end else if (hd_hsync_negedge && r_ryg == 5'd31) begin
    if (r_hdl != 4'd15) r_hdl <= r_hdl + 4'd1;
    r_yn <= (r_hdl == 4'd1) ? w_yb : r_yn + $signed({10'd0, r_dy});
  end else if (r_line_start && r_hdl[3:1] == 3'd1)
    r_yn <= r_yn + $signed({10'd0, r_dy});
end
assign o_vphase = r_vph;

// The row's two lines: where they start in the ring (r_ltab, entry a + the
// picture's first line) and whether the picture has them (chipset 15 kHz: a >= 0; the
// sequencer's: 0 <= a < H and
// the sequencer's geometry holds, r_val_o; neither in lines 0..7, r_hdl[3]:
// all blanking, and the first ones still step the last frame's y).
// r_lc .. r_nv follow r_yn (the next HD line's y) and are taken at the HD
// line's start.  The table is read all the time, a and a + 1 in turn by the
// HD pixel clock (r_hd_clk_); r_ltq is a's while r_hd_clk_ is 0.
logic signed [11:0] w_a;
assign w_a = r_yn[35:24];
logic signed [12:0] r_lc   = 13'sd0;
logic               r_hd_clk_ = 1'b0;
logic [5:0]         r_lti  = 6'd0;
logic [13:0]        r_ltq  = 14'd0;
logic               r_cv   = 1'b0, r_nv = 1'b0;
logic [13:0]        r_bcur = 14'd0, r_bnxt = 14'd0;   // this HD line's word 1 of a and a + 1
logic               r_rowc = 1'b0, r_rown = 1'b0;     // ... shown
always_ff @(posedge clk_out) begin
  r_lc <= w_a + (r_seq_o ? r_top_o : 13'sd0);
  r_lti <= r_lc[5:0] + 6'(r_hd_clk_);
  r_ltq <= r_ltab[r_lti];
  r_cv <= r_hdl[3] && (w_a >= 0) && (!r_seq_o || w_a < $signed({1'b0, r_h_o})) && r_val_o;
  r_nv <= r_hdl[3] && (w_a >= -1) && (!r_seq_o || w_a + 12'sd1 < $signed({1'b0, r_h_o})) && r_val_o;
  r_line_start <= hd_hsync_negedge;
  // two clocks, one for each line (r_ltq follows r_yn only 4 clocks later)
  if (hd_hsync_negedge || r_line_start) begin
    if (r_hd_clk_) r_bnxt <= r_ltq;
    else           r_bcur <= r_ltq;
  end
  if (hd_hsync_negedge) begin
    r_rowc <= r_cv;
    r_rown <= r_nv;
    r_vph  <= r_yn[23:16];
    r_vp16 <= r_yn[23:8];
`ifndef SYNTHESIS
    r_yl   <= r_yn;
`endif
  end
end
assign o_line_start = r_line_start;

// The vertical box weights (kernels 0 / 1; native-scaler-plan.md 2.5): the
// box k dy high around the HD line's centre, d0 below line a's centre, on
// line a + 1 (which covers 0.5 .. 1.5): w1 = (d0 - 1/2) Gy + 1/2 within
// 0..1, Gy = 1 / (k dy); w0 = 1 - w1.  d0 is the 16-bit phase's centre,
// the chipset's 8-bit bucket centre, so its weights are crt_swrom.mem's
// bit for bit (scl_mkroms.py check).  For k dy > 1 (RTG 1024x768 Area) the
// third line's sliver is dropped and the two renormalised (the formula is
// the same, the min against 1.5 left out).  Four registers after the line
// start; the line's first pixel is ~260 HD px later.
logic signed [17:0] r_ve = 18'sd0;   // d0 - 1/2, Q17
logic [19:0]        r_vg = 20'd0;    // Gy, Q16
(* use_dsp = "yes" *) logic signed [38:0] r_vm = 39'sd0;
logic signed [21:0] r_vq = 22'sd0;
logic [15:0]        r_lw1 = 16'd0;
always_ff @(posedge clk_out) begin
  r_ve  <= $signed({1'b0, r_seq_o ? {r_vp16, 1'b1} : {r_vph, 1'b1, 8'd0}}) - 18'sd65536;
  r_vg  <= r_seq_o ? (i_area ? r_sga : r_sgs) :
           i_hz60  ? (i_area ? GY60A : GY60S) : (i_area ? GY50A : GY50S);
  r_vm  <= r_ve * $signed({1'b0, r_vg}) + 39'sd4295098368;   // + 1/2 (2^32) and the rounding (2^17), in the DSP
  r_vq  <= 22'(r_vm >>> 18);
  r_lw1 <= r_vq[21] ? 16'd0 : (r_vq > 22'sd32768) ? 16'd32768 : r_vq[15:0];
end
assign o_lw1 = r_lw1;
assign o_lw0 = 16'd32768 - r_lw1;

// ---------------------------------------------------------------------------
// Horizontal (native-scaler-plan.md 2.4; nat_model.py hweights is the
// definition).  Per HD pixel n the left edge of its box, lo = c0 + n dx -
// b / 2 in Q24 samples (b = dx / 2 Sharp, dx Area), taps i0 = floor(lo),
// i0 + 1, i0 + 2, weights w0 = min(1, (i0 + 1 - lo) G), w2 = min(1 - w0,
// max(0, lo + b - (i0 + 2)) G), G = 1 / b in Q16, Q15 out.  The chipset at
// 15 kHz: Aspect 4:3 at the true PAR, dx 20/13 PAL (2.6 HD px per lowres
// pixel) and 14/9 NTSC (2.571); Aspect Fill the old scaler's width, dx 5/4
// PAL (3.2) and 9/8 NTSC (3.56; the 60 Hz time path stepped 4.5 clk_in a
// pixel); its standard window (DIW lowres 129..448) centred (CX below).
// Superhires is one sample a pixel: Sharp's box (dx / 2) is narrower than a
// sample, so its dithers alias -- use Area for superhires (Paul's Q3).
// RTG and the chipset at 31 kHz from the sequencer.
// ---------------------------------------------------------------------------
localparam logic [63:0] Q = 64'd1 << 24;
localparam logic [25:0] DX50 = 26'((40 * Q + 13) / 26);
localparam logic [25:0] DX60 = 26'((28 * Q + 9) / 18);
localparam logic [25:0] DXF50 = 26'(5 * Q / 4);   // Fill, exact
localparam logic [25:0] DXF60 = 26'(9 * Q / 8);
// G = 1 / b, Q16, rounded: chipset {PAL, NTSC} x {Sharp, Area}
localparam logic [19:0] G50S = 20'(((64'd1 << 41) + (DX50 >> 1)) / (2 * (DX50 >> 1)));
localparam logic [19:0] G50A = 20'(((64'd1 << 41) + DX50) / (2 * DX50));
localparam logic [19:0] G60S = 20'(((64'd1 << 41) + (DX60 >> 1)) / (2 * (DX60 >> 1)));
localparam logic [19:0] G60A = 20'(((64'd1 << 41) + DX60) / (2 * DX60));
localparam logic [19:0] GF50S = 20'(((64'd1 << 41) + (DXF50 >> 1)) / (2 * (DXF50 >> 1)));
localparam logic [19:0] GF50A = 20'(((64'd1 << 41) + DXF50) / (2 * DXF50));
localparam logic [19:0] GF60S = 20'(((64'd1 << 41) + (DXF60 >> 1)) / (2 * (DXF60 >> 1)));
localparam logic [19:0] GF60A = 20'(((64'd1 << 41) + DXF60) / (2 * DXF60));
// CX: the chipset's horizontal centre, the sample (bench line samples,
// 4 per lowres pixel) at HD x 639.5: DIW lowres 129..448 = samples
// 516..1795, centre 1156 (nat_model.py's chip modes).  On the bench the PAL
// frame's centre lands at HD x ~611 (the bench's picture is not centred in
// its DIW); the V5 board shows the PAL Workbench ~45 HD px further left than
// the bench.  Awaiting a board calibration: Paul nudges the OSD horizontal
// Video Pos and reports the value; then CX moves by -(that) x dx samples.
localparam logic [63:0] CX = 64'd1156;
// The chipset's c0, HD pixel 0's centre in samples (CX - 639.5 dx: PAL
// 2238/13, NTSC 1451/9 in the bench line's samples), less the 282 samples
// from the bench line's start to this writer's sample 0 (the hsync's end,
// sim/hdmi_upsample/tb_crt_frame.v: hsync hpos 37..69, the syncs 6 clk_in
// behind the RGB here).  The accumulator starts at the HD hsync's end, XP
// pixels before HD pixel 0: V = c0 - b / 2 - XP dx.
localparam logic [63:0] C050 = (CX * 26 * Q - 1279 * 20 * Q + 13) / 26 - 282 * Q;
localparam logic [63:0] C060 = (CX * 18 * Q - 1279 * 14 * Q + 9) / 18 - 282 * Q;
localparam logic [63:0] V50S = C050 - 64'(DX50 >> 2) - 64'(XP50) * 64'(DX50);
localparam logic [63:0] V50A = C050 - 64'(DX50 >> 1) - 64'(XP50) * 64'(DX50);
localparam logic [63:0] V60S = C060 - 64'(DX60 >> 2) - 64'(XP60) * 64'(DX60);
localparam logic [63:0] V60A = C060 - 64'(DX60 >> 1) - 64'(XP60) * 64'(DX60);
// Fill: c0 = CX - 639.5 dx - 282, exact (dx a multiple of 2^-3)
localparam logic [63:0] CF50 = (CX - 64'd282) * Q - 64'd1279 * 64'(DXF50) / 64'd2;
localparam logic [63:0] CF60 = (CX - 64'd282) * Q - 64'd1279 * 64'(DXF60) / 64'd2;
localparam logic [63:0] VF50S = CF50 - 64'(DXF50 >> 2) - 64'(XP50) * 64'(DXF50);
localparam logic [63:0] VF50A = CF50 - 64'(DXF50 >> 1) - 64'(XP50) * 64'(DXF50);
localparam logic [63:0] VF60S = CF60 - 64'(DXF60 >> 2) - 64'(XP60) * 64'(DXF60);
localparam logic [63:0] VF60A = CF60 - 64'(DXF60 >> 1) - 64'(XP60) * 64'(DXF60);
// Edges CRT (Paul 2026-12-18): what a CRT showed of the 15 kHz line, 352
// lowres pixels (1408 samples) centred on the standard window's centre CX;
// the taps outside are black.  Writer samples (sample 0 = the bench line's
// 282); Edges Full: the whole line, [0, W).  Vertical is not cropped.
localparam logic signed [13:0] EC0 = 14'(CX - 64'd704 - 64'd282);
localparam logic signed [13:0] EC1 = 14'(CX + 64'd704 - 64'd282);

// the geometry registers (static per frame)
logic [25:0]        r_dx = DX50;   // dx, Q24
logic [25:0]        r_bq = DX50;   // b, Q24
logic [19:0]        r_g  = G50S;
logic signed [37:0] r_v  = 38'sd0; // lo at the HD hsync's end
logic signed [13:0] r_e0 = 14'sd0, r_e1 = 14'sd0;   // the samples shown, [r_e0, r_e1)
always_ff @(posedge clk_out) begin
  r_dx   <= r_seq_o ? r_sd :
            i_hz60  ? (i_fill ? DXF60 : DX60) : (i_fill ? DXF50 : DX50);
  r_bq   <= i_area ? r_dx : r_dx >> 1;
  r_g    <= r_seq_o ? (i_area ? r_sga : r_sgs) :
            i_hz60  ? (i_fill ? (i_area ? GF60A : GF60S) : (i_area ? G60A : G60S)) :
                      (i_fill ? (i_area ? GF50A : GF50S) : (i_area ? G50A : G50S));
  r_v    <= r_seq_o ? (i_area ? r_sva : r_svs) :
            38'(i_hz60 ? (i_fill ? (i_area ? VF60A : VF60S) : (i_area ? V60A : V60S)) :
                         (i_fill ? (i_area ? VF50A : VF50S) : (i_area ? V50A : V50S)));
  r_e0   <= (r_seq_o || i_edge_full) ? 14'sd0 : EC0;
  r_e1   <= (r_seq_o || i_edge_full) ? $signed({2'b0, r_w_o}) : EC1;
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
//   E2  products (overlap x G): the low   the reads
//       17 bits' and the rounding, 2^24
//   E3  ... and the high bits'            the windows
//   E4  w0, w2 clamped to 1               the taps (gamma), black outside
//   E5  w2 <= 1 - w0                      outputs
logic        w_hdfall, w_upd;
assign w_hdfall = (r_hd_clk_ == 1'b1 && i_hd_clk == 1'b0);   // the update clock, sync or not
assign w_upd    = w_hdfall && ~i_hd_hsync;

// E0
logic signed [7:0]  w_hoff;
assign w_hoff = r_rtg_o ? i_hd_hoffset_rtg : i_hd_hoffset;
logic signed [37:0] r_lo   = 38'sd0;
logic [7:0]         r_hk   = 8'd0;    // pixels of HPOS left to apply
logic               r_hdbl = 1'b0;    // ... by double steps (HPOS < 0)
logic               r_hdb2 = 1'b0;    // the second of them, the clock after
always_ff @(posedge clk_out) begin
  r_hd_clk_ <= i_hd_clk;
  r_hdb2    <= w_upd && r_hk != 8'd0 && r_hdbl;
  if (hd_hsync_negedge || r_hdb2 || (w_upd && (r_hk == 8'd0 || r_hdbl)))
    r_lo <= (hd_hsync_negedge ? r_v : r_lo) + (hd_hsync_negedge ? 38'sd0 : $signed({12'd0, r_dx}));
  if (hd_hsync_negedge) begin
    r_hk   <= w_hoff[7] ? 8'(-w_hoff) : w_hoff;
    r_hdbl <= w_hoff[7];
  end else if (w_upd && r_hk != 8'd0)
    r_hk <= r_hk - 8'd1;
end

// E1
logic signed [13:0] w_i0;
logic signed [12:0] w_wd;
logic signed [26:0] w_ov2;
logic signed [14:0] w_e0, w_e1;   // i0 from the samples shown, [r_e0, r_e1)
assign w_i0  = r_lo[37:24];
assign w_e0  = w_i0 - r_e0;
assign w_e1  = w_i0 - r_e1;
assign w_wd  = w_i0[13:1];
assign w_ov2 = $signed({3'd0, r_lo[23:0]}) + $signed({1'b0, r_bq}) - 27'sd33554432;
logic [13:0]        r_acur = 14'd0, r_anxt = 14'd0;
logic signed [12:0] r_wl   = 13'sd0;
logic               r_adv1 = 1'b0, r_adv2 = 1'b0;
logic               r_i0b1 = 1'b0, r_i0b2 = 1'b0, r_i0b3 = 1'b0;
logic [2:0]         r_tv1  = 3'd0, r_tv2  = 3'd0, r_tv3  = 3'd0;   // taps inside [0, W)
logic [24:0]        r_ov0  = 25'd0;
logic [23:0]        r_ov2  = 24'd0;
// E2, E3, E4
(* use_dsp = "yes" *) logic [37:0] r_m0 = 38'd0, r_m2 = 38'd0;
(* use_dsp = "yes" *) logic [27:0] r_p0 = 28'd0, r_p2 = 28'd0;   // bits 44:17 of the products
logic [7:0]         r_ov0h = 8'd0;
logic [6:0]         r_ov2h = 7'd0;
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
    r_acur <= wrap(r_bcur + 14'(w_wd));
    r_anxt <= wrap(r_bnxt + 14'(w_wd));
    r_wl   <= w_wd;
    r_adv1 <= (w_wd != r_wl);
    r_i0b1 <= w_i0[0];
    // the taps inside the samples shown, [r_e0, r_e1): the line's [0, W),
    // or the chipset's Edges CRT window
    r_tv1  <= {(!w_e0[14] || &w_e0[13:1]) && w_e1[14] && !(&w_e1[13:1]),     // i0 + 2: w_e0 >= -2, w_e1 < -2
               (!w_e0[14] || &w_e0[13:0]) && w_e1[14] && !(&w_e1[13:0]),     // i0 + 1
                !w_e0[14]                 && w_e1[14]};
    r_ov0  <= 25'h1000000 - {1'b0, r_lo[23:0]};
    r_ov2  <= w_ov2[26] ? 24'd0 : w_ov2[23:0];
    // E2
    r_m0   <= r_g * r_ov0[16:0] + 38'd16777216;
    r_m2   <= r_g * r_ov2[16:0] + 38'd16777216;
    r_ov0h <= r_ov0[24:17];
    r_ov2h <= r_ov2[23:17];
    r_adv2 <= r_adv1;
    r_i0b2 <= r_i0b1;
    r_tv2  <= r_tv1;
    // E3
    r_p0   <= r_g * r_ov0h + r_m0[37:17];
    r_p2   <= r_g * r_ov2h + r_m2[37:17];
    if (r_adv2) begin
      r_c0 <= r_c1;
      r_n0 <= r_n1;
    end
    r_c1   <= r_dcur;
    r_n1   <= r_dnxt;
    r_i0b3 <= r_i0b2;
    r_tv3  <= r_tv2;
    // E4
    r_w04  <= (r_p0[27:8] >= 20'd32768) ? 16'd32768 : r_p0[23:8];
    r_w24  <= (r_p2[27:8] >= 20'd32768) ? 16'd32768 : r_p2[23:8];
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

// ---------------------------------------------------------------------------
// scl_seq: the sequencer's arithmetic (see "The sequencer" above), one
// operation a clock: an adder (acc), a divider in the same adder, a multiplier
// and a memory of 32 words of 40 bits that holds the constants too.  About
// 375 clk_in from the start to the last output.  Numbers are Q24, whole
// numbers stand 24 bits up; everything wraps at 40 bits, far above any value.
// Checked against the formulas written out, with random and extreme inputs:
// sim/scl_seq.
// ---------------------------------------------------------------------------
module scl_seq #(
  parameter logic [10:0] KM50 = 11'd1675,
  parameter logic [10:0] KM60 = 11'd1671
)(
  input  logic               clk,
  input  logic               start,
  input  logic               hz60,
  input  logic               m31,     // the measured frame was the chipset at 31 kHz
  input  logic               valid,   // ... that, or RTG
  input  logic [13:0]        tlen,    // T
  input  logic [13:0]        p0,      // P0
  input  logic [11:0]        wm,      // W
  input  logic [11:0]        hm,      // H
  input  logic [10:0]        hh,      // the picture's centre line
  input  logic signed [7:0]  voff,    // VPOS
  input  logic signed [11:0] topm,    // TOP
  input  logic signed [10:0] lc,      // this restart's move
  input  logic [2:0]         ws,      // the genlock band
  output logic [25:0]        o_d,
  output logic signed [37:0] o_vs, o_va,
  output logic [19:0]        o_gs, o_ga,
  output logic signed [35:0] o_y,
  output logic signed [12:0] o_top,
  output logic [10:0]        o_l,
  output logic               o_val
);

// the memory.  0 .. 6: the genlock bands in input lines per HD line: 58, 44,
// 26, 20, 10, 7, 19 lines / 720 (6: a reader faster than the writer, band 3)
localparam logic [4:0] Z = 7, QHD = 8, SAT = 10, ONE = 11, C1280 = 12, C720 = 13, DMIN = 14, DMAX = 15, LAGC = 16, HALF = 17,
                       TL = 18, T = 19, Q = 20, P = 21, D = 22, B = 23, S1 = 24, S2 = 25, S3 = 26, Y = 27;
(* ram_style = "distributed" *) logic [39:0] mem [0:31];
integer i;
initial begin
  for (i = 0; i < 32; i = i + 1) mem[i] = 40'd0;
  mem[0] = 40'd1351497; mem[1] = 40'd1025274; mem[2] = 40'd605843; mem[3] = 40'd466033;
  mem[4] = 40'd233016;  mem[5] = 40'd163111;  mem[6] = 40'd442732;
  mem[QHD]     = 40'd50702838051;        // 3960 clk_148 in clk_in, Q24 (nat_seq.py QHD)
  mem[QHD + 1] = 40'd42252365043;        // 3300
  mem[SAT]     = 40'h3FFFFFF;
  mem[ONE]     = 40'd16777216;
  mem[C1280]   = 40'd1280;
  mem[C720]    = 40'd720;
  mem[DMIN]    = 40'd4194304;            // 0.25
  mem[DMAX]    = 40'd33554432;           // 2.0
  mem[LAGC]    = 40'd5872026 - 40'd33554432;   // 0.35 line, calibrated (scaler_run.sh rtg*), less the 2 lines
  mem[HALF]    = 40'd8388608;
end

// operations: on acc with the word at the address; ST*: the word is written
typedef enum logic [3:0] {
  LD, ADD, SUB,    // SUB also keeps the sign, for the operations with "if"
  DBL,                  // acc = 2 acc + word
  ST, STQ, STP, STX,    // acc, the quotient, half the product, an input (x)
  NUM,                  // the word is the numerator (x: + 2^41); acc = 0
  DIV,                  // 42 clocks, by the word
  MUL,                  // word * (x), there two operations later
  OUT,                  // to an output (x): acc; OD the word, OGS and OGA the quotient
  TST,                  // "if" is now m31
  FIN
} op_t;
typedef struct packed { op_t op; logic c; logic [4:0] a; logic [3:0] x; } ins_t;
localparam logic [3:0] XT = 0, XP0 = 1, XW = 2, XH = 3, XW2 = 4, XHH = 5, XV = 6, XTOP = 7, XL = 8;      // STX
localparam logic [3:0] MK = 0, M719 = 1, M1438 = 2, M1 = 3;                                              // MUL
localparam logic [3:0] OD = 0, OVS = 1, OVA = 2, OGS = 3, OGA = 4, OY = 5, OTOP = 6, OL = 7;             // OUT
localparam logic [3:0] WLO = 1, WHI = 2, HZ = 4;                                                         // the address: + the band, + hz60

function automatic logic [13:0] n(op_t op, logic [4:0] a, logic [3:0] x);
  n = {op, 1'b0, a, x};
endfunction
function automatic logic [13:0] f(op_t op, logic [4:0] a);    // only if
  f = {op, 1'b1, a, 4'd0};
endfunction

logic [6:0] pc = 7'd0;
logic [13:0] w_ib;     // bits, not ins_t: Quartus 20.1 stops on a struct written in this case
always_comb
  case (pc)
    // q = QHD / T, at most SAT
    7'd0: w_ib = n(STX, TL, XT);
    7'd1: w_ib = n(NUM, QHD, HZ);
    7'd2: w_ib = n(DIV, TL, 4'd0);
    7'd3: w_ib = n(STX, TL, XT);
    7'd4: w_ib = n(STQ, Q, 4'd0);
    7'd5: w_ib = n(LD, SAT, 4'd0);
    7'd6: w_ib = n(SUB, Q, 4'd0);
    7'd7: w_ib = f(LD, SAT);
    7'd8: w_ib = f(ST, Q);
    // p = 1 - P0 / T, at least 0
    7'd9: w_ib = n(STX, T, XP0);
    7'd10: w_ib = n(NUM, T, 4'd0);
    7'd11: w_ib = n(DIV, TL, 4'd0);
    7'd12: w_ib = n(STQ, T, 4'd0);
    7'd13: w_ib = n(LD, ONE, 4'd0);
    7'd14: w_ib = n(SUB, T, 4'd0);
    7'd15: w_ib = f(LD, Z);
    7'd16: w_ib = n(ST, P, 4'd0);
    // d = max(W / 1280, H / 720 (at most SAT)), or q
    7'd17: w_ib = n(STX, T, XW);
    7'd18: w_ib = n(NUM, T, 4'd0);
    7'd19: w_ib = n(DIV, C1280, 4'd0);
    7'd20: w_ib = n(STQ, D, 4'd0);
    7'd21: w_ib = n(STX, T, XH);
    7'd22: w_ib = n(NUM, T, 4'd0);
    7'd23: w_ib = n(DIV, C720, 4'd0);
    7'd24: w_ib = n(STQ, T, 4'd0);
    7'd25: w_ib = n(LD, SAT, 4'd0);
    7'd26: w_ib = n(SUB, T, 4'd0);
    7'd27: w_ib = f(LD, SAT);
    7'd28: w_ib = f(ST, T);
    7'd29: w_ib = n(LD, D, 4'd0);
    7'd30: w_ib = n(SUB, T, 4'd0);
    7'd31: w_ib = f(LD, T);
    7'd32: w_ib = f(ST, D);
    7'd33: w_ib = n(TST, 5'd0, 4'd0);
    7'd34: w_ib = f(LD, Q);
    7'd35: w_ib = f(ST, D);
    // ... at least q - the band, at most q + the band
    7'd36: w_ib = n(LD, Q, 4'd0);
    7'd37: w_ib = n(SUB, 5'd0, WLO);
    7'd38: w_ib = n(ST, T, 4'd0);
    7'd39: w_ib = n(LD, D, 4'd0);
    7'd40: w_ib = n(SUB, T, 4'd0);
    7'd41: w_ib = f(LD, T);
    7'd42: w_ib = f(ST, D);
    7'd43: w_ib = n(LD, Q, 4'd0);
    7'd44: w_ib = n(ADD, 5'd0, WHI);
    7'd45: w_ib = n(ST, T, 4'd0);
    7'd46: w_ib = n(SUB, D, 4'd0);
    7'd47: w_ib = f(LD, T);
    7'd48: w_ib = f(ST, D);
    // ... 0.25 .. 2
    7'd49: w_ib = n(LD, D, 4'd0);
    7'd50: w_ib = n(SUB, DMIN, 4'd0);
    7'd51: w_ib = f(LD, DMIN);
    7'd52: w_ib = f(ST, D);
    7'd53: w_ib = n(LD, DMAX, 4'd0);
    7'd54: w_ib = n(SUB, D, 4'd0);
    7'd55: w_ib = f(LD, DMAX);
    7'd56: w_ib = f(ST, D);
    // B = d / 2, S2 = 719 d / 2, S3 = 719 (q - d), at most 0
    7'd57: w_ib = n(MUL, D, M1);
    7'd58: w_ib = n(LD, Q, 4'd0);
    7'd59: w_ib = n(STP, B, 4'd0);
    7'd60: w_ib = n(SUB, D, 4'd0);
    7'd61: w_ib = n(ST, S3, 4'd0);
    7'd62: w_ib = n(MUL, D, M719);
    7'd63: w_ib = n(LD, Z, 4'd0);
    7'd64: w_ib = n(STP, S2, 4'd0);
    7'd65: w_ib = n(MUL, S3, M1438);
    7'd66: w_ib = n(OUT, D, OD);
    7'd67: w_ib = n(STP, S3, 4'd0);
    7'd68: w_ib = n(SUB, S3, 4'd0);
    7'd69: w_ib = f(LD, Z);
    7'd70: w_ib = f(ST, S3);
    // G = 1 / b, b = d / 2 and d: (2^41 + b) / 2 b
    7'd71: w_ib = n(LD, B, 4'd0);
    7'd72: w_ib = n(ADD, B, 4'd0);
    7'd73: w_ib = n(ST, T, 4'd0);
    7'd74: w_ib = n(NUM, B, 4'd1);
    7'd75: w_ib = n(DIV, T, 4'd0);
    7'd76: w_ib = n(OUT, 5'd0, OGS);
    7'd77: w_ib = n(LD, D, 4'd0);
    7'd78: w_ib = n(ADD, D, 4'd0);
    7'd79: w_ib = n(ST, T, 4'd0);
    7'd80: w_ib = n(NUM, D, 4'd1);
    7'd81: w_ib = n(DIV, T, 4'd0);
    7'd82: w_ib = n(OUT, 5'd0, OGA);
    // V = W / 2 - KM d / 2 - b / 2
    7'd83: w_ib = n(MUL, D, MK);
    7'd84: w_ib = n(STX, T, XW2);
    7'd85: w_ib = n(STP, S1, 4'd0);
    7'd86: w_ib = n(MUL, B, M1);
    7'd87: w_ib = n(LD, T, 4'd0);
    7'd88: w_ib = n(STP, T, 4'd0);
    7'd89: w_ib = n(SUB, S1, 4'd0);
    7'd90: w_ib = n(ST, S1, 4'd0);
    7'd91: w_ib = n(SUB, B, 4'd0);
    7'd92: w_ib = n(OUT, 5'd0, OVA);
    7'd93: w_ib = n(LD, S1, 4'd0);
    7'd94: w_ib = n(SUB, T, 4'd0);
    7'd95: w_ib = n(OUT, 5'd0, OVS);
    // row 0's y = the centre line - VPOS - 719 d / 2 - 1/2; y = it - 15 d; S1 = it + TOP
    7'd96: w_ib = n(LD, D, 4'd0);
    7'd97: w_ib = n(DBL, D, 4'd0);
    7'd98: w_ib = n(DBL, D, 4'd0);
    7'd99: w_ib = n(DBL, D, 4'd0);
    7'd100: w_ib = n(ST, S1, 4'd0);
    7'd101: w_ib = n(STX, T, XHH);
    7'd102: w_ib = n(LD, T, 4'd0);
    7'd103: w_ib = n(STX, T, XV);
    7'd104: w_ib = n(SUB, T, 4'd0);
    7'd105: w_ib = n(SUB, S2, 4'd0);
    7'd106: w_ib = n(STX, T, XTOP);
    7'd107: w_ib = n(SUB, HALF, 4'd0);
    7'd108: w_ib = n(ST, Y, 4'd0);
    7'd109: w_ib = n(SUB, S1, 4'd0);
    7'd110: w_ib = n(OUT, 5'd0, OY);
    7'd111: w_ib = n(LD, Y, 4'd0);
    7'd112: w_ib = n(ADD, T, 4'd0);
    7'd113: w_ib = n(ST, S1, 4'd0);
    // the first line: TOP + this restart's move
    7'd114: w_ib = n(LD, T, 4'd0);
    7'd115: w_ib = n(STX, T, XL);
    7'd116: w_ib = n(ADD, T, 4'd0);
    7'd117: w_ib = n(OUT, 5'd0, OTOP);
    // the lag: 15 q + S3 - p - S1 + LAGC
    7'd118: w_ib = n(LD, Q, 4'd0);
    7'd119: w_ib = n(DBL, Q, 4'd0);
    7'd120: w_ib = n(DBL, Q, 4'd0);
    7'd121: w_ib = n(DBL, Q, 4'd0);
    7'd122: w_ib = n(ADD, S3, 4'd0);
    7'd123: w_ib = n(SUB, P, 4'd0);
    7'd124: w_ib = n(SUB, S1, 4'd0);
    7'd125: w_ib = n(ADD, LAGC, 4'd0);
    7'd126: w_ib = n(OUT, 5'd0, OL);
    default: w_ib = n(FIN, 5'd0, 4'd0);
  endcase


ins_t w_i;
assign w_i = w_ib;

// the operation after the next clock: the address and the input are chosen here
ins_t ir = {FIN, 1'b0, 5'd0, 4'd0};
logic [5:0] cnt = 6'd0;
wire w_busy = ir.op == DIV && cnt != 6'd41;
always_ff @(posedge clk) begin
  cnt <= w_busy ? cnt + 6'd1 : 6'd0;
  if (ir.op == FIN && !start) pc <= 7'd0;
  else if (!w_busy) pc <= pc + 7'd1;
  if (ir.op == FIN ? start : !w_busy) begin
    ir <= w_i;
    if ((w_i.op == SUB || w_i.op == ADD) && w_i.x == WLO) ir.a <= {2'd0, ws};
    if ((w_i.op == SUB || w_i.op == ADD) && w_i.x == WHI) ir.a <= {2'd0, (ws == 3'd3) ? 3'd6 : ws};
    if (w_i.op == NUM && w_i.x == HZ)             ir.a <= w_i.a | {4'd0, hz60};
  end
end

logic signed [39:0] acc = 40'sd0;
logic               neg = 1'b0;
logic [41:0]        quo = 42'd0;          // the numerator, shifted out as the quotient shifts in
logic signed [27:0] ma  = 28'sd0;
logic [10:0]        mb  = 11'd0;
(* use_dsp = "yes" *) logic signed [39:0] mp = 40'sd0;

wire [39:0] w = mem[ir.a];
wire        w_go  = !ir.c || neg;
// a remainder below 0 gets the divisor back in the next step: the quotient's bits are those of the restoring division
wire        w_sub = ir.op == SUB || (ir.op == DIV && !acc[39]);
wire [39:0] w_x   = (ir.op == LD) ? 40'd0 : (ir.op == DBL || ir.op == DIV) ? {acc[38:0], ir.op == DIV && quo[41]} : acc;
wire [39:0] w_s   = w_x + (w ^ {40{w_sub}}) + {39'd0, w_sub};

// an input 24 bits up; T as it is
logic signed [15:0] w_hi;
always_comb
  case (ir.x)
    XP0:     w_hi = {2'd0, p0};
    XW:      w_hi = {4'd0, wm};
    XH:      w_hi = {4'd0, hm};
    XW2:     w_hi = {5'd0, wm[11:1]};
    XHH:     w_hi = {5'd0, hh};
    XV:      w_hi = {{8{voff[7]}}, voff};
    XTOP:    w_hi = m31 ? 16'd0 : {{4{topm[11]}}, topm};     // (at 31 kHz every line has samples: the field from the vsync)
    XL:      w_hi = {{5{lc[10]}}, lc};
    default: w_hi = 16'd0;
  endcase

wire        w_we = w_go && (ir.op == ST || ir.op == STQ || ir.op == STP || ir.op == STX);
logic [39:0] w_wd;
always_comb
  case (ir.op)
    STQ:     w_wd = {1'b0, quo[38:0]};
    STP:     w_wd = {mp[39], mp[39:1]};
    STX:     w_wd = {w_hi, 10'd0, (ir.x == XT) ? tlen : 14'd0};
    default: w_wd = acc;
  endcase

always_ff @(posedge clk) begin
  if (w_we) mem[ir.a] <= w_wd;     // (one write: one port)
  if (ir.op == NUM) acc <= 40'd0;
  else if (w_go && (ir.op == LD || ir.op == ADD || ir.op == SUB || ir.op == DBL || ir.op == DIV)) acc <= w_s;
  if (ir.op == SUB) neg <= w_s[39];
  if (ir.op == TST) neg <= m31;
  if (ir.op == NUM) quo <= {ir.x == 4'd1, 1'b0, w};
  if (ir.op == DIV) quo <= {quo[40:0], !w_s[39]};
  if (ir.op == MUL) begin
    ma <= w[27:0];
    mb <= (ir.x == M719) ? 11'd719 : (ir.x == M1438) ? 11'd1438 : (ir.x == M1) ? 11'd1 : hz60 ? KM60 : KM50;
  end
  mp <= ma * $signed({1'b0, mb});
end

initial begin
  o_d = 26'd16777216; o_vs = 38'sd0; o_va = 38'sd0; o_gs = 20'd131072; o_ga = 20'd65536;
  o_y = 36'sd0; o_top = 13'sd0; o_l = 11'd0; o_val = 1'b0;
end
always_ff @(posedge clk)
  if (ir.op == OUT)
    case (ir.x)
      OD:      o_d   <= w[25:0];
      OVS:     o_vs  <= acc[37:0];
      OVA:     o_va  <= acc[37:0];
      OGS:     o_gs  <= quo[19:0];
      OGA:     o_ga  <= quo[19:0];
      OY:      o_y   <= acc[35:0];
      OTOP:    o_top <= acc[36:24];
      default: begin
        o_l   <= valid ? acc[34:24] : 11'd0;
        o_val <= valid && acc[34:24] == lc;
      end
    endcase
endmodule
