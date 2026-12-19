// tb_rtg_crtc.v -- rtl/rtg/rtg_crtc.v (R9, findings/rtg-review/r9-crtc.md)
// against every mode of amiga_sw/rtg/Picasso96Settings.txt, next to the AGA
// beam counter (rtl/minimig/agnus_beamcounter.v, PAL).  bash sim/rtg_crtc/run.sh
//
// Per mode (build/modes.vh, made by run.sh from Picasso96Settings.txt: the
// ModeInfo, the control word ResolvePixelClock picks, the expected numbers
// from minimig.card SetCrtc's integer arithmetic) the bench writes the
// registers as SetCrtc does, ON, waits two frames and measures two:
//   frame    clk_114 from one frame start to the next = the line's clocks
//            x (VerTotal - 1), and the DUAL path's frame (colour clocks)
//            printed beside it
//   active   lines with active clocks = Height; every one Width x clocks
//            per pixel clocks, one run
//   syncs    hsync HorSyncSize x clocks per pixel clocks a line, vsync
//            VerSyncSize lines; hsync inside the active area is reported
//            (a ModeInfo whose sync overlaps its picture)
// The whole run: the beam counter's vertical interrupt (vbl_int) every
// 312 x 227 colour clocks = 2266368 clk_114 and its DUAL bit (rtg_ena) 0:
// the chipset keeps its PAL raster while RTG shows, whatever mode.
// The interrupt: IE on, pending at the frame start, status {C7, .., IE, ON,
// pending, vblank}, ACK clears it, an ACK whose write meets a frame start
// does not eat it, IE off clears it.
//   +dualdriver  also do what the DUAL path's SetHardware does every frame
//                (beam registers, VTOTAL, BEAMCON0 $1BC0): the chipset check
//                must fail (the check's own mutant)
// -DRTG_CRTC_MUTANT (run.sh mutant): the RTL's line one clock long; the
// frame check must fail.
// Prints "FAIL ..." per fault, "PASS" / "FAILED n" at the end.
`timescale 1ns/1ps
module tb;

reg clk = 1'b0;
always #4.4075 clk = ~clk;        // clk_114, 113.4375 MHz
// CLK_28 (a quarter, phase-aligned) and Agnus's clk7_en / cck
reg       clk28 = 1'b0;
reg [1:0] c4 = 2'd0;
always @(posedge clk) begin
    c4 <= c4 + 2'd1;
    if (c4[0]) clk28 <= ~clk28;
end
reg [1:0] c7 = 2'd0;
reg       cck = 1'b0;
wire      clk7_en = (c7 == 2'd3);
always @(posedge clk28) begin
    c7 <= c7 + 2'd1;
    if (clk7_en) cck <= ~cck;
end

integer fails = 0;
integer t = 0;                    // clk_114 since the start
always @(posedge clk) t = t + 1;

// ---- the CRTC ----
reg         we = 1'b0;
reg  [4:1]  a = 4'd0;
reg  [15:0] d = 16'd0;
wire [15:0] q;
wire on, disp, hs, vs, hblank, vblank, fstart, irq;
reg  rst_n = 1'b0;
rtg_crtc dut (.clk(clk), .reset_n(rst_n), .we(we), .a(a), .d(d), .q(q), .on(on), .disp(disp),
              .hs(hs), .vs(vs), .hblank(hblank), .vblank(vblank), .fstart(fstart), .irq(irq));
task wr(input [4:1] ra, input [15:0] rd);
    begin
        @(posedge clk); we <= 1'b1; a <= ra; d <= rd;
        repeat (3) @(posedge clk);
        we <= 1'b0;
        repeat (2) @(posedge clk);
    end
endtask

// ---- the chipset's beam counter (PAL) ----
reg  [8:1]  ra = 8'hFF;           // $1FE: no register
reg  [15:0] rdat = 16'd0;
reg         creset = 1'b1;
wire [8:0]  hpos;
wire [10:0] vpos;
wire        vbl_int, dual;
/* verilator lint_off PINCONNECTEMPTY */
agnus_beamcounter chip (
    .clk(clk28), .clk7_en(clk7_en), .reset(creset), .cck(cck), .ntsc(1'b0), .aga(1'b1), .ecs(1'b1),
    .a1k(1'b0), .data_in(rdat), .data_out(), .reg_address_in(ra), .hpos(hpos), .vpos(vpos),
    ._hsync(), .hsyncpol(), ._vsync(), .vsyncpol(), ._csync(), .blank(), .vbl(), .vblend(),
    .eol(), .eof(), .vbl_int(vbl_int), .htotal_out(), .harddis_out(), .varbeamen_out(),
    .rtg_ena(dual), .hblank_out()
);
/* verilator lint_on PINCONNECTEMPTY */
// a custom register write: the address for one clk7_en
task cwr(input [8:0] adr, input [15:0] val);
    begin
        @(posedge clk28); while (!clk7_en) @(posedge clk28);
        ra <= adr[8:1]; rdat <= val;
        @(posedge clk28); while (!clk7_en) @(posedge clk28);
        ra <= 8'hFF;
    end
endtask

// the chipset's frame: vbl_int's rising edges, in clk_114
integer cv_last = -1, cv_n = 0, cv_bad = 0, dual_seen = 0;
reg     cv_q = 1'b0;
always @(posedge clk) begin
    cv_q <= vbl_int;
    if (vbl_int && !cv_q && !creset) begin
        if (cv_last >= 0) begin
            cv_n = cv_n + 1;
            if (t - cv_last != 2266368) begin
                cv_bad = cv_bad + 1;
                if (cv_bad <= 3) $display("FAIL chipset frame %0d: %0d clk_114, PAL is 2266368", cv_n, t - cv_last);
            end
        end
        cv_last = t;
    end
    if (dual && dual_seen == 0) begin
        dual_seen = 1;
        $display("FAIL chipset: BEAMCON0 DUAL set (rtg_ena) at %0t", $time);
    end
end

// ---- the DUAL path's per-frame writes (+dualdriver: SetHardware) ----
reg dualdriver = 1'b0;
integer m_ht_cc = 94, m_vt = 754;
initial dualdriver = $test$plusargs("dualdriver");
always @(posedge clk) if (dualdriver && vbl_int && !cv_q && !creset) fork
    begin
        cwr(9'h1E2, 16'd0);                 // hcenter
        cwr(9'h1C0, 16'(m_ht_cc - 1));      // htotal
        cwr(9'h1C8, 16'(m_vt - 2));         // vtotal (CardData_VTotal - 1)
        cwr(9'h1DC, 16'h1BC0);              // beamcon0 with DUAL
    end
join_none

// ---- measuring the CRTC (two frames) ----
integer meas = 0;                 // 1: measuring
integer mf = 0, f_last = -1, f_clk0 = 0, f_clk1 = 0;
integer act_lines = 0, act_bad = 0, act_w = -1, run_clk = 0, runs = 0;
integer hs_clk = 0, hs_bad = 0, hs_w = -1, hs_inact = 0;
integer vs_lines = 0, vs_w = -1, vs_bad = 0;
reg     in_act = 1'b0, hs_q = 1'b0, vs_q = 1'b0, line_act = 1'b0;
integer exp_w = 0, exp_hs = 0;
always @(posedge clk) begin
    if (meas != 0) begin
        if (fstart) begin
            if (f_last >= 0) begin
                if (mf == 0) f_clk0 = t - f_last; else f_clk1 = t - f_last;
                mf = mf + 1;
                // a frame ended: its active lines and vsync lines
                if (act_lines != -1) begin
                    if (vs_w == -1) vs_w = vs_lines; else if (vs_lines != vs_w) vs_bad = vs_bad + 1;
                end
            end
            f_last = t;
            if (mf < 2) begin act_lines = 0; vs_lines = 0; end
        end
        // the active clocks of each line: one run, Width clocks per pixel long
        if (!hblank && !vblank) begin
            if (!in_act) begin run_clk = 0; runs = runs + 1; end
            run_clk = run_clk + 1;
            in_act = 1'b1;
            if (hs) hs_inact = hs_inact + 1;
        end else if (in_act) begin
            in_act = 1'b0;
            if (f_last >= 0 && mf < 2) begin
                act_lines = act_lines + 1;
                if (run_clk != exp_w) begin
                    act_bad = act_bad + 1;
                    if (act_bad <= 2) $display("  line of %0d active clocks, want %0d", run_clk, exp_w);
                end
            end
        end
        // hsync clocks per line, vsync lines per frame (counted at its rising hsync)
        if (hs) hs_clk = hs_clk + 1;
        if (!hs && hs_q) begin
            if (f_last >= 0 && mf < 2 && hs_clk != exp_hs) begin
                hs_bad = hs_bad + 1;
                if (hs_bad <= 2) $display("  hsync of %0d clocks, want %0d", hs_clk, exp_hs);
            end
            hs_clk = 0;
        end
        if (hs && !hs_q && vs && f_last >= 0 && mf < 2) vs_lines = vs_lines + 1;
    end
    hs_q <= hs;
    vs_q <= vs;
end

// one mode: program it as SetCrtc, ON, measure two frames, check
integer nmodes = 0, mode_bad = 0;
task mode(input integer idx, input integer w, input integer h, input integer ht, input integer hss,
          input integer hsz, input integer vt, input integer vss, input integer vsz, input integer cw,
          input integer exp_frame, input integer dual_frame, input integer cc);
    integer k2, lc, hs0, hs1, bad;
    begin
        k2  = (cw[3:0] + 1) * (cw[15] ? 1 : 2);
        lc  = ht * k2 / 2;
        hs0 = ((hss < 0) ? 0 : hss) * k2 / 2;
        hs1 = hs0 + hsz * k2 / 2;
        if (hs1 >= lc) hs1 = hs1 - lc;
        m_ht_cc = cc; m_vt = vt;
        wr(4'h4, 16'(lc - 1));
        wr(4'h5, 16'(lc - w * k2 / 2 - 1));
        wr(4'h6, 16'(hs0));
        wr(4'h7, 16'(hs1));
        wr(4'h8, 16'(vt - 2));
        wr(4'h9, 16'(vt - 2 - h));
        wr(4'hA, 16'(vss));
        wr(4'hB, 16'(vss + vsz));
        wr(4'hC, 16'd1);
        exp_w = w * k2 / 2; exp_hs = hsz * k2 / 2;
        // two frames to settle (the mode was written mid-frame), then two
        repeat (2) @(posedge fstart);
        @(negedge clk);
        mf = 0; f_last = -1; act_lines = 0; act_bad = 0; hs_bad = 0; hs_inact = 0; vs_w = -1; vs_bad = 0;
        hs_clk = 0; in_act = 1'b0;
        meas = 1;
        wait (mf == 2);
        meas = 0;
        bad = 0;
        if (f_clk0 != exp_frame || f_clk1 != exp_frame) bad = bad + 1;
        if (act_lines != h || act_bad != 0) bad = bad + 1;
        if (hs_bad != 0 || vs_w != vsz || vs_bad != 0) bad = bad + 1;
        $display("%0s mode %0d %0dx%0d %0s: frame %0d %0d clk_114 (want %0d; DUAL path %0d, %0s), %0.3f Hz, active %0d lines x %0d clk, hsync %0d clk, vsync %0d lines%0s",
                 bad ? "FAIL" : "ok  ", idx, w, h, cw[15] ? "CLUT" : "HiColor", f_clk0, f_clk1, exp_frame,
                 dual_frame, dual_frame == exp_frame ? "same" : "differs", 113437500.0 / f_clk0,
                 act_lines, exp_w, exp_hs, vs_w, hs_inact ? "; NOTE hsync inside the active area" : "");
        nmodes = nmodes + 1;
        mode_bad = mode_bad + (bad ? 1 : 0);
    end
endtask

// ---- the interrupt and status ----
task irq_test;
    integer ok;
    begin
        ok = 1;
        if (q[15:8] != 8'hC7) begin ok = 0; $display("FAIL status %04x: no C7 signature", q); end
        wr(4'hE, 16'd1);                                    // IE
        @(posedge fstart); @(posedge clk); #1;
        if (!irq || !q[1] || !q[3]) begin ok = 0; $display("FAIL irq %0d status %04x after a frame start, IE on", irq, q); end
        wr(4'hF, 16'd0);                                    // ACK
        #1 if (irq) begin ok = 0; $display("FAIL irq after ACK"); end
        // an ACK whose write (we_r's first clock) meets the frame start: the set wins
        wait (dut.v == dut.vtotal && dut.h == dut.htotal - 14'd2);
        @(posedge clk); we <= 1'b1; a <= 4'hF;
        repeat (3) @(posedge clk); we <= 1'b0;
        #1 if (!irq) begin ok = 0; $display("FAIL an ACK at the frame start ate its interrupt"); end
        wr(4'hF, 16'd0);
        @(posedge fstart); @(posedge clk); #1;
        if (!irq) begin ok = 0; $display("FAIL no interrupt at the next frame"); end
        wr(4'hE, 16'd0);                                    // IE off
        #1 if (irq || q[3]) begin ok = 0; $display("FAIL IE off left irq %0d status %04x", irq, q); end
        @(posedge fstart); @(posedge clk); #1;
        if (irq) begin ok = 0; $display("FAIL interrupt with IE off"); end
        // vblank bit live
        wait (!vblank); #1 if (q[0]) begin ok = 0; $display("FAIL status vblank 1 in the active area"); end
        wait (vblank);  #1 if (!q[0]) begin ok = 0; $display("FAIL status vblank 0 in the blank"); end
        $display("%0s interrupt / status", ok ? "ok  " : "FAIL");
        if (!ok) fails = fails + 1;
    end
endtask

initial begin
    repeat (40) @(posedge clk28);
    creset = 1'b0;
    // hpos / vpos have no reset (X in simulation): start them at 0, the
    // short frame (VPOSW bit 15 = 0, 312 lines, the frame clk_hdmi matches)
    cwr(9'h02C, 16'd0);
    cwr(9'h02A, 16'd0);
    rst_n  = 1'b1;
    repeat (10) @(posedge clk);
`include "modes.vh"
    irq_test;
    // RTG off: the CRTC's flag drops, the chipset's raster never moved
    wr(4'hC, 16'd0);
    #1 if (on) begin fails = fails + 1; $display("FAIL ON stays set"); end
    $display("chipset: %0d frames measured, %0d not PAL; DUAL %0s", cv_n, cv_bad, dual_seen ? "SET" : "never set");
    if (cv_bad != 0 || dual_seen || cv_n < 20) fails = fails + 1;
    if (mode_bad != 0) fails = fails + 1;
    $display("modes: %0d, %0d failed", nmodes, mode_bad);
    if (fails == 0) $display("PASS"); else $display("FAILED %0d", fails);
    $finish;
end
endmodule
