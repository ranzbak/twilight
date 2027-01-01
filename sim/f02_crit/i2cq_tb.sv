// Critic's check of 90333278: the queue of rtl/host/i2c_master_mmio.sv against a list.  Random commands at random times, often into a full queue and with
// recoveries among them, from a bus that is sometimes stuck (SDA or SCL held) or used by somebody else.  Every command the module begins and every one it ends
// must be the head of the list: nothing lost that was accepted, nothing done that was dropped, no command changed while it is being done.
`timescale 1ns/1ps
module i2cq_tb;
logic clk = 0, rst = 1; always #17.5 clk = ~clk;
logic [15:0] d = 0, q; logic [31:2] addr = 0; logic sel = 0, req = 0, wr = 0, irq;
logic scl_o, scl_t, sda_o, sda_t, hc = 0, hd = 0;
wire scl = scl_t & ~hc, sda = sda_t & ~hd;
i2c_master_mmio dut(.clk, .rst, .d, .q, .interrupt(irq), .addr, .i2c_select(sel), .interrupt_select(1'b0), .req, .wr,
	.scl_i(scl), .scl_o, .scl_t, .sda_i(sda), .sda_o, .sda_t, .ext_int(1'b0));
logic [11:0] l[$]; int n_done = 0, n_drop = 0, n_flush = 0, n_late = 0, n_cut = 0, bad = 0, ops = 20000, seed = 1, both = 0;
// before each clock: what the module is about to do with its queue
wire ends = !dut.any && dut.act, begins = !dut.any && !dut.act && !dut.empty;
always @(posedge clk) if (!rst) begin
	automatic bit st = sel && req && wr && !dut.req_d, fl = d[11:8] == 4'hf, was_full = l.size() == 7;
	if (l.size() != int'(3'(dut.wp - dut.rp)) || dut.full != (l.size() == 7) || dut.empty != (l.size() == 0)) begin bad++; if (bad < 6) $display("BAD fill %0d, %0d expected, %0t", 3'(dut.wp - dut.rp), l.size(), $time); end
	if (!dut.empty && l.size() > 0 && dut.fifo[dut.rp] !== l[0]) begin bad++; if (bad < 6) $display("BAD head %h, %h expected, %0t", dut.fifo[dut.rp], l[0], $time); end
	if (st && ends) both++;
	if (st && fl) begin n_flush++; if (l.size() > 1) n_cut++; while (l.size() > 1) void'(l.pop_back()); l.push_back(d[11:0]); end      // (the head stays, begun or not)
	else if (st && !was_full) l.push_back(d[11:0]);
	else if (st) n_drop++;
	if (ends) begin n_done++; void'(l.pop_front()); end
end
task put(input logic [11:0] c); @(negedge clk); sel = 1; req = 1; wr = 1; d = {4'h0, c}; @(negedge clk); if ($urandom % 3 == 0) @(negedge clk); sel = 0; req = 0; wr = 0; endtask
logic [3:0] cs[0:9] = '{1, 2, 2, 2, 5, 5, 4'hb, 4'hc, 4'hf, 7};
initial begin
	void'($value$plusargs("s=%d", seed)); void'($value$plusargs("ops=%d", ops)); void'($urandom(seed));
	repeat (4) @(negedge clk); rst = 0; put(12'hc01);
	for (int i = 0; i < ops; i++) begin automatic logic [3:0] c = cs[$urandom % 10];
		put({c, c == 4'hc ? 8'($urandom % 3) : 8'($urandom)});
		case ($urandom % 8) 0: repeat ($urandom % 900) @(negedge clk); 1, 2: repeat ($urandom % 90) @(negedge clk); default: repeat ($urandom % 3) @(negedge clk); endcase
		if ($urandom % 50 == 0) hd = $urandom; if ($urandom % 50 == 0) hc = $urandom;
	end
	hc = 0; hd = 0; put(12'hf00); repeat (40000) @(negedge clk);
	if (l.size() != 0) bad++;
	$display("%s seed %0d: %0d written, %0d done, %0d dropped (full), %0d recoveries, %0d of them over waiting commands, %0d writes in the clock a command ends; %0d errors",
		bad == 0 && n_drop > 50 && n_cut > 50 ? "PASS" : "FAIL", seed, ops + 2, n_done, n_drop, n_flush, n_cut, both, bad);
	$finish;
end
endmodule
