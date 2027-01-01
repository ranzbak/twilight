//--------------------------------------------------------------------------//
// tg68k_rules.sv - what TG68K.vhd's wrapper relies on with the AP68080     //
// (ap080 = 1, cpu_clk_ratio = 1), checked in every clock of a simulation:  //
// bound into GHDL's Verilog of it by sim/ap080_port and sim/kick.  The     //
// core raises x_req on ANY clock edge, K, not on a clkena_r edge only.     //
//   1  q_req is first high in (K+1, K+2): a sequencer never looks at a     //
//      request in its first clock, and the fields stand still in a request //
//   2  the 16-bit adapter takes a request, and CHIP32 starts, only with    //
//      the registered decode of this address                               //
//   3  an answer comes only to a request; after the last one, or no        //
//      burst, x_req is low for a clock; a burst has 4 answers, or 16 with  //
//      m_blk                                                               //
//   4  the Turbo switches do not change under a request                    //
//   5  nothing is still done from the request before: x_done and           //
//      chipset_done are low in the first clock of a request                //
//--------------------------------------------------------------------------//
module tg68k_rules (
	input logic clk, reset, x_req, x_we, x_instr, input logic [1:0] x_size, input logic [31:0] x_addr, x_wdata, input logic [3:0] m_blk,
	input logic q_req, q_c32, a16_req, clkena_r, x_a16, x_a16_s, x_c32, x_c32_s, pc_ack, x_burst_r, x_done, chipset_done,
	input logic turbochip_d, turbokick_d, turboslow_d, fastchip_d, chip32_d, input logic [1:0] state
);
logic        req_q = 1'b0, last_q = 1'b0;
logic [71:0] f_q = '0;
logic  [4:0] sw_q = '0;
logic  [3:0] beat = '0;
wire  [71:0] f  = {m_blk, x_we, x_instr, x_size, x_addr, x_wdata & {32{x_we}}};
wire   [4:0] sw = {turbochip_d, turbokick_d, turboslow_d, fastchip_d, chip32_d};
wire         last = pc_ack && !(x_burst_r && beat != (m_blk == 0 ? 4'd3 : 4'd15));
longint      n = 0;                                      // requests seen: the check is alive
task automatic bad(input int r);
	$display("TG68K RULE %0d broken at %0t: address %h", r, $time, x_addr);
	$fatal(1);
endtask
always @(posedge clk) if (reset) begin
	req_q <= x_req; f_q <= f; sw_q <= sw; last_q <= last;
	if (pc_ack) beat <= last ? 4'd0 : beat + 4'd1;
	if (x_req && !req_q) n <= n + 1;
	if (q_req && !(x_req && req_q))                      bad(1);
	if (x_req && req_q && f != f_q)                      bad(1);
	if (clkena_r && a16_req && x_a16 != x_a16_s)         bad(2);
	if (q_c32 && x_c32 != x_c32_s)                       bad(2);
	if (pc_ack && beat != 0 && !x_burst_r)               bad(3);
	if (pc_ack && !x_req)                                bad(3);
	if (last_q && x_req)                                 bad(3);
	if (sw != sw_q && req_q)                             bad(4);
	if (x_req && !req_q && (x_done || (chipset_done && state != 2'b01))) bad(5);
end
else begin req_q <= 1'b0; last_q <= 1'b0; beat <= 4'd0; end
final $display("TG68K rules: %0d requests", n);
endmodule
bind TG68K tg68k_rules rules (.clk, .reset, .x_req, .x_we, .x_instr, .x_size, .x_addr, .x_wdata, .m_blk, .q_req, .q_c32, .a16_req, .clkena_r,
	.x_a16, .x_a16_s, .x_c32, .x_c32_s, .pc_ack, .x_burst_r, .x_done, .chipset_done, .turbochip_d, .turbokick_d, .turboslow_d,
	.fastchip_d, .chip32_d, .state);
