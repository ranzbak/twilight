//--------------------------------------------------------------------------//
// tb_ap080_port.sv - the AP68080 in the real TG68K.vhd (GHDL's Verilog of  //
// it), on models of what the wrapper talks to: the SDRAM unit port, the    //
// DDR3 unit and line ports, and the 7 MHz chipset bus.  Chip RAM is one    //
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
//--------------------------------------------------------------------------//
`timescale 1ns/1ps
module tb_ap080_port;
logic clk = 0; always #4 clk = ~clk;
logic reset = 0;
int turbo = 1, aga = 1, minline = 0, minhi = 0, maxchip = 0, timeout = 20000000, seed = 1;
string prog;

logic [15:0] chip [0:4194303];          // chip RAM: 1 MB, 8 MB with +chip8m
bit chip8m; initial chip8m = $test$plusargs("chip8m") != 0;
logic [15:0] ddr  [0:524287];           // 1 MB of the DDR3 board (repeats)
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
logic ddr_req, ddr_we, ddr_ir, ddr_ack = 0; logic [26:0] ddr_wadr; logic [3:0] ddr_bs; logic [31:0] ddr_wdat, ddr_rdat = 0;
logic l_req, l_ack = 0; logic [127:0] l_rdat = 0;
int rw8 = 0, dw8 = 0, lw8 = 0;
logic [31:0] dbg_pc;

// the Honig unit: its registers, and a job that waits 3 clocks and runs 1000
bit honig; initial honig = $test$plusargs("honig") != 0;
logic mg_we, mg_long, mg_reg_busy, mg_busy, mg_job; logic [5:1] mg_a; logic [31:0] mg_d; logic [15:0] mg_q;
int mg_t = 0, mg_n = 0, nmir = 0, nmg = 0, mg_last = 0, mg_min = 1000, cyc = 0;
wire mg_taken = mg_job && mg_t == 0;
honig_regs regs (.clk, .reset_n(reset), .reg_we(mg_we), .reg_long(mg_long), .reg_a(mg_a), .reg_d(mg_d), .reg_busy(mg_reg_busy), .reg_q(mg_q),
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
	.ram_rdat, .ram_ack, .ram_hit(1'b0), .ddr_rdat, .ddr_ack, .ddr_hit(1'b0), .ddr_line_ack(l_ack), .ddr_line_rdat(l_rdat), .ddr_ready(1'b1),
	.ziiram_active(1'b0), .ziiiram_active(1'b0), .ziiiram2_active(1'b0), .ziiiram3_active(1'b1), .z3ram_rtg(1'b0), .chip8m,
	.z3ram3_base(8'h50), .z3ram2_base(8'h00), .z3ram3x_base(24'd0), .ziiiram3x_active(3'd0), .snoop_stb(1'b0), .snoop_addr(32'd0),
	.eth_en(1'b1), .frometh(16'd0), .ethready(1'b0), .slow_config(2'b00), .aga(aga[0]), .turbochipram(turbo[0]), .turbokick(1'b0),
	.fastchip(1'b0), .ichip_ok(1'b1), .rtg_clut_idx(eg_idx), .rtg_blt_q(16'd0), .rtg_crtc_q(16'd0), .audio_buf(1'b0), .host_ack(1'b0), .host_q(16'd0),
	.addr, .data_write(dw), .data_write2(dw2), .as, .uds, .lds, .uds2, .lds2, .rw, .vma(), .wrd(),
	.ram_req, .ram_we, .ram_ir, .ram_wadr, .ram_bs, .ram_wdat, .ddr_req, .ddr_we, .ddr_ir, .ddr_wadr, .ddr_bs, .ddr_wdat, .ddr_line_req(l_req),
	.mg_we, .mg_long, .mg_a, .mg_d, .mg_reg_busy, .mg_q, .mg_busy, .nt_we(), .nt_a, .nt_busy(1'b0), .nt_q(16'd0), .nt_irq(1'b0), .mg_wr_idle(1'b1), .mg_ext_stb(1'b0), .mg_ext_busy(1'b0), .mg_ext_addr(16'd0), .eaga_scr(1'b0), .eg_we, .eg_ra, .eg_hold, .eg_q, .eg_spr_we(eg_spr), .eg_np_we(np_we), .eg_np_win(np_win),
	.mg_ext_card(1'b0), .eaga_n(7'd0), .eaga_all(1'b0), .snd_req(1'b0), .snd_ln(26'd0), .snd_ok(),
	.dbg_pc, .dbg_fault_addr(), .dbg_ir(), .dbg_sr(), .dbg_exc_vec(), .dbg_flags(), .dbg_phist(), .dbg_rtg(), .sel_eth(), .cache_inhibit(), .cacheline_clr(),
	.nResetOut(), .skipFetch(), .CACR_out(), .VBR_out(), .rtg_addr(), .rtg_vbend(), .rtg_ext(), .rtg_pixelclock(), .rtg_clut(), .rtg_16bit(),
	.rtg_clut_r(eg_r), .rtg_clut_g(eg_g), .rtg_clut_b(eg_b), .rtg_spr_we(), .rtg_blt_we(), .rtg_blt_we32(), .rtg_blt_a32(), .rtg_blt_d32(), .rtg_crtc_we(),
	.audio_ena(), .audio_int(), .rst_req(1'b0), .rst_ack(), .host_req(), .host_addr(h_a), .host_d(h_d), .host_wr()
);

int result = 0, nline = 0, nram = 0, nchip = 0, nc32 = 0, nhi = 0, errors = 0;
function automatic void wrote(logic [21:0] a, logic [15:0] d);    // a word of chip RAM was written
	if (a == 22'(32'hF102 >> 1)) result = d == 16'h600D ? 1 : 2;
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
wire [18:0] da = ddr_wadr[18:0];
always @(posedge clk) begin
	if (!ram_req) begin ram_ack <= 0; rw8 <= 1 + rnd(7); ram_rdat <= 32'hDEADDEAD; end
	else if (rw8 != 0) rw8 <= rw8 - 1;
	else if (!ram_ack) begin
		ram_ack <= 1; nram++;
		if (ram_wadr[24:20] != 0 || (ram_wadr[19] && !chip8m)) complain("SDRAM request outside chip RAM");
		if (ram_we) begin
			chip[ra] = mix(chip[ra], ram_wdat[31:16], ram_bs[3], ram_bs[2]);
			chip[ra + 1] = mix(chip[ra + 1], ram_wdat[15:0], ram_bs[1], ram_bs[0]);
			if (ram_bs[3:2] != 0) wrote(ra, chip[ra]);
			if (ram_bs[1:0] != 0) wrote(ra + 1, chip[ra + 1]);
		end
		ram_rdat <= {chip[ra], chip[ra + 1]};
	end
	if (!ddr_req) begin ddr_ack <= 0; dw8 <= 1 + rnd(7); ddr_rdat <= 32'hDEADDEAD; end
	else if (dw8 != 0) dw8 <= dw8 - 1;
	else if (!ddr_ack) begin
		ddr_ack <= 1;
		if (ddr_we) begin
			ddr[da] = mix(ddr[da], ddr_wdat[31:16], ddr_bs[3], ddr_bs[2]);
			ddr[da + 1] = mix(ddr[da + 1], ddr_wdat[15:0], ddr_bs[1], ddr_bs[0]);
		end
		ddr_rdat <= {ddr[da], ddr[da + 1]};
	end
	if (!l_req) begin l_ack <= 0; lw8 <= 1 + rnd(7); end   // the line stays until the next one
	else if (lw8 != 0) lw8 <= lw8 - 1;
	else if (!l_ack) begin
		l_ack <= 1; nline++;
		for (int i = 0; i < 8; i++) l_rdat[16 * i +: 16] <= ddr[{da[18:3], 3'(i)}];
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
	for (int i = 0; i < 524288; i++) ddr[i] = 16'(i * 7 + 3);
	$readmemh(prog, chip);
	repeat (40) @(posedge clk); reset <= 1;
	while (result == 0 && timeout > 0) begin @(posedge clk); timeout--; end
	$display("%0d SDRAM units, %0d chipset cycles (%0d long), %0d DDR3 lines, pc %h", nram, nchip, nc32, nline, dbg_pc);
	if (chip8m) $display("%0d long chipset cycles above 2 MB", nhi);
	if (nhi < minhi) complain("too few long cycles above 2 MB");
	if (maxchip != 0 && nchip > maxchip) complain("too many chipset cycles: the code is not cached");
	if (honig) honig_end();
	if (eaga) eaga_end();
	if (timeout == 0) $display("time limit");
	if (nline < minline) $display("ERROR only %0d DDR3 line reads", nline);
	if (result == 1 && errors == 0 && nline >= minline) $display("AP080 PORT: PASS"); else $display("AP080 PORT: FAIL");
	$finish;
end
endmodule
