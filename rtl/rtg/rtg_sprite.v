// rtg_sprite: the RTG hardware mouse sprite (findings/rtg-review/report.md
// R7).  A 32 x 32 two-bit image, three colours and transparent, laid over
// the RTG picture in minimig_virtual_top.v's colour register (red_reg & co.),
// before the HDMI scaler, so it scales with the picture.  Optional 2x zoom
// (64 x 64) for Picasso96's BIGSPRITE.  Driver: amiga_sw/rtg/minimig.card.
//
// Registers (akiko.vhd decodes the windows; word writes, write-only):
//   $B80180  X    sprite's left column, framebuffer pixels, signed 12 bit
//   $B80182  Y    sprite's top line, signed 12 bit
//   $B80184  ENA  bit 0: sprite on
//   $B80186  ZOOM bit 0: every image pixel 2 x 2
//   $B80188  colour 1 red (bits 7:0), $B8018A colour 1 green:blue
//   $B8018C / $B8018E colour 2, $B80190 / $B80192 colour 3
//   $B80300 + 8 * row: plane 0 bits 31:16, 15:0, plane 1 bits 31:16, 15:0
//            (row 0..31; bit 31 is the left pixel; pixel = {plane 1, plane 0},
//            0 transparent)
// X, Y, ENA and ZOOM take effect at the next RTG vertical blank; colours and
// the image at once.
//
// Alignment: the colour register takes the picture from "stage 0" (the
// FIFO word VideoStream.vhd holds, rtg_r/g/b) in the HiColor modes and from
// akiko's CLUT register, one clock later, in the CLUT modes.  Stage 0 moves
// to the next pixel exactly at the clocks pix_adv marks (HiColor: q changes
// the clock after rtg_pixel_d; CLUT: rtg_clut_in_sel_d toggles there too), so
// a counter of those strobes is stage 0's pixel, and the sprite's index is
// delayed one clock more in the CLUT modes.  Whatever the scaler's tap, the
// sprite replaces exactly the picture pixels it covers (sim/rtg_sprite).
//
// Everything is clk_114 and local; the CPU side is one register stage from
// akiko's bus.  Cost: ~150 LUT (44 as LUT RAM), ~190 FF, no block RAM.
module rtg_sprite (
    input             clk,      // CLK_114
    input             reset_n,
    // akiko's sprite windows (level while akiko_req, may last several clocks)
    input             reg_we,   // $B80180-$B801FF
    input             img_we,   // $B80300-$B803FF
    input      [7:1]  a,        // akiko_addr(7:1)
    input      [15:0] d,
    // the RTG pixel stream
    input             pix_adv,  // stage 0 advances after this clock (VGA_PIXEL, in the CLUT modes a clock before it)
    input             blank,    // rtg_blank
    input             vblank,   // rtg_vblank
    input             clut,     // rtg_clut
    // to the colour register, aligned with the picture's colour
    output            on,
    output     [23:0] rgb
);

// CPU side: one register stage, so akiko's bus sees one load per bit
reg        reg_we_r = 1'b0, img_we_r = 1'b0;
reg [7:1]  a_r;
reg [15:0] d_r;
always @(posedge clk) begin
    reg_we_r <= reg_we;
    img_we_r <= img_we;
    a_r      <= a;
    d_r      <= d;
end

reg [11:0] x, y;
reg        ena = 1'b0, zoom = 1'b0;
reg [23:0] c1, c2, c3;
always @(posedge clk) begin
    if (!reset_n)
        ena <= 1'b0;
    else if (reg_we_r)
        case (a_r[4:1])
            4'h0: x          <= d_r[11:0];
            4'h1: y          <= d_r[11:0];
            4'h2: ena        <= d_r[0];
            4'h3: zoom       <= d_r[0];
            4'h4: c1[23:16]  <= d_r[7:0];
            4'h5: c1[15:0]   <= d_r;
            4'h6: c2[23:16]  <= d_r[7:0];
            4'h7: c2[15:0]   <= d_r;
            4'h8: c3[23:16]  <= d_r[7:0];
            4'h9: c3[15:0]   <= d_r;
            default: ;
        endcase
end

// The image: one 32 x 16 RAM per word of a row, so a row reads in one clock.
reg [15:0] m0 [0:31];   // plane 0, pixels 0..15
reg [15:0] m1 [0:31];   // plane 0, pixels 16..31
reg [15:0] m2 [0:31];   // plane 1, pixels 0..15
reg [15:0] m3 [0:31];   // plane 1, pixels 16..31
always @(posedge clk)
    if (img_we_r)
        case (a_r[2:1])
            2'd0: m0[a_r[7:3]] <= d_r;
            2'd1: m1[a_r[7:3]] <= d_r;
            2'd2: m2[a_r[7:3]] <= d_r;
            2'd3: m3[a_r[7:3]] <= d_r;
        endcase

// Lines.  lrst: blank for three clocks, so the line's last pixel (and
// rtg_ext's extra one) has left stage 0 and the colour register's blank gate
// (rtg_blank_d2) is shut.  rtg_blank is the vblank OR the hblank, so a whole
// vertical blank is one blank: the row is (re)loaded on every blank clock.
reg b1 = 1'b0, b2 = 1'b0;
always @(posedge clk) begin
    b1 <= blank;
    b2 <= b1;
end
wire lrst = blank & b1 & b2;

// Frame-latched position and mode (no tear when the pointer moves); not
// before lrst: the vblank can start with the last line's hblank, and its
// last pixel is still on the way (the CLUT modes' for two more clocks).
reg [11:0] xl;
reg        enal = 1'b0, zooml = 1'b0;
always @(posedge clk)
    if (vblank && lrst) begin
        xl    <= x;
        enal  <= ena;
        zooml <= zoom;
    end

// ryn: the sprite row of the next active line (-Y at the frame's first)
reg [11:0] ryn;
always @(posedge clk)
    if (vblank)
        ryn <= -y;
    else if (!blank && b1)     // an active line starts: its row is loaded
        ryn <= ryn + 12'd1;

wire [4:0] row = zooml ? ryn[5:1] : ryn[4:0];
reg [31:0] p0, p1;
reg        visy = 1'b0;
always @(posedge clk)
    if (lrst) begin
        p0   <= {m0[row], m1[row]};
        p1   <= {m2[row], m3[row]};
        visy <= enal & (zooml ? ryn[11:6] == 6'd0 : ryn[11:5] == 7'd0);
    end

// Columns: rx is stage 0's pixel minus X; idx0 is the sprite at stage 0.
reg  [11:0] rx;
wire [11:0] rx_d = lrst ? -xl : rx + {11'd0, pix_adv};
wire [4:0]  col  = zooml ? rx_d[5:1] : rx_d[4:0];
wire        visx = zooml ? rx_d[11:6] == 6'd0 : rx_d[11:5] == 7'd0;
reg  [1:0]  idx0 = 2'd0, idx1 = 2'd0;
always @(posedge clk) begin
    rx   <= rx_d;
    idx0 <= (visx & visy) ? {p1[~col], p0[~col]} : 2'd0;
    idx1 <= idx0;   // the CLUT register's clock
end

wire [1:0] idx = clut ? idx1 : idx0;
assign on  = |idx;
assign rgb = idx == 2'd1 ? c1 : idx == 2'd2 ? c2 : c3;

endmodule
