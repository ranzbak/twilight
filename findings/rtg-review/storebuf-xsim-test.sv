// xsim and an always_comb that also writes an array it reads (the faster
// core's register-file read mux, ap68040_backend.sv rrd; findings/rtg-review/
// storebuf-bug.md).  `rd` comes from a submodule's output port (a register
// file: data follows the address); `r_old` is the old block, which also
// zeroes fd[1] -- an element it also reads -- in a dead `if (!DUAL)` branch -- so fd is "written within the
// block" and drops out of the implicit sensitivity (IEEE 1800 9.2.2.2.1);
// `r_new` is the fixed form.  Only the address changes, each clock.
//   xvlog -sv storebuf-xsim-test.sv && xelab -relax t -s t && xsim t -R
// Vivado 2023.2: "stale: old form 193, fixed form 0 (of 200)".
`timescale 1ns/1ps
module rf(input logic [4:0] ra [2], output logic [31:0] rd [2]);
	logic [31:0] mem [32];
	initial for (int i = 0; i < 32; i++) mem[i] = 32'h1000 + i;
	always_comb for (int r = 0; r < 2; r++) rd[r] = mem[ra[r]];
endmodule
module t;
localparam bit DUAL = 1;
logic clk = 0;
logic [4:0] ra = 0;
logic [4:0] rra [2];
assign rra[0] = 5'd7;
assign rra[1] = ra;
localparam int NRP = DUAL ? 2 : 1;
logic [31:0] fd [2], rd_old [2], rd_new [2];
rf u (.ra(rra), .rd(fd[0:NRP-1]));
always_comb begin
	for (int i = 0; i < NRP; i++) rd_old[i] = fd[i];
	if (!DUAL) begin fd[1] = '0; rd_old[1] = '0; end
end
always_comb for (int i = 0; i < 2; i++) rd_new[i] = (i < NRP) ? fd[i] : 32'd0;
wire [31:0] r_old = rd_old[1], r_new = rd_new[1];
int bad_old = 0, bad_new = 0;
always #5 clk = ~clk;
always @(posedge clk) ra <= ra + 1;
always @(negedge clk) begin
	if (r_old !== 32'h1000 + ra) bad_old++;
	if (r_new !== 32'h1000 + ra) bad_new++;
end
initial begin #2000; $display("stale: old form %0d, fixed form %0d (of 200)", bad_old, bad_new); $finish; end
endmodule
