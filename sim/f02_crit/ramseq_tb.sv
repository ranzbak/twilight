// Critic's bench of be3f7e52: ap040_ram_seq before and after in lock step, with fewer assumptions than the builder's proof: any address and size, lw at any
// time without a request, resets in any state (also shorter than a clock).  u_wadr at every clock after the first access;
// u_wdat in the selected lanes; rdata whenever ack is high (req or not).
// +wild=1: a request that ends or changes before its answer.  2: lw together with a request, 3: lines at any address and size: outside the port's rules, where
// the two do differ in rdata (the version before had cleared its read register).
module ramseq_tb #(parameter AW = 28);
	logic clk = 0, reset = 0; always #5 clk = !clk;
	logic req = 0, we = 0, ir = 0, gate = 0, hit = 0, u_ack = 0, line = 0, take = 0, l_ack = 0, lw = 0; logic [1:0] size = 0; logic [AW-1:0] addr = 0;
	logic [31:0] wdata = 0, u_rdat = 0; logic [3:0] blk = 0; logic [127:0] l_rdat = 0;
	typedef struct packed { logic ack, wpend, req, we, ir, burst, lreq, lw, idle; logic [3:0] bs; logic [31:0] rdata, wdat; logic [AW-1:1] wadr; } o_t;
	o_t o, n;
`define P(s) .clk, .reset, .req, .we, .ir, .size, .addr, .wdata, .gate, .hit, .u_rdat, .u_ack, .line, .blk, .take, .l_ack, .l_rdat, .lw, .ack(s.ack), .wpend(s.wpend), \
		.rdata(s.rdata), .u_req(s.req), .u_we(s.we), .u_ir(s.ir), .u_wadr(s.wadr), .u_bs(s.bs), .u_wdat(s.wdat), .burst(s.burst), .l_req(s.lreq), .u_lw(s.lw), .idle(s.idle)
	seq_old a (`P(o));
	seq_new c (`P(n));
	int bad = 0, acks = 0, two = 0, rsts = 0, beats = 0, seen = 0, N = 2000000, wild = 0; o_t m;
	always_comb begin
		m = o ^ n;
		for (int i = 0; i < 4; i++) if (!o.bs[i]) m.wdat[8*i +: 8] = 0;
		if (!o.ack || o.we) m.rdata = 0;
		if (seen == 0) m.wadr = 0;
	end
	initial begin
		void'($value$plusargs("n=%d", N)); void'($value$plusargs("wild=%d", wild)); repeat (3) @(negedge clk); reset = 1;
		for (int k = 0; k < N; k++) begin
			if ($urandom_range(299) == 0) begin #1 reset = 0; rsts++; seen = 0; if ($urandom_range(1) == 0) begin req = 0; lw = 0; end if ($urandom_range(2) == 0) #2 reset = 1; end else if ($urandom_range(1) == 0) reset = 1;
			{gate, hit} = 2'($urandom); take = o.ack && $urandom_range(1) == 0; u_rdat = $urandom; l_rdat = {$urandom, $urandom, $urandom, $urandom}; lw = 0;
			u_ack = o.req && $urandom_range(2) == 0; l_ack = o.lreq && $urandom_range(3) == 0;
			if (!req ? $urandom_range(2) != 0 : wild != 0 && $urandom_range(39) == 0) begin
				req = !req; {we, ir, size, blk, wdata} = 40'({$urandom, $urandom}); addr = AW'($urandom); if ($urandom_range(3) == 0) addr[3:1] = 7; if ($urandom_range(30) == 0) addr[AW-1:4] = '1;
				line = $urandom_range(2) == 0; if (line && wild < 3) begin addr[1:0] = 0; size = 2; end
			end else if (req && o.ack && $urandom_range(1) == 0 && !(o.burst && $urandom_range(7) != 0)) req = 0;
			if ((!req || wild > 1) && o.idle && $urandom_range(3) == 0) begin lw = 1; if (!req) begin addr = AW'($urandom); wdata = $urandom; size = 2; we = 1; end end
			@(posedge clk); #1;
			if (reset && (o.lw || !o.idle)) seen = 1;
			#1 if (m != 0 && reset) begin if (bad < 4) $display("clock %0d: %h, not %h", k, n, o); bad++; end
			if (o.ack) acks++; if (o.ack && o.burst) beats++; if (o.req && o.bs[0] == 0) two++;
			@(negedge clk);
		end
		$display("%s: %0d clocks, %0d differences; ack %0d, beats %0d, units short of four lanes %0d, resets %0d", bad != 0 || acks < N / 50 ? "FAIL" : "PASS", N, bad, acks, beats, two, rsts); $finish;
	end
endmodule
