// RTG scan-out memory side for sdram_ctrl's RTG port
// (findings/rtg-review/r10-r12-stride-format.md)
//
// Takes lines (first word address, words) from rtg_linegen and reads them in
// 16-byte aligned bursts of 8 words, as VideoStream did: req while the FIFO
// has room, the burst's words on fill, the address advanced on the eighth.
// The words before the line's first word and after its last are dropped; the
// rest go to the FIFO.  ln_words = 0: the line never ends (one contiguous
// stream from the start address, the behaviour before R10).
//
// A DDR3 stream port would replace this block only: same line interface in,
// same FIFO interface out.
module rtg_fetch_sdram (
  input             clk,
  input             reset_n,     // low in the vertical blank
  input             enable,
  // lines
  input      [25:1] ln_addr,
  input      [11:0] ln_words,
  output            ln_next,
  // sdram_ctrl
  output     [25:0] a,
  output            req,
  input      [15:0] d,
  input             fill,
  // FIFO
  output            we,
  output     [15:0] wd,
  input      [10:0] level        // words in the FIFO (negative: underrun)
);
  reg [25:4] blk;
  reg [2:0]  fcnt, skip;
  reg [11:0] left;
  reg        loaded, room;

  wire unb  = ln_words == 12'd0;
  wire keep = skip == 3'd0 && (left != 12'd0 || unb);
  // the line is done with this burst: switch to the next at its last word
  wire done = !unb && (left == 12'd0 || (left == 12'd1 && keep));
  wire ld   = !loaded || (fill && fcnt == 3'd7 && done);

  assign ln_next = reset_n && ld;
  assign we      = reset_n && fill && keep;
  assign wd      = d;
  assign a       = {blk, 4'b0000};
  // registered: a clock late it may let one burst too many in, 16 words of
  // margin under 1024 take it
  assign req     = reset_n && enable && loaded && room;

  always @(posedge clk) room <= level < 11'd1008 || level[10];

  always @(posedge clk)
    if (!reset_n) begin
      loaded <= 1'b0;
      fcnt   <= 3'd0;
    end else begin
      if (fill) begin
        fcnt <= fcnt + 3'd1;
        if (skip != 3'd0) skip <= skip - 3'd1;
        if (keep && !unb) left <= left - 12'd1;
        if (fcnt == 3'd7) blk <= blk + 22'd1;
      end
      if (ld) begin
        loaded <= 1'b1;
        blk    <= ln_addr[25:4];
        skip   <= ln_addr[3:1];
        left   <= ln_words;
      end
    end
endmodule
