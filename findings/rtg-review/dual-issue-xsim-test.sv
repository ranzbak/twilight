// xsim and a continuous assignment calling a function that reads a module
// signal (findings/rtg-review/dual-issue-bug.md).  g/gv change alone, two
// time units after av; each form is checked half a clock later.
//   xvlog -sv dual-issue-xsim-test.sv && xelab t -s t && xsim t -R
// Vivado 2023.2: "stale: continuous assign 199, always_comb 0, always @* 199
// (of 200)"; Icarus 12 the same; Verilator 0/0/0 (as synthesis: the function
// is flattened into the logic).
`timescale 1ns/1ps
module t;
logic clk = 0, g = 0, a = 0;
logic [31:0] gv = 0, av = 0;
function automatic logic [31:0] f(input logic [4:0] r, input logic [31:0] v);
	f = (g && r == 5'd3) ? gv : v;
endfunction
wire [31:0] w_ca = f(5'd3, av);
logic [31:0] w_ac;
always_comb w_ac = f(5'd3, av);
logic [31:0] w_as;
always @* w_as = f(5'd3, av);
int bad_ca = 0, bad_ac = 0, bad_as = 0;
always #5 clk = ~clk;
// av and g/gv change on the same edge, from different processes
always @(posedge clk) av <= av + 1;
always @(posedge clk) #2 begin g <= ~g; gv <= gv + 32'h100; end
always @(negedge clk) begin
	logic [31:0] e; e = (g) ? gv : av;
	if (w_ca !== e) bad_ca++;
	if (w_ac !== e) bad_ac++;
	if (w_as !== e) bad_as++;
end
initial begin #2000; $display("stale: continuous assign %0d, always_comb %0d, always @* %0d (of 200)", bad_ca, bad_ac, bad_as); $finish; end
endmodule
