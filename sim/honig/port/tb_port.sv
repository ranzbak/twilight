// tb_port: honig_port (TG68K.vhd, GHDL's Verilog of it) in front of the real honig_regs.  Random accesses of the CPU's
// port, all sizes and alignments, in and around $DFF250-$DFF28F, $DFF3EA, $DFF3FC and at their mirrors.  What must
// reach the unit is worked out here from the bytes of the access: the words the chipset would have seen, a byte in both halves.
// NATTY=1: with the audio unit's registers too ($DFF400-$DFF4FF, $DFF202, $DFF21C-F, $DFF294-F; doc/natty.md); the unit is a few lines here.
`timescale 1ns/1ps
`ifndef NATTY
`define NATTY 0
`endif
module tb_port;
logic clk = 0; always #4 clk = ~clk;
logic reset = 0, req = 0, we = 0, wr_idle = 1, reg_we, reg_long, reg_busy, sel, done, rd_stb, job, job_taken = 0, run = 0;
logic [1:0] size = 0; logic [31:0] addr = 0, wdata = 0, rdata, reg_d, rd_q; logic [5:1] reg_a; logic [15:0] reg_q;
wire sel_ak, eg_we, eg_hold, np_we, np_win; wire [6:1] eg_ra; logic [15:0] eg_q = 0;      // (eaga = 0: not used)
wire busy, nt_we; logic nt_busy = 0; logic [10:6] nt_a; wire [15:0] nt_q = 16'h1357 * {6'd0, nt_a, reg_a};
honig_port dut (.*);
honig_regs regs (.clk, .reset_n(reset), .reg_we, .reg_long, .reg_a, .reg_d, .reg_busy, .reg_q, .busy, .bad_addr(1'b1), .bad_clr(),
	.job, .job_tex(), .job_new(), .job_cont(), .job_len(), .job_taken, .rd_a(4'd0), .rd_q, .span_busy(run));

int errors = 0, nacc = 0, nin = 0, nstart = 0, worst = 0, best = 1000;
task bad(string s); if (errors++ < 8) $display("ERROR %s: %s size %0d %h data %h at %0t", s, we ? "write" : "read", size, addr, wdata, $time); endtask
function int rnd(int n); return int'($urandom_range(n)); endfunction

// the unit: a job is taken after a while, then runs for a while
int t_job = 0, t_run = 0;
always @(posedge clk) begin
	job_taken <= 0;
	if (!job || job_taken) t_job <= rnd(30); else if (t_job != 0) t_job <= t_job - 1; else if (!run && !job_taken) begin job_taken <= 1; run <= 1; t_run <= rnd(60); end
	if (run && t_run != 0) t_run <= t_run - 1; else if (run && !job_taken) run <= 0;
end
// wr_idle: low for a while now and then
int t_wr = 0;
always @(posedge clk) if (t_wr != 0) t_wr <= t_wr - 1; else begin wr_idle <= !wr_idle || rnd(3) != 0; t_wr <= rnd(40); end

// the strobes, as words
typedef struct packed { logic [10:1] a; logic [15:0] d; } word_t;
word_t exp[$];
logic busy_q = 0, idle_q = 1, nt_busy_q = 0; int nnt = 0;
task got(logic [10:1] a, logic [15:0] d);
	if (exp.size() == 0) bad("a write too many");
	else begin word_t e; e = exp.pop_front(); if (e != {a, d}) bad($sformatf("register %h <= %h, must be %h <= %h", {a, 1'b0}, d, {e.a, 1'b0}, e.d)); end
endtask
task words(logic [10:6] h);
	if (reg_long) begin got({h, reg_a}, reg_d[31:16]); got({h, reg_a | 5'd1}, reg_d[15:0]); end else got({h, reg_a}, reg_d[15:0]);
endtask
always @(posedge clk) begin
	busy_q <= reg_busy; idle_q <= wr_idle; nt_busy_q <= nt_busy;
	nt_busy <= nt_we || (nt_busy && rnd(9) != 0);
	if (nt_we) begin
		nnt++; words(nt_a);
		if (nt_busy && nt_busy_q) bad("strobe while the audio unit is busy");
		if (reg_long && (reg_a[1] || !nt_a[10])) bad("long to a word register");
		if (!idle_q) bad("an audio register is written before the CPU's writes are in memory");
	end
	if (reg_we) begin
		if (reg_busy && busy_q) bad("strobe while the unit is busy");
		if (reg_long && reg_a[1]) bad("long at bit 1 = 1");
		words(reg_a[5:4] == 0 ? 5'h0A : 5'h09);
		if (reg_a[5:2] == 4'h7 && (reg_long || reg_a[1])) begin nstart++; if (!idle_q) bad("job started before the CPU's writes are in memory"); end
	end
end

function automatic bit in_regs(logic [31:0] a); return a >= 32'hDFF250 && a <= 32'hDFF28F; endfunction
function automatic bit nt_wr(logic [31:0] a); return `NATTY && ((a >= 32'hDFF400 && a <= 32'hDFF4FF) || (a >= 32'hDFF290 && a <= 32'hDFF29F)); endfunction
function automatic bit nt_rd(logic [31:0] a); return `NATTY && (a[31:1] == 32'hDFF202 >> 1 || a[31:2] == 32'hDFF21C >> 2); endfunction
function automatic bit ours(logic [31:0] a); return in_regs(a) || a[31:1] == 32'hDFF3EA >> 1 || a[31:1] == 32'hDFF3FC >> 1; endfunction
task access;
	automatic int n = size == 0 ? 1 : size == 1 ? 2 : 4, t = 0;
	automatic logic [31:0] sh = wdata << (32 - 8 * n), a = addr, q = 0, m = 0;      // m: the bits to compare (all but the status' busy)
	automatic bit hit = 0;
	for (int i = 0; i < n; i++) hit |= ours(addr + i) || nt_rd(addr + i);
	if (`NATTY && a >= 32'hDFF200 && a <= 32'hDFF21B) begin hit = 0; for (int i = 0; i < n; i++) hit |= addr + i == 32'hDFF202 || addr + i == 32'hDFF203; end
	hit |= nt_wr(a) && !(a >= 32'hDFF290 && a <= 32'hDFF293);
	for (int left = n; left > 0; ) begin
		automatic int k = !a[0] && left >= 2 ? 2 : 1;
		automatic logic [15:0] r = a[31:1] == 32'hDFF264 >> 1 ? 16'h0002 : a[31:1] == 32'hDFF3EA >> 1 ? 16'd12847 : a[31:1] == 32'hDFF3FC >> 1 ? 16'h0510 : nt_rd(a) ? 16'h1357 * {6'd0, a[10:1]} : 16'd0;
		if (we && (in_regs(a) || nt_wr(a) || (`NATTY && a[31:8] == 24'h00DFF5))) exp.push_back({a[10:1], k == 2 ? sh[31:16] : {2{sh[31:24]}}});
		q = k == 2 ? {q[15:0], r} : {q[23:0], a[0] ? r[7:0] : r[15:8]};
		m = k == 2 ? {m[15:0], a[31:1] == 32'hDFF264 >> 1 ? 16'hFFFE : 16'hFFFF} : {m[23:0], a == 32'hDFF265 ? 8'hFE : 8'hFF};
		sh <<= 8 * k; a += k; left -= k;
	end
	req <= 1; nacc++;
	@(negedge clk);
	if (sel != hit) bad(hit ? "not taken" : "taken");
	if (!hit) begin repeat (6) begin @(negedge clk); if (done || reg_we) bad("answered"); end exp.delete(); end
	else begin
		nin++;
		while (!done && t < 400) begin @(negedge clk); t++; end
		if (!done) bad("no answer");
		if (t < best) best = t;
		if (t > worst) worst = t;
		repeat (rnd(1)) @(negedge clk);
		if (!done) bad("the answer went away");
		// the answer goes to the core through a register: rdata a clock after rd_stb is Akiko's
		if (!we && (rq & m) != (q & m)) bad($sformatf("read %h, must be %h", rq, q));
	end
	@(posedge clk); req <= 0; @(posedge clk);          // low for one clock at least
	if (rnd(1)) repeat (rnd(20)) @(posedge clk);
endtask
logic [31:0] rq = 0; always @(posedge clk) if (rd_stb) rq <= rdata;
always @(posedge clk) if (reset && !req && exp.size() != 0 && !reg_we && !nt_we) begin bad($sformatf("%0d words lost", exp.size())); exp.delete(); end

initial begin
	repeat (4) @(posedge clk); reset <= 1; @(posedge clk);
	for (int i = 0; i < 60000 && errors < 8; i++) begin
		automatic int k = rnd(19);
		we <= rnd(3) != 0; size <= 2'(rnd(2)); wdata <= $urandom;
		addr <= k < 12 ? 32'hDFF24C + rnd(72) : k < 14 ? 32'hDFF25A + rnd(6) : k == 14 ? 32'hDFF3E6 + rnd(6) : k == 15 ? 32'hDFF3F8 + rnd(7) :
			k == 16 ? 32'hDFF000 + rnd(4095) :
			`NATTY && k == 17 ? 32'hDFF3FC + rnd(263) : `NATTY && k == 18 ? 32'hDFF28C + rnd(23) : `NATTY && k == 19 ? 32'hDFF200 + rnd(33) :
			(32'hDFF250 + rnd(63)) ^ (32'd1 << (6 + rnd(25)));          // a mirror: one address bit wrong
		@(posedge clk); access();
	end
	repeat (4) @(posedge clk);
	$display("%0d accesses, %0d for the unit, %0d jobs, %0d to %0d clocks to done", nacc, nin, nstart, best, worst);
	if (errors == 0 && nstart > 500 && nin > 10000 && (!`NATTY || nnt > 2000)) $display("HONIG PORT: PASS"); else $display("HONIG PORT: FAIL");
	$finish;
end
endmodule
