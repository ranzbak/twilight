// EAGA: the scan-out FIFO, the byte shifter and the colour (plan/complete/eaga.md, S02).
//
// 512 x 36, half a block RAM: 128 lines of four words, bits 35:32 the marks of
// eaga_fetch.  q is the word after the one being shown (cur), so three bytes
// from any place on are always at hand: that is a pixel of every format.
//
// Behind it is a pipe that moves only with the pixels: every adv (once a pixel)
// it goes one on, and the colour of the next pixel is there two clocks later,
// as the old path's 16-bit pixel was.  So a format may have as many steps as it
// likes (YUV has five): the pipe is filled in the blank, before the row begins.
//
// line_end (once, after each shown row): what is left of the row is thrown away
// and the next one is brought up.  A row shown too short, too long or with
// words missing (the FIFO ran dry) does not disturb the next; seven rows may
// end while the FIFO is dry; after more the picture is shifted until the next frame.
`default_nettype none
module eaga_unpack (
  input  wire        clk,
  input  wire        reset_n,      // low: frame start
  input  wire        stream,       // one endless row: no line_end
  input  wire [2:0]  fmt,          // Apollo's: 1 8 bit, 2 R5G6B5, 3 1R5G5B5, 4 R8G8B8, 5 A8R8G8B8, 6 YUV
  // FIFO, from eaga_fetch
  input  wire        we,
  input  wire [8:0]  waddr,
  input  wire [35:0] wd,
  input  wire [6:0]  wline,
  output wire        line_free,
  // display
  input  wire        adv,
  input  wire        line_end,
  output reg  [23:0] rgb           // R, G, B; 8 bit: the palette index in R
);
  localparam [3:0] RUN = 4'd0, SKIP = 4'd1, HEAD = 4'd2, SET = 4'd3, W1 = 4'd4, W2 = 4'd5,
                   PIPE5 = 4'd11, PIPE2 = 4'd14;      // to 15, then RUN

  (* ram_style = "block" *) reg [35:0] mem [0:511];
  reg  [35:0] q;
  reg  [31:0] cur;
  reg  [8:0]  rptr;
  reg         q3;                  // q is a line's word 3
  reg  [1:0]  at;                  // the pixel's first byte in cur
  reg  [3:0]  st = HEAD;
  reg         adv_r = 1'b0;
  reg  [2:0]  behind;              // rows that ended before they were there: to be thrown away

  // ---- format
  reg         is15, is1x, isyuv;
  always @(posedge clk) begin
    is15  <= fmt == 3'd3;
    is1x  <= fmt == 3'd2 || fmt == 3'd3;
    isyuv <= fmt == 3'd6;
  end
  wire [2:0]  size = fmt == 3'd1 ? 3'd1 : fmt == 3'd4 ? 3'd3 : fmt == 3'd5 ? 3'd4 : 3'd2;

  // ---- reader
  wire        full    = rptr[8:2] != wline;           // a whole line is there
  wire        row_end = q3 && q[32];
  wire        ready   = full || row_end;
  wire        step    = st == RUN ? adv_r : st[3] && ready;
  wire [2:0]  next    = {1'b0, at} + size;
  wire        shift   = step && next[2];
  wire        ren     = full && (st == HEAD || (!row_end && (st == SKIP || st == W1 || st == W2 || shift)));
  wire        missed  = line_end && !stream && (st == HEAD || st == SKIP);
  wire        thrown  = st == HEAD && full && behind != 3'd0;
  assign line_free = ren && rptr[1:0] == 2'd3;

  always @(posedge clk) begin
    if (we) mem[waddr] <= wd;
    if (ren) q <= mem[rptr];
  end

  always @(posedge clk) begin
    adv_r <= adv;
    if (ren) q3 <= rptr[1:0] == 2'd3;
    if (st == W2 || shift) cur <= q[31:0];
    if (step) at <= next[1:0];
    if (!reset_n) begin
      st     <= HEAD;
      rptr   <= 9'd0;
      q3     <= 1'b0;
      behind <= 3'd0;
    end else begin
      behind <= behind + {{2{thrown && !missed}}, thrown != missed};
      if (ren) rptr <= rptr + 9'd1;
      case (st)
        RUN:  ;
        SKIP: if (row_end) st <= HEAD;
        HEAD: if (full) st <= thrown ? SKIP : SET;
        SET: begin                 // q is word 0: its mark says where the row starts
          rptr[1:0] <= q[35:34];
          at        <= q[33:32];
          st        <= W1;
        end
        W1:   st <= W2;            // (the same line: it is there)
        W2:   if (ready) st <= isyuv ? PIPE5 : PIPE2;
        default: if (ready) st <= st + 4'd1;
      endcase
      if (line_end && !stream && !missed) st <= SKIP;
    end
  end

  // ---- the pixel's three bytes
  wire [63:0] w = {cur, q[31:0]};
  wire [47:0] v = w[63:16];
  reg  [7:0]  b0, b1, b2, u, vv;
  always @(posedge clk) if (step) begin
    b0 <= v[8 * (3'd5 - at) +: 8];
    b1 <= v[8 * (3'd4 - at) +: 8];
    b2 <= v[8 * (3'd3 - at) +: 8];
    u  <= cur[23:16];              // Y0 U Y1 V, on a long word
    vv <= cur[7:0];
  end

  // ---- colour
  wire [7:0]  yr, yg, yb;
  eaga_yuv yuv (.clk(clk), .en(step), .y(b0), .u(u), .v(vv), .r(yr), .g(yg), .b(yb));
  wire [15:0] p = {b0, b1};
  wire [4:0]  r5 = is15 ? p[14:10] : p[15:11];
  wire [5:0]  g6 = is15 ? {p[9:5], p[9]} : p[10:5];
  always @(posedge clk) if (step) begin
    rgb[23:16] <= isyuv ? yr : is1x ? {r5, r5[4:2]} : b0;
    rgb[15:8]  <= isyuv ? yg : is1x ? {g6, is15 ? g6[4:3] : g6[5:4]} : b1;
    rgb[7:0]   <= isyuv ? yb : is1x ? {p[4:0], p[4:2]} : b2;
  end

`ifdef SOC_SIM
  integer n_dry = 0;               // pixels that needed a word the FIFO did not have
  always @(posedge clk) if (reset_n && st == RUN && shift && !ready) n_dry = n_dry + 1;
`endif
endmodule
`default_nettype wire
