// The AP68080's commit port (doc/INTERFACES.md section 3 of the core), for kick.cpp: the same calls as tap040.sv.
module kick_tap080 import ap68080_pkg::*; (input logic clk, input commit_t [1:0] cmt, input logic halted);
import "DPI-C" function void kick_commit(input bit v, input bit last, input int pc, input bit v2, input int pc2, input int sr,
	input int we, input int wa, input bit [95:0] wd);
import "DPI-C" function void kick_exc(input int vec, input int pc);
import "DPI-C" function void kick_halt(input bit halted);
logic h = 1'b0;
always_ff @(posedge clk) begin
	for (int i = 0; i < 2; i++) if (cmt[i].valid) begin
		if (cmt[i].exc) begin     // one commit for each store of its frame: count the last
			if (cmt[i].last) kick_exc({24'd0, cmt[i].vec}, cmt[i].pc);
		end else kick_commit(1'b1, cmt[i].last, cmt[i].pc, 1'b0, 0, {16'd0, cmt[i].sr},
		                 {30'd0, cmt[i].upd_we && !cmt[i].upd_reg[5], cmt[i].reg_we && !cmt[i].rnum[5]},
		                 {16'd0, 2'd0, cmt[i].upd_reg, 2'd0, cmt[i].rnum}, {32'd0, cmt[i].upd_val, cmt[i].val[31:0]});
	end
	h <= halted;
	if (h != halted) kick_halt(halted);
end
endmodule
bind ap68080 kick_tap080 kick_tap(.clk, .cmt, .halted(debug_halted));
