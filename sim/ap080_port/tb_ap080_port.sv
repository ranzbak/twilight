//--------------------------------------------------------------------------//
// tb_ap080_port.sv - the AP68080 in the real TG68K.vhd (GHDL's Verilog of  //
// it), on models of what the wrapper talks to: the SDRAM unit port and the //
// 7 MHz chipset bus; the DDR3 is the real front end and scheduler with a   //
// memory behind it, and store_rules.sv watches.  Chip RAM is one           //
// memory behind both the SDRAM port and the chipset bus, so +turbo and     //
// +aga choose the way the program goes:                                    //
//   +turbo=1          SDRAM unit port                                      //
//   +turbo=0 +aga=1   chipset bus, long words in one cycle (CHIP32)        //
//   +turbo=0 +aga=0   chipset bus through the 16-bit adapter               //
// The program writes $600D to $F102 (PASS) or anything else (FAIL, its     //
// number in $F100).  +minline=<n>: at least n line reads on the DDR3.      //
// +chip8m: 8 MB of chip RAM, t_chip8m.s; what lies above 2 MB is on the     //
// chipset bus whatever +turbo says; +minhi=<n>: at least n long cycles there; //
// +maxchip=<n>: at most n chipset cycles, more if code there is not cached.  //
// +honig: t_honig.s; the unit's real registers, and custom registers with  //
// Agnus' decode (bits 8-1, a read is a write of $FFFF).                    //
// +eaga: t_eaga.s (TG68K.vhd eaga = 1), with rtl/eaga/eaga_prog.v.         //
// POST, LINE64, LINEW: ddr3_fastram's (with TG68K.vhd ddr_post, ddr_line64, ddr_linew).  //
// +minlw=<n>: at least n blocks written with LINEW.  +scan: a screen of  //
// 1280x720x32 reads the DDR3; +eng: a unit that reads and writes there at  //
// random, +engfull: reads without a pause; +maxwait=<n>: the screen's       //
// longest wait for the scheduler.  +resets=<n>: n resets of the CPU at any time, as the machine    //
// (+hard: every second one in the middle of a line that the memory holds  //
// up: the board's, the front end's too, or without POST in turn one that   //
// does not wait for the core, as ap68080_reset's after 4.6 ms)             //
// does them (ap68080_reset); then the program has to run to its end.       //
// A write to $F110 prints the clocks since the last one (t_rate.s).        //
//--------------------------------------------------------------------------//
`timescale 1ns/1ps
module tb_ap080_port #(parameter int POST = 0, parameter int LINE64 = 0, parameter int LINEW = 0);
logic clk = 0; always #4 clk = ~clk;
wire  reset;
logic sysrst = 0, nrst_in = 0; initial begin repeat (20) @(posedge clk); sysrst = 1; end
wire  memrdy, rst_req, rst_ack, wr_idle;
int turbo = 1, aga = 1, minline = 0, minhi = 0, maxchip = 0, timeout = 20000000, resets = 0;
string prog;

logic [15:0] chip [0:4194303];          // chip RAM: 1 MB, 8 MB with +chip8m
bit chip8m; initial chip8m = $test$plusargs("chip8m") != 0;
bit board; initial board = $test$plusargs("board") != 0;       // the image's memory map, ShowConfig on the board: card at $40, DDR3 boards at $48, $50, $54, $56, the SDRAM board at $57
logic [15:0] zmem [0:16383];            // some of that SDRAM board: bits 23 and 22 of the address, and the lowest 8 KB
function automatic int rnd(int n); return int'($urandom_range(n)); endfunction

// chipset bus: a round of 16 clocks, ena7RDreg in phase 6, ena7WRreg in 14, clkena_in one clock in four
logic [3:0] ph = 0; always @(posedge clk) ph <= ph + 1;
wire ena7RD = ph == 6, ena7WR = ph == 14, ena28 = ph[1:0] == 2;
logic [31:0] addr; logic [15:0] dw, dw2; logic as, uds, lds, uds2, lds2, rw;
logic dtack = 1; int dwait = 0;
wire [21:0] ca = {addr[22:20] & {3{chip8m}}, addr[19:1]};
wire        cust = addr[31:16] == 16'h00DF;
wire [15:0] dr  = as ? 16'hDEAD : cust ? (addr[8:1] == 8'h01 ? 16'hA345 : 16'hFFFF) : chip[ca];
wire [15:0] dr2 = as ? 16'hBEEF : chip[ca + 1];

logic ram_req, ram_we, ram_ir, ram_ack = 0; logic [24:0] ram_wadr; logic [3:0] ram_bs; logic [31:0] ram_wdat, ram_rdat = 0;
logic ddr_req, ddr_we, ddr_ir, ddr_ack; logic [26:0] ddr_wadr; logic [3:0] ddr_bs; logic [31:0] ddr_wdat, ddr_rdat; logic wr_pend;
logic l_req, l_ack16, l_beat; logic [127:0] l_rdat; logic [3:0] l_blk; wire [1:0] l_go; wire l_ack = LINE64 != 0 ? l_beat : l_ack16;
wire lw_req, lw_v, lw_room, lw_on;
int rw8 = 0;
logic [31:0] dbg_pc;

// the Honig unit: its registers, and a job that waits 3 clocks and runs 1000
bit honig; initial honig = $test$plusargs("honig") != 0;
logic mg_we, mg_long, mg_reg_busy, mg_busy, mg_job; logic [5:1] mg_a; logic [31:0] mg_d; logic [15:0] mg_q;
int mg_t = 0, mg_n = 0, nmir = 0, nmg = 0, mg_last = 0, mg_min = 1000, cyc = 0;
wire mg_taken = mg_job && mg_t == 0;
honig_regs regs (.x_tgl(1'b0), .x_hit(1'b0), .x_a(5'd0), .x_d(16'd0), .x_we(), .clk, .reset_n(reset), .reg_we(mg_we), .reg_long(mg_long), .reg_a(mg_a), .reg_d(mg_d), .reg_busy(mg_reg_busy), .reg_q(mg_q),
	.busy(mg_busy), .bad_addr(1'b0), .bad_clr(), .job(mg_job), .job_tex(), .job_new(), .job_cont(), .job_len(), .job_taken(mg_taken),
	.rd_a(4'd0), .rd_q(), .span_busy(mg_t != 0));
always @(posedge clk) begin
	cyc <= cyc + 1;
	if (mg_taken) mg_t <= 1000; else if (mg_t != 0) mg_t <= mg_t - 1;
	if (mg_we) begin nmg <= nmg + 1; mg_last <= cyc; if (cyc - mg_last < mg_min) mg_min <= cyc - mg_last; end
end
task honig_end();       // what t_honig.s has written
	static logic [31:0] w [16] = '{32'hAAAA0304, 32'h12131415, 32'h23242526, 32'h00550004, 32'h33334444, 32'h55556666, 32'h77777788, 32'h88880000,
		32'h0, 32'h0, 32'h0, 32'h0, 32'h0, 32'h0, 32'h0, 32'h0000BBBB};
	for (int i = 0; i < 16; i++) if (i < 7 || i == 15) begin            // (270 to 28C: MOVEM and the clock's loop)
		automatic logic [31:0] r = {regs.hi[4'(i + 4)], regs.lo[4'(i + 4)]}, m = i == 15 ? 32'h0000FFFF : i == 5 ? 32'h0000FFFF : '1;
		if ((r & m) != (w[i] & m)) complain($sformatf("register %h is %h, must be %h", 'h250 + 4 * i, r, w[i]));
	end
	if (regs.hi[11] != 16'h8888 || nmir != 8 * 2) complain($sformatf("26C is %h, %0d chipset writes", regs.hi[11], nmir));
	$display("%0d register strobes, %0d clocks between two at the least", nmg, mg_min);
endtask

// EAGA: its registers, the palette read back by the bench, the pointer's strobes
bit eaga; initial eaga = $test$plusargs("eaga") != 0;
wire eg_we, eg_hold, np_we, np_win; wire [10:6] nt_a; logic [26:0] npq [$]; wire [6:1] eg_ra; wire [15:0] eg_q, h_d; wire [1:0] eg_spr; wire [8:1] h_a;
wire [31:0] eg_addr; wire [4:0] eg_size; wire [2:0] eg_fmt; logic [7:0] eg_idx = 0; wire [7:0] eg_r, eg_g, eg_b;
int neg = 0, nspr = 0, ncol = 0; logic [1:0] spr_q = 0; logic [15:0] img [32], col [4];
eaga_prog prog_regs (.clk, .reset_n(reset), .prog_n(reset), .ena_mm(1'b0), .p_we(eg_we), .p_a(mg_a), .p_d(mg_d[15:0]), .p_ra(eg_ra), .p_hold(eg_hold), .q(eg_q), .moving(), .t_tgl(1'b0), .t_a(5'd0), .t_d(16'd0),
	.we(1'b0), .a(7'd0), .d(16'd0), .start(23'd0), .clut(1'b0), .f16(1'b0), .fmt32(1'b0), .cur(eg_size), .line(12'h123), .vt(12'd0), .va(12'd0), .width(12'd0), .stride(15'd0), .n(), .all(), .in_board(1'b1), .in_card(1'b0),
	.addr(eg_addr), .use_addr(), .size(eg_size), .fmt(eg_fmt), .modulo(), .scr(), .hold(), .ptr_we(), .ptr_y(), .ptr_d());
always @(posedge clk) begin
	spr_q <= eg_spr; if (eg_we) neg++;
	if (np_we) npq.push_back({np_win, nt_a, mg_a, mg_d[15:0]});
	if (eg_spr[1] && !spr_q[1]) begin nspr++; img[h_a[5:1]] = h_d; end
	if (eg_spr[0] && !spr_q[0]) begin ncol++; col[h_a[2:1]] = h_d; end
end
task eaga_end();        // what t_eaga.s has written, twice
	if (eg_size != 11 || eg_fmt != 5 || eg_addr != 32'h10203040) complain($sformatf("mode %0d %0d at %h", eg_size, eg_fmt, eg_addr));
	for (int i = 0; i < 256; i++) begin
		eg_idx <= 8'(i); repeat (3) @(posedge clk);
		if ({eg_r, eg_g, eg_b} != {8'(i), 8'(~i), 8'h5A}) complain($sformatf("colour %0d is %h%h%h", i, eg_r, eg_g, eg_b));
	end
	for (int i = 0; i < 32; i++) if (img[i] != 16'(16'h0100 + i)) complain($sformatf("pointer word %0d is %h", i, img[i]));
	if (nspr != 64 || ncol != 6 || col[1] != 16'h0111 || col[2] != 16'h0222 || col[3] != 16'h0333) complain($sformatf("%0d pointer words, %0d colours", nspr, ncol));
	begin static logic [26:0] w [12] = '{{11'h1C8, 16'h0102}, {11'h1C9, 16'h0304}, {11'h1CA, 16'h0102}, {11'h1CB, 16'h0304}, {11'h1D4, 16'h0102}, {11'h1D5, 16'h0304}, {11'h1D5, 16'h00A1}, {11'h1D6, 16'hB2C3},
			{11'h400, 16'h0506}, {11'h401, 16'h0708}, {11'h7FE, 16'h0506}, {11'h7FF, 16'h0708}};
		if (npq.size() != 24) complain($sformatf("%0d words for the new pointer", npq.size()));
		foreach (npq[i]) if (npq[i] != w[i % 12]) complain($sformatf("new pointer's word %0d is %h", i, npq[i])); end
	if (neg != 2 * 9 || nmir != 2 * 11) complain($sformatf("%0d words for EAGA, %0d chipset writes", neg, nmir));
endtask

TG68K dut (
	.clk, .clk_cpu(clk), .reset, .clkena_in(ena28), .IPL(3'b111), .dtack, .vpa(1'b1), .ein(1'b1),
	.data_read(dr), .data_read2(dr2), .ena7RDreg(ena7RD), .ena7WRreg(ena7WR),
	.ram_rdat, .ram_ack, .ram_hit(1'b0), .ddr_rdat, .ddr_ack, .ddr_hit(1'b0), .ddr_line_ack(l_ack), .ddr_line_rdat(l_rdat), .ddr_ready(memrdy), .ddr_wr_pend(wr_pend), .ddr_lw_req(lw_req), .ddr_lw_v(lw_v), .ddr_lw_room(lw_room), .ddr_lw_on(lw_on),
	.ziiram_active(1'b0), .ziiiram_active(board), .ziiiram2_active(board), .ziiiram3_active(1'b1), .z3ram_rtg(board), .chip8m,
	.z3ram3_base(board ? 8'h48 : 8'h50), .z3ram2_base(board ? 8'h57 : 8'h00), .z3ram3x_base(board ? 24'h565450 : 24'h5E5C58), .ziiiram3x_active(3'd7), .snoop_stb(1'b0), .snoop_addr(32'd0),
	.eth_en(1'b1), .frometh(16'd0), .ethready(1'b0), .slow_config(2'b00), .aga(aga[0]), .turbochipram(turbo[0]), .turbokick(1'b0),
	.fastchip(1'b0), .ichip_ok(1'b1), .rtg_clut_idx(eg_idx), .rtg_blt_q(16'd0), .rtg_crtc_q(16'd0), .audio_buf(1'b0), .host_ack(1'b0), .host_q(16'd0),
	.addr, .data_write(dw), .data_write2(dw2), .as, .uds, .lds, .uds2, .lds2, .rw, .vma(), .wrd(),
	.ram_req, .ram_we, .ram_ir, .ram_wadr, .ram_bs, .ram_wdat, .ddr_req, .ddr_we, .ddr_ir, .ddr_wadr, .ddr_bs, .ddr_wdat, .ddr_line_req(l_req), .ddr_line_blk(l_blk),
	.mg_we, .mg_long, .mg_a, .mg_d, .mg_reg_busy, .mg_q, .mg_busy, .nt_we(), .nt_a, .nt_busy(1'b0), .nt_q(16'd0), .nt_irq(1'b0), .mg_wr_idle(wr_idle), .mg_ext_stb(1'b0), .mg_ext_busy(1'b0), .mg_ext_addr(16'd0), .eaga_scr(1'b0), .eg_we, .eg_ra, .eg_hold, .eg_q, .eg_spr_we(eg_spr), .eg_np_we(np_we), .eg_np_win(np_win),
	.eaga_pal_tgl(1'b0), .eaga_pal(32'd0), .mg_ext_card(1'b0), .eaga_n(7'd0), .eaga_all(1'b0), .snd_req(1'b0), .snd_ln(26'd0), .snd_ok(),
	.dbg_pc, .dbg_fault_addr(), .dbg_ir(), .dbg_sr(), .dbg_exc_vec(), .dbg_flags(), .dbg_phist(), .dbg_rtg(), .sel_eth(), .cache_inhibit(), .cacheline_clr(),
	.nResetOut(), .skipFetch(), .CACR_out(), .VBR_out(), .rtg_addr(), .rtg_vbend(), .rtg_ext(), .rtg_pixelclock(), .rtg_clut(), .rtg_16bit(),
	.rtg_clut_r(eg_r), .rtg_clut_g(eg_g), .rtg_clut_b(eg_b), .rtg_spr_we(), .rtg_blt_we(), .rtg_blt_we32(), .rtg_blt_a32(), .rtg_blt_d32(), .rtg_crtc_we(),
	.audio_ena(), .audio_int(), .rst_req, .rst_ack, .host_req(), .host_addr(h_a), .host_d(h_d), .host_wr()
);

ap68080_reset #(.LIMIT(17)) rst (.clk, .ram_ok(memrdy && !hard && !cut), .nreset_in(nrst_in), .nreset(reset), .rst_req, .rst_ack, .hurry());

int   nmid = 0; bit   hard = 0, cut = 0, hard_on; initial hard_on = $test$plusargs("hard") != 0;
//                                        // the board's reset: the front end's and the scheduler's too

// ---- the DDR3: the real front end and scheduler, and a memory whose reads come 9 clocks after dfi_rddata_en (sim/kick/tb_kick.sv: g_sched)
wire         req_v, req_acc, rsp_v, init, fr_idle; wire [15:0] req_wr; wire [31:0] req_a; wire [127:0] req_d, rsp_d;
assign       wr_idle = fr_idle && !wr_pend;           // as in minimig_virtual_top.v
/* verilator lint_off PINMISSING */
ddr3_fastram #(.SYNC(1), .RTG_WIN(4'hF), .L2(0), .POST(POST), .LINE64(LINE64), .LINEW(LINEW)) fr (.sysclk(clk), .reset_in(sysrst && !hard), .cache_rst(reset), .cacheline_clr(1'b0), .cpu_cache_ctrl(4'd0), .ddr_ready(memrdy),
	.wr_idle(fr_idle), .wr_push(fence && (nw == 1 || nw == 2)), .rtg_wr(p2_v && p2_acc && p2_wr != 0), .cpu_req(ddr_req), .cpu_we(ddr_we), .cpu_ir(ddr_ir), .cpu_wadr(ddr_wadr), .cpu_bs(ddr_bs), .cpu_wdat(ddr_wdat), .cpu_rdat(ddr_rdat),
	.cpu_ack(ddr_ack), .cpu_hit(), .line_req(l_req), .line_ack(l_ack16), .line_rdat(l_rdat), .line_all(l_blk[0]), .line_go(l_go), .line_beat(l_beat), .lw_req, .lw_v, .lw_room, .lw_on, .clk_mem(clk), .init_done(init),
	.req_valid(req_v), .req_wr(req_wr), .req_addr(req_a), .req_wdata(req_d), .req_accept(req_acc), .resp_valid(rsp_v), .resp_rdata(rsp_d));
/* verilator lint_on PINMISSING */
bit   fence; int nw = 0; initial fence = $test$plusargs("fence") != 0;
bit   scan, eng, engfull; int maxwait = 0; initial begin scan = $test$plusargs("scan") != 0; eng = $test$plusargs("eng") != 0; engfull = $test$plusargs("engfull") != 0; void'($value$plusargs("maxwait=%d", maxwait)); end
logic p1_v = 0, p2_v = 0; logic [31:0] p1_a = 32'h0F000000, p2_a = 32'h00800000; logic [15:0] p2_wr = 0; wire p1_acc, p1_ack, p2_acc;
wire [14:0] fa; wire [2:0] fba; wire cas_n, cs_n, ras_n, we_n, wd_en, rd_en; wire [31:0] wd; wire [3:0] wm; logic [31:0] rd = 0; logic rd_valid = 0;
// +stall: a memory that now and then takes nothing for up to 4,000 clocks.  The real one never waits like that; but only then is a store still
// in ap040_ram_seq when the core is ready for a reset, for it goes through all its cache first
bit   stall_on; initial stall_on = $test$plusargs("stall") != 0; int stall = 0; wire req_vs = req_v && stall == 0, sch_acc; assign req_acc = sch_acc && stall == 0;
always @(posedge clk) stall <= stall != 0 ? stall - 1 : stall_on && req_v && req_acc && rnd(63) == 0 ? rnd(4095) : 0;
ddr3_sched #(.DDR_MHZ(1)) sch (.clk_i(clk), .rst_i(!sysrst || hard), .init_done_o(init),
	.p0_valid_i(req_vs), .p0_wr_i(req_wr), .p0_addr_i(req_a), .p0_wdata_i(req_d), .p0_accept_o(sch_acc), .p0_ack_o(rsp_v), .p0_rdata_o(rsp_d), .p0_go_o(l_go),
	.p1_valid_i(p1_v), .p1_addr_i(p1_a), .p1_accept_o(p1_acc), .p1_ack_o(p1_ack),
	.p2_valid_i(p2_v), .p2_wr_i(p2_wr), .p2_addr_i(p2_a), .p2_wdata_i({4{p2_a}}), .p2_accept_o(p2_acc), .p2_ack_o(), .p2_ack_rd_o(), .rdata_o(),
	.dfi_address_o(fa), .dfi_bank_o(fba), .dfi_cas_n_o(cas_n), .dfi_cke_o(), .dfi_cs_n_o(cs_n), .dfi_odt_o(), .dfi_ras_n_o(ras_n), .dfi_reset_n_o(),
	.dfi_we_n_o(we_n), .dfi_wrdata_o(wd), .dfi_wrdata_en_o(wd_en), .dfi_wrdata_mask_o(wm), .dfi_rddata_en_o(rd_en), .dfi_rddata_i(rd), .dfi_rddata_valid_i(rd_valid), .dfi_rddata_dnv_i(2'b00));
logic [127:0] dm [0:16777215]; initial for (int i = 0; i < 16777216; i++) dm[i] = '0;       // 256 MB
logic [13:0] mrow [0:7]; logic [23:0] wqa [0:63]; logic [127:0] rqd [0:63]; logic [5:0] wq_w = 0, wq_r = 0, rq_w = 0, rq_r = 0; logic [1:0] wb = 0, rb = 0; logic [8:0] en_d = 0;
wire [3:0] cmd = {cs_n, ras_n, cas_n, we_n}; wire [23:0] dla = {mrow[fba], fba, fa[9:3]};
always @(posedge clk) begin
	if (cmd == 4'b0011) mrow[fba] <= fa[13:0];
	if (cmd == 4'b0101) begin rqd[rq_w] <= dm[dla]; rq_w <= rq_w + 1; end
	if (cmd == 4'b0100) begin wqa[wq_w] <= dla; wq_w <= wq_w + 1; end
	if (wd_en) begin
		for (int k = 0; k < 4; k++) if (!wm[k]) dm[wqa[wq_r]][32 * wb + 8 * k +: 8] <= wd[8 * k +: 8];
		wb <= wb + 1; if (wb == 3) wq_r <= wq_r + 1;
	end
	en_d <= {en_d[7:0], rd_en}; rd_valid <= en_d[8];
	if (en_d[8]) begin rd <= rqd[rq_r][32 * rb +: 32]; rb <= rb + 1; if (rb == 3) rq_r <= rq_r + 1; end
	if (hard) begin en_d <= 0; rd_valid <= 0; wb <= 0; rb <= 0; wq_r <= wq_w; rq_r <= rq_w; end        // the controller forgets them too
	if (p2_acc || !p2_v) begin p2_v <= eng && init && (engfull || rnd(3) != 0); p2_wr <= !engfull && rnd(1) != 0 ? 16'hFFFF : 16'h0; p2_a <= 32'h00800000 + 32'(16 * rnd(4095)); end
end
int  w1 = 0, maxw = 0, lvl = 128, fly = 0, hc = 0, minl = 128, nmark = 0, mark0 = 0, nrd = 0, nwr = 0;
bit  lq = 0;
always @(posedge clk) begin
	lq <= l_ack; if (l_ack && !lq) nline++;
	if (req_v && req_acc) begin if (req_wr == 0) nrd++; else nwr++; end
	if (init && scan) begin
		hc <= hc == 3007 ? 0 : hc + 1;
		if (hc < 2560 && hc % 8 == 7 && lvl != 0) lvl = lvl - 1;
		if (p1_ack) begin lvl = lvl + 1; fly = fly - 1; end
		if (p1_v && p1_acc) begin fly = fly + 1; p1_a <= {8'h0F, p1_a[23:0] + 24'd16}; end
		w1 <= p1_v && !p1_acc ? w1 + 1 : 0; if (w1 > maxw) maxw = w1; if (maxwait != 0 && w1 > maxwait) begin $display("ERROR the screen waits for more than %0d clocks", maxwait); $finish; end
		p1_v <= fly < 8 && lvl + fly < 128; if (lvl < minl) minl = lvl;
	end
end
final if (scan) $display("the screen's FIFO: lowest %0d of 128, longest wait %0d clocks", minl, maxw);
store_rules stores (.clk, .on(memrdy && !hard), .nreset(reset), .wr_idle, .s_ack((dut.x_req && dut.x_ack_r && dut.x_we && dut.x_ddr) || dut.m_wv), .s_size(dut.m_wv ? 2'd2 : dut.x_size), .s_addr(dut.ddraddr), .s_data(dut.x_wdata),
	.w_ack(req_v && req_acc && req_wr != 0), .w_be(req_wr), .w_addr(req_a), .w_data(req_d));
// Natty's wait for the stores before its question (natty_mem.v, NATTY_COH), asked again and again: a clock with took, then one with sent.  +nopend: took
// does not know of the store in ap040_ram_seq.  +fence: with wr_push, as Natty and the blitter ask; +maxfence=<n>: none waits longer
bit   nopend; initial nopend = $test$plusargs("nopend") != 0;
// (gone: that store has left since the question came, in any clock, as nt_gone and blt_past[0] in minimig_virtual_top.v)
logic gone = 0; always @(posedge clk) gone <= nw == 1 && (gone || !wr_pend);
wire  took = fr.wr_took && (gone || nopend), sent = fr.wr_sent;
int   nwaits = 0, nwc = 0, nwmax = 0, maxfence = 0; longint nt = 0; initial void'($value$plusargs("maxfence=%d", maxfence));
always @(posedge clk) begin nwc <= nw == 1 || nw == 2 ? nwc + 1 : 0; if (nwc > nwmax) nwmax <= nwc; if (maxfence != 0 && nwc == maxfence) complain($sformatf("a fence waits for more than %0d clocks", maxfence)); case (nw)
	0: if (reset && rnd(7) == 0) begin nw <= 1; nt <= stores.t; end
	1: if (took) nw <= 2;
	2: if (sent) nw <= 3;
	3: begin foreach (stores.at[i]) if (stores.at[i] < nt) stores.bad("Natty reads before a store is written", i); nw <= 0; nwaits++; end
endcase end
final if (fence) $display("%0d fences, the longest %0d clocks", nwaits, nwmax);
int  nheld = 0; bit held_q = 0;                   // resets that the store in the sequencer held up: 0 would mean that nothing tests that
always @(posedge clk) begin held_q <= dut.g_ap040_g_080_cpu.rst_ack && wr_pend; if (dut.g_ap040_g_080_cpu.rst_ack && wr_pend && !held_q) nheld++; end
final if (resets != 0) $display("%0d of %0d resets held up", nheld, resets);

// LINEW: what the parts rely on.  A long word comes only for room, into a block that is not complete, and while no store or read of the CPU is on its way
int nlw = 0, nref = 0, nwt = 0, minlw = 0; initial void'($value$plusargs("minlw=%d", minlw));
always @(posedge clk) if (reset) begin
	if (lw_room) nlw++;
	if (dut.lw_no) nref++;
	if (dut.m_wv && (ddr_req || wr_pend || dut.x_req)) complain("a line write beside a request");
	if (lw_v && !lw_on) complain("a long word of a line without room");
	if (fr.lw_word && (fr.lw_full || (fr.wc_v && fr.wc_la != fr.writebufferAddr[27:4]))) complain("a long word of a line into a block that is not gone");
	if (lw_v && fr.writebuffer_req) complain("a long word of a line over a store that waits");
	if (lw_on && fr.writebuffer_req) nwt++;
end
final if (LINEW != 0) $display("%0d blocks written with their line, %0d lines refused, %0d clocks with a store waiting behind one", nlw, nref, nwt);

int result = 0, nline = 0, nram = 0, nchip = 0, nc32 = 0, nhi = 0, errors = 0;
function automatic void wrote(logic [21:0] a, logic [15:0] d);    // a word of chip RAM was written
	if (a == 22'(32'hF102 >> 1)) result = d == 16'h600D ? 1 : 2;
	if (a == 22'(32'hF110 >> 1)) begin $display("mark %0d: %0d clocks, %0d reads %0d writes at the DDR3", nmark, cyc - mark0, nrd, nwr); nmark++; mark0 = cyc; nrd = 0; nwr = 0; end
	if (a == 22'(32'hF100 >> 1)) $display("test %0d failed (pc %h)", d, dbg_pc);
endfunction
function automatic logic [15:0] mix(logic [15:0] o, logic [15:0] d, logic hi, logic lo); return {hi ? d[15:8] : o[15:8], lo ? d[7:0] : o[7:0]}; endfunction
function automatic void complain(string s); if (errors++ < 5) $display("ERROR %s at %0t", s, $time); endfunction

// chipset bus slave: dtack after 0 to 3 rounds, in phase 8, until AS goes up
always @(posedge clk) begin
	if (as) begin dtack <= 1; dwait <= rnd(3); end
	else if (ph == 8 && dtack) begin
		if (dwait != 0) dwait <= dwait - 1;
		else begin
			dtack <= 0; nchip++;
			if (addr[31:21] == 0 ? 1'b0 : !uds2 || !lds2) nhi++;
			if (!uds2 || !lds2) nc32++;
			if (honig && cust) begin
				if (addr inside {[32'hDFF250:32'hDFF28F], [32'hDFF3EA:32'hDFF3EB], [32'hDFF3FC:32'hDFF3FD]}) complain($sformatf("chipset cycle at %h", addr));
				if (addr[8:1] != 8'h01 && addr != 32'hDFF000 && !rw) begin nmir++; if (trace) $display("chipset write %h %h", addr, dw); end
			end
			else if (eaga && cust) begin
				if (addr[15:12] == 4'hD && !addr[11] || addr[15:0] inside {[16'hE1C0:16'hE1FF], [16'hF204:16'hF207], [16'hF388:16'hF38B], [16'hF390:16'hF397],
					[16'hF3A2:16'hF3AD], [16'hF800:16'hF83F]} && (rw || addr[15:12] == 4'hF)) complain($sformatf("chipset cycle at %h", addr));
				if (!rw) begin nmir++; if (trace) $display("chipset write %h %h", addr, dw); end
			end
			else if (addr[31:20] != 0 && !(chip8m && addr[31:23] == 0)) complain("chipset cycle outside chip RAM");
			if (!rw && !cust) begin
				chip[ca] = mix(chip[ca], dw, !uds, !lds); wrote(ca, chip[ca]);
				if (!uds2 || !lds2) chip[ca + 1] = mix(chip[ca + 1], dw2, !uds2, !lds2);
				if (!uds2 || !lds2) wrote(ca + 1, chip[ca + 1]);
			end
		end
	end
end
// unit ports: the answer 2 to 9 clocks after the request, a level until the request drops
wire [21:0] ra = 22'(ram_wadr[19:0]);
wire        zs = board && ram_wadr[23];
wire [13:0] za = {ram_wadr[22:21], ram_wadr[11:0]};
always @(posedge clk) begin
	if (!ram_req) begin ram_ack <= 0; rw8 <= 1 + rnd(7); ram_rdat <= 32'hDEADDEAD; end
	else if (rw8 != 0) rw8 <= rw8 - 1;
	else if (!ram_ack) begin
		ram_ack <= 1; nram++;
		if (!zs && ram_wadr[24:20] != 0 || !zs && (ram_wadr[19] && !chip8m)) complain("SDRAM request outside chip RAM");
		if (ram_we && zs) begin
			zmem[za] = mix(zmem[za], ram_wdat[31:16], ram_bs[3], ram_bs[2]);
			zmem[za + 1] = mix(zmem[za + 1], ram_wdat[15:0], ram_bs[1], ram_bs[0]);
		end else if (ram_we) begin
			chip[ra] = mix(chip[ra], ram_wdat[31:16], ram_bs[3], ram_bs[2]);
			chip[ra + 1] = mix(chip[ra + 1], ram_wdat[15:0], ram_bs[1], ram_bs[0]);
			if (ram_bs[3:2] != 0) wrote(ra, chip[ra]);
			if (ram_bs[1:0] != 0) wrote(ra + 1, chip[ra + 1]);
		end
		ram_rdat <= zs ? {zmem[za], zmem[za + 1]} : {chip[ra], chip[ra + 1]};
	end
end

// What the image's timing exceptions rest on: `addr` moves only on the clock after ena7WRreg (cpu_r1.xdc), and the
// fields of a unit request stand still until its answer.  +trace: every request of the core with its answer.
bit monrd; initial monrd = $test$plusargs("monrd") != 0;   // the wrong strobe: the check must complain
logic [31:0] addr_q; logic ena7WR_q, rq_q, dq_q; logic [61:0] rf_q; logic [63:0] df_q;
always @(posedge clk) begin
	addr_q <= addr; ena7WR_q <= monrd ? ena7RD : ena7WR;
	rq_q <= ram_req && !ram_ack; rf_q <= {ram_we, ram_wadr, ram_bs, ram_wdat};
	dq_q <= ddr_req && !ddr_ack; df_q <= {ddr_we, ddr_wadr, ddr_bs, ddr_wdat};
	if (reset && addr !== addr_q && !ena7WR_q) complain("addr moved without ena7WRreg");
	if (rq_q && ram_req && rf_q !== {ram_we, ram_wadr, ram_bs, ram_wdat}) complain("SDRAM request moved");
	if (dq_q && ddr_req && df_q !== {ddr_we, ddr_wadr, ddr_bs, ddr_wdat}) complain("DDR3 request moved");
end

`define CPU dut.g_ap040_g_080_cpu
bit trace; initial trace = $test$plusargs("trace") != 0;
always @(posedge clk) if (trace && `CPU.mem_ack)
	$display("%0t %s%s%s size %0d fc %0d %h read %h write %h pc %h", $time, `CPU.mem_write ? "W" : "R", `CPU.mem_line ? "L" : " ", `CPU.mem_burst ? "b" : " ",
		`CPU.mem_size, `CPU.mem_fc, `CPU.mem_addr, `CPU.mem_rdata, `CPU.mem_wdata, dbg_pc);

initial begin
	void'($value$plusargs("turbo=%d", turbo)); void'($value$plusargs("aga=%d", aga));
	void'($value$plusargs("minline=%d", minline)); void'($value$plusargs("minhi=%d", minhi)); void'($value$plusargs("maxchip=%d", maxchip)); void'($value$plusargs("timeout=%d", timeout));
	if (!$value$plusargs("prog=%s", prog)) $fatal(1, "+prog=<hex>");
	for (int i = 0; i < 4194304; i++) chip[i] = 0;
	$readmemh(prog, chip);
	void'($value$plusargs("resets=%d", resets));
	wait (memrdy); nrst_in <= 1;
	for (int i = 0; i < resets; i++) begin
		repeat (500 + rnd(20000)) @(posedge clk);
		nrst_in <= 0; for (int k = 0; k < 100000 && reset; k++) @(posedge clk);
		if (reset) complain("no reset");
		if (hard_on && i % 2 != 0) begin nrst_in <= 1; wait (reset); repeat (500 + rnd(20000)) @(posedge clk);
			for (int k = 0; k < 200000 && LINE64 != 0 && !(stall > 3000 && fr.g_sync.fly > 1); k++) @(posedge clk);
			if (stall > 3000 && fr.g_sync.fly > 1) nmid++;
			nrst_in <= 0; if (POST == 0 && i % 4 == 3) cut <= 1; else hard <= 1; repeat (20) @(posedge clk); hard <= 0; cut <= 0; wait (!reset); end
		repeat (rnd(100)) @(posedge clk);
		result = 0; nrst_in <= 1;
	end
	while (result == 0 && timeout > 0) begin @(posedge clk); timeout--; end
	$display("%0d SDRAM units, %0d chipset cycles (%0d long), %0d DDR3 lines, pc %h", nram, nchip, nc32, nline, dbg_pc);
	if (hard_on) $display("%0d resets in the middle of a line", nmid);
	if (chip8m) $display("%0d long chipset cycles above 2 MB", nhi);
	if (nhi < minhi) complain("too few long cycles above 2 MB");
	if (maxchip != 0 && nchip > maxchip) complain("too many chipset cycles: the code is not cached");
	if (honig) honig_end();
	if (eaga) eaga_end();
	if (timeout == 0) $display("time limit");
	if (nline < minline) $display("ERROR only %0d DDR3 line reads", nline);
	if (nlw < minlw) $display("ERROR only %0d blocks written with their line", nlw);
	if (result == 1 && errors == 0 && nline >= minline && nlw >= minlw) $display("AP080 PORT: PASS"); else $display("AP080 PORT: FAIL");
	$finish;
end
endmodule
