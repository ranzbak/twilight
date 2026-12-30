// RTG scan-out FIFO, per-line read restart and 32-bit unpack
// (findings/rtg-review/r10-r12-stride-format.md)
//
// 1024 x 16 (one block RAM).  The memory side writes exactly `words` words
// per line; at line_end (the end of each displayed line) the read pointer
// goes to the next line's first word, however many words the display read.
// words = 0: no restart (one contiguous stream).
//
// Reads: rdreq is the pixel strobe; in the 32-bit format pre reads the
// pixel's first word one clock before it.  q is the word at the read pointer
// one clock late, as VideoStream's.  rgb32 = {R, G, B} of an A8R8G8B8
// pixel, valid from the clock after the strobe (the 16-bit path's pixel
// clock) until the next pixel's.
module rtg_fifo (
  input             clk,
  input             reset_n,     // low in the vertical blank
  input             we,
  input      [15:0] wd,
  output     [10:0] level,
  input      [11:0] words,
  input             line_end,
  input             rdreq,
  input             pre,
  input             fmt32,
  output reg [15:0] q,
  output     [23:0] rgb32
);
  // The full design got LUT RAM here (512 LUTs) without the attribute
  (* ram_style = "block" *) reg [15:0] mem [0:1023];
  reg [10:0] wptr, rptr, rline;

  assign level = wptr - rptr;

  always @(posedge clk) begin
    if (we) mem[wptr[9:0]] <= wd;
    q <= mem[rptr[9:0]];
  end

  always @(posedge clk)
    if (!reset_n) begin
      wptr  <= 11'd0;
      rptr  <= 11'd0;
      rline <= 11'd0;
    end else begin
      if (we) wptr <= wptr + 11'd1;
      if (rdreq || (fmt32 && pre)) rptr <= rptr + 11'd1;
      if (line_end && words != 12'd0) begin
        rline <= rline + words[10:0];
        rptr  <= rline + words[10:0];
      end
    end

  // A8R8G8B8: q holds A:R in the strobe's clock, G:B in the next
  reg        rd_d;
  reg [7:0]  hi;
  reg [15:0] lo;
  always @(posedge clk) begin
    rd_d <= rdreq;
    if (rdreq) hi <= q[7:0];
    if (rd_d)  lo <= q;
  end
  assign rgb32 = {hi, rd_d ? q : lo};
endmodule
