// tb_store_rules.sv - store_rules.sv itself: +case=<n>, 0 to 2 must end with RULES QUIET, 3 to 6 must not
module tb_store_rules;
logic clk = 0; always #4 clk = ~clk;
logic s = 0, w = 0, idle = 0; logic [27:0] sa = 0; logic [31:0] sd = 0, wa = 0; logic [15:0] be = 0; logic [127:0] wd = 0;
store_rules dut (.clk, .on(1'b1), .nreset(1'b1), .wr_idle(idle), .s_ack(s), .s_size(2'd0), .s_addr(sa), .s_data(sd), .w_ack(w), .w_be(be), .w_addr(wa), .w_data(wd));
task store(int a, int v); s <= 1; sa <= 28'(a); sd <= v; @(posedge clk); s <= 0; endtask                       // a byte
task write(int a, int v); w <= 1; wa <= a & ~15; be <= 16'd1 << (a[3:0] ^ 1); wd <= {16{8'(v)}}; @(posedge clk); w <= 0; endtask
int c;
initial begin
	void'($value$plusargs("case=%d", c)); repeat (4) @(posedge clk);
	store(5, 1); store(5, 2);
	case (c)
	0: begin write(5, 1); write(5, 2); end
	1: begin write(5, 2); write(5, 2); end                  // combined; the same once more
	2: begin write(5, 2); write(5, 3); store(5, 3); end     // the controller before the CPU's answer
	3: begin write(5, 2); write(5, 1); end                  // the old one last
	4: begin write(5, 2); write(32'h01000005, 2); end       // in another board
	5: write(5, 1);                                         // the last one is lost
	6: begin write(5, 1); idle <= 1; end                    // the fence too early
	endcase
	repeat (21000) @(posedge clk);
	$display("RULES QUIET"); $finish;
end
endmodule
