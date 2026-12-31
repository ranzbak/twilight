// tb_crt_frame.v -- the HDMI path with the CRT emulation (pal_to_ddr.sv as
// in the tree) against the HDMI path as committed before it
// (ref/pal_to_ddr_ref.sv + ref/pal_to_hd_upsample_ref.v, 662cd10), fed the
// same Amiga picture.  Both pictures are taken where adv_ddr gets them
// (the 50/60 Hz select of the signal generators' outputs, 24 bit, one pixel
// per HD pixel clock while DE), 1280x720 per HD frame.
//
// Amiga side (clk_114) as in the CRT study (agnus_beamcounter.v PAL timing):
// 454 lowres pixels (7264 clk_114) per line, hsync hpos 37..69, 312 lines
// (313 in a long field), vsync lines 2..5 (short field: hsstrt .. hcenter;
// long field: hcenter .. line 6 hsstrt).  RGB from build/amiga_frame.hex
// (crt_mkframe.py), one word per superhires pixel (4 clk_114).  Syncs active
// high and two clk_114 after RGB, as pal_to_ddr gets them.
//
// plusargs
//   +cfg=H       OSD video config {scaling, beam, bloom, mask, 2 reserved
//                bits, edges full, aspect fill, scanline}, 14 bits, hex
//                (default 0; scaling, bits 13:12: 2 area, else sharp; bit 3
//                Edges Full (else CRT), bit 2 Aspect Fill (else 4:3))
//   +frame=F     the Amiga picture from F instead of build/amiga_frame.hex
//                (312 x 1816 words, crt_mkdither.py's format)
//   +hires=F     Denise's HIRES per line from F (312 words 0/1; default 0)
//   +srcdelay=N  delay the Amiga side (RGB, syncs, HIRES) by N clk_114, both
//                paths (the beam alignment leg: a pre-filtered source, delayed
//                as the filter delays the picture)
//   +sdump=F     the horizontal beam filter's output stream (crt_beamh.v) of
//                one input field from frame 2 on: "V S RRGGBB" per output
//                sample, V / S the line and sample the bench sends then
//   +cfg2=H +cfgframe=N +cfgline=L   change the config to cfg2 during HD
//                frame N, line L of the new path (the OSD-change leg; 3.1 ns
//                after that line's start, off the clk_148 grid)
//   +dbl         31 kHz input (amber's scandoubler: each line twice in 32 us;
//                since S4 the upsampler takes it as a native 31 kHz field of
//                624 lines, the chipset's 31 kHz geometry)
//   +lace        interlaced: long and short fields alternate
//   +split       a generated lowres/hires split screen instead of the picture
//                (see below), with Denise's HIRES driven to match
//   +rtg         i_rtg_enable = 1 on the Amiga picture above, with the pixel
//                strobe (vga_clk_pixel) VGA_PIXEL's chipset one: vga_strobe,
//                one clk_114 in 4 (minimig_virtual_top.v; one in 8 with
//                +dbl).  Without +rtg / +rtg720* the strobe is 0
//   +rtg720      an RTG source instead (see "RTG source" below): the
//                Picasso96 mode 1280x720 HiColor at 56.72 MHz, 1504 x 754
//                (50.0 Hz), i_rtg_enable 1
//   +rtg720c     the same at 113.44 MHz (256 colours, a CLUT mode), 2496 x
//                757 (60.04 Hz)
//   +rtght=N +rtgvt=N   N pixels per line / lines per frame instead
//   +rtgw=N +rtgh=N     N active pixels per line / active lines (default
//                1280 / 720)
//   +rtgvbp=N    lines from the end of vsync to the first active line
//                (default: the frame's rest after the active lines, 12
//                front porch, 5 vsync -- Picasso96 vertical sync position 12)
//   +rtgcpp=N    clk_114 per RTG pixel (default 2, +rtg720c 1; 1 is the
//                CLUT timing, any other N the 16-bit one: the pixel on RGB
//                in clocks S .. S + N - 1)
//   +rtghs=N +rtgha0=N   hsync pixels 0..N-1 (default 64), the first active
//                pixel (default 128)
//   +rtgvs=N +rtgfp=N    vsync lines (default 5), front porch lines from the
//                picture to vsync (default 12; sets the +rtgvbp default)
//   +rtgimg=F    the RTG picture from F (hex RRGGBB, +rtgw x +rtgh words,
//                line-major; nat_model.py pattern writes them) in place of
//                the coded pixel below
//   +hoffrtg=N +voffrtg=N   the RTG picture's Video Pos pair (default 0)
//   +swrtg=N     the PAL picture until input field N, then the RTG source
//                and i_rtg_enable (Workbench -> RTG)
//   +rtgsw=N     an RTG mode switch: at field N to 1280x720 (+rtg720's
//                timing, the coded pixel), at N + 8 back to the +rtg* mode
//   +rtgswv=N +rtgswv2=N   ... the first / the second starting in its line N
//                (default 0, the vsync)
//   +hoff=N +voff=N   the OSD Video Pos offsets of the new path (8 bit,
//                signed, -128..127; default 0, the reference path keeps 0)
//   +voff2=N +vofframe=F +voffline=L   change VPOS to voff2 during HD frame
//                F, line L of the new path (the VPOS-change legs)
//   +force60     both paths use the 60 Hz upsampler (r_50hz 0: forced)
//   +ring16      the line-rate mode on all 16 line buffers (see "ring")
//   +ntsc        NTSC input: 262-line fields (263 long with +lace), the
//                picture's lines 0..261; the line stays 227 CCK as Agnus
//                makes it here (agnus_beamcounter.v: no long lines), vsync
//                lines 2..5 as in PAL.  frame_freq then picks the 60 Hz path
//   +swfrom=F +swto=G   input fields F..G-1 NTSC, the others PAL (the
//                mode-switch leg, golden.sh: PAL -> NTSC -> PAL); a field
//                is one vcnt wrap, the first (partial) one is field 0
//   +first=N +frames=M   compare (and dump) HD frames N .. N+M-1 (default 3, 1)
//   +wrdump=F    the writer's view of one frame: every ring write from the
//                first write-side restart in HD frame 4 or later to the
//                next, "LINE WORD DATA" (LINE: of the picture, from the
//                sequencer's first line r_stop after the restart's line 0,
//                WORD in the line, DATA the 48-bit word, two samples
//                {b,g,r}); scaler_run.sh nat31 makes the model's source of it
//   +out=PREFIX  dump the new path's frames as PREFIX_<n>.hex (RRGGBB per
//                line, raster order) and its line phases as PREFIX_phase.txt:
//                per HD line "frame line phase hires vphase ratio y cur next"
//                (y: the exact-ratio stepping's position, 1/2^20 line; cur,
//                next: the source lines (vcnt) in the two buffers read)
//   +pins=F +pinsfile=PATH   dump the pins "sig F" hashes (see below), one
//                line per clk_148 half-cycle, "C D V H XXX" (o_clk_pixel
//                o_de o_vsync o_hsync, o_data in hex), to PATH (default
//                build/pins_<F>.txt); pins_diff.py compares two dumps
//   +nosync=F    from HD frame F of the new path on, its Amiga hsync and
//                vsync are held inactive (the chipset's syncs stopped, as in
//                RTG mode with the sync start past the frame size) while RGB
//                runs on; the reference path keeps them.  The signal
//                generator's watchdog then ends one frame of 1500 lines
//                (1499 hsyncs counted) and the raster free-runs at 750
//                lines (749 counted); a frame reaching 4000 lines ends the
//                run ("hd frame N: L lines, V vsync, no frame end")
// Prints "frame N: D pixels differ" per compared frame, "pic N: H P" for
// EVERY HD frame of the new path (a 64-bit FNV-1a hash of its captured
// pixels in raster order, and their count), "sig N: H C" for every HD frame
// at the pins (pal_to_ddr's outputs o_clk_pixel, o_de, o_vsync, o_hsync,
// o_data folded in at both clk_148 edges, from one rising edge of o_vsync
// to the next; C = clk_148 cycles), "fsig N" the same per input field N
// -- golden.sh compares them against the frames of the RTL before the
// scaler work (3987b84) -- "path N -> M at frame F field G" when the new
// path's 50/60 Hz choice moves, "lf N L" when HD frame N starts (L: in a
// long field), "lines N" (pixels
// captured, non-black), the path (50/60), "hd frame N: L lines, V vsync"
// for every HD frame of the new path (HD lines, and rising edges of the
// selected signal generator's vsync in it), with an RTG source "rtg path N:
// 1:1|time" (the upsampler's path in HD frame N, at line 360), every change of the
// frame-latched config ("cfg latched ... at frame end: 1" when it happened
// the clock after a frame end; "beam latched ..." for the beam filter's own
// latch in clk_114, with the input line it happened in).
// The vsync check at the pins: every HD frame from 1 on gets exactly one
// o_vsync pulse, 5 HD lines long (o_hsync rises while it is high), where a
// pulse that starts in a frame's lines 0..4 is the frame before's (late:
// signal_generator.sv).  "vsync FAIL: ..." for each fault, and at the end
// "vsync check: N frames, F faults" (golden.sh fails a leg on any FAIL).
//
// RTG source (+rtg720, +rtg720c): what minimig_virtual_top.v gives
// pal_to_ddr in RTG mode.  One strobe (vga_clk_pixel = VGA_PIXEL) per RTG
// pixel, in clock S, only in the active area (VGA_PIXEL is rtg_blank-gated).
// Its pixel on i_pal_r/g/b, black elsewhere, as the RTL times it (whatever
// pal_to_hd_upsample's tap): a 16-bit pixel (2 clk_114) in clocks S and
// S + 1 -- VideoStream.vhd's word is out ahead of the fetch strobe, VGA_PIXEL
// is rtg_pixel_d (one clock after it), red_reg one more -- except a line's
// first pixel, only in S + 1 (red_reg's blank gate, rtg_blank_d2); a CLUT
// pixel (+rtg720c, 1 clk_114) only in S + 1 too (akiko.vhd's CLUT register,
// a clock late, and the strobe with it; +oldstb, MUTANT: the strobe a clock
// early, as it was until 2026-12-30).
// Lines of +rtght pixels of 2 clk_114 (+rtg720c: of 1); hsync pixels
// 0..63, the active pixels from 128 on; +rtgvt lines: vsync lines 0..4
// (both edges at an hsync start, as Agnus's programmable sync), then
// +rtgvbp lines, +rtgh active lines, the rest.  (minimig.card
// programs the line length in colour clocks: 16 pixels at 56.72 MHz, 32
// at 113.44 MHz -- 1504 and 2496 are the nearest to 720p50 / 720p60.)
// Syncs active high, as pal_to_ddr gets them.  The pixel at (x, y) is
// 800000 | y << 11 | x (never black; rtg_check.py decodes it).
//
// +split picture: 32-superhires-pixel stripes (0 / 255).  Lowres lines carry
// them in green, hires lines in red; line 150 switches lowres -> hires at
// hpos 120 (before the upsampler's mid-line resolution sample) and is
// marked blue C8, line 200 switches at hpos 300 (after it) and is marked
// blue 64.  Lines 26..149 lowres, 151..199 hires, 201..249 lowres, 250..311 hires.
`timescale 1ns/1ps
module tb_crt_frame;

reg clk_114 = 0, clk_148 = 0, reset = 1;
always #4.4075 clk_114 = ~clk_114;   // 113.4375 MHz
`ifdef HP148
always #(`HP148) clk_148 = ~clk_148;  // another clk_hdmi (e.g. 3.367: 148.5 MHz)
`else
always #3.36364 clk_148 = ~clk_148;  // 148.6486 MHz, clk_hdmi (minimig_openaars_top.v)
`endif

