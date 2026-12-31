//--------------------------------------------------------------------------//
// pic.sv - gives every super hires dot that Denise puts out, before the    //
// scaler, to pic.cpp: line, place in the line, {blank, red, green, blue}.  //
// The line changes where Denise's own counter starts again.                //
// With +define+KICK it is bound into minimig (sim/kick's whole machine):   //
// +pic=<file> +picfrom=<n> +picto=<n>, frames counted from the reset.      //
//--------------------------------------------------------------------------//
module pic(input logic clk, clk7_en, strhor, blank, input logic [8:0] hpos, input logic [10:0] vpos, input logic [23:0] rgb);
import "DPI-C" function void pic_dot(input int line, input int x, input int dot);
logic [10:0] line = 11'd2047;
logic  [1:0] sub = 0;
always_ff @(posedge clk) begin
	sub <= clk7_en ? 2'd0 : sub + 2'd1;
	if (clk7_en && strhor) line <= vpos;
	pic_dot({21'd0, line}, {21'd0, hpos, sub}, {7'd0, blank, rgb});
end
`ifdef KICK
import "DPI-C" function void pic_open(input string name, input int from, input int to);
string n; int from = 1, to = 1;
initial if ($value$plusargs("pic=%s", n)) begin
	void'($value$plusargs("picfrom=%d", from)); void'($value$plusargs("picto=%d", to));
	pic_open(n, from, to);
end
`endif
endmodule
`ifdef KICK
bind minimig pic pic_i(.clk(clk), .clk7_en(clk7_en), .strhor(strhor_denise), .blank(blank), .hpos(DENISE1.hpos), .vpos(AGNUS1.vpos), .rgb({red_i, green_i, blue_i}));
`endif
