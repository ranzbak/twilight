// EAGA: the Copper's writes to $DFF1C0-$DFF1FC, read off the chipset's register
// bus (plan/complete/eaga.md section 1, S05).  It only looks.  The CPU's are not
// taken here: the bus shows neither its whole address nor its reads as reads.
// dbr = 1: the chipset has the bus; no other DMA than the Copper's shows these
// addresses.  $1FE is what the bus rests at.
// tgl changes with each write; a and d then stand still for a clk7 at least.
`default_nettype none
module eaga_tap (
  input  wire        clk,          // CLK_28
  input  wire        clk7_en,
  input  wire        dbr,
  input  wire [8:1]  reg_address,
  input  wire [15:0] reg_data,
  output reg         tgl = 1'b0,
  output reg  [5:1]  a,
  output reg  [15:0] d
);
  always @(posedge clk)
    if (clk7_en && dbr && reg_address[8:6] == 3'b111 && reg_address[5:1] != 5'h1F) begin
      tgl <= !tgl;
      a   <= reg_address[5:1];
      d   <= reg_data;
    end
endmodule
`default_nettype wire