// ---- controls ----
integer frames = 1, first = 3, cfgframe = -1, cfgline = 0, cfg = 0, cfg2 = 0;
reg lace = 0, dbl = 0, split = 0, rtg = 0, force60 = 0, dump = 0;
integer srcdelay = 0;
integer hoff = 0, voff = 0, voff2 = 0, vofframe = -1, voffline = 0;
integer hoffrtg = 0, voffrtg = 0;
integer ntscfrom = -1, ntscto = -1;
reg ntsc = 0;
reg [8*160-1:0] out;
initial begin
	if (!$value$plusargs("cfg=%h", cfg)) cfg = 0;
	if (!$value$plusargs("cfg2=%h", cfg2)) cfg2 = 0;
	if (!$value$plusargs("cfgframe=%d", cfgframe)) cfgframe = -1;
	if (!$value$plusargs("cfgline=%d", cfgline)) cfgline = 0;
	if (!$value$plusargs("frames=%d", frames)) frames = 1;
	if (!$value$plusargs("first=%d", first)) first = 3;
	dump = $value$plusargs("out=%s", out);
	lace    = $test$plusargs("lace");
	dbl     = $test$plusargs("dbl");
	split   = $test$plusargs("split");
	rtg     = $test$plusargs("rtg");   // +rtg720* match too
	force60 = $test$plusargs("force60");
	if (!$value$plusargs("srcdelay=%d", srcdelay)) srcdelay = 0;
	if (!$value$plusargs("hoff=%d", hoff)) hoff = 0;
	if (!$value$plusargs("hoffrtg=%d", hoffrtg)) hoffrtg = 0;
	if (!$value$plusargs("voffrtg=%d", voffrtg)) voffrtg = 0;
	if (!$value$plusargs("voff=%d", voff)) voff = 0;
	if (!$value$plusargs("voff2=%d", voff2)) voff2 = 0;
	if (!$value$plusargs("vofframe=%d", vofframe)) vofframe = -1;
	if (!$value$plusargs("voffline=%d", voffline)) voffline = 0;
	ntsc = $test$plusargs("ntsc");
	if (!$value$plusargs("swfrom=%d", ntscfrom)) ntscfrom = -1;
	if (!$value$plusargs("swto=%d", ntscto)) ntscto = -1;
end

// the OSD config, as userio_osd holds it (CLK_28; changes asynchronously to clk_148)
reg [13:0] crt_cfg = 14'd0;
reg        cfg_changed = 0;
initial #1 crt_cfg = cfg[13:0];


// ---- Amiga source ----
localparam W = 1816, H = 312;
integer i;
reg [23:0] img [0:W*H-1];
reg [8*300-1:0] framefn, hiresfn;
reg hl [0:H-1];
initial begin
	for (i = 0; i < H; i = i + 1) hl[i] = 0;
	if (!$value$plusargs("frame=%s", framefn)) framefn = "build/amiga_frame.hex";
	if (!$test$plusargs("split")) $readmemh(framefn, img);
	if ($value$plusargs("hires=%s", hiresfn)) $readmemh(hiresfn, hl);
end

