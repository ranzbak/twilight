// a2065_ram -- one byte lane of the A2065's 32 KB: true dual port, 16K x 8, one clock.
// Both ports read the old byte on a write (READ_FIRST): that also makes a read by one port in the clock in which the other
// writes the same byte good on Xilinx 7, where the other modes give garbage (UG473, "Conflict Avoidance", one clock).
// Both ports writing the same byte in one clock is undefined in the hardware; the descriptors' OWN bit keeps the two sides apart.
module a2065_ram (
	input             clk,
	input             a_en, a_we,
	input      [13:0] a_addr,
	input       [7:0] a_d,
	output reg  [7:0] a_q,
	input             b_en, b_we,
	input      [13:0] b_addr,
	input       [7:0] b_d,
	output reg  [7:0] b_q
);
(* ram_style = "block" *) reg [7:0] mem [0:16383];
always @(posedge clk) if (a_en) begin
	if (a_we) mem[a_addr] <= a_d;
	a_q <= mem[a_addr];
end
always @(posedge clk) if (b_en) begin
	if (b_we) mem[b_addr] <= b_d;
	b_q <= mem[b_addr];
end
endmodule
