//--------------------------------------------------------------------------//
// tb_line64.sv - the critic's bench of H02 part B: the real ap040_ram_seq   //
// (GHDL's Verilog), ddr3_fastram and ddr3_sched under random traffic, with  //
// TG68K.vhd's handshake registers copied (ap080 = 1, cpu_clk_ratio = 1) and //
// a requester that keeps the core's rules (a line: 16 beats, then x_req low //
// for LGAP clocks; between other requests 1 or more).                       //
// Checked: every long word of every read, against the CPU's own stores in   //
// its private lines, and in lines that port 2 writes as well against all    //
// values the word had since the request; ports 1 and 2 by the order in      //
// which the controller took the requests; no hang; ddr3_fastram does not    //
// change a request that waits; the fly counter against the bench's own.     //
// +n=<requests> +rst=<n>: every n-th request (mean) a CPU reset in it       //
// +hard: every fourth of them the front end's and the controller's too, as  //
// minimig_virtual_top and ddr3_top (answers and writes under way are lost, //
// the DRAM keeps what it has; no calibration: sim/ddr3_hard)   +stall: p0's accept is  //
// held back at random   +dlat=<n>: read latency   +p2=<0 off|1 mixed|2 reads|//
// 3 writes>   +lines=<d>: only lines, d dirty blocks written before each    //
// +bank: port 2 and the CPU's lines all in bank 0, each in another row     //
// +minfifo=<n>: the screen's FIFO of 128 blocks must never hold fewer       //
// +p1=<0 off|1 the 1280x720x32 screen|2 always> +w2=<n> pause of p2         //
//--------------------------------------------------------------------------//
`timescale 1ns/1ps
module tb #(parameter int LINE64 = 1, POST = 1, LGAP = 3);
logic clk = 0; always #4 clk = !clk;
int n = 200000, rst_n1 = 0, dlat = 9, p2m = 1, p1m = 1, lines = -1, w2 = 3, minfifo = 0; bit hard_on, stall_on, bank;
int errors = 0; longint t = 0; always @(posedge clk) t <= t + 1;
function automatic int rnd(int k); return int'($urandom_range(k - 1)); endfunction
task automatic bad(string s); $display("ERROR %s at %0d", s, t); errors++; if (errors > 5) begin $display("LINE64 TB: FAIL"); $finish; end endtask

// ---- addresses: long word numbers [27:2].  Pools of 64-byte lines that meet in rows, banks and at both ends
function automatic logic [27:6] pool(int k);          // 0-15 private, 16-31 shared with port 2
	logic [27:6] b;
	case (k & 7)
		0: b = 22'(32'h0000000 >> 6); 1: b = 22'(32'h0000040 >> 6); 2: b = 22'(32'h0003FC0 >> 6); 3: b = 22'(32'h0004000 >> 6);
		4: b = 22'(32'h00007C0 >> 6); 5: b = 22'(32'h0800000 >> 6); 6: b = 22'(32'hFFFFF40 >> 6); default: b = 22'(32'h7FFFF40 >> 6);
	endcase
	if (k & 8)  b ^= 22'h010000;                      // the same bank, another row
	if (k & 16) b ^= 22'h2;                           // (two lines on)
	return b;
endfunction

// ---- DUT
logic nreset = 0, sysn = 0, x_req = 0, x_we = 0, x_line = 0; logic [1:0] x_size = 2; logic [27:0] x_addr = 0; logic [31:0] x_wdata = 0; logic [3:0] m_blk = 0;
logic cpu_ph = 0, clkena_r = 0, x_fresh = 0, x_ack_r = 0, x_burst_r = 0; logic [31:0] x_rdata_r = 0;
wire rd_ack, rd_burst, wpend, u_req, u_we, u_ir, u_ack, l_req, l_ack16, l_beat, rdy, init, fr_idle; wire [31:0] rd_rdata, u_wdat, u_rdat; wire [27:1] u_wadr; wire [3:0] u_bs; wire [127:0] l_rdat; wire [1:0] go;
wire q_ddr = x_req && !clkena_r && !x_fresh;
ap040_ram_seq seq (.clk, .reset(nreset), .req(q_ddr), .we(x_we), .ir(1'b0), .size(x_size), .addr(x_addr), .wdata(x_wdata), .ack(rd_ack), .wpend, .rdata(rd_rdata), .gate(1'b1), .hit(1'b0),
	.u_req, .u_we, .u_ir, .u_wadr, .u_bs, .u_wdat, .u_rdat, .u_ack(u_ack && rdy), .line(x_line), .blk(m_blk), .take(x_ack_r), .burst(rd_burst), .l_req, .l_ack(LINE64 != 0 ? l_beat : l_ack16), .l_rdat);
wire bus_release = !x_req || rd_ack;
always @(posedge clk) begin                            // TG68K.vhd 2867-2912
	cpu_ph <= !cpu_ph; clkena_r <= cpu_ph && bus_release; x_fresh <= clkena_r; x_ack_r <= 0; x_burst_r <= 0;
	if (cpu_ph && bus_release && x_req && rd_ack) begin x_ack_r <= 1; x_rdata_r <= rd_rdata; x_burst_r <= rd_burst; end
	if (LINE64 != 0) begin
		if (x_req && rd_ack && rd_burst) begin x_ack_r <= 1; x_burst_r <= 1; end
		x_rdata_r <= rd_rdata;
	end
	if (!nreset) begin cpu_ph <= !cpu_ph; end
end
logic x_req_q = 0; always @(posedge clk) begin x_req_q <= x_req && nreset; if (q_ddr && !x_req_q && nreset) bad("rule 1: the sequencer sees a request in its first clock"); end   // sim/ap080_port/tg68k_rules.sv
wire req_v, sacc, rsp_v; wire [15:0] req_wr; wire [31:0] req_a; wire [127:0] req_d, rsp_d;
int stall = 0; wire req_vs = req_v && stall == 0, req_acc = sacc && stall == 0;
always @(posedge clk) stall <= stall != 0 ? stall - 1 : stall_on && rnd(6) == 0 ? rnd(rnd(8) == 0 ? 80 : 5) : 0;
logic p1_v = 0, p2_v = 0; logic [31:0] p1_a = 0, p2_a = 0; logic [15:0] p2_wr = 0; logic [127:0] p2_d = 0; wire p1_acc, p1_ack, p2_acc, p2_ack, p2_rd; wire [127:0] rdata;
ddr3_fastram #(.SYNC(1), .RTG_WIN(4'hF), .L2(0), .POST(POST), .LINE64(LINE64)) fr (.sysclk(clk), .reset_in(sysn), .cache_rst(nreset), .cacheline_clr(1'b0), .cpu_cache_ctrl(4'd0), .ddr_ready(rdy),
	.wr_idle(fr_idle), .wr_took(), .wr_sent(), .wr_push(t[9:4] == 0), .rtg_wr(p2_v && p2_acc && p2_wr != 0), .cpu_req(u_req), .cpu_we(u_we), .cpu_ir(u_ir), .cpu_wadr(u_wadr), .cpu_bs(u_bs), .cpu_wdat(u_wdat), .cpu_rdat(u_rdat),
	.cpu_ack(u_ack), .cpu_hit(), .line_req(l_req), .line_ack(l_ack16), .line_rdat(l_rdat), .line_all(m_blk[0]), .line_go(go), .line_beat(l_beat), .clk_mem(clk), .init_done(init),
	.req_valid(req_v), .req_wr(req_wr), .req_addr(req_a), .req_wdata(req_d), .req_accept(req_acc), .resp_valid(rsp_v), .resp_rdata(rsp_d));
wire [14:0] fa; wire [2:0] fba; wire cas_n, cs_n, ras_n, we_n, wd_en, rd_en; wire [31:0] wd; wire [3:0] wm; logic [31:0] rd = 0; logic rd_valid = 0;
logic [3:0] rs = '1; logic crst = 1, crst_q = 1;       // ddr3_top's rst_sync_q and core_rst_q
always @(posedge clk or negedge sysn) if (!sysn) rs <= '1; else rs <= {rs[2:0], 1'b0};
always @(posedge clk) begin crst <= rs[2]; crst_q <= crst; end
ddr3_sched #(.DDR_MHZ(1)) sch (.clk_i(clk), .rst_i(crst), .init_done_o(init),
	.p0_valid_i(req_vs), .p0_wr_i(req_wr), .p0_addr_i(req_a), .p0_wdata_i(req_d), .p0_accept_o(sacc), .p0_ack_o(rsp_v), .p0_rdata_o(rsp_d), .p0_go_o(go),
	.p1_valid_i(p1_v), .p1_addr_i(p1_a), .p1_accept_o(p1_acc), .p1_ack_o(p1_ack),
	.p2_valid_i(p2_v), .p2_wr_i(p2_wr), .p2_addr_i(p2_a), .p2_wdata_i(p2_d), .p2_accept_o(p2_acc), .p2_ack_o(p2_ack), .p2_ack_rd_o(p2_rd), .rdata_o(rdata),
	.dfi_address_o(fa), .dfi_bank_o(fba), .dfi_cas_n_o(cas_n), .dfi_cke_o(), .dfi_cs_n_o(cs_n), .dfi_odt_o(), .dfi_ras_n_o(ras_n), .dfi_reset_n_o(),
	.dfi_we_n_o(we_n), .dfi_wrdata_o(wd), .dfi_wrdata_en_o(wd_en), .dfi_wrdata_mask_o(wm), .dfi_rddata_en_o(rd_en), .dfi_rddata_i(rd), .dfi_rddata_valid_i(rd_valid), .dfi_rddata_dnv_i(2'b00));

// ---- the DRAM (sim/ap080_port)
function automatic logic [127:0] dflt(logic [23:0] l); return {8'h3, l, 8'h2, l, 8'h1, l, 8'h0, l}; endfunction
logic [127:0] dm [int];
function automatic logic [127:0] dget(logic [23:0] l); return dm.exists(int'(l)) ? dm[int'(l)] : dflt(l); endfunction
logic [13:0] mrow [0:7]; logic [23:0] wqa [0:63]; logic [127:0] rqd [0:63]; logic [5:0] wq_w = 0, wq_r = 0, rq_w = 0, rq_r = 0; logic [1:0] wb = 0, rb = 0; logic [31:0] en_d = 0;
wire [3:0] cmd = {cs_n, ras_n, cas_n, we_n}; wire [23:0] dla = {mrow[fba], fba, fa[9:3]};
always @(posedge clk) begin
	logic [127:0] v;
	if (cmd == 4'b0011) mrow[fba] <= fa[13:0];
	if (cmd == 4'b0101) begin rqd[rq_w] <= dget(dla); rq_w <= rq_w + 1; end
	if (cmd == 4'b0100) begin wqa[wq_w] <= dla; wq_w <= wq_w + 1; end
	if (wd_en) begin
		v = dget(wqa[wq_r]); for (int k = 0; k < 4; k++) if (!wm[k]) v[32 * wb + 8 * k +: 8] = wd[8 * k +: 8];
		dm[int'(wqa[wq_r])] = v; wb <= wb + 1; if (wb == 3) wq_r <= wq_r + 1;
	end
	if (crst) begin wq_w <= 0; wq_r <= 0; rq_w <= 0; rq_r <= 0; wb <= 0; rb <= 0; en_d <= 0; rd_valid <= 0; end else begin
	en_d <= {en_d[30:0], rd_en}; rd_valid <= en_d[dlat - 1];
	if (en_d[dlat - 1]) begin rd <= rqd[rq_r][32 * rb +: 32]; rb <= rb + 1; if (rb == 3) rq_r <= rq_r + 1; end
	end
end

// ---- what memory holds in the order in which the controller took the writes; the values a line had
logic [127:0] mm [int]; typedef struct { longint until_t; logic [127:0] d; } old_t; old_t hist [int][$];
function automatic logic [127:0] mget(logic [23:0] l); return mm.exists(int'(l)) ? mm[int'(l)] : dflt(l); endfunction
function automatic void mput(logic [23:0] l, logic [15:0] be, logic [127:0] d);
	automatic logic [127:0] v = mget(l); automatic old_t o; o.until_t = t; o.d = v; hist[int'(l)].push_back(o); if (hist[int'(l)].size() > 400) void'(hist[int'(l)].pop_front());
	for (int i = 0; i < 16; i++) if (be[i]) v[8 * i +: 8] = d[8 * i +: 8];
	mm[int'(l)] = v;
endfunction
function automatic logic [31:0] lwof(logic [127:0] v, logic [1:0] w); return {v[32 * w +: 16], v[32 * w + 16 +: 16]}; endfunction
function automatic bit was(logic [27:2] a, logic [31:0] q, longint t0);   // the word had this value at some time since t0
	if (lwof(mget(a[27:4]), a[3:2]) == q) return 1;
	if (hist.exists(int'(a[27:4]))) foreach (hist[int'(a[27:4])][i]) if (hist[int'(a[27:4])][i].until_t >= t0 - 1 && lwof(hist[int'(a[27:4])][i].d, a[3:2]) == q) return 1;
	return 0;
endfunction
logic [127:0] e1 [$], e2 [$]; int fly = 0; logic hv_q = 0; logic [176:0] hf_q = 0;
int maxfly = 0, nbeat = 0;
always @(posedge clk) begin
	if (crst) begin fly = 0; e1.delete(); e2.delete(); if (rsp_v && crst_q) bad("an answer in the reset"); if (crst_q && !rs[2]) begin mm.delete(); foreach (dm[l]) mm[l] = dm[l]; end end else begin
	if (rsp_v) fly = fly - 1; if (req_v && req_acc) fly = fly + 1; if (fly < 0) bad("an answer to nobody"); if (fly > maxfly) maxfly = fly;
	if (hv_q && !(req_v && hf_q == {1'b0, req_wr, req_a, req_d})) if (sysn && !hard_q[3]) bad("a request changed while it waited");
	end
	hv_q <= req_v && !req_acc; hf_q <= {1'b0, req_wr, req_a, req_d};
	// reads and writes that go in, one a clock
	if (!crst) begin
	if (req_v && req_acc && req_wr != 0) mput(req_a[27:4], req_wr, req_d);
	if (p1_v && p1_acc) e1.push_back(mget(p1_a[27:4]));
	if (p2_v && p2_acc) if (p2_wr != 0) mput(p2_a[27:4], p2_wr, p2_d); else e2.push_back(mget(p2_a[27:4]));
	if (p1_ack) begin if (e1.size() == 0) bad("p1: an answer to nobody"); else if (rdata_h() != e1[0]) bad("p1 data"); void'(e1.pop_front()); end
	if (p2_ack && p2_rd) begin if (e2.size() == 0) bad("p2: an answer to nobody"); else if (rdata_h() != e2[0]) bad("p2 data"); void'(e2.pop_front()); end
	end
end
function automatic logic [127:0] rdata_h(); return rdata; endfunction
logic [3:0] hard_q = 0; always @(posedge clk) hard_q <= {hard_q[2:0] | {3{!sysn}}, !sysn};

// ---- port 1: the screen, 320 blocks in 2560 of 3008 clocks, 8 under way, a FIFO of 128; the longest wait, the longest way of a block
int lvl = 128, minl = 128, f1 = 0, hc = 0, w1 = 0, maxw1 = 0, maxl1 = 0, n1 = 0; longint a1 [$];
always @(posedge clk) if (crst) begin p1_v <= 0; f1 = 0; w1 <= 0; a1.delete(); lvl = 128; end else if (init && (p1m != 0 || p1_v || f1 != 0)) begin
	hc <= hc == 3007 ? 0 : hc + 1; if (p1m == 1 && hc < 2560 && hc % 8 == 7 && lvl != 0) lvl--;
	if (p1_ack) begin lvl++; f1--; n1++; if (int'(t - a1[0]) > maxl1) maxl1 = int'(t - a1[0]); void'(a1.pop_front()); end
	if (p1_v && w1 == 0) a1.push_back(t);
	if (p1_v && p1_acc) f1++;
	w1 <= p1_v && !p1_acc ? w1 + 1 : 0; if (w1 > maxw1) maxw1 = w1;
	if (p1_acc || !p1_v) begin p1_v <= p1m != 0 && f1 < 8 && (p1m == 2 || lvl + f1 < 128); p1_a <= lines >= 0 || rnd(4) != 0 ? {8'h0F, p1_a[23:0] + 24'd16} : {4'd0, pool(rnd(32)), 2'(rnd(4)), 4'd0}; end
	if (p1m == 2) lvl = 128; if (lvl < minl) minl = lvl;
end
// ---- port 2
int w2c = 0, maxw2 = 0, w2w = 0, n2 = 0;
always @(posedge clk) if (crst) begin p2_v <= 0; w2w <= 0; end else if (init && (p2m != 0 || p2_v)) begin
	w2w <= p2_v && !p2_acc ? w2w + 1 : 0; if (w2w > maxw2) maxw2 = w2w; if (p2_v && p2_acc) n2++;
	if (p2_acc || !p2_v) begin
		p2_v <= p2m != 0 && (w2 == 0 || rnd(w2) == 0); p2_wr <= p2m == 2 || (p2m == 1 && rnd(2) == 0) ? 16'd0 : lines >= 0 || rnd(2) == 0 ? 16'hFFFF : 16'(rnd(65535) + 1);
		p2_a <= bank ? 32'h02000000 + (rnd(1024) << 14) + 32'(16 * rnd(128)) : lines >= 0 ? 32'h02000000 + 32'(16 * rnd(8192)) : rnd(4) == 0 ? 32'h02000000 + 32'(16 * rnd(4096)) : {4'd0, pool(16 + rnd(16)), 2'(rnd(4)), 4'd0}; p2_d <= {$urandom(), $urandom(), $urandom(), $urandom()};
	end
	if (fr.reset == 0 && lines < 0) ;
end

// ---- the CPU
logic [31:0] sh [int]; bit know [int];                 // private long words as the CPU stored them
int nl = 0, ns = 0, nr = 0, nrst = 0, nmid = 0, nhard = 0; longint tl = 0; int maxl = 0, seen_wait = 0;
bit in_line = 0; int beat_now = 0;
bit kill = 0;                                          // a reset came
task automatic low(int g); x_req <= 0; repeat (g) @(posedge clk); endtask
task automatic access(bit we, int kind, logic [27:2] a, logic [1:0] sz, logic [1:0] b, logic [31:0] d);   // kind 0 single, 1 a line of 64, 2 of 16
	automatic longint t0; automatic int nb = kind == 0 ? 1 : kind == 1 && LINE64 != 0 ? 16 : 4, k = 0, w = 0; automatic logic [27:2] w_a;
	x_req <= 1; x_we <= we; x_line <= kind != 0; m_blk <= kind == 1 && LINE64 != 0 ? 4'hF : 4'h0; x_size <= sz; x_addr <= {a, kind != 0 ? 2'b00 : b}; x_wdata <= d; t0 = t; in_line = kind == 1; beat_now = 0;
	if (kind != 0) x_size <= 2;
	while (k < nb && !kill) begin
		@(posedge clk); w++; if (w > 6000) begin bad("the CPU hangs"); $display("LINE64 TB: FAIL"); $finish; end
		if (x_ack_r && !kill) begin
			if (x_burst_r != (kind != 0)) bad("burst flag");
			w_a = kind == 0 ? a : {a[27:6], 4'(a[5:2] + k)}; if (kind == 2 || (kind == 1 && LINE64 == 0)) w_a = {a[27:4], 2'(a[3:2] + k)};
			if (!we) chk(w_a, kind == 0 ? sz : 2'd2, b, x_rdata_r, t0, kind, k);
			k++; w = 0; nbeat++; beat_now = k;
		end
	end
	x_req <= 0; in_line = 0;
endtask
function automatic logic [31:0] part(logic [31:0] v, logic [1:0] sz, logic [1:0] b); return sz == 0 ? (v >> (8 * (3 - b))) & 32'hFF : sz == 1 ? (v >> (b[1] ? 0 : 16)) & 32'hFFFF : v; endfunction
function automatic bit wasp(logic [27:2] a, logic [1:0] sz, logic [1:0] b, logic [31:0] q, longint t0);
	if (part(lwof(mget(a[27:4]), a[3:2]), sz, b) == q) return 1;
	if (hist.exists(int'(a[27:4]))) foreach (hist[int'(a[27:4])][i]) if (hist[int'(a[27:4])][i].until_t >= t0 - 1 && part(lwof(hist[int'(a[27:4])][i].d, a[3:2]), sz, b) == q) return 1;
	return 0;
endfunction
task automatic chk(logic [27:2] a, logic [1:0] sz, logic [1:0] b, logic [31:0] q, longint t0, int kind, int k);
	if (know.exists(int'(a)) && know[int'(a)] && q != part(sh[int'(a)], sz, b)) bad($sformatf("read %h of %0d is %h, stored %h (kind %0d, beat %0d)", {a, b}, sz, q, part(sh[int'(a)], sz, b), kind, k));
	else if (!wasp(a, sz, b, q, t0)) bad($sformatf("read %h of %0d is %h, never there since the request; now %h (kind %0d, beat %0d)", {a, b}, sz, q, part(lwof(mget(a[27:4]), a[3:2]), sz, b), kind, k));
endtask
task automatic store(logic [27:2] a, bit priv, logic [1:0] sz, logic [1:0] b);
	automatic logic [31:0] d = $urandom(), v; automatic int sf = sz == 0 ? 8 * (3 - b) : sz == 1 ? (b[1] ? 0 : 16) : 0; automatic logic [31:0] m = (sz == 0 ? 32'hFF : sz == 1 ? 32'hFFFF : 32'hFFFFFFFF);
	if (!priv || !know.exists(int'(a)) || !know[int'(a)]) begin sz = 2; b = 0; sf = 0; m = '1; end
	d = d & m; if (priv) begin v = (know.exists(int'(a)) ? sh[int'(a)] : 0) & ~(m << sf) | (d << sf); know[int'(a)] = 0; end
	access(1, 0, a, sz, b, d); ns++;
	if (priv && !kill) begin sh[int'(a)] = v; know[int'(a)] = 1; end
endtask
task automatic line(logic [27:4] a);                   // the core's fill of 64 bytes
	automatic longint t0 = t;
	if (LINE64 != 0) access(0, 1, {a, 2'b00}, 2, 0, 0);
	else for (int i = 0; i < 4 && !kill; i++) begin access(0, 1, {a[27:6], 2'(a[5:4] + i), 2'b00}, 2, 0, 0); low(1); end
	if (!kill) begin nl++; tl += t - t0; if (int'(t - t0) > maxl) maxl = int'(t - t0); end
endtask
logic [27:6] la; int gap;
initial begin
	void'($value$plusargs("n=%d", n)); void'($value$plusargs("rst=%d", rst_n1)); void'($value$plusargs("dlat=%d", dlat)); void'($value$plusargs("p1=%d", p1m)); void'($value$plusargs("p2=%d", p2m)); void'($value$plusargs("lines=%d", lines)); void'($value$plusargs("w2=%d", w2)); void'($value$plusargs("minfifo=%d", minfifo));
	hard_on = $test$plusargs("hard") != 0; stall_on = $test$plusargs("stall") != 0; bank = $test$plusargs("bank") != 0;
	repeat (20) @(posedge clk); sysn <= 1; wait (rdy); repeat (5) @(posedge clk); nreset <= 1; repeat (5) @(posedge clk);
	for (int i = 0; i < n; i++) begin
		if (kill) begin
			x_req <= 0; wait (nreset); @(posedge clk); kill = 0; repeat (rnd(4) == 0 ? rnd(200) : 1 + rnd(8)) @(posedge clk);
			if (lines < 0 && rnd(2) == 0) for (int j = 0; j < 2 && !kill; j++) begin access(0, 0, {j == 0 ? la : pool(rnd(32)), 4'(rnd(16))}, 2, 0, 0); low(1 + rnd(4)); end   // in the line that the reset met, then elsewhere
		end
		gap = 1 + (rnd(3) == 0 ? rnd(20) : rnd(3));
		if (lines >= 0) begin                             // a miss with `lines` dirty blocks; every line in a row of its own
			la = 22'($urandom()); la[27:26] = 0; if (bank) la[13:11] = 0;
			for (int b = 0; b < lines && !kill; b++) for (int w = 0; w < 4 && !kill; w++) begin store({la ^ 22'h020000, 2'(b), 2'(w)}, 0, 2, 0); low(3); end
			if (!kill) line({la, 2'(rnd(4))});
			low(LGAP + 2);
			continue;
		end
		la = pool(rnd(32)); 
		case (rnd(10))
			0, 1, 2, 3: begin line({la, 2'(rnd(4))}); low(LGAP + (rnd(2) == 0 ? 0 : rnd(6))); end
			4: begin access(0, 2, {la, 2'(rnd(4)), 2'b00}, 2, 0, 0); nr++; low(LGAP + rnd(3)); end
			5, 6: begin automatic logic [1:0] sz = 2'(rnd(3)), b = sz == 0 ? 2'(rnd(4)) : sz == 1 ? {1'(rnd(2)), 1'b0} : 2'd0; access(0, 0, {la, 4'(rnd(16))}, sz, b, 0); nr++; low(gap); end
			default: begin automatic int m = 1 + rnd(6); automatic bit priv; automatic int k = rnd(32); priv = k < 16;
				for (int j = 0; j < m && !kill; j++) begin automatic logic [1:0] sz = 2'(rnd(3)), b = sz == 0 ? 2'(rnd(4)) : sz == 1 ? {1'(rnd(2)), 1'b0} : 2'd0; store({pool(k), 4'(rnd(16))}, priv, sz, b); low(gap); end end
		endcase
	end
	low(3);
	// the end: every private word from memory
	p1m = 0; p2m = 0; repeat (3000) @(posedge clk); foreach (know[a]) if (know[a] && lwof(mget(24'(a >> 2)), 2'(a)) != sh[a]) bad($sformatf("at the end %h", a << 2));
	foreach (mm[l]) if (dget(24'(l)) != mm[l]) bad($sformatf("DRAM and model at line %h", l << 4));
	if (minl < minfifo) bad($sformatf("the screen's FIFO was at %0d of 128", minl));
	$display("%0d lines, mean %0.1f, longest %0d clocks; %0d stores, %0d reads; screen: %0d blocks, longest wait %0d, longest way %0d, FIFO lowest %0d; p2: %0d, longest wait %0d; %0d CPU resets, %0d in a line, %0d hard; %0d requests under way at most",
		nl, nl == 0 ? 0.0 : 1.0 * tl / nl, maxl, ns, nr, n1, maxw1, maxl1, minl, n2, maxw2, nrst, nmid, nhard, maxfly);
	$display("LINE64 TB: %s", errors == 0 ? "PASS" : "FAIL"); $finish;
end
// ---- resets: any clock; a posted store that the sequencer still has holds it, as TG68K's rst_ack
initial begin
	wait (nreset); if (rst_n1 != 0) forever begin
		repeat (1 + rnd(2 * rst_n1)) @(posedge clk);
		if (rnd(2) == 0) begin for (int k = 0; k < 3000 && !(in_line && beat_now > rnd(16)); k++) @(posedge clk); repeat (rnd(40)) @(posedge clk); end
		while (wpend) @(posedge clk);
		kill = 1; nreset <= 0; x_req <= 0; nrst++; if (in_line) nmid++;
		if (hard_on && rnd(4) == 0) begin nhard++; repeat (rnd(12)) @(posedge clk); foreach (know[a]) know[a] = 0; sysn <= 0; repeat (4 + rnd(200)) @(posedge clk); sysn <= 1; foreach (know[a]) know[a] = 0; repeat (4) @(posedge clk); wait (rdy); end
		repeat (4 + rnd(rnd(3) == 0 ? 100 : 6)) @(posedge clk); if (LINE64 == 0) do repeat (20) @(posedge clk); while (fr.g_sync.inflight || req_v); nreset <= 1; repeat (300) @(posedge clk);
	end
end
endmodule