reg [12:0] hcnt = 0;       // clk_114 in the line, 0..7263
reg [8:0]  vcnt = 300;     // start just before a vsync
reg        long_field = 0; // this field is the long one (lace)
reg        longnl = 0;     // +long: non-interlaced long fields, 313 lines each
initial longnl = $test$plusargs("long");
integer    field_no = 0;   // vcnt wraps so far
reg        ntsc_f = 0;     // this field is an NTSC one
initial #1 ntsc_f = ntsc || (ntscfrom == 0);
reg        jit = 0;        // +jit: every third field a line longer
initial jit = $test$plusargs("jit");
wire [8:0] vlast = (ntsc_f ? (long_field ? 9'd262 : 9'd261) : (long_field ? 9'd312 : 9'd311)) + (jit && field_no % 3 == 0);
wire [8:0] hpos = hcnt[12:4];
wire [12:0] h2 = (hcnt >= 13'd3632) ? hcnt - 13'd3632 : hcnt;   // +dbl: position in the half line
wire [8:0]  h2pos = h2[12:4];
reg        hs = 0, vs = 0;
reg [23:0] rgb = 0;
reg        hires = 0;
reg [1:0]  hs_d = 0, vs_d = 0;

// +split: the generated picture and Denise's HIRES at (vcnt, hpos)
function sp_hires(input [8:0] v, input [8:0] h);
	sp_hires = (v >= 151 && v <= 199) || (v >= 250) ||
	           (v == 150 && h >= 120) || (v == 200 && h >= 300);
endfunction
function [23:0] sp_rgb(input [8:0] v, input [8:0] h, input [10:0] x);
	reg [7:0] s, mk;
	begin
		s  = x[5] ? 8'hFF : 8'h00;
		mk = (v == 150) ? 8'hC8 : (v == 200) ? 8'h64 : 8'h00;
		// black up to hpos 88: hpos 0..12 already counts as the next line
		// (vcnt steps at hpos 0) but lands at the end of this line's buffer
		if (v < 26 || h < 89) sp_rgb = 24'h0;
		else if (sp_hires(v, h)) sp_rgb = {s, 8'h00, mk};     // {r, g, b}: red stripes
		else                     sp_rgb = {8'h00, s, mk};     // green stripes
	end
endfunction

always @(posedge clk_114) begin
	if (hcnt == 13'd7263) begin
		hcnt <= 0;
		if (vcnt == vlast) begin
			vcnt <= 0;
			long_field <= lace ? ~long_field : longnl;
			field_no = field_no + 1;
			ntsc_f <= ntsc || (field_no >= ntscfrom && field_no < ntscto);
		end else vcnt <= vcnt + 1'b1;
	end else hcnt <= hcnt + 1'b1;
	if (dbl) hs <= (h2pos >= 18 && h2pos < 35);
	else     hs <= (hpos >= 37 && hpos < 70);
	if (!long_field) begin
		if (vcnt == 2 && hpos == 37) vs <= 1;
		if (vcnt == 5 && hpos == 264) vs <= 0;
	end else begin
		if (vcnt == 2 && hpos == 264) vs <= 1;
		if (vcnt == 6 && hpos == 37) vs <= 0;
	end
	if (split) begin
		rgb   <= (vcnt >= H) ? 24'h0 : dbl ? sp_rgb(vcnt, h2pos, h2[12:2]) : sp_rgb(vcnt, hpos, hcnt[12:2]);
		hires <= (vcnt < H) && (dbl ? sp_hires(vcnt, h2pos) : sp_hires(vcnt, hpos));
	end else begin
		rgb   <= (vcnt >= H) ? 24'h0 : dbl ? img[vcnt * W + h2[11:1]] : img[vcnt * W + hcnt[12:2]];
		hires <= (vcnt < H) && hl[vcnt];
	end
	hs_d <= {hs_d[0], hs};
	vs_d <= {vs_d[0], vs};
end
// +srcdelay: the whole Amiga side N clk_114 later
reg [26:0] sd_line [0:255];
reg [7:0]  sd_wp = 8'd0;
initial for (i = 0; i < 256; i = i + 1) sd_line[i] = 27'd0;
wire [26:0] src_now = {hs_d[1], vs_d[1], hires, rgb};
always @(posedge clk_114) begin
	sd_line[sd_wp] <= src_now;
	sd_wp <= sd_wp + 8'd1;
end
// sd_line[sd_wp - n] holds src_now of n clocks ago
wire [7:0]  sd_rp = sd_wp - srcdelay[7:0];
wire [26:0] src_pal = (srcdelay > 0) ? sd_line[sd_rp] : src_now;

// ---- RTG source (+rtg720, +rtg720c; see the header) ----
reg     rtgsrc = 0;
integer rt_cpp = 2, rt_ht = 1504, rt_vt = 754, rt_w = 1280, rt_va = 720, rt_vbp = 24;
integer RT_VS = 5, RT_HS = 64, RT_HA0 = 128;
integer RT_FP = 12;   // lines from the picture to vsync: Picasso96 vert. sync position
reg [23:0] rt_img [0:(1 << 21) - 1];   // +rtgimg: up to 2M pixels
reg [8*300-1:0] rt_imgfn;
reg        rt_useimg = 0;
initial begin
	rtgsrc = $test$plusargs("rtg720");
	if ($test$plusargs("rtg720c")) rt_cpp = 1;
	if ($value$plusargs("rtgcpp=%d", rt_cpp)) ;
	if ($value$plusargs("rtghs=%d", RT_HS)) ;
	if ($value$plusargs("rtgha0=%d", RT_HA0)) ;
	if ($value$plusargs("rtgvs=%d", RT_VS)) ;
	if ($value$plusargs("rtgfp=%d", RT_FP)) ;
	rt_useimg = $value$plusargs("rtgimg=%s", rt_imgfn);
	if (rt_useimg) $readmemh(rt_imgfn, rt_img);
	if (!$value$plusargs("rtght=%d", rt_ht)) rt_ht = (rt_cpp == 1) ? 2496 : 1504;
	if (!$value$plusargs("rtgvt=%d", rt_vt)) rt_vt = (rt_cpp == 1) ? 757 : 754;
	if (!$value$plusargs("rtgw=%d", rt_w)) rt_w = 1280;
	if (!$value$plusargs("rtgh=%d", rt_va)) rt_va = 720;
	if (!$value$plusargs("rtgvbp=%d", rt_vbp)) rt_vbp = rt_vt - rt_va - RT_VS - RT_FP;
	if (rtgsrc) $display("rtg source: %0d x %0d pixels of %0d clk_114, %0d x %0d active, back porch %0d, %s",
	                     rt_ht, rt_vt, rt_cpp, rt_w, rt_va, rt_vbp, (rt_cpp == 1) ? "CLUT" : "16-bit");
end
integer rt_c = 0, rt_v = 0;   // clk_114 in the line, line in the frame
// +swrtg=N: the PAL picture until field N, then the RTG source with
// i_rtg_enable (the board's Workbench -> RTG mode switch)
integer swrtg = -1;
initial if (!$value$plusargs("swrtg=%d", swrtg)) swrtg = -1;
// +rtg is a prefix match, so +rtghs=... sets it too: off until the switch
initial #1 if (swrtg >= 0) rtg = 0;
// +rtgsw=N: an RTG mode switch at field N to the 1280x720 default (+rtg720's
// timing, the coded pixel) and back to the +rtg* mode at field N + 8
integer rtgsw = -1, sw_n = 0, rtgswv = 0, rtgswv2 = 0;
initial if (!$value$plusargs("rtgswv=%d", rtgswv)) rtgswv = 0;
initial if (!$value$plusargs("rtgswv2=%d", rtgswv2)) rtgswv2 = 0;
integer sw_s [0:10];   // the +rtg* mode's timing, kept for the way back
initial if (!$value$plusargs("rtgsw=%d", rtgsw)) rtgsw = -1;
initial #2 begin
	sw_s[0] = rt_ht; sw_s[1] = rt_vt; sw_s[2] = rt_w; sw_s[3] = rt_va; sw_s[4] = rt_vbp; sw_s[5] = rt_cpp;
	sw_s[6] = RT_HS; sw_s[7] = RT_HA0; sw_s[8] = RT_VS; sw_s[9] = RT_FP; sw_s[10] = rt_useimg;
end
always @(posedge clk_114) begin
	if (rtgsw >= 0 && sw_n < 2 && field_no == rtgsw + 8 * sw_n) begin
		if (sw_n == 0) begin
			rt_ht = 1504; rt_vt = 754; rt_w = 1280; rt_va = 720; rt_cpp = 2;
			RT_HS = 64; RT_HA0 = 128; RT_VS = 5; RT_FP = 12; rt_vbp = 17; rt_useimg = 0;
		end else begin
			rt_ht = sw_s[0]; rt_vt = sw_s[1]; rt_w = sw_s[2]; rt_va = sw_s[3]; rt_vbp = sw_s[4]; rt_cpp = sw_s[5];
			RT_HS = sw_s[6]; RT_HA0 = sw_s[7]; RT_VS = sw_s[8]; RT_FP = sw_s[9]; rt_useimg = sw_s[10];
		end
		rt_c <= 0;
		rt_v <= (sw_n == 0) ? rtgswv : rtgswv2;
		$display("rtgsw: RTG mode %0d x %0d at field %0d, %0t", rt_w, rt_va, field_no, $time);
		sw_n = sw_n + 1;
	end else if (swrtg >= 0 && !rtgsrc && field_no == swrtg) begin
		rtgsrc <= 1'b1;
		rtg    <= 1'b1;
		rt_c   <= 0;
		rt_v   <= 0;
		$display("swrtg: RTG source and enable on at field %0d, %0t", field_no, $time);
	end else if (rt_c == rt_ht * rt_cpp - 1) begin
		rt_c <= 0;
		rt_v <= (rt_v == rt_vt - 1) ? 0 : rt_v + 1;
	end else rt_c <= rt_c + 1;
end
integer rt_y, rt_q, rt_p, rt_sq;
reg     oldstb = 0;
initial oldstb = $test$plusargs("oldstb");
reg [23:0] rt_rgb;
reg        rt_stb, rt_hs, rt_vs;
always @* begin
	rt_y   = rt_v - (RT_VS + rt_vbp);   // active line, 0 .. +rtgh - 1
	rt_q   = rt_c - RT_HA0 * rt_cpp;    // clk_114 since the line's first strobe
	// the pixel on RGB this clock (see the header), -1 none
	if (rt_cpp == 1) rt_p = rt_q - 2;                                     // CLUT
	else             rt_p = (rt_q >= 1 && rt_q < rt_w * rt_cpp) ? rt_q / rt_cpp : -1;   // 16-bit: S .. S + cpp - 1
	rt_hs  = (rt_c < RT_HS * rt_cpp);
	rt_vs  = (rt_v < RT_VS);
	rt_sq  = rt_q - (rt_cpp == 1 && !oldstb);
	rt_stb = (rt_y >= 0 && rt_y < rt_va && rt_sq >= 0 && rt_sq < rt_w * rt_cpp && rt_sq % rt_cpp == 0);
	rt_rgb = !(rt_y >= 0 && rt_y < rt_va && rt_p >= 0 && rt_p < rt_w) ? 24'h0 :
	         rt_useimg ? rt_img[rt_y * rt_w + rt_p] : 24'h800000 | (rt_y[9:0] << 11) | rt_p[10:0];
end
// ---- +crtc: the RTG source from the RTL (R9, findings/rtg-review/r9-crtc.md) ----
// rtl/rtg/rtg_crtc.v makes the raster; minimig_virtual_top.v's RTG path
// around it is copied: the fetch counter, rtg_pixel, the CLUT byte select,
// VGA_PIXEL's RTG term, the blank delays and the colour register (red_reg
// & co., black in the blank and with DISP off), VGA_HS / VGA_VS = the
// CRTC's syncs while it is on (pal_to_ddr gets them active high);
// VideoStream.vhd's read side (q registered from the read pointer, which
// rdreq advances and the CRTC's frame start reloads) and akiko.vhd's CLUT
// register.  Pixel n of the frame (the n-th the FIFO hands out) is the
// coded pixel (n mod W, n / W) -- or +rtgimg's word n -- so the scaler's
// checks (rtg_check.py, the writer's) see whether the raster's active area
// is exactly the mode's.  The registers are written through the CRTC's
// bus port as minimig.card's SetCrtc computes them from the P96 ModeInfo:
//   +p96w=N +p96h=N +p96ht=N +p96hss=N +p96hsz=N +p96vt=N +p96vss=N +p96vsz=N
//                the mode (default 1280x720 HiColor, Paul's 1504 x 754)
//   +p96cw=H     the control word (akiko $B80104): bit 15 CLUT, 3:0 the
//                fetch divider (default 0001: 56.72 MHz HiColor)
//   +crtcon=F    ON written at input field F (default 4; the chipset's
//                PAL source shows before, and runs on underneath)
//   +crtcsw=F    an RTG-to-RTG mode change: at field F to 640x480 HiColor
//                (Paul's 1096 x 518 at 28.36 MHz), at F + 8 back ("rtgsw:")
//   +crtcoff=F   ON cleared at field F: the chipset's picture again
// Built with -DEAGA (crt_build.sh EAGA=1) the raster is rtl/eaga/eaga_raster.v (S03), the driver's side as above and
//   +size=N +sizeon=F   Apollo's size N (1..21) asked for at field F (default 1)
//   +size2=N +size2on=F   ... then size N (0: none, the driver's or the chipset's picture)
//   +clut8       the picture in 8 bit
//   (the raster takes the chipset's first fields for the end of a long steady run: in step from the first field it may)
//   +vbloff=F +vblon=G   no vertical blank pulses of the chipset in fields F..G-1
//   +nofollow, +badtap (MUTANTS): the raster never in step / the blank ends as for the driver
//   +wrdx=N      the writer check's pixel offset (default 0), and
//   +wrdup=1     every even pixel twice, no odd one: wrong expectations, for
//                crtc_run.sh's planted faults
reg     crtc = 0;
integer p96w = 1280, p96h = 720, p96ht = 1504, p96hss = 0, p96hsz = 22, p96vt = 754, p96vss = 16, p96vsz = 4;
integer p96cw = 1, crtcon = 4, crtcsw = -1, crtcoff = -1, cr_wrdx = 0, cr_wrdup = 0, cr_w = 1280, cr_wd = 1280;
initial begin
	crtc = $test$plusargs("crtc");
	if ($value$plusargs("p96w=%d", p96w)) ;
	if ($value$plusargs("p96h=%d", p96h)) ;
	if ($value$plusargs("p96ht=%d", p96ht)) ;
	if ($value$plusargs("p96hss=%d", p96hss)) ;
	if ($value$plusargs("p96hsz=%d", p96hsz)) ;
	if ($value$plusargs("p96vt=%d", p96vt)) ;
	if ($value$plusargs("p96vss=%d", p96vss)) ;
	if ($value$plusargs("p96vsz=%d", p96vsz)) ;
	if ($value$plusargs("p96cw=%h", p96cw)) ;
	if ($value$plusargs("crtcon=%d", crtcon)) ;
	if ($value$plusargs("crtcsw=%d", crtcsw)) ;
	if ($value$plusargs("crtcoff=%d", crtcoff)) ;
	if ($value$plusargs("wrdx=%d", cr_wrdx)) ;
	if ($value$plusargs("wrdup=%d", cr_wrdup)) ;
end
reg         cr_we = 1'b0;
reg  [4:1]  cr_a = 4'd0;
reg  [15:0] cr_d = 16'd0;
wire [15:0] cr_q;
wire        cr_on, cr_disp, cr_hs, cr_vs, cr_hb, cr_vb, cr_fs, cr_irq;
reg  [3:0]  cr_pwd = 4'd1;   // akiko's control word: fetch divider, CLUT
reg         cr_clutd = 1'b0;
`ifdef EAGA
integer     ea_size = 0, ea_on = 1, ea_size2 = 0, ea_on2 = 1000000, ea_voff = 1000000, ea_von = 1000000;
reg         ea_8 = 1'b0, ea_vbl = 1'b0;
initial begin
	if ($value$plusargs("size=%d", ea_size)) ;
	if ($value$plusargs("sizeon=%d", ea_on)) ;
	if ($value$plusargs("size2=%d", ea_size2)) ;
	if ($value$plusargs("size2on=%d", ea_on2)) ;
	if ($value$plusargs("vbloff=%d", ea_voff)) ;
	if ($value$plusargs("vblon=%d", ea_von)) ;
	ea_8 = $test$plusargs("clut8");
end
always @(posedge clk_114) ea_vbl <= vcnt == 9'd0 && hpos == 9'd8 && !(field_no >= ea_voff && field_no < ea_von);   // agnus_beamcounter vbl_int
wire [4:0]  ea_req = field_no >= ea_on2 ? 5'(ea_size2) : field_no >= ea_on ? 5'(ea_size) : 5'd0, ea_cur;
wire [3:0]  ea_pw;
wire [11:0] ea_w, ea_line;
wire        ea_twice, ea_fn;
eaga_raster cr (.clk(clk_114), .reset_n(1'b1), .we(cr_we), .a(cr_a), .d(cr_d), .q(cr_q),
             .size(ea_req), .vbl(ea_vbl), .cur(ea_cur), .pw(ea_pw), .width(ea_w), .twice(ea_twice), .line(ea_line),
             .on(cr_on), .disp(cr_disp), .hs(cr_hs), .vs(cr_vs), .hblank(cr_hb), .vblank(cr_vb),
             .frame_n(ea_fn), .irq(cr_irq));
assign      cr_fs = !ea_fn;
wire        ea_ap = ea_cur != 5'd0;
wire [3:0]  cr_pw = ea_ap ? ea_pw : cr_pwd;
wire        cr_clut = !ea_ap && cr_clutd;
reg         ea_bt = 1'b0;
initial ea_bt = $test$plusargs("badtap");
wire        ea_first = ea_ap && !ea_8 && !ea_bt;   // the blank ends in time for the first pixel (minimig_virtual_top.v)
always @(posedge clk_114) if (cr_fs) cr_w = ea_ap ? int'(ea_w) : cr_wd;
reg [4:0]   ea_cq = 5'd0;
reg         ea_fq = 1'b0;
always @(posedge clk_114) begin
	ea_cq <= ea_cur; ea_fq <= cr.follow;
	if (ea_cq != ea_cur) $display("eaga: size %0d at field %0d, line %0d, clock %0d", ea_cur, field_no, vcnt, hcnt);
	if (ea_fq != cr.follow) $display("eaga: following %0d at field %0d", cr.follow, field_no);
end
initial begin
	#1;
	if ($test$plusargs("nofollow")) force cr.goods = 3'd0;
	else begin force cr.goods = 3'd7; wait (field_no == 2); release cr.goods; end
end
`else
rtg_crtc cr (.clk(clk_114), .reset_n(1'b1), .we(cr_we), .a(cr_a), .d(cr_d), .q(cr_q),
             .on(cr_on), .disp(cr_disp), .hs(cr_hs), .vs(cr_vs), .hblank(cr_hb), .vblank(cr_vb),
             .fstart(cr_fs), .irq(cr_irq));
wire [3:0]  cr_pw = cr_pwd;
wire        cr_clut = cr_clutd, ea_ap = 1'b0, ea_first = 1'b0;
localparam  ea_8 = 1'b0;
always @* cr_w = cr_wd;
`endif
// one register write as akiko makes it: the level for a few clocks
task cr_wr(input [4:1] a, input [15:0] d);
	begin
		@(posedge clk_114); cr_we <= 1'b1; cr_a <= a; cr_d <= d;
		repeat (3) @(posedge clk_114);
		cr_we <= 1'b0;
		repeat (2) @(posedge clk_114);
	end
endtask
// minimig.card SetCrtc: the ModeInfo in clk_114 clocks (2 x clocks per
// pixel k2 = the fetch's clocks in CLUT, twice them in HiColor)
task cr_mode(input integer w, input integer h, input integer ht, input integer hss, input integer hsz,
             input integer vt, input integer vss, input integer vsz, input integer cw);
	integer k2, lc, hs0, hs1;
	begin
		k2 = (cw[3:0] + 1) * (cw[15] ? 1 : 2);
		lc = ht * k2 / 2;
		hs0 = ((hss < 0) ? 0 : hss) * k2 / 2;
		hs1 = hs0 + hsz * k2 / 2;
		if (hs1 >= lc) hs1 = hs1 - lc;
		cr_pwd = cw[3:0]; cr_clutd = cw[15]; cr_wd = w;
		cr_wr(4'h4, 16'(lc - 1));
		cr_wr(4'h5, 16'(lc - w * k2 / 2 - 1));
		cr_wr(4'h6, 16'(hs0));
		cr_wr(4'h7, 16'(hs1));
		cr_wr(4'h8, 16'(vt - 2));
		cr_wr(4'h9, 16'(vt - 2 - h));
		cr_wr(4'hA, 16'(vss));
		cr_wr(4'hB, 16'(vss + vsz));
		$display("crtc mode %0d x %0d, line %0d clk_114 (%0d / pixel x2), frame %0d lines, %0s, at field %0d, %0t",
		         w, h, lc, k2, vt - 1, cw[15] ? "CLUT" : "HiColor", field_no, $time);
	end
endtask
// the driver's sequence: SetGC (the mode), SetSwitch (ON) at +crtcon,
// the mode changes, SetSwitch off
initial if ($test$plusargs("crtc")) begin
	#10;
	cr_mode(p96w, p96h, p96ht, p96hss, p96hsz, p96vt, p96vss, p96vsz, p96cw);
	wait (field_no == crtcon);
	cr_wr(4'hC, 16'd1);
	$display("swrtg: crtc ON at field %0d, %0t", field_no, $time);
	if (crtcsw >= 0) begin
		wait (field_no == crtcsw);
		$display("rtgsw: RTG mode 640 x 480 at field %0d, %0t", field_no, $time);
		cr_mode(640, 480, 1096, 16, 64, 518, 12, 5, 16'h0003);
		wait (field_no == crtcsw + 8);
		$display("rtgsw: RTG mode %0d x %0d at field %0d, %0t", p96w, p96h, field_no, $time);
		cr_mode(p96w, p96h, p96ht, p96hss, p96hsz, p96vt, p96vss, p96vsz, p96cw);
	end
	if (crtcoff >= 0) begin
		wait (field_no == crtcoff);
		cr_wr(4'hC, 16'd0);
		$display("crtc OFF at field %0d, %0t", field_no, $time);
	end
end
// minimig_virtual_top.v's RTG path (copied; rtg_ext 0, no sprite)
wire       cr_ena   = cr_on;
wire       cr_blank = cr_vb | cr_hb;
reg  [3:0] cr_pc = 4'd0;
reg        cr_sel = 1'b0, cr_sel_d = 1'b0, cr_pd = 1'b0, cr_bd = 1'b1, cr_bd2 = 1'b1;
wire       cr_pix  = cr_ena && !cr_blank && cr_pc == cr_pw;
wire       cr_cpix = cr_sel & !cr_sel_d;
reg        cr_cstb = 1'b0;
wire       cr_stb  = (cr_clut || (ea_ap && ea_8)) && !oldstb ? cr_cstb : cr_pd | (cr_cpix & cr_clut);
always @(posedge clk_114) begin
	cr_pd    <= cr_pix;
	cr_cstb  <= cr_pd | (cr_cpix & cr_clut);
	cr_bd    <= cr_blank;
	cr_bd2   <= cr_bd;
	cr_sel_d <= cr_sel;
	if (cr_pc == {1'b0, cr_pw[3:1]}) cr_sel <= 1'b1;
	if (cr_blank || cr_pix) begin
		cr_pc  <= 4'd0;
		cr_sel <= 1'b0;
	end else cr_pc <= cr_pc + 4'd1;
end
// VideoStream's read side (reset_n = !fstart & ena) and akiko's CLUT register
integer cr_out = 0, cr_qw = 0, cr_cid = 0;
always @(posedge clk_114) begin
	if (cr_pix) cr_out <= cr_out + 1;
	if (cr_fs || !cr_ena) cr_out <= 0;
	cr_qw  <= cr_out;
	cr_cid <= 2 * cr_qw + (cr_sel_d ? 1 : 0);   // the low byte is the word's second pixel
end
function [23:0] cr_code(input integer n);
	integer y, x;
	begin
		y = n / cr_w; x = n % cr_w;
		cr_code = rt_useimg ? rt_img[n] : 24'h800000 | (24'(y[9:0]) << 11) | 24'(x[10:0]);
	end
endfunction
reg [23:0] cr_rgb = 24'd0;
reg [23:0] cr_pal = 24'd0;   // Apollo's 8 bit: a step a pixel, then akiko's CLUT register
always @(posedge clk_114) begin
	cr_pal <= cr_code(cr_qw);
	cr_rgb <= !(!(ea_first ? cr_bd : cr_bd2) && cr_disp) ? 24'd0 : cr_clut ? cr_code(cr_cid) : ea_ap && ea_8 ? cr_pal : cr_code(cr_qw);
end
wire rtgsrc_e = crtc ? cr_on : rtgsrc;   // the RTG source drives the scaler
wire rtg_e    = crtc ? cr_on : rtg;      // i_rtg_enable (RTG_ENABLE)
// the CRTC's frames shown (the PAL source runs on underneath, untouched)
integer cr_frames = 0;
always @(posedge clk_114) if (crtc && cr_on && cr_fs) cr_frames = cr_frames + 1;
final if (crtc) $display("crtc: %0d RTG frames shown", cr_frames);

// +crtcnomux (MUTANT, crtc_run.sh nomux): the CRTC's picture with the
// chipset's syncs, as without the input mux in minimig_virtual_top.v
reg crtcnomux = 0;
initial crtcnomux = $test$plusargs("crtcnomux");
wire [1:0]  cr_sync = crtcnomux ? src_pal[26:25] : {cr_hs, cr_vs};
wire [26:0] src = rtgsrc_e ? (crtc ? {cr_sync, 1'b0, cr_rgb} : {rt_hs, rt_vs, 1'b0, rt_rgb}) : src_pal;
// the pixel strobe: VGA_PIXEL as minimig_virtual_top.v makes it.  RTG
// source: rtg_pixel_d (above); the Amiga picture with +rtg: vga_strobe,
// its counter as there (_15khz: steps of 2 -> one clk_114 in 4).  The
// hardware never gets that pair (with RTG on VGA_PIXEL is the RTG strobe);
// its 312-line frames take the time-based path, which does not use the
// strobe (crt_run.sh rtg, rtg0: the CRT effects gated off with RTG on)
reg [2:0] vga_strobe_ctr = 3'd0;
always @(posedge clk_114)
	vga_strobe_ctr <= !dbl ? {vga_strobe_ctr[2:1], 1'b0} + 3'b010 : vga_strobe_ctr + 3'b001;
wire pix_stb = rtgsrc_e ? (crtc ? cr_stb : rt_stb) : rtg_e ? (vga_strobe_ctr == 3'b000) : 1'b0;
wire        pal_hs = src[26], pal_vs = src[25], src_hires = src[24];
// +nosync: the new path's syncs from HD frame nosync on (set below)
integer     nosync = -1;
reg         ns_on = 1'b0;
initial if (!$value$plusargs("nosync=%d", nosync)) nosync = -1;
wire        dut_hs = ns_on ? 1'b0 : pal_hs, dut_vs = ns_on ? 1'b0 : pal_vs;
wire [23:0] src_rgb = src[23:0];

// ---- the two HDMI paths ----
wire n_clk, n_de, n_vs, n_hs, r_clk, r_de, r_vs, r_hs;
wire [11:0] n_d, r_d;
pal_to_ddr #(.CRT_LUT_FILE("../../rtl/openaars/adv7511/crt_lut.mem"),
             .CRT_BLOOM_FILE("../../rtl/openaars/adv7511/crt_bloom.mem"),
             .CRT_HDEC_FILE("../../rtl/openaars/adv7511/crt_hdec.mem"),
             .CRT_HENC_FILE("../../rtl/openaars/adv7511/crt_henc.mem"),
             .CRT_HK_FILE("../../rtl/openaars/adv7511/crt_hk.mem"),
             .CRT_SDEC_FILE("../../rtl/openaars/adv7511/crt_sdec.mem"),
             .CRT_SENC_FILE("../../rtl/openaars/adv7511/crt_senc.mem"),
             .CRT_SWROM_FILE("../../rtl/openaars/adv7511/crt_swrom.mem"),
             .OSD_FONT_FILE("../../rtl/openaars/adv7511/osd_font.mem")) dut (
	.clk_148(clk_148), .clk_114(clk_114), .reset(reset), .vga_clk_pixel(pix_stb),
	.i_pal_hsync(dut_hs), .i_pal_vsync(dut_vs),
	.i_pal_r(src_rgb[23:16]), .i_pal_g(src_rgb[15:8]), .i_pal_b(src_rgb[7:0]),
	.i_hoffset(hoff[7:0]), .i_voffset(voff[7:0]), .i_rtg_enable(rtg_e),
	.i_hoffset_rtg(hoffrtg[7:0]), .i_voffset_rtg(voffrtg[7:0]),
	.i_crt_cfg(crt_cfg), .i_pal_hires(src_hires), .i_pal_shres(1'b0),
	.i_osd_clk(osd_clk), .i_osd_txt(osd_txt),   // the OSD text layer: tb_crt_osd2.vh
	.o_clk_pixel(n_clk), .o_de(n_de), .o_vsync(n_vs), .o_hsync(n_hs), .o_data(n_d)
);
pal_to_ddr_ref ref0 (
	.clk_148(clk_148), .clk_114(clk_114), .reset(reset), .vga_clk_pixel(1'b0),
	.i_pal_hsync(pal_hs), .i_pal_vsync(pal_vs),
	.i_pal_r(src_rgb[23:16]), .i_pal_g(src_rgb[15:8]), .i_pal_b(src_rgb[7:0]),
	.i_hoffset(8'd0), .i_voffset(8'd0), .i_rtg_enable(rtg_e),
	.o_clk_pixel(r_clk), .o_de(r_de), .o_vsync(r_vs), .o_hsync(r_hs), .o_data(r_d)
);

initial begin
	#200 reset = 0;
end
// +force60: both paths on the 60 Hz upsampler
initial begin
	#1;
	if ($test$plusargs("force60")) begin
		// the new path's r_50hz is a wire (~myfreq.o_hz60): Verilator's force
		// reaches a register's readers, not a wire's, so force the register
		force dut.myfreq.r_hz60 = 1'b1;
		force ref0.r_50hz = 1'b0;
	end
end

// the line buffers start black (a real BRAM powers up 0 too)
initial begin
	for (i = 0; i < 8192; i = i + 1) dut.myupsample.upsample_blk_ram.mem[i] = 0;
	for (i = 0; i < dut.myupsample.RING_WORDS - 8192; i = i + 1) dut.myupsample.upsample_blk_ram_hi.mem[i] = 0;
end
initial for (i = 0; i < 16384; i = i + 1) begin
	ref0.my50hzupsample.upsample_blk_ram.mem[i] = 0;
	ref0.my60hzupsample.upsample_blk_ram.mem[i] = 0;
end

// ---- capture: what adv_ddr gets ----
wire        n_sel = dut.r_50hz;
wire        n_hdclk = dut.w_adv_clk;
wire        n_dee   = dut.w_adv_de;
wire        n_frame = dut.hd_gen.r_frame;
wire [23:0] n_px    = {dut.w_o_r, dut.w_o_g, dut.w_o_b};
wire        r_sel = ref0.r_50hz;
wire        r_hdclk = ref0.w_adv_clk;
wire        r_dee   = r_sel ? ref0.w_50_adv_de : ref0.w_60_adv_de;
wire        r_frame = r_sel ? ref0.hd_50hz_gen.r_frame : ref0.hd_60hz_gen.r_frame;
wire [23:0] r_px    = {ref0.w_o_r, ref0.w_o_g, ref0.w_o_b};

reg [23:0] fb_n [0:1280*720-1];
reg [23:0] fb_r [0:1280*720-1];
integer hdl = 0;
integer px_n = 0, px_r = 0, fno_n = 0, fno_r = 0, done_n = 0, done_r = 0, lit_n = 0;
reg ck_n = 0, ck_r = 0;

task dump_n(input integer n);
	integer fo, ko; reg [8*200-1:0] fn;
	begin
		$sformat(fn, "%0s_%0d.hex", out, n);
		fo = $fopen(fn, "w");
		for (ko = 0; ko < 1280*720; ko = ko + 1) $fwrite(fo, "%06x\n", fb_n[ko]);
		$fclose(fo);
	end
endtask

// pixel hash per HD frame (all frames), FNV-1a 64
localparam [63:0] FNV0 = 64'hcbf29ce484222325, FNVP = 64'h00000100000001b3;
reg [63:0] ph_n = FNV0;
reg        sel_q = 1'b1;
always @(posedge clk_148) begin
	ck_n <= n_hdclk;
	sel_q <= n_sel;
	if (n_sel != sel_q) $display("path %0d -> %0d at frame %0d field %0d", sel_q ? 50 : 60, n_sel ? 50 : 60, fno_n, field_no);
	if (n_frame) begin
		$display("pic %0d: %016h %0d", fno_n, ph_n, px_n);
		ph_n = FNV0;
		if (fno_n >= first && fno_n < first + frames) begin
			$display("new frame %0d: %0d pixels, %0d non-black, path %0d Hz", fno_n, px_n, lit_n, n_sel ? 50 : 60);
			if (dump) dump_n(fno_n);
			done_n = done_n + 1;
		end
		fno_n = fno_n + 1; px_n = 0; lit_n = 0;
		$display("lf %0d %0d", fno_n, long_field);   // the HD frame starting: long field?
	end else if (ck_n && !n_hdclk && n_dee) begin
		ph_n = (ph_n ^ {40'd0, n_px}) * FNVP;
		if (px_n < 1280*720) fb_n[px_n] = n_px;
		if (n_px != 24'd0) lit_n = lit_n + 1;
		px_n = px_n + 1;
	end
end
// the pins, both clk_148 edges, from one o_vsync rising edge to the next
reg [63:0] sg_h = FNV0;
integer    sg_n = 0, sg_c = 0;
reg        sg_vs = 1'b0;
wire [15:0] pins = {n_clk, n_de, n_vs, n_hs, n_d};
// +pins=F: the samples sig F folds in, as text, one line each
integer    pn_f = -1, pn_fd = 0, pn_c = 0;
reg [8*200-1:0] pn_fn;
initial if ($value$plusargs("pins=%d", pn_f)) begin
	if (!$value$plusargs("pinsfile=%s", pn_fn)) $sformat(pn_fn, "build/pins_%0d.txt", pn_f);
	pn_fd = $fopen(pn_fn, "w");
	if (pn_fd == 0) $display("pins: cannot open %0s", pn_fn);
end
task pins_line;
	begin
		$fwrite(pn_fd, "%b %b %b %b %03h\n", pins[15], pins[14], pins[13], pins[12], pins[11:0]);
		pn_c = pn_c + 1;
	end
endtask
always @(posedge clk_148) begin
	sg_vs <= n_vs;
	if (n_vs && !sg_vs) begin
		$display("sig %0d: %016h %0d", sg_n, sg_h, sg_c);
		sg_n = sg_n + 1; sg_h = FNV0; sg_c = 0;
		if (pn_fd != 0 && sg_n == pn_f + 1) begin
			$fclose(pn_fd); pn_fd = 0;
			$display("pins %0d: %0d lines", pn_f, pn_c);
		end
	end
	if (pn_fd != 0 && sg_n == pn_f) pins_line;
	sg_h = (sg_h ^ {48'd0, pins}) * FNVP;
	sg_c = sg_c + 1;
end
always @(negedge clk_148) begin
	if (pn_fd != 0 && sg_n == pn_f) pins_line;
	sg_h = (sg_h ^ {47'd0, 1'b1, pins}) * FNVP;
end
final if (pn_fd != 0) begin
	$fclose(pn_fd);
	$display("pins %0d: the run ended inside the window (%0d lines)", pn_f, pn_c);
end
// the same per INPUT field ("fsig N": field N of the Amiga side, from its
// first clk_148 to its last): windows at fixed times, so a design that
// puts out one vsync more or less (the two-chain design's splice at a
// 50/60 Hz switch) does not renumber the later ones
reg [63:0] fs_h = FNV0;
integer    fs_n = 0, fs_c = 0;
always @(posedge clk_148) begin
	if (field_no != fs_n) begin
		$display("fsig %0d: %016h %0d", fs_n, fs_h, fs_c);
		fs_n = field_no; fs_h = FNV0; fs_c = 0;
	end
	fs_h = (fs_h ^ {48'd0, pins}) * FNVP;
	fs_c = fs_c + 1;
end
always @(negedge clk_148) fs_h = (fs_h ^ {47'd0, 1'b1, pins}) * FNVP;
integer diff, kd;
always @(posedge clk_148) begin
	ck_r <= r_hdclk;
	if (r_frame) begin
		if (fno_r >= first && fno_r < first + frames) begin
			// fb_n of the same frame is complete: the paths run in lockstep
			// (same clocks, same frame-end source), checked below
			diff = 0;
			for (kd = 0; kd < 1280*720; kd = kd + 1) if (fb_n[kd] !== fb_r[kd]) diff = diff + 1;
			$display("frame %0d: %0d pixels differ (ref %0d pixels, new frame no %0d)", fno_r, diff, px_r, fno_n);
			done_r = done_r + 1;
		end
		fno_r = fno_r + 1; px_r = 0;
	end else if (ck_r && !r_hdclk && r_dee) begin
		if (px_r < 1280*720) fb_r[px_r] = r_px;
		px_r = px_r + 1;
	end
end

// ---- the vsync check at the pins (see the header) ----
localparam VC_N = 4096;
integer vc_cnt [0:VC_N-1];
integer vc_f = 0, vc_hs = 0, vc_bad = 0, vc_k, vc_done = 0;
reg     vc_vq = 1'b0, vc_hq = 1'b0;
initial for (vc_k = 0; vc_k < VC_N; vc_k = vc_k + 1) vc_cnt[vc_k] = 0;
always @(posedge clk_148) begin
	vc_vq <= n_vs;
	vc_hq <= n_hs;
	if (n_hs && !vc_hq) vc_hs = vc_hs + 1;
	if (n_vs && !vc_vq) begin
		vc_hs = 0;
		vc_k = (dut.hd_gen.vt_count < 5) ? vc_f - 1 : vc_f;
		if (vc_k >= 0 && vc_k < VC_N) vc_cnt[vc_k] = vc_cnt[vc_k] + 1;
	end
	if (!n_vs && vc_vq && vc_hs != 5) begin
		vc_bad = vc_bad + 1;
		$display("vsync FAIL: a pulse of %0d lines, ending in HD frame %0d", vc_hs, vc_f);
	end
	if (n_frame) begin
		// HD frame vc_f + 1 starts: frame vc_f - 1's late lines are over
		if (vc_f >= 2 && vc_f - 1 < VC_N) begin
			vc_done = vc_done + 1;
			if (vc_cnt[vc_f - 1] != 1) begin
				vc_bad = vc_bad + 1;
				$display("vsync FAIL: HD frame %0d has %0d vsync pulses", vc_f - 1, vc_cnt[vc_f - 1]);
			end
		end
		vc_f = vc_f + 1;
	end
end
final $display("vsync check: %0d frames, %0d faults", vc_done, vc_bad);

// ---- logs: line phase (new path), frame ends and the config latch ----
integer fdp = 0;
reg [8*200-1:0] fname;
integer hdvs = 0, hdfno = 0;
reg     vs_q = 0;
// the generator's hsync period (rising edge to rising edge), per HD frame
integer hsp_t = 0, hsp_last = -1, hsp_min = 1 << 30, hsp_max = 0;
reg     hsp_q = 0;
always @(posedge clk_148) begin
	hsp_t = hsp_t + 1;
	hsp_q <= dut.w_hd_gen_hsync;
	if (dut.w_hd_gen_hsync && !hsp_q) begin
		if (hsp_last >= 0) begin
			if (hsp_t - hsp_last < hsp_min) hsp_min = hsp_t - hsp_last;
			if (hsp_t - hsp_last > hsp_max) hsp_max = hsp_t - hsp_last;
		end
		hsp_last = hsp_t;
	end
end
always @(posedge clk_148) begin
	vs_q <= dut.w_hd_vsync;
	if (dut.w_hd_vsync && !vs_q) hdvs = hdvs + 1;
	if (n_frame) begin
		// the frame that ends here: same numbering as "new frame N"
		$display("hd frame %0d: %0d lines, %0d vsync, generator hsync period %0d..%0d clocks", hdfno, hdl, hdvs, hsp_min, hsp_max);
		hsp_min = 1 << 30; hsp_max = 0;
		hdfno = hdfno + 1;
		hdvs = 0;
		hdl = 0;
	end
	if (dut.w_m_lstart) begin
		if (dump) begin
			if (fdp == 0) begin $sformat(fname, "%0s_phase.txt", out); fdp = $fopen(fname, "w"); end
			$fwrite(fdp, "%0d %0d %0d %0d %0d %0d %0d %0d %0d\n", fno_n, hdl, 0, 0,
			        dut.w_m_vphase, 1, $signed(dut.myupsample.r_yl) >>> 4, rg_vc[rg_want(0) & 1023],
			        rg_vc[rg_want(1) & 1023]);
		end
		// the RTG source: the path this HD frame shows it on (mid-frame)
		if (rtgsrc_e && hdl == 360)
			$display("rtg path %0d: %0s", hdfno, dut.myupsample.r_rtg_o ? "rtg" : "chip");
		hdl = hdl + 1;
	end
	if (nosync >= 0 && fno_n >= nosync) ns_on <= 1'b1;
	// +nosync without a frame restart: the frame never ends, stop here
	if (nosync >= 0 && hdl >= 4000) begin
		$display("hd frame %0d: %0d lines, %0d vsync, no frame end", hdfno, hdl, hdvs);
		$finish;
	end
end
// the OSD-change leg
always @(posedge clk_148)
	if (cfgframe >= 0 && !cfg_changed && fno_n == cfgframe && hdl == cfgline) begin
		cfg_changed = 1;
		#3.1 crt_cfg = cfg2[13:0];
		$display("cfg change %03h -> %03h at %0t (frame %0d line %0d)", cfg[11:0], cfg2[11:0], $time, fno_n, hdl);
	end
// +vpdebug: the 50 Hz upsampler's HD raster restarts (Video Pos VPOS)
wire vp_real = dut.myupsample.w_vp_realf;
wire vp_virt = dut.myupsample.r_vp_fire;
always @(posedge clk_114)
	if ($test$plusargs("vpdebug") && (vp_real || vp_virt))
		$display("vp %0s restart at input line %0d hpos %0d: cnt %0d cyc %0d n1 %0d n2 %0d p0 %0d p1 %0d tgt %0d ph %0d since %0d s %0d dbl %0d lb %0d jump %0d seenl %0d sval %0d",
		         vp_real ? "real" : "virtual", vcnt, hpos, dut.myupsample.r_vp_cnt, dut.myupsample.r_vp_cyc,
		         dut.myupsample.r_vp_n1, dut.myupsample.r_vp_n2, dut.myupsample.r_vp_p0,
		         dut.myupsample.r_vp_p1, dut.myupsample.r_vp_tgt, dut.myupsample.r_vp_ph,
		         dut.myupsample.r_vp_since, $signed(dut.myupsample.r_vp_s), dut.myupsample.r_vp_dbl,
		         $signed(dut.myupsample.r_vp_lb), dut.myupsample.r_vp_jump, dut.myupsample.r_vp_seenl, dut.myupsample.r_sval);
// the VPOS-change legs
reg voff_changed = 0;
always @(posedge clk_148)
	if (vofframe >= 0 && !voff_changed && fno_n == vofframe && hdl == voffline) begin
		voff_changed = 1;
		#3.1 voff = voff2;
		$display("voff change -> %0d at %0t (frame %0d line %0d)", voff2, $time, fno_n, hdl);
	end
reg [11:0] cfg_q = 12'd0;
reg ck_fend = 0;
always @(posedge clk_148) begin
	cfg_q <= dut.r_crt_cfg;
	if (cfgframe >= 0 && dut.w_crt_fend) $display("frame end at %0t (frame no %0d)", $time, fno_n);
	if (dut.r_crt_cfg != cfg_q)
		$display("cfg latched %03h -> %03h at %0t, at frame end: %0d", cfg_q, dut.r_crt_cfg, $time, ck_fend);
end
always @(posedge clk_148) ck_fend <= dut.w_crt_fend;   // the latch takes effect the clock after w_crt_fend

// ---- the horizontal beam filter (crt_beamh.v, clk_114) ----
// its frame latch: {on, bloom, width}, logged (once per latch, when it
// changed) with the input line it moved in
reg [4:0] beam_q = 5'd0;
reg       beam_set = 1'b0;
wire [4:0] beam_now = {dut.my_beamh.r_on, dut.my_beamh.r_bloom, dut.my_beamh.r_width};
always @(posedge clk_114) begin
	beam_set <= dut.my_beamh.lset;          // r_on has moved after this
	if (beam_set && beam_now != beam_q) begin
		$display("beam latched %02h -> %02h at %0t, input line %0d hpos %0d, sync delay %0d",
		         beam_q, beam_now, $time, vcnt, hpos, dut.my_beamh.w_sdly);
		beam_q <= beam_now;
	end
end
// bypass: whenever the filter is not on, what the upsamplers get is the
// input exactly (RGB, syncs, HIRES), every clk_114
integer bh_clk = 0, bh_on = 0, bh_bad = 0;
always @(posedge clk_114) if (!reset) begin
	bh_clk = bh_clk + 1;
	if (dut.my_beamh.r_on) bh_on = bh_on + 1;
	else if ({dut.w_bh_r, dut.w_bh_g, dut.w_bh_b, dut.w_bh_hs, dut.w_bh_vs, dut.w_bh_hires, dut.w_bh_shres} !==
	         {dut.w_pal_r, dut.w_pal_g, dut.w_pal_b, dut.w_pal_hsync, dut.w_pal_vsync, dut.i_pal_hires, dut.i_pal_shres})
		bh_bad = bh_bad + 1;
end
// +sdump: one input field of its output stream, from frame 2 on
integer sdf = 0, sd_state = 0;
reg [8*300-1:0] sdfn;
initial if ($value$plusargs("sdump=%s", sdfn)) sdf = $fopen(sdfn, "w");
always @(posedge clk_114) if (sdf != 0) begin
	if (sd_state == 0 && fno_n >= 2 && vcnt == 0 && hcnt == 0) sd_state = 1;
	else if (sd_state == 1 && vcnt == 0 && hcnt == 0) begin sd_state = 2; $fclose(sdf); end
	if (sd_state == 1 && dut.my_beamh.o_stb)
		$fwrite(sdf, "%0d %0d %06x\n", vcnt, hcnt[12:2], dut.my_beamh.f_rgb);
end

// ---- the line ring (pal_to_hd_upsample.sv "The ring") ----
// Bench-side bookkeeping of what the upsampler's write side puts where:
// every ring word carries the number of the line it was written for (lines
// started since power-up) and its place in that line, every line the address
// of its word 0 and its source line.  Every read of a word that holds a
// sample the picture shows is looked up,
// in the HD lines DE shows:
//   rd-wr        it still holds something older: the writer has not written
//                the wanted word yet
//   overwritten  it holds a later line: the writer has gone round the ring
// and per HD line
//   wrongline    r_bcur / r_bnxt are not the starts of the lines the stepping
//                asks for: the restart's first line + floor(y) (+ RTG's first
//                line), and the next
// All three over the active HD lines whose cur line the picture shows (a >=
// 0; RTG a < H).  Printed per HD frame: "ring N: L lines, lag A..B, rd-wr R,
// overwritten O, wrongline W, ratio 1 (top 0), time lag C..D, words U of S",
// lag = the line being written minus the cur line at the line's first read,
// time lag the same in lines of time (the write side's position inside its
// line counted) at the first read (C, >= 2: the next line is complete) and at
// the last (D), U the most words the ring had to hold for a read: from the
// word read to the one written last (< S, the ring's size).
// the reader's address of word k of a line that starts at word b (the table
// holds b + 1), around the end of the ring: every b there, every k
integer rw_b, rw_k, rw_n;
initial begin
	rw_n = dut.myupsample.RING_WORDS;
	for (rw_b = rw_n - 1100; rw_b < rw_n; rw_b = rw_b + 1)
		for (rw_k = 0; rw_k < 1024; rw_k = rw_k + 1)
			if (dut.myupsample.wrap(dut.myupsample.wrap(14'(rw_b + 1)) + 14'(rw_k - 1)) != 14'((rw_b + rw_k) % rw_n))
				$fatal(1, "ring wrap: line at %0d, word %0d", rw_b, rw_k);
end
integer wd_f = 0, wd_st = 0;       // +wrdump's file and state (below)
integer rg_tagl [0:16383];         // number of the line each word was written for
integer rg_tagw [0:16383];         // and the word's place in it
integer rg_base [0:1023];          // where line n (mod 1024) starts
integer rg_vc [0:1023];            // and its source line (vcnt)
integer rg_gl = 0;                 // lines started so far
integer rg_ww = 0;                 // words written of the current one
integer rg_first = 0;              // the first line after the last write-side restart
reg     rg_tq = 1'b0;
realtime rg_tt = 0, rg_tl = 64000;   // the last toggle's time, the line time (ns)
reg     rg_wpend = 1'b0;
initial for (i = 0; i < 16384; i = i + 1) begin rg_tagl[i] = -1000; rg_tagw[i] = -1; end
initial for (i = 0; i < 1024; i = i + 1) begin rg_base[i] = -1; rg_vc[i] = -1; end
always @(posedge clk_114) begin
	if (dut.myupsample.w_vp_wr_reset) rg_wpend = 1'b1;
	// before the toggle: a lone last sample is written in the clock it flips
	if (dut.myupsample.r_wea) begin
		rg_tagl[dut.myupsample.r_addra] = rg_gl - 1;
		rg_tagw[dut.myupsample.r_addra] = rg_ww;
		if (rg_ww == 0) rg_base[(rg_gl - 1) & 1023] = dut.myupsample.r_addra;
		if (wd_f != 0 && wd_st == 1)   // +wrdump
			$fwrite(wd_f, "%0d %0d %012h\n", rg_gl - 1 - rg_first - $signed(dut.myupsample.r_stop), rg_ww, dut.myupsample.r_dina);
		rg_ww = rg_ww + 1;
	end
	if (dut.myupsample.r_nb_tgl != rg_tq) begin
		if ($realtime - rg_tt > 10000 && $realtime - rg_tt < 100000) rg_tl = $realtime - rg_tt;
		rg_tt = $realtime;
		rg_vc[rg_gl & 1023] = vcnt;
		if (rg_wpend) begin rg_first = rg_gl; rg_wpend = 1'b0; end
		rg_gl = rg_gl + 1;
		rg_ww = 0;
	end
	rg_tq <= dut.myupsample.r_nb_tgl;
end
// the number of this HD line's line a + k
function integer rg_want(input integer k);
	rg_want = rg_first + $signed(dut.myupsample.r_yl[35:24]) + k +
	          (dut.myupsample.r_seq_o ? dut.myupsample.r_top_o : 0);
endfunction
integer    rg_cl = 0;
reg        rg_act = 1'b0, rg_cnt = 1'b0, rg_lsq = 1'b0, rg_rd = 1'b0;
real       rg_f, rg_fmin = 99, rg_fmax = -99;   // the lag in time, at the line's first and last read
integer    rg_rw = 0, rg_ow = 0, rg_wl = 0, rg_lmin = 99, rg_lmax = -99, rg_lines = 0, rg_lag;
integer    rg_w, rg_l, rg_u, rg_umax = 0, rg_n;
integer    rg_rwl = 0, rg_owl = 0, rg_wll = 0, rg_ul = 0;   // this HD line's, counted if DE shows it
reg [8*200-1:0] rg_msg;
reg        rg_de = 1'b0;
always @(posedge clk_148) begin
	rg_n = dut.myupsample.RING_WORDS;
	if (rg_lsq && rg_cnt && hdl < 750 &&
	    (dut.myupsample.r_bcur != (rg_base[rg_cl & 1023] + 1) % rg_n ||
	     (dut.myupsample.r_rown && dut.myupsample.r_bnxt != (rg_base[(rg_cl + 1) & 1023] + 1) % rg_n))) begin
		rg_wll = 1;
		if (rg_wl == 0) $sformat(rg_msg, "ring wrongline: frame %0d line %0d starts %0d %0d, line %0d (first %0d) at %0d, the next at %0d", fno_n, hdl,
		                         dut.myupsample.r_bcur, dut.myupsample.r_bnxt, rg_cl, rg_first, rg_base[rg_cl & 1023], rg_base[(rg_cl + 1) & 1023]);
	end
	rg_lsq = dut.myupsample.r_line_start;   // r_bcur / r_bnxt have both moved the clock after
	if (dut.myupsample.r_line_start) begin
		if (rg_de) begin
			if (rg_rwl + rg_owl + rg_wll != 0 && rg_rw + rg_ow + rg_wl == 0) $display("%0s", rg_msg);
			rg_rw = rg_rw + rg_rwl; rg_ow = rg_ow + rg_owl; rg_wl = rg_wl + rg_wll;
			if (rg_ul > rg_umax) rg_umax = rg_ul;
		end
		rg_rwl = 0; rg_owl = 0; rg_wll = 0; rg_ul = 0; rg_de = 1'b0;
		rg_cl = rg_want(0);
		rg_act = 1'b0;
		rg_rd  = 1'b0;
		rg_cnt = dut.myupsample.r_rowc;
	end
	// the read of this clock (port B): the word after r_wl, of line a in the
	// update clock, of a + 1 in the other; from the line's first update on
	if (rg_rd && hdl < 750 && (dut.myupsample.w_hdfall ? dut.myupsample.r_rowc : dut.myupsample.r_rown)) begin
		rg_w = $signed(dut.myupsample.r_wl) + 1;
		rg_l = rg_cl + (dut.myupsample.w_hdfall ? 0 : 1);
		if (2 * rg_w + 1 >= $signed(dut.myupsample.r_e0) && 2 * rg_w < $signed(dut.myupsample.r_e1)) begin
			if (rg_tagl[dut.myupsample.w_addrb] != rg_l || rg_tagw[dut.myupsample.w_addrb] != rg_w) begin
				if (rg_tagl[dut.myupsample.w_addrb] > rg_l) rg_owl = rg_owl + 1; else rg_rwl = rg_rwl + 1;
				if (rg_owl + rg_rwl == 1 && rg_wll == 0) $sformat(rg_msg, "ring wrong word: frame %0d line %0d reads %0d: line %0d word %0d, want line %0d word %0d", fno_n, hdl,
				                                 dut.myupsample.w_addrb, rg_tagl[dut.myupsample.w_addrb], rg_tagw[dut.myupsample.w_addrb], rg_l, rg_w);
			end
			rg_u = (dut.myupsample.r_addra - dut.myupsample.w_addrb + rg_n) % rg_n + 1;
			if (rg_u > rg_ul) rg_ul = rg_u;
		end
	end
	if (dut.myupsample.w_upd) rg_rd = 1'b1;
	if (n_dee) rg_de = 1'b1;
	if (n_dee && rg_cnt) begin
		rg_f = (rg_gl - 1) + ($realtime - rg_tt) / rg_tl - rg_cl;
		if (!rg_act) begin
			rg_act = 1'b1;
			rg_lines = rg_lines + 1;
			rg_lag = (rg_gl - 1) - rg_cl;
			if (rg_lag < rg_lmin) rg_lmin = rg_lag;
			if (rg_lag > rg_lmax) rg_lmax = rg_lag;
			if (rg_f < rg_fmin) rg_fmin = rg_f;
			if ($test$plusargs("ringdbg") && rg_lag > 4) $display("ringdbg frame %0d line %0d lag %0d cl %0d first %0d gl %0d vcnt %0d", fno_n, hdl, rg_lag, rg_cl, rg_first, rg_gl, vcnt);
		end
		if (rg_f > rg_fmax) rg_fmax = rg_f;
	end
	if (n_frame) begin
		$display("ring %0d: %0d lines, lag %0d..%0d, rd-wr %0d, overwritten %0d, wrongline %0d, ratio %0d (top %0d), time lag %0.3f..%0.3f, words %0d of %0d",
		         fno_n, rg_lines, rg_lmin, rg_lmax, rg_rw, rg_ow, rg_wl, 1, 0, rg_fmin, rg_fmax, rg_umax, rg_n);
		rg_lines = 0; rg_lmin = 99; rg_lmax = -99; rg_rw = 0; rg_ow = 0; rg_wl = 0; rg_fmin = 99; rg_fmax = -99; rg_umax = 0;
	end
end

// ---- the writer (native-scaler-plan.md S1) ----
// Per write-side restart its frame measurements: "wr frame: W w top t H h
// band b" (the frame that ended; b: band_of).  With the coded RTG pixel (+rtg720*
// without +rtgimg) every ring write is checked: it goes to the word after the
// last write's, and the line's write n / 2 (n = 0, 2, 4, ...) holds samples n and
// n + 1, sample k = pixel (k - dx, y) -- +wrdx, pixel -1 black -- the high one 0 for a
// lone last sample: every pixel stored once, in order.  "wr check: N
// writes, B bad" at the end.
integer wr_n = 0, wr_bad = 0, wr_x = 0, wr_dx, wr_st, wr_adr = 0;
reg [23:0] wr_lo, wr_hi;
reg        wr_rst_q = 1'b0, wr_le_q = 1'b0;
always @(posedge clk_114) begin
	// the clock after the restart / line end: its registers have moved
	wr_rst_q <= dut.myupsample.w_vp_wr_reset;
	wr_le_q  <= dut.myupsample.w_line_end;
	if (wr_rst_q)
		$display("wr frame: W %0d top %0d H %0d band %0d", dut.myupsample.r_wm, dut.myupsample.r_topm,
		         dut.myupsample.r_hm, dut.myupsample.r_ws);
	if (rtgsrc_e && !rt_useimg && dut.myupsample.r_rtg_on && dut.myupsample.r_wea) begin
		// the ring holds {b, g, r}, the coded pixel is {r, g, b}
		wr_lo = {dut.myupsample.r_dina[7:0], dut.myupsample.r_dina[15:8], dut.myupsample.r_dina[23:16]};
		wr_hi = {dut.myupsample.r_dina[31:24], dut.myupsample.r_dina[39:32], dut.myupsample.r_dina[47:40]};
		wr_n = wr_n + 1;
		wr_dx = cr_wrdx;
		wr_st = cr_wrdup ? 0 : 1;
		if (dut.myupsample.r_addra != (wr_adr + 1) % dut.myupsample.RING_WORDS ||
		    (wr_x - wr_dx < 0 ? wr_lo != 24'd0 : (!wr_lo[23] || wr_lo[10:0] != 11'(wr_x - wr_dx))) ||
		    !(wr_hi == 24'd0 || (wr_hi[23] && wr_hi[10:0] == 11'(wr_x + wr_st - wr_dx) && (wr_lo == 24'd0 || wr_hi == wr_lo + 24'(wr_st))))) begin
			wr_bad = wr_bad + 1;
			if (wr_bad <= 5) $display("wr bad: addr %04x data %06x %06x, want sample %0d", dut.myupsample.r_addra, wr_hi, wr_lo, wr_x);
		end
		wr_x = wr_x + 2;
	end
	if (dut.myupsample.r_wea) wr_adr = dut.myupsample.r_addra;
	if (wr_le_q) wr_x = 0;   // after the line's last (lone) sample
end
final if ((rtgsrc || crtc) && !rt_useimg) $display("wr check: %0d writes, %0d bad", wr_n, wr_bad);
// +wrdump (see the header)
reg [8*300-1:0] wd_fn;
initial if ($value$plusargs("wrdump=%s", wd_fn)) wd_f = $fopen(wd_fn, "w");
always @(posedge clk_114) if (wd_f != 0) begin
	if (wr_rst_q && (wd_st == 1 || fno_n >= 4)) wd_st = wd_st + 1;
	if (wd_st == 2) begin $fclose(wd_f); wd_f = 0; end
end

initial begin
	wait (done_n >= frames && done_r >= frames);
	#100;
	$display("beam bypass: %0d mismatches in %0d clocks off, %0d clocks on", bh_bad, bh_clk - bh_on, bh_on);
	$display("done: %0d frames", frames);
	$finish;
end
// the OSD text layer: +osd2, +osd2gen, the pin raster position (crt_run.sh osd2*)
`include "tb_crt_osd2.vh"
endmodule
