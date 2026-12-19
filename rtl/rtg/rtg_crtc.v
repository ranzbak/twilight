// rtg_crtc: the RTG card's own raster (findings/rtg-review/report.md R9,
// design note findings/rtg-review/r9-crtc.md).  Horizontal and vertical
// counters, programmed by minimig.card, make the RTG picture's blanking,
// syncs and frame start, instead of BEAMCON0's DUAL bit and the AGA beam
// counter.  The chipset keeps its PAL / NTSC raster while RTG shows; the
// HDMI scaler takes these syncs (minimig_virtual_top.v VGA_HS / VGA_VS).
//
// Registers (akiko.vhd decodes the window $B80160-$B8017F; word writes):
//   $B80168  HTOTAL  last clock of a line (clk_114 units, 14 bit)
//   $B8016A  HACT    last blank clock: active from HACT + 1 to HTOTAL
//   $B8016C  HSSTRT  hsync from the clock after HSSTRT ...
//   $B8016E  HSSTOP  ... to HSSTOP
//   $B80170  VTOTAL  last line of a frame (12 bit)
//   $B80172  VACT    last blank line: active from VACT + 1 to VTOTAL
//   $B80174  VSSTRT  vsync from line VSSTRT's hsync start ...
//   $B80176  VSSTOP  ... to line VSSTOP's
//   $B80178  ON      bit 0: RTG on, on this raster (SetSwitch)
//   $B8017A  DISP    bit 0: the picture shown, else black (SetDisplay; 1 after reset)
//   $B8017C  IE      bit 0: the vertical blank interrupt (INT2) enabled
//   $B8017E  ACK     any write: the pending interrupt acknowledged
//   read anywhere in the window: {8'hC7, 4'b0, IE, ON, pending, vblank}
// $B80160-$B80166 are not written: a core without this block decodes only
// addr(4:1) of the RTG window, so there they would be the framebuffer
// address and the control word; from $B80168 on such a core ignores them.
// The driver writes here only after it read the C7 signature.
//
// Line 0 starts right after the last active line (the vertical blank
// starts there and so does the interrupt), clock 0 right after the last
// active clock, as minimig.card's DUAL path programs Agnus.  Units are
// clk_114 clocks, so a line is any length (no colour-clock step): the
// driver multiplies P96's pixels by the clocks per pixel.  Totals are taken
// as ">=", so a register written smaller than the counter ends the line /
// frame there (a mode change mid-frame) instead of running to the wrap.
//
// Everything is clk_114 and local; the CPU side is one register stage from
// akiko's bus.  irq is a level until acknowledged (Paula's INT2 input is a
// level: minimig.v ext_int2).
module rtg_crtc (
    input             clk,        // CLK_114
    input             reset_n,    // the CPU reset: RTG off, interrupt off
    input             we,         // the window written (level while akiko_req)
    input      [4:1]  a,          // akiko_addr(4:1)
    input      [15:0] d,
    output     [15:0] q,          // the status
    output reg        on   = 1'b0,
    output reg        disp = 1'b1,
    output reg        hs     = 1'b0,   // active high
    output reg        vs     = 1'b0,   // active high
    output reg        hblank = 1'b1,
    output reg        vblank = 1'b1,
    output reg        fstart = 1'b0,   // one clock at line 0's start: VideoStream reloads
    output reg        irq    = 1'b0    // vertical blank interrupt pending
);

// CPU side: one register stage, the write taken at its first clock (a
// write lasts several clocks; an ACK must not eat a frame start's set)
reg        we_r = 1'b0, we_rr = 1'b0;
reg [4:1]  a_r;
reg [15:0] d_r;
always @(posedge clk) begin
    we_r  <= we;
    we_rr <= we_r;
    a_r   <= a;
    d_r   <= d;
end
wire wr = we_r & ~we_rr;

reg [13:0] htotal = 14'd0, hact = 14'd0, hsstrt = 14'd0, hsstop = 14'd0;
reg [11:0] vtotal = 12'd0, vact = 12'd0, vsstrt = 12'd0, vsstop = 12'd0;
reg        ie = 1'b0;
always @(posedge clk) begin
    if (!reset_n) begin
        on   <= 1'b0;
        disp <= 1'b1;
        ie   <= 1'b0;
    end else if (wr)
        case (a_r)
            4'h4: htotal <= d_r[13:0];
            4'h5: hact   <= d_r[13:0];
            4'h6: hsstrt <= d_r[13:0];
            4'h7: hsstop <= d_r[13:0];
            4'h8: vtotal <= d_r[11:0];
            4'h9: vact   <= d_r[11:0];
            4'hA: vsstrt <= d_r[11:0];
            4'hB: vsstop <= d_r[11:0];
            4'hC: on     <= d_r[0];
            4'hD: disp   <= d_r[0];
            4'hE: ie     <= d_r[0];
            default: ;
        endcase
end

assign q = {8'hC7, 4'h0, ie, on, irq, vblank};

// The raster.  It runs whether on or not, so the interrupt keeps the RTG
// frame's rate while the chipset's picture shows (P96 may wait on it).
reg  [13:0] h = 14'd0;
reg  [11:0] v = 12'd0;
`ifdef RTG_CRTC_MUTANT
// MUTANT (bench only): the line one clock longer than HTOTAL says
wire eol = h > htotal;
`else
wire eol = h >= htotal;
`endif
wire eof = v >= vtotal;
always @(posedge clk) begin
    fstart <= 1'b0;
    if (eol) begin
        h      <= 14'd0;
        hblank <= 1'b1;
        if (eof) begin
            v      <= 12'd0;
            vblank <= 1'b1;
            fstart <= 1'b1;
        end else begin
            v <= v + 12'd1;
            if (v == vact) vblank <= 1'b0;
        end
    end else begin
        h <= h + 14'd1;
        if (h == hact) hblank <= 1'b0;
    end
    // vsync switches at the hsync's start, as Agnus's programmable sync
    if (h == hsstrt) begin
        hs <= 1'b1;
        if (v == vsstrt)      vs <= 1'b1;
        else if (v == vsstop) vs <= 1'b0;
    end else if (h == hsstop)
        hs <= 1'b0;
end

// The interrupt: set at each frame start while enabled, held until ACK
always @(posedge clk)
    if (!reset_n || !ie)
        irq <= 1'b0;
    else if (eol && eof)
        irq <= 1'b1;
    else if (wr && a_r == 4'hF)
        irq <= 1'b0;

endmodule
