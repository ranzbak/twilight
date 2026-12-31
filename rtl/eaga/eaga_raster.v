// EAGA: the screen's raster (plan/complete/eaga.md section 3, S03), in place of
// rtl/rtg/rtg_crtc.v.  For the RTG driver it is that block: same registers, same
// raster (see there).  Beside it a table of Apollo's 21 screen sizes, all at 50 Hz.
//
//   size    Apollo's size, 1 to 21, or 0: the driver's raster.  Taken at a frame
//           start, so no picture is made of two sizes; cur is the one shown.
//   vbl     the chipset's vertical blank (vbl_int, CLK_28).  Once eight pictures in
//           a row took 312 or 313 lines, and as long as they do, an Apollo raster is
//           put to its start by it and changes to and from Apollo's sizes happen
//           there.  Programs time themselves by that interrupt.  Else the raster runs
//           by itself.  The driver's raster always does.
//   on      the RTG picture is shown: the driver's ON, or an Apollo size
//   frame_n low from the frame start until a line before the picture: the pixel
//           path takes the picture's address as this rises (eaga_pixel reset_n).
//           So "wait for the blank, write the address, draw" is right as well as
//           "write, wait, draw".  In the driver's raster it is low for line 0 and a
//           clock, as rtg_crtc's frame start in minimig_virtual_top.v.
//   line    the line the raster is at, 0 = the blank's first ($DFF204, S05)
//   vt, va  the last line and the last blank line of the raster shown (eaga_prog.v)
//   pw, width, twice   of Apollo's size: clocks a pixel - 1, pixels, each row shown twice
//
// The table's rasters are 0 to 1392 clocks shorter than 312 chipset lines, so one
// in step has begun its next blank when the pulse starts it again (313 lines: 7264
// clocks later, and 928 more are let through).  Its vsync must not come before
// that: in line 5.
`default_nettype none
module eaga_raster (
  input  wire        clk,          // CLK_114
  input  wire        reset_n,
  // the driver's registers, as in rtg_crtc
  input  wire        we,
  input  wire [4:1]  a,
  input  wire [15:0] d,
  output wire [15:0] q,
  // Apollo's
  input  wire [4:0]  size,
  input  wire        vbl,
  output reg  [4:0]  cur = 5'd0,
  output wire [3:0]  pw,
  output wire [11:0] width,
  output wire        twice,
  output wire [11:0] line,
  output wire [11:0] vt, va,
  // the raster
  output wire        on,
  output wire        disp,
  output reg         hs      = 1'b0,
  output reg         vs      = 1'b0,
  output reg         hblank  = 1'b1,
  output reg         vblank  = 1'b1,
  output reg         frame_n = 1'b1,
  output reg         irq     = 1'b0
);
  // ---- the driver's registers (rtg_crtc.v)
  reg         we_r = 1'b0, we_rr = 1'b0;
  reg  [4:1]  a_r;
  reg  [15:0] d_r;
  always @(posedge clk) begin
    we_r  <= we;
    we_rr <= we_r;
    a_r   <= a;
    d_r   <= d;
  end
  wire        wr = we_r & ~we_rr;
  reg  [13:0] htotal = 14'd0, hact = 14'd0, hsstrt = 14'd0, hsstop = 14'd0;
  reg  [11:0] vtotal = 12'd0, vact = 12'd0, vsstrt = 12'd0, vsstop = 12'd0;
  reg         drv_on = 1'b0, drv_disp = 1'b1, ie = 1'b0;
  always @(posedge clk)
    if (!reset_n) begin
      drv_on   <= 1'b0;
      drv_disp <= 1'b1;
      ie       <= 1'b0;
    end else if (wr)
      case (a_r)
        4'h4: htotal   <= d_r[13:0];
        4'h5: hact     <= d_r[13:0];
        4'h6: hsstrt   <= d_r[13:0];
        4'h7: hsstop   <= d_r[13:0];
        4'h8: vtotal   <= d_r[11:0];
        4'h9: vact     <= d_r[11:0];
        4'hA: vsstrt   <= d_r[11:0];
        4'hB: vsstop   <= d_r[11:0];
        4'hC: drv_on   <= d_r[0];
        4'hD: drv_disp <= d_r[0];
        4'hE: ie       <= d_r[0];
        default: ;
      endcase
  assign q = {8'hC7, 4'h0, ie, drv_on, irq, vblank};

  // ---- Apollo's sizes: {last clock of a line and last blank clock / 16, last line, last
  // blank line, clocks a pixel - 1, width / 16}; checked by sim/eaga/raster_table.py.
  // Lines and their shown parts are multiples of 16 clocks.
  function [55:0] row(input [11:0] w, input [11:0] h, input [13:0] cpp, input [13:0] clocks, input [11:0] lines);
    reg [13:0] act;
    begin
      act = clocks - {2'b00, w} * cpp - 14'd1;
      row = {clocks[13:4] - 10'd1, act[13:4], lines - 12'd1, lines - h - 12'd1, cpp[3:0] - 4'd1, w[11:4]};
    end
  endfunction
  reg  [55:0] t;
  always @*
    case (cur)
      5'd1:    t = row( 320,  200, 16, 10208,  222);
      5'd2:    t = row( 320,  240, 16,  8784,  258);
      5'd3:    t = row( 320,  256, 16,  8064,  281);
      5'd4:    t = row( 640,  400,  8,  5408,  419);
      5'd5:    t = row( 640,  480,  6,  4496,  504);
      5'd6:    t = row( 640,  512,  6,  4128,  549);
      5'd7:    t = row( 960,  540,  4,  4032,  562);
      5'd8:    t = row( 480,  270, 16,  7840,  289);
      5'd9:    t = row( 304,  224, 16,  8784,  258);
      5'd11:   t = row( 640,  360,  8,  5856,  387);
      5'd12:   t = row( 800,  600,  4,  3632,  624);
      5'd13:   t = row(1024,  768,  2,  2832,  800);
      5'd14:   t = row( 720,  576,  5,  3776,  600);
      5'd15:   t = row( 848,  480,  5,  4496,  504);
      5'd16:   t = row( 640,  400,  8,  5408,  419);   // 640x200, each row twice
      5'd17:   t = row(1920, 1080,  1,  2048, 1106);
      5'd18:   t = row(1280, 1024,  1,  2128, 1065);
      5'd19:   t = row(1280,  800,  2,  2720,  833);
      5'd20:   t = row(1440,  900,  1,  2416,  938);
      5'd21:   t = row( 720,  405,  7,  5344,  424);
      default: t = row(1280,  720,  2,  3008,  753);   // 10
    endcase
  reg         apollo = 1'b0;         // cur != 0; a register because that takes 60 LUTs less
  wire [13:0] ht  = apollo ? {t[55:46], 4'hF} : htotal;
  wire [13:0] ha  = apollo ? {t[45:36], 4'hF} : hact;
  assign      vt  = apollo ? t[35:24] : vtotal;
  assign      va  = apollo ? t[23:12] : vact;
  wire [13:0] hs0 = apollo ? 14'd16 : hsstrt;
  wire [13:0] hs1 = apollo ? 14'd80 : hsstop;
  wire [11:0] vs0 = apollo ? 12'd5  : vsstrt;
  wire [11:0] vs1 = apollo ? 12'd7  : vsstop;
  assign pw    = t[11:8];
  assign width = {t[7:0], 4'b0000};
  assign twice = cur == 5'd16;
  assign on    = drv_on || apollo;
  assign disp  = drv_disp || apollo;

  // ---- the chipset's picture length.  From 312 lines (2266368 clocks; never shorter than
  // a raster of the table, or its last line would be cut) to 313 lines and 928 clocks the
  // upper bits of len are $100, since it starts at 2^22 + 2^21 - 2266367
  localparam [21:0] LEN0 = 22'd4025089;
  reg         vbl_d = 1'b0, vbl_dd = 1'b0;
  reg  [21:0] len    = LEN0;
  reg  [2:0]  goods  = 3'd0;           // the pictures of that length in a row, up to 7
  reg         follow = 1'b0;           // eight or more
  wire        pulse = vbl_d && !vbl_dd;
  wire        fits  = len[21:13] == 9'h100;
  wire        over  = len[21:13] == 9'h101;
  wire        lock  = pulse && fits && goods == 3'd7;
  always @(posedge clk) begin
    vbl_d  <= vbl;
    vbl_dd <= vbl_d;
    if (pulse)      len <= LEN0;
    else if (!over) len <= len + 22'd1;
    if (over || (pulse && !fits)) goods <= 3'd0;
    else if (pulse && !lock)      goods <= goods + 3'd1;
    if (pulse)      follow <= lock;
    else if (over)  follow <= 1'b0;
  end

  // ---- the raster
  reg  [13:0] h = 14'd0;
  reg  [11:0] v = 12'd0;
  reg         first = 1'b0, hblank_d = 1'b0;   // the first clock of a frame; hblank a clock ago
  wire        eol     = h >= ht;
  wire        eof     = eol && v >= vt;
  wire        want    = apollo || size != 5'd0;
  wire        start   = eof || (lock && want);
  wire        picture = (eof && !(follow && want)) || (lock && want);   // one a picture; start comes twice in step
  assign line = v;
  always @(posedge clk) begin
    if (start || eol) begin
      h      <= 14'd0;
      hblank <= 1'b1;
    end else begin
      h <= h + 14'd1;
      if (h == ha) hblank <= 1'b0;
    end
    if (start)    v <= 12'd0;
    else if (eol) v <= v + 12'd1;
    if (start)                vblank <= 1'b1;
    else if (eol && v == va)  vblank <= 1'b0;
    first    <= start;
    hblank_d <= hblank;
    if (start)                frame_n <= 1'b0;
    else if (apollo ? h == ha && v == va : hblank && !hblank_d && !first) frame_n <= 1'b1;
    // vsync switches at the hsync's start, as Agnus's programmable sync
    if (h == hs0) begin
      hs <= 1'b1;
      if (v == vs0)      vs <= 1'b1;
      else if (v == vs1) vs <= 1'b0;
    end else if (h == hs1)
      hs <= 1'b0;
    if (!reset_n) begin
      cur    <= 5'd0;
      apollo <= 1'b0;
    end else if (picture) begin
      cur    <= size;
      apollo <= size != 5'd0;
    end
    if (!reset_n || !ie)          irq <= 1'b0;
    else if (picture)             irq <= 1'b1;
    else if (wr && a_r == 4'hF)   irq <= 1'b0;
  end
endmodule
`default_nettype wire
