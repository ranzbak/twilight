`timescale 1ns / 1ps
// pal_to_ddr: the HDMI output chain.  Amiga video (PAL / NTSC, 15 / 31 kHz,
// RTG) to 720p50 / 720p60 for the ADV7511, 12-bit DDR at the pins:
//   crt_beamh -> pal_to_hd_upsample -> crt_post -> signal_generator
//     -> osd_text (the OSD's 720p text layer) -> adv_ddr,
// with frame_freq choosing the 50 / 60 Hz raster from the input frame period.
// Clock domains:
//   clk_114  the Amiga stream: input delay, crt_beamh, the upsampler's write
//            side and its VPOS decision
//   CLK_28   Denise's HIRES / SHRES and the OSD / RTG bits (phase-aligned
//            with clk_114; the static bits get 2-FF synchronisers anyway)
//   clk_148  720p: frame_freq, upsampler read side, crt_post, generator,
//            osd_text, adv_ddr
//   i_osd_clk (CLK_28) osd_text's write side: cell / font RAM, staging
//            palette and window, from userio_osd.v
// Design notes: findings/hdmi/native-scaler-plan.md (the native-pixel
// scaler), findings/scaler/plan.md (one chain, linear light), findings/adv7511/.  Benches: sim/hdmi_upsample (crt_build.sh, golden.sh,
// crt_run.sh, scaler_run.sh, run.sh).
module pal_to_ddr #(
  // crt_post tables (design sources next to this file)
  parameter CRT_LUT_FILE   = "crt_lut.mem",
  parameter CRT_BLOOM_FILE = "crt_bloom.mem",
  // crt_beamh's horizontal beam spot tables
  parameter CRT_HDEC_FILE  = "crt_hdec.mem",
  parameter CRT_HENC_FILE  = "crt_henc.mem",
  parameter CRT_HK_FILE    = "crt_hk.mem",
  // crt_post's linear-light tables (sim/hdmi_upsample/scl_mkroms.py)
  parameter CRT_SDEC_FILE  = "crt_sdec.mem",
  parameter CRT_SENC_FILE  = "crt_senc.mem",
  parameter CRT_SWROM_FILE = "crt_swrom.mem",
  // the OSD text layer's font RAM power-up content (fw/ctrl/tools/mkfontmem.py)
  parameter OSD_FONT_FILE  = "osd_font.mem"
) (
  // clk_114: the Amiga video stream
  input  logic        clk_114,
  input  logic        vga_clk_pixel,  // RTG pixel strobe (VGA_PIXEL): the RTG sample
  input  logic        i_pal_hsync,
  input  logic        i_pal_vsync,
  input  logic [7:0]  i_pal_r,
  input  logic [7:0]  i_pal_g,
  input  logic [7:0]  i_pal_b,
  // CLK_28 / static: Denise's resolution per line, OSD settings, RTG
  input  logic        i_pal_hires,    // BPLCON0 HIRES
  input  logic        i_pal_shres,    // BPLCON0 SHRES
  input  logic [7:0]  i_hoffset,      // OSD Video Pos HPOS: signed HD pixels
  input  logic [7:0]  i_voffset,      // OSD Video Pos VPOS: signed 64 us steps, positive down
  input  logic [7:0]  i_hoffset_rtg,  // the same pair for the RTG picture (applied instead
  input  logic [7:0]  i_voffset_rtg,  //   while RTG is on; 0: centred), same encodings
  input  logic        i_rtg_enable,
  input  logic [13:0] i_crt_cfg,      // OSD Video page, as osd_cfg_t below
  // CLK_28: the OSD text layer's write side (userio_osd.v "OSD text layer")
  input  logic        i_osd_clk,
  input  logic [106:0] i_osd_txt,
  // clk_148: 720p to the ADV7511 (adv_ddr's pad registers); reset: system reset
  input  logic        clk_148,
  input  logic        reset,
  output logic        o_clk_pixel,
  output logic        o_de,
  output logic        o_vsync,
  output logic        o_hsync,
  output logic [11:0] o_data
);
  // The OSD Video page as userio_osd latches it, msb first (bit 13 down)
  typedef struct packed {
    logic [1:0] scaling;  // 2 area, else sharp (0, the old line rate, too)
    logic [1:0] beam;     // beam width off / sharp / medium / soft
    logic [1:0] bloom;    // off / low / high
    logic [1:0] mask;     // off / grille / grille strong / shadow
    logic [1:0] rsvd;     // reserved, 0 (was the Hires Filter, removed 2026-10-26)
    logic       edge_full; // Edges: 0 CRT, 1 Full (was the Lores Filter's V bit)
    logic       fill;     // Aspect: 0 4:3, 1 Fill (was the Lores Filter's H bit)
    logic [1:0] scan;     // scanlines off / dim / black
  } osd_cfg_t;
  // Its clk_148 part (the beam goes to crt_beamh in clk_114), 12 bits
  typedef struct packed {
    logic [1:0] scaling;
    logic [1:0] bloom;
    logic [1:0] mask;
    logic [1:0] rsvd;
    logic       edge_full;
    logic       fill;
    logic [1:0] scan;
  } crt_cfg_t;

  osd_cfg_t w_osd_cfg;
  assign w_osd_cfg = i_crt_cfg;

  // The input in its own clock: hsync / vsync two clk_114 later, RGB as it
  // comes.  A delay, not a CDC; its depth sets the input-side edge latency,
  // which decides the ring buffer each HD line shows.
  logic [1:0] r_pal_hs_dly;
  logic [1:0] r_pal_vs_dly;
  always_ff @(posedge clk_114) begin
    r_pal_hs_dly <= {r_pal_hs_dly[0], i_pal_hsync};
    r_pal_vs_dly <= {r_pal_vs_dly[0], i_pal_vsync};
  end
  logic       w_pal_hsync, w_pal_vsync;
  logic [7:0] w_pal_r, w_pal_g, w_pal_b;
  assign w_pal_hsync = r_pal_hs_dly[1];
  assign w_pal_vsync = r_pal_vs_dly[1];
  assign w_pal_r     = i_pal_r;
  assign w_pal_g     = i_pal_g;
  assign w_pal_b     = i_pal_b;

  // 50 / 60 Hz raster from the input frame period (12.5 .. 19.5 ms: 60 Hz).
  // r_50hz is what tb_crt_frame.v reads (its +force60 forces myfreq.r_hz60).
  logic w_freq_hz60, r_50hz, w_hz60;
  assign r_50hz = ~w_freq_hz60;
  assign w_hz60 = ~r_50hz;
  frame_freq myfreq (
    .clk(clk_148),
    .reset(reset),
    .i_vsync(w_pal_vsync),
    .o_hz60(w_freq_hz60)
  );

  // OSD Video page -> hardware (frame-latched).  Scaling applies always;
  // the CRT effects only while the last input frame had < 400 lines and RTG
  // is off:
  //   Scaling      sharp / area -> the box half / one HD pixel wide, both axes
  //                (pal_to_hd_upsample i_area, crt_post kernel 0 / 1)
  //   Aspect       4:3 / Fill, Edges CRT / Full: the chipset's 15 kHz
  //                geometry (pal_to_hd_upsample i_fill, i_edge_full), always
  //   Scanlines    off / dim / black -> crt_post kernel (the two-line beam) and LUT page 0 / 2 / 3
  //   CRT mask     off / grille / grille strong / shadow -> crt_post i_mask
  //   Bloom        off / low / high -> crt_post i_bloom (+ crt_beamh's, beam on)
  //   Beam width   off / sharp / medium / soft -> crt_beamh (clk_114, before the upsampler)

  // Static settings into their clock, 2-FF synchronisers (wizard.xdc bounds
  // the crossings with set_max_delay -datapath_only): HPOS into clk_148;
  // VPOS into clk_114, where the upsampler decides at each input hsync where
  // the HD raster restarts (pal_to_hd_upsample.sv, "Video Pos VPOS").
  (* ASYNC_REG = "TRUE" *) logic [7:0] s_hoff0 = 8'd0;
  (* ASYNC_REG = "TRUE" *) logic [7:0] s_hoff1 = 8'd0;
  (* ASYNC_REG = "TRUE" *) logic [7:0] s_hoffr0 = 8'd0;
  (* ASYNC_REG = "TRUE" *) logic [7:0] s_hoffr1 = 8'd0;
  always_ff @(posedge clk_148) begin
    s_hoff0  <= i_hoffset;
    s_hoff1  <= s_hoff0;
    s_hoffr0 <= i_hoffset_rtg;
    s_hoffr1 <= s_hoffr0;
  end
  (* ASYNC_REG = "TRUE" *) logic [7:0] s_voff0 = 8'd0;
  (* ASYNC_REG = "TRUE" *) logic [7:0] s_voff1 = 8'd0;
  (* ASYNC_REG = "TRUE" *) logic [7:0] s_voffr0 = 8'd0;
  (* ASYNC_REG = "TRUE" *) logic [7:0] s_voffr1 = 8'd0;
  always_ff @(posedge clk_114) begin
    s_voff0  <= i_voffset;
    s_voff1  <= s_voff0;
    s_voffr0 <= i_voffset_rtg;
    s_voffr1 <= s_voffr0;
  end
  // RTG into clk_114: the upsampler's write side takes one sample per RTG
  // pixel (vga_clk_pixel) while it is on
  (* ASYNC_REG = "TRUE" *) logic [1:0] s_rtg_114 = 2'b00;
  always_ff @(posedge clk_114)
    s_rtg_114 <= {s_rtg_114[0], i_rtg_enable};

  // the upsampler's stream and line / frame marks (clk_148)
  logic [71:0] w_m_cur, w_m_nxt;
  logic [15:0] w_m_w0, w_m_w2;
  logic        w_m_stb;
  logic        w_m_lstart;
  logic [7:0]  w_m_vphase;
  logic [15:0] w_m_lw0, w_m_lw1;
  logic        w_vsync;
  logic        w_frame_end;
  logic [7:0]  w_crt_r, w_crt_g, w_crt_b;

  // OSD bits and RTG into clk_148, latched at the frame end (a change applies
  // from the next frame); r_crt_ok: the last frame had < 400 input lines and
  // RTG off, the condition of the CRT effects.
  (* ASYNC_REG = "TRUE" *) crt_cfg_t   s_crt_cfg0 = '0;
  (* ASYNC_REG = "TRUE" *) crt_cfg_t   s_crt_cfg1 = '0;
  (* ASYNC_REG = "TRUE" *) logic [1:0] s_crt_rtg  = 2'b00;
  (* ASYNC_REG = "TRUE" *) logic [2:0] s_crt_hs   = 3'b000;
  crt_cfg_t   r_crt_cfg   = '0;     // frame-latched OSD bits
  logic       r_crt_ok    = 1'b0;   // last frame: 15 kHz and no RTG
  logic [9:0] r_crt_lines = 10'd0;  // input lines in this frame
  logic       w_crt_fend;
  assign w_crt_fend = w_frame_end;
  always_ff @(posedge clk_148) begin
    s_crt_cfg0 <= {w_osd_cfg.scaling, w_osd_cfg.bloom, w_osd_cfg.mask,   // crt_cfg_t order
                   w_osd_cfg.rsvd, w_osd_cfg.edge_full, w_osd_cfg.fill, w_osd_cfg.scan};
    s_crt_cfg1 <= s_crt_cfg0;
    s_crt_rtg  <= {s_crt_rtg[0], i_rtg_enable};
    s_crt_hs   <= {s_crt_hs[1:0], w_pal_hsync};
    if (s_crt_hs[2:1] == 2'b01 && r_crt_lines != 10'h3FF)
      r_crt_lines <= r_crt_lines + 1'b1;
    if (w_crt_fend) begin
      r_crt_cfg   <= s_crt_cfg1;
      r_crt_ok    <= (r_crt_lines < 10'd400) && !s_crt_rtg[1];
      r_crt_lines <= 10'd0;
    end
  end

  // controls: static per frame (OSD) and per HD line (resolution, latched
  // by the upsampler at the HD hsync); registered, they change in hblank
  // r_crt_cfg[5:4] (the Hires Filter: H blur, V blend) are reserved since
  // 2026-10-26 (findings/osd-redesign/plan.md 3.13): ignored; [3:2] were the
  // Lores Filter's, Edges and Aspect since S5 of native-scaler-plan.md
  wire [1:0] w_crt_scan = (r_crt_cfg[1:0] == 2'd0) ? 2'd0 :
                          (r_crt_cfg[1:0] == 2'd1) ? 2'd2 : 2'd3;
  reg  [1:0] r_ctl_scan  = 2'd0;
  reg  [1:0] r_ctl_mask  = 2'd0;
  reg  [1:0] r_ctl_bloom = 2'd0;
  reg  [1:0] r_ctl_kern  = 2'd0;   // the vertical kernel: sharp, area, beam dim, beam black
  reg        r_ctl_area  = 1'b0;   // Scaling area (else sharp)
  always @(posedge clk_148) begin
    r_ctl_scan  <= r_crt_ok ? w_crt_scan : 2'd0;
    r_ctl_area  <= (r_crt_cfg.scaling == 2'd2);
    r_ctl_kern  <= (!r_crt_ok || w_crt_scan == 2'd0) ? {1'b0, r_crt_cfg.scaling == 2'd2} :
                   (w_crt_scan == 2'd3) ? 2'd3 : 2'd2;
    r_ctl_mask  <= r_crt_ok ? r_crt_cfg[7:6] : 2'd0;
    r_ctl_bloom <= r_crt_ok ? r_crt_cfg[9:8] : 2'd0;
  end

  wire [23:0] w_crt_rgb;
  // HAS_HBLUR 0: the H filter's blur (reserved, above)
  crt_post #(
    .HAS_HBLUR(0), .HAS_MASK(1), .HAS_BLOOM(1), .HAS_LUT(1),
    .LUT_FILE(CRT_LUT_FILE), .BLOOM_FILE(CRT_BLOOM_FILE),
    .SDEC_FILE(CRT_SDEC_FILE), .SENC_FILE(CRT_SENC_FILE), .SWROM_FILE(CRT_SWROM_FILE)
  ) my_crt_post (
    .clk(clk_148),
    .i_stb(w_m_stb),
    .i_line_start(w_m_lstart),
    .i_cur(w_m_cur),
    .i_nxt(w_m_nxt),
    .i_w0(w_m_w0),
    .i_w2(w_m_w2),
    .i_hblur(2'd0),
    .i_mask(r_ctl_mask),
    .i_bloom(r_ctl_bloom),
    .i_lut(r_ctl_scan),       // the LUT page that goes with the beam profile
    .i_kern(r_ctl_kern),
    .i_vphase(w_m_vphase),    // static per HD line
    .i_lw0(w_m_lw0),
    .i_lw1(w_m_lw1),
    .o_rgb(w_crt_rgb)
  );
  assign {w_crt_b, w_crt_g, w_crt_r} = w_crt_rgb;

  // Horizontal beam spot on the Amiga stream (off, 31 kHz, RTG: w_bh_* = the input)
  logic [7:0] w_bh_r, w_bh_g, w_bh_b;
  logic       w_bh_hs, w_bh_vs, w_bh_hires, w_bh_shres;
  crt_beamh #(
    .HAS_BLOOM(1),
    .DEC_FILE(CRT_HDEC_FILE), .ENC_FILE(CRT_HENC_FILE), .K_FILE(CRT_HK_FILE)
  ) my_beamh (
    .clk(clk_114),
    .i_r(w_pal_r), .i_g(w_pal_g), .i_b(w_pal_b),
    .i_hs(w_pal_hsync), .i_vs(w_pal_vsync),
    .i_hires(i_pal_hires), .i_shres(i_pal_shres),
    .i_width(w_osd_cfg.beam),
    .i_bloom(w_osd_cfg.bloom),
    .i_rtg(i_rtg_enable),
    .o_r(w_bh_r), .o_g(w_bh_g), .o_b(w_bh_b),
    .o_hs(w_bh_hs), .o_vs(w_bh_vs),
    .o_hires(w_bh_hires), .o_shres(w_bh_shres)
  );

  // HD hsync the upsampler samples: 50 Hz the generator's, 60 Hz adv_ddr's hsync_out
  logic w_hd_gen_hsync, w_hd_vsync, w_adv_clk, w_adv_hsync;
  // The upsampler (pal_to_hd_upsample.sv).  XP: its X origin per path,
  // calibrated by scaler_run.sh's rtg720 (50 Hz) and rtg720c (60 Hz), RTG
  // 1:1 pixel-exact; it holds crt_post's latency and the generator's window.
  pal_to_hd_upsample #(
    .XP50(198),
    .XP60(196)
  ) myupsample (
    .clk_in(clk_114),
    .clk_out(clk_148),
    .i_pal_hsync(w_bh_hs),
    .i_pal_vsync(w_bh_vs),
    .i_pal_r(w_bh_r),
    .i_pal_g(w_bh_g),
    .i_pal_b(w_bh_b),
    .i_pix_stb(vga_clk_pixel),
    .i_rtg(s_rtg_114[1]),
    .i_hz60(w_hz60),
    .i_area(r_ctl_area),
    .i_fill(r_crt_cfg.fill),
    .i_edge_full(r_crt_cfg.edge_full),
    .o_hd_vsync(w_vsync),
    .o_frame_end(w_frame_end),
    .i_hd_hsync(r_50hz ? w_hd_gen_hsync : w_adv_hsync),
    .i_hd_vsync(w_hd_vsync),
    .i_hd_clk(w_adv_clk),
    .i_hd_hoffset(s_hoff1),
    .i_hd_voffset(s_voff1),
    .i_hd_hoffset_rtg(s_hoffr1),
    .i_hd_voffset_rtg(s_voffr1),
    .o_cur(w_m_cur),
    .o_nxt(w_m_nxt),
    .o_w0(w_m_w0),
    .o_w2(w_m_w2),
    .o_pix_stb(w_m_stb),
    .o_line_start(w_m_lstart),
    .o_vphase(w_m_vphase),
    .o_lw0(w_m_lw0),
    .o_lw1(w_m_lw1)
  );

  // the generator's active window: the pin DE (adv_ddr), osd_text's position;
  // tb_crt_frame.v's DE probe (n_dee)
  logic       w_adv_de;
  logic [7:0] w_o_r, w_o_g, w_o_b;      // the picture adv_ddr gets: the generator's + the OSD layer
  logic [7:0] w_gen_r, w_gen_g, w_gen_b;
  logic       w_gen_frame;
  // 720p50 / 720p60 raster (front porch by w_hz60), restarted at the upsampler's frame end.
  // Vertically: 15 blank lines, the 720 active ones (the rows the display showed when
  // adv_ddr made its own DE), the CEA-861 front porch (5), vsync (5) and back porch
  // (20, the 15 top lines included): 750 lines.  A frame VPOS ends before its vsync
  // line gets the vsync on the next frame's top lines (the generator's owed vsync).
  // Until 2026-12-17 the front porch was 0 / back porch 25.  (A Samsung
  // UE32ES6140W TV says "no signal" with either; still open 2026-12-18.)
  /* verilator lint_off PINCONNECTEMPTY */
  signal_generator #(
    .PAL_HZ_ACT_PIX(1280),
    .PAL_HZ_FRONT_PORCH(440),
    .PAL_HZ_FRONT_PORCH60(110),
    .PAL_HZ_SYNC_WIDTH(40),
    .PAL_HZ_BACK_PORCH(220),
    .PAL_VT_TOP(15),
    .PAL_VT_ACT_LN(720),
    .PAL_VT_FRONT_PORCH(5),
    .PAL_VT_SYNC_WIDTH(5),
    .PAL_VT_BACK_PORCH(20)
  ) hd_gen (
    .clk(clk_148),
    .reset(reset),
    .i_hz60(w_hz60),
    .i_frame_end(w_frame_end),
    .i_r(w_crt_r),
    .i_g(w_crt_g),
    .i_b(w_crt_b),
    .o_x(),
    .o_y(),
    .o_r(w_gen_r),
    .o_g(w_gen_g),
    .o_b(w_gen_b),
    .o_adv_clk(w_adv_clk),
    .o_hsync(w_hd_gen_hsync),
    .o_vsync(w_hd_vsync),
    .o_adv_de(w_adv_de),
    .o_frame(w_gen_frame)
  );

  // The OSD's text layer (findings/osd-redesign/plan.md 3.1, 4.2), over the
  // finished 720p picture: pixel-exact whatever the Amiga mode, the scaler
  // and the CRT effects.  It finds its position from the generator's pixel
  // enable, hsync, DE and frame pulse.  LAT 0: the overlay pipeline runs
  // ahead of the pixel, the last step is a combinational blend with the
  // generator's video, the syncs are not touched -- adv_ddr, the 60 Hz
  // upsampler (hsync_out) and the pins keep the generator's timing exactly,
  // and with the layer off w_o_* = w_gen_*.  (A LAT above 0 would delay the
  // video 2*LAT clk_148 and need the delayed o_hs / o_vs into adv_ddr.)
  // Write side: userio_osd's registered bus in CLK_28; palette and window
  // cross into clk_148 by a commit toggle at the frame pulse (wizard.xdc's
  // dll_28 -> clk_148 set_max_delay covers the static staging bits).
  // PE_PHASE 1: the video here changes at the pixel boundaries of adv_ddr's
  // word pairs, i.e. on the clock with ~w_adv_clk high (osd_text "Position");
  // VS_DE 15: the window's first frame after power-up already starts at the
  // generator's first DE line (PAL_VT_TOP 15; osd_text measures it from then on).
  localparam OSD_LAT = 0;
  osd_text #(
    .FONT_FILE(OSD_FONT_FILE),
    .LAT(OSD_LAT),
    .PE_PHASE(1),
    .VS_DE(15)
  ) my_osd_text (
    .clk(clk_148),
    .i_pe(~w_adv_clk),
    .i_frame(w_gen_frame),
    .i_r(w_gen_r),
    .i_g(w_gen_g),
    .i_b(w_gen_b),
    .i_hs(w_hd_gen_hsync),
    .i_vs(w_hd_vsync),
    .i_de(w_adv_de),
    .o_r(w_o_r),
    .o_g(w_o_g),
    .o_b(w_o_b),
    .o_hs(),
    .o_vs(),
    .o_de(),
    .wclk(i_osd_clk),
    // i_osd_txt: {commit, cfg[39:0], pal_we, pal_adr[5:0], pal_dat[7:0],
    //             font_we, font_adr[11:0], font_dat[7:0],
    //             txt_we, txt_lane[1:0], txt_adr[10:0], txt_dat[15:0]}
    .txt_commit(i_osd_txt[106]),
    .txt_cfg(i_osd_txt[105:66]),
    .pal_we(i_osd_txt[65]),
    .pal_adr(i_osd_txt[64:59]),
    .pal_dat(i_osd_txt[58:51]),
    .font_we(i_osd_txt[50]),
    .font_adr(i_osd_txt[49:38]),
    .font_dat(i_osd_txt[37:30]),
    .txt_we(i_osd_txt[29]),
    .txt_lane(i_osd_txt[28:27]),
    .txt_adr(i_osd_txt[26:16]),
    .txt_dat(i_osd_txt[15:0])
  );

  // 12-bit DDR to the ADV7511; DE the generator's window, the pins from IOB pad registers
  adv_ddr myadr_ddr (
    .clk_out(clk_148),
    .clk_in(w_adv_clk),
    .reset(reset),
    .hsync(w_hd_gen_hsync),
    .vsync(w_vsync),
    .de_in(w_adv_de),
    .data({w_o_r, w_o_g, w_o_b}),
    .clk_pixel_out(),
    .de_out(),
    .vsync_out(),
    .hsync_out(w_adv_hsync),
    .data_out(),
    .pad_clk(o_clk_pixel),
    .pad_de(o_de),
    .pad_vsync(o_vsync),
    .pad_hsync(o_hsync),
    .pad_data(o_data)
  );
  /* verilator lint_on PINCONNECTEMPTY */
endmodule
