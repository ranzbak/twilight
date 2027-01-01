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
// EAGA (plan/complete/eaga.md section 1, S05): a second door, Apollo's old
// pointer, 16 x 16, for vampiregfx.card; same image RAM, colours and bus:
//   $DFF800 + 4 * row: plane 0, plane 1, a word each (row 0..15)
//   $DFF3A2 / 3A4 / 3A6: colours 1 to 3, 0RGB
//   $DFF1D0 / 1D2: X + 16, Y + 8 (eaga_prog.v); hid: hides the pointer
// It is this pointer from a write of its image or colours until the driver's
// next one here (in an Apollo size, app: the next one of its image); the driver's X, Y, ENA
// and ZOOM are left as they are.  The driver's pointer is hidden by it too.
//
// And Apollo's new pointer (S07), 32 x 32 of its own 256 colours, with an image and a
// palette of its own (half a block RAM), one word a clock from honig_port:
//   $DFF390 W  where the next long of the image goes, 0 to 511
//   $DFF394 L  two pixels {colour, $FF solid or $00 half transparent}, colour 0 transparent;
//              the place goes one up behind its second word
//   $DFF3A8 W  a colour's number, $DFF3AA L that colour, 0RGB in bytes
//   $DFD000 + 64 * row + 2 * column: the same image, where older cores had it
// It is the pointer shown from a write of its image until the next one of another's image, or the
// end of a program in an Apollo size: then the driver's is back.  Its place is $DFF1D0 / 1D2's, or
// over the driver's screen the last one written, the driver's (with its ENA) or that.  No zoom.
// In Apollo's sizes the driver's writes choose nothing: neither its place nor, over the new pointer,
// its image; and a program that only writes the place moves the driver's image.
//
// The Copper (S09) writes $DFF390-396, $3A2-3A6 and $3A8-3AC too, as the CPU does: one place in the image and one
// colour's number for both, a word of either's at a time, the CPU's first.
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
// akiko's bus.  Cost: ~150 LUT (44 as LUT RAM), ~190 FF, no block RAM (the new pointer: S07).
module rtg_sprite #(
    parameter         EAGA = 0
) (
    input             clk,      // CLK_114
    input             reset_n,
    // akiko's sprite windows (level while akiko_req, may last several clocks)
    input             reg_we,   // $B80180-$B801FF
    input             img_we,   // $B80300-$B803FF
    input      [7:1]  a,        // akiko_addr(7:1)
    input      [15:0] d,
    // EAGA: Apollo's door: $DFF3A2-3A7 and $DFF800-83F on the same bus, and its place, one clock a word
    input             col_we,
    input             pimg_we,
    input             pos_we,
    input             pos_y,
    input      [13:0] pos_d,    // bit 13: hide
    input             app,      // a picture in one of Apollo's sizes
    input             rep,      // the line about to be shown comes once more (640x200)
    // the new pointer: $DFF390-3AC, with np_win $DFD000-7FF
    input             np_we,
    input             np_win,
    input      [10:1] np_a,
    input      [15:0] np_d,
    // the Copper's words (rtl/eaga/eaga_tap.v): x_tgl changes with each, x_hit: one for $DFF380-3BF, at x_a.  They stand for 64 clocks at least
    input             x_tgl,
    input             x_hit,
    input      [5:1]  x_a,
    input      [15:0] x_d,
    // the RTG pixel stream
    input             pix_adv,  // stage 0 advances after this clock (VGA_PIXEL, in the CLUT modes a clock before it)
    input             blank,    // rtg_blank
    input             vblank,   // rtg_vblank
    input             clut,     // rtg_clut
    // to the colour register, aligned with the picture's colour
    output            on,
    output            half,     // with on: half transparent
    output     [23:0] rgb
);

