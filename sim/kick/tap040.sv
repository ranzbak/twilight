// The AP68040's commits (WB of ap68040_backend.sv), exceptions and register writes, for kick.cpp.
module kick_tap040 import ap68040_pkg::*; (
	input logic clk, commit, input uop_t u, input logic go2, input logic [31:0] pc2, input logic [15:0] sr,
	input logic [2:0] we, input logic [2:0][4:0] wa, input logic [2:0][31:0] wd,
	input logic x_go, x_irq, input logic [2:0] lvl, input logic [7:0] x_vec, input logic [31:0] x_pc, input logic halted
);
import "DPI-C" function void kick_commit(input bit v, input bit last, input int pc, input bit v2, input int pc2, input int sr,
	input int we, input int wa, input bit [95:0] wd);
import "DPI-C" function void kick_exc(input int vec, input int pc);
import "DPI-C" function void kick_halt(input bit halted);
logic h = 1'b0;
always_ff @(posedge clk) begin
	if (commit || we != 0) kick_commit(commit && u.exc == 8'd0 && !u.exr, u.last, u.pc, go2, pc2, {16'd0, sr}, {29'd0, we},
	                                   {8'd0, 3'd0, wa[2], 3'd0, wa[1], 3'd0, wa[0]}, wd);
	if (x_go) kick_exc(x_irq ? 24 + {29'd0, lvl} : {24'd0, x_vec}, x_pc);
	h <= halted;
	if (h != halted) kick_halt(halted);
end
endmodule
bind ap68040_backend kick_tap040 kick_tap(.clk, .commit(wb_commit), .u(wb_u), .go2(wb1_commit), .pc2(wb_redir_pc), .sr({sr_r[15:8], 3'd0, ccr_b}),
	.we(bwe), .wa({bwa[2], bwa[1], bwa[0]}), .wd({bwd[2], bwd[1], bwd[0]}), .x_go, .x_irq(take_irq), .lvl(irq_lvl), .x_vec, .x_pc, .halted);
