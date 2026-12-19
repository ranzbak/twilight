// RTG scan-out line address generator (findings/rtg-review/r10-r12-stride-format.md)
//
// The fetch registers in the Akiko RTG window ($B80100-$B8017F; we = a write
// there, a = address bits 7:1, d = data) and the address of the next line
// to fetch.  Line 0 starts at the start address, each next line one stride
// on; from the split line on, the lines come from the split address.  The
// memory side takes a line with ln_next and has the following one a clock
// later.  Reset (the vertical blank) goes back to line 0 and takes the start
// and split addresses as they are now.
//
//   $00 start 25:16  $02 start 15:1   $06 bit 2: 32-bit format
//   $08 stride 15:1 (bytes)           $0A words per line (0 = no restart)
//   $0C split line (first line of the lower screen, $FFF = off)
//   $0E split 25:16  $10 split 15:1
module rtg_linegen (
  input             clk,
  input             reg_rst_n,   // the registers' reset (system)
  input             reset_n,     // frame start: low in the vertical blank
  input             we,
  input      [7:1]  a,
  input      [15:0] d,
  output reg        fmt32,
  output     [25:1] ln_addr,
  output reg [11:0] ln_words,
  input             ln_next
);
  reg [24:1] start, sbase, cur;
  reg [15:1] stride;
  reg [11:0] split, line;

  always @(posedge clk) begin
    if (!reg_rst_n) begin
      ln_words <= 12'd0;
      split    <= 12'hfff;
      fmt32    <= 1'b0;
    end else if (we && a[7:5] == 3'b000)
      case (a[4:1])
        4'h0: start[24:16]  <= d[8:0];   // bit 25: always 0 (as VideoStream's baseaddr)
        4'h1: start[15:1]   <= d[15:1];
        4'h3: fmt32         <= d[2];
        4'h4: stride        <= d[15:1];
        4'h5: ln_words      <= d[11:0];
        4'h6: split         <= d[11:0];
        4'h7: sbase[24:16]  <= d[8:0];
        4'h8: sbase[15:1]   <= d[15:1];
        default: ;
      endcase
  end

  // cur: the line the memory side takes next; line: its number
  always @(posedge clk)
    if (!reset_n) begin
      line <= 12'd0;
      cur  <= split == 12'd0 ? sbase : start;
    end else if (ln_next) begin
      line <= line + 12'd1;
      cur  <= line + 12'd1 == split ? sbase : cur + {9'd0, stride};
    end

  assign ln_addr = {1'b0, cur};
endmodule
