// EAGA: the registers of the scan-out (plan/complete/eaga.md, S02).
//
// For now only the driver's own, those of rtl/rtg/rtg_linegen.v with the same
// addresses and meaning (window $B80100, a = address bits 7:1); S05 adds
// Apollo's and the choice between the two.
//   $00 start 24:16  $02 start 15:1   $06 bit 2: 32-bit format
//   $08 stride 15:1 (bytes)           $0A words per line (0 = one contiguous stream)
//   $0C split line (first line of the lower screen, $FFF = off)
//   $0E split 24:16  $10 split 15:1
// Start and split are places in the card (16 MB): bit 24 up are dropped, as before.
`default_nettype none
module eaga_regs (
  input  wire        clk,
  input  wire        reset_n,
  input  wire        we,
  input  wire [7:1]  a,
  input  wire [15:0] d,
  output reg  [23:1] start, sbase,
  output reg  [15:1] stride,
  output reg  [11:0] words, split,
  output reg         fmt32
);
  always @(posedge clk)
    if (!reset_n) begin
      words <= 12'd0;
      split <= 12'hfff;
      fmt32 <= 1'b0;
    end else if (we && a[7:5] == 3'b000)
      case (a[4:1])
        4'h0: start[23:16] <= d[7:0];
        4'h1: start[15:1]  <= d[15:1];
        4'h3: fmt32        <= d[2];
        4'h4: stride       <= d[15:1];
        4'h5: words        <= d[11:0];
        4'h6: split        <= d[11:0];
        4'h7: sbase[23:16] <= d[7:0];
        4'h8: sbase[15:1]  <= d[15:1];
        default: ;
      endcase
endmodule
`default_nettype wire