// CPU side: one register stage, so akiko's bus sees one load per bit
reg        reg_we_r = 1'b0, img_we_r = 1'b0;
reg        col_we_r = 1'b0, pimg_we_r = 1'b0;     // (always 0 without EAGA)
reg [7:1]  a_r;
reg [15:0] d_r;
always @(posedge clk) begin
    reg_we_r <= reg_we;
    img_we_r <= img_we;
    if (EAGA != 0) begin
        col_we_r  <= col_we;
        pimg_we_r <= pimg_we;
    end
    a_r      <= a;
    d_r      <= d;
end

// The Copper's word goes in when the CPU writes neither the old pointer nor on the new one's port, so one of them was last
reg        x_seen = 1'b0, x_due = 1'b0;           // (always 0 without EAGA)
wire       x_go  = x_due && !np_we && !reg_we_r && !col_we_r && !pimg_we_r;
always @(posedge clk)
    if (EAGA != 0) begin
        x_seen <= x_tgl;
        x_due  <= x_tgl != x_seen ? x_hit : x_due && !x_go;
    end
wire        x_col = x_go && x_a[5:3] == 3'b100 && x_a[2:1] != 2'd0;      // ($DFF3A0 is no register)
wire        o_we  = col_we_r || x_col;            // the old pointer's colours
wire [2:1]  o_a   = x_col ? x_a[2:1] : a_r[2:1];
wire [15:0] o_d   = x_col ? x_d : d_r;
wire        n_win = np_win && !x_go;              // the new pointer's port
wire        n_reg = x_go || (np_we && !np_win);
wire [5:1]  n_a   = x_go ? x_a : np_a[5:1];
wire [15:0] n_d   = x_go ? x_d : np_d;

