// EAGA: the Copper's writes to $DFF1C0-$DFF1FC, read off the chipset's register
// bus (plan/complete/eaga.md section 1, S05).  It only looks.  The CPU's are not
// taken here: the bus shows neither its whole address nor its reads as reads.
// dbr = 1: the chipset has the bus; no other DMA than the Copper's shows these
// addresses.  $1FE is what the bus rests at.
// tgl changes with each write; a and d then stand still for a clk7 at least.
// Its words above $DFF1FF (S09) are not on that bus: far_we, far_a from Agnus.
// $DFF388, a long: pal_tgl changes with the low word, pal stands until the next
// low word, two of the Copper's slots at least (64 clocks of clk_114).
// $DFF380, a long: goes to Denise in the cycle of its low word (pl_we).  The
// CPU's come too (cpu_we, cpu_lo: the low word), with a high half of their own.
`default_nettype none
module eaga_tap (
  input  wire        clk,          // CLK_28
  input  wire        clk7_en,
  input  wire        dbr,
  input  wire [8:1]  reg_address,
  input  wire [15:0] reg_data,
  input  wire        far_we,
  input  wire [10:1] far_a,
  input  wire        cpu_we,
  input  wire        cpu_lo,
  output reg         tgl = 1'b0,
  output reg  [5:1]  a,
  output reg  [15:0] d,
  output reg         pal_tgl = 1'b0,
  output wire [31:0] pal,          // the number, red, green, blue
  output wire        pl_we,
  output wire [31:0] pl            // the same
);
  reg  [15:0] hi = 16'd0;          // the last high word above $DFF1FF, for whichever unit
  wire        near_we = dbr && reg_address[8:6] == 3'b111 && reg_address[5:1] != 5'h1F;
  wire        pal_we  = far_we && far_a == 10'h38A >> 1;
  assign pal = {hi, d};
  reg  [15:0] chi = 16'd0;         // the CPU's to $DFF380
  assign pl_we = (far_we && far_a == 10'h382 >> 1) || (cpu_we && cpu_lo);
  assign pl    = {far_we ? hi : chi, reg_data};
  always @(posedge clk) if (clk7_en) begin
    if (near_we) begin
      tgl <= !tgl;
      a   <= reg_address[5:1];
    end
    if (near_we || pal_we) d <= reg_data;
    if (pal_we) pal_tgl <= !pal_tgl;
    if (far_we && !far_a[1]) hi <= reg_data;
    if (cpu_we && !cpu_lo) chi <= reg_data;
  end
endmodule
`default_nettype wire
