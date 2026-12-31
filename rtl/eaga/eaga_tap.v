// EAGA: the Copper's writes to $DFF1C0-$DFF1FC, read off the chipset's register
// bus (plan/complete/eaga.md section 1, S05).  It only looks.  The CPU's are not
// taken here: the bus shows neither its whole address nor its reads as reads.
// dbr = 1: the chipset has the bus; no other DMA than the Copper's shows these
// addresses.  $1FE is what the bus rests at.
// tgl changes with each write; a and d then stand still for 64 clocks of clk_114.
// Its words above $DFF1FF (S09) are not on that bus: far_we, far_a from Agnus.
// $DFF388, a long: pal_tgl changes with the low word, pal stands until the next
// word, two of the Copper's slots at least (64 clocks of clk_114).
// $DFF380, a long: goes to Denise in the cycle of its low word (pl_we).  The
// CPU's come too (cpu_we, cpu_lo: the low word), with a high half of their own.
// $DFF250-$28F, Honig: hn_tgl changes with each word of the Copper's that is in a
// and d, hn_hit: it is Honig's.  It stands until the next one, for whichever unit.
// Natty: the same toggle; nt_hit[1]: $DFF400-$4FF, then nt_a and a are the address
// there and pal[31:16] is a long's high word; nt_hit[0]: $DFF290-$29F.
// The pointers: the same toggle; pt_hit: $DFF380-$3BF.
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
  output reg         hn_tgl = 1'b0,
  output reg         hn_hit = 1'b0,
  output reg  [1:0]  nt_hit = 2'b00,
  output reg  [7:6]  nt_a,
  output reg         pt_hit = 1'b0,
  output wire        pl_we,
  output wire [31:0] pl            // the same
);
  reg  [15:0] hi = 16'd0;          // the last high word above $DFF1FF, for whichever unit
  wire        near_we = dbr && reg_address[8:6] == 3'b111 && reg_address[5:1] != 5'h1F;
  wire        pal_we  = far_we && far_a == 10'h38A >> 1;
  wire        hn_we   = far_we && far_a >= 10'h250 >> 1 && far_a <= 10'h28E >> 1;
  assign pal = {hi, d};
  reg  [15:0] chi = 16'd0;         // the CPU's to $DFF380
  assign pl_we = (far_we && far_a == 10'h382 >> 1) || (cpu_we && cpu_lo);
  assign pl    = {far_we ? hi : chi, reg_data};
  always @(posedge clk) if (clk7_en) begin
    if (near_we) tgl <= !tgl;
    if (near_we || far_we) begin
      a      <= far_we ? far_a[5:1] : reg_address[5:1];
      d      <= reg_data;
      hn_tgl <= !hn_tgl;
      hn_hit <= hn_we;
      nt_hit <= {2{far_we}} & {far_a[10:8] == 3'b100, far_a[10:4] == 7'h29};
      nt_a   <= far_a[7:6];
      pt_hit <= far_we && far_a[10:6] == 5'h0E;
    end
    if (pal_we) pal_tgl <= !pal_tgl;
    if (far_we && !far_a[1]) hi <= reg_data;
    if (cpu_we && !cpu_lo) chi <= reg_data;
  end
endmodule
`default_nettype wire