reg [11:0] x, y;
reg        ena = 1'b0, zoom = 1'b0;
reg [23:0] c1, c2, c3;
// Apollo's pointer: ap: it is the one shown
reg [11:0] ax, ay;
reg        ap = 1'b0, offx = 1'b0, offy = 1'b0;
// np: the new one is; pa: Apollo's place was written after the driver's
reg        np = 1'b0, pa = 1'b0, app_d = 1'b0;
wire       np_img = (np_we && np_win) || (n_reg && n_a[5:2] == 4'b0101);
always @(posedge clk)
    if (EAGA != 0) begin
        app_d <= app;
        if (!reset_n || (reg_we_r && !app) || img_we_r || np_img) ap <= 1'b0;
        else if (o_we || pimg_we_r)           ap <= 1'b1;
        if (!reset_n || (img_we_r && !app) || o_we || pimg_we_r || (app_d && !app)) np <= 1'b0;
        else if (np_img)          np <= 1'b1;
        if (!reset_n || (reg_we_r && !app) || (app_d && !app)) pa <= 1'b0;
        else if (pos_we)          pa <= 1'b1;
        if (pos_we && !pos_y) {offx, ax} <= {pos_d[13], pos_d[11:0]};
        if (pos_we && pos_y)  {offy, ay} <= {pos_d[13], pos_d[11:0]};
    end
wire        as  = np ? pa || app : ap || (pa && app);              // the place is Apollo's
wire        hid = (offx || offy) && (pa || (np && app));
wire [23:0] cd = o_we ? {{2{o_d[11:8]}}, {2{o_d[7:4]}}, {2{o_d[3:0]}}} : {d_r[7:0], d_r};
always @(posedge clk) begin
    if (!reset_n)
        ena <= 1'b0;
    else if (reg_we_r)
        case (a_r[4:1])
            4'h0: x          <= d_r[11:0];
            4'h1: y          <= d_r[11:0];
            4'h2: ena        <= d_r[0];
            4'h3: zoom       <= d_r[0];
            default: ;
        endcase
    if (reset_n && ((reg_we_r && a_r[4:1] == 4'h4) || (o_we && o_a == 2'd1))) c1[23:16] <= cd[23:16];
    if (reset_n && ((reg_we_r && a_r[4:1] == 4'h5) || (o_we && o_a == 2'd1))) c1[15:0]  <= cd[15:0];
    if (reset_n && ((reg_we_r && a_r[4:1] == 4'h6) || (o_we && o_a == 2'd2))) c2[23:16] <= cd[23:16];
    if (reset_n && ((reg_we_r && a_r[4:1] == 4'h7) || (o_we && o_a == 2'd2))) c2[15:0]  <= cd[15:0];
    if (reset_n && ((reg_we_r && a_r[4:1] == 4'h8) || (o_we && o_a == 2'd3))) c3[23:16] <= cd[23:16];
    if (reset_n && ((reg_we_r && a_r[4:1] == 4'h9) || (o_we && o_a == 2'd3))) c3[15:0]  <= cd[15:0];
end

// The image: one 32 x 16 RAM per word of a row, so a row reads in one clock.
// (Left alone, Vivado may take half a block RAM for each.)
(* ram_style = "distributed" *) reg [15:0] m0 [0:31];   // plane 0, pixels 0..15
(* ram_style = "distributed" *) reg [15:0] m1 [0:31];   // plane 0, pixels 16..31
(* ram_style = "distributed" *) reg [15:0] m2 [0:31];   // plane 1, pixels 0..15
(* ram_style = "distributed" *) reg [15:0] m3 [0:31];   // plane 1, pixels 16..31
// (Apollo's image: the left half of rows 0 to 15)
wire [4:0] wrow = pimg_we_r ? {1'b0, a_r[5:2]} : a_r[7:3];
always @(posedge clk) begin
    if ((img_we_r && a_r[2:1] == 2'd0) || (pimg_we_r && !a_r[1])) m0[wrow] <= d_r;
    if (img_we_r && a_r[2:1] == 2'd1) m1[wrow] <= d_r;
    if ((img_we_r && a_r[2:1] == 2'd2) || (pimg_we_r &&  a_r[1])) m2[wrow] <= d_r;
    if (img_we_r && a_r[2:1] == 2'd3) m3[wrow] <= d_r;
end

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
reg        apl = 1'b0, npl = 1'b0, asl = 1'b0;      // Apollo's old, new pointer, place; 0 without EAGA
always @(posedge clk)
    if (vblank && lrst) begin
        xl    <= as ? ax : x;
        enal  <= (as || (ena && !(EAGA != 0 && app))) && !hid;
        zooml <= zoom && !ap && !np;
        apl   <= ap && !np;
        npl   <= np;
        asl   <= as;
    end

// ryn: the sprite row of the next active line (-Y at the frame's first)
reg [11:0] ryn;
always @(posedge clk)
    if (vblank)
        ryn <= ~(as ? ay : y) + {8'd0, as, 3'd1};       // -y, or 8 - ay
    else if (!blank && b1 && !(EAGA != 0 && rep))     // an active line starts: its row is loaded
        ryn <= ryn + 12'd1;

wire [4:0] row = zooml ? ryn[5:1] : ryn[4:0];
reg [31:0] p0, p1;
reg        visy = 1'b0;
always @(posedge clk)
    if (lrst) begin
        p0   <= {m0[row], m1[row]};
        p1   <= {m2[row], m3[row]};
        visy <= enal & !npl & (zooml ? ryn[11:6] == 6'd0 : ryn[11:5] == 7'd0 && !(apl && ryn[4]));
    end

// Columns: rx is stage 0's pixel minus X; idx0 is the sprite at stage 0.
reg  [11:0] rx;
wire [11:0] rx_d = (lrst ? ~xl : rx) + {7'd0, lrst & asl, 3'd0, lrst | pix_adv};    // -xl, or 16 - xl
wire [4:0]  col  = zooml ? rx_d[5:1] : rx_d[4:0];
wire        visx = zooml ? rx_d[11:6] == 6'd0 : rx_d[11:5] == 7'd0 && !(apl && rx_d[4]);
reg  [1:0]  idx0 = 2'd0, idx1 = 2'd0;
always @(posedge clk) begin
    rx   <= rx_d;
    idx0 <= (visx & visy) ? {p1[~col], p0[~col]} : 2'd0;
    idx1 <= idx0;   // the CLUT register's clock
end

wire [1:0] idx = clut ? idx1 : idx0;
generate if (EAGA != 0) begin : g_new
    // Image and palette: 256 words of four pixels {solid, colour}, 256 of {-, B, G, R}, nine bits each
    reg  [8:0]  iptr = 9'd0;
    reg  [7:0]  pidx = 8'd0;
    wire        w_r   = n_reg && n_a == 5'h15, w_gb = n_reg && n_a == 5'h16;
    wire        hi    = n_win ? np_a[2] : iptr[0];
    wire [8:0]  wa    = np_img ? {1'b0, n_win ? np_a[10:3] : iptr[8:1]} : {1'b1, pidx};
    wire [3:0]  wbe   = {np_img && hi && n_a[1], (np_img && hi && !n_a[1]) || w_gb, (np_img && !hi && n_a[1]) || w_gb, (np_img && !hi && !n_a[1]) || w_r};
    wire [8:0]  wodd  = {n_d[7], n_d[15:8]};
    wire [8:0]  weven = {n_d[7], np_img ? n_d[15:8] : n_d[7:0]};
    always @(posedge clk) begin
        iptr <= (n_reg && n_a == 5'h08 ? n_d[8:0] : iptr) + {8'd0, n_reg && n_a == 5'h0B};
        if (n_reg && n_a == 5'h14) pidx <= n_d[7:0];
    end
    (* ram_style = "block" *) reg [35:0] mem [0:511];
    integer i;
    initial for (i = 0; i < 512; i = i + 1) mem[i] = 36'd0;

    // In each blank the row goes through the palette into line: two clocks a pixel, round and round, so 67 clocks of
    // blank are enough (the shortest there is, 1920x1080: 128)
    reg  [5:0]  n = 6'd0;
    reg  [35:0] q;
    wire [8:0]  pix = q[9 * n[2:1] +: 9];             // n odd: pixel n / 2
    wire [8:0]  ra  = n[0] ? {1'b1, pix[7:0]} : {1'b0, ryn[4:0], n[5:3]};
    reg  [4:0]  at;
    reg         seen, solid;
    (* ram_style = "distributed" *) reg [25:0] line [0:31];
    always @(posedge clk) begin
        if (wbe[0]) mem[wa][8:0]   <= weven;
        if (wbe[1]) mem[wa][17:9]  <= wodd;
        if (wbe[2]) mem[wa][26:18] <= weven;
        if (wbe[3]) mem[wa][35:27] <= wodd;
        q <= mem[ra];
        n <= n + 6'd1;
        at    <= n[5:1];
        seen  <= |pix[7:0];
        solid <= pix[8];
        if (lrst && !n[0]) line[at] <= {solid, seen, q[7:0], q[16:9], q[25:18]};
    end

    // Its pixel stands where the old one's does: at stage 0, a clock later in the CLUT modes
    reg         vis = 1'b0, vis1 = 1'b0, non = 1'b0, nhalf = 1'b0;
    reg  [23:0] nrgb = 24'd0;
    wire [25:0] l  = line[clut ? rx[4:0] : rx_d[4:0]];
    wire        v0 = visx & vis;
    wire        v  = (clut ? vis1 : v0) & l[24];
    always @(posedge clk) begin
        if (lrst) vis <= enal & npl & ryn[11:5] == 7'd0;
        vis1  <= v0;
        non   <= v;
        nhalf <= v & !l[25];
        nrgb  <= npl ? l[23:0] : 24'd0;
    end
    assign on   = |idx | non;
    assign half = nhalf;
    assign rgb  = (idx == 2'd1 ? c1 : idx == 2'd2 ? c2 : idx == 2'd3 ? c3 : 24'd0) | nrgb;
end else begin : g_old
    assign on   = |idx;
    assign half = 1'b0;
    assign rgb  = idx == 2'd1 ? c1 : idx == 2'd2 ? c2 : c3;
end endgenerate

endmodule
