// rtl/rtg/VideoStream.vhd, line for line in Verilog, for speed: the ghdl
// --synth netlist keeps the 512-word buffer as one 8192-bit vector and runs
// at a few hundred clocks a second in iverilog.  vs_equiv_tb.v checks this
// copy against that netlist cycle by cycle (run.sh, before the bench).
module VideoStream_sim (
  input             clk,
  input             reset_n,
  input             enable,
  input      [25:0] baseaddr,
  output     [25:0] a,
  output            req,
  input      [15:0] d,
  input             fill,
  input             rdreq,
  output reg [15:0] q
);
  reg [15:0] samplebuf [0:511];
  reg [25:4] address_high;
  reg [2:0]  address_low;
  reg [8:0]  outptr;
  reg        first_fill;
  wire [8:0] inptr = {address_high[9:4], address_low};
  wire       full  = inptr[8:4] == outptr[8:4];

  assign req = reset_n & enable & (first_fill | !full);
  assign a   = {address_high, address_low, 1'b0};

  always @(posedge clk) begin
    if (!reset_n) begin
      address_high <= baseaddr[25:4];
      address_low  <= 3'b000;
      first_fill   <= 1'b1;
      samplebuf[inptr] <= 16'h0000;
    end else if (fill) begin
      samplebuf[inptr] <= d;
      address_low <= address_low + 3'd1;
      if (address_low == 3'b111) address_high <= address_high + 22'd1;
      if (inptr[8] != baseaddr[9]) first_fill <= 1'b0;
    end
  end

  always @(posedge clk) begin
    if (rdreq) outptr <= outptr + 9'd1;
    if (!reset_n) outptr <= baseaddr[9:1];
    q <= samplebuf[outptr];
  end
endmodule
