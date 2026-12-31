// tb_top.sv -- the real minimig_virtual_top (minimig.v, gary, the autoconfig chain, Paula, cfide by way of ghdl) around the
// A2065, with two hand-driven buses: the CPU's (in place of TG68K.vhd, whose chipset cycle it repeats) and the OSD CPU's (in
// place of host_bridge.vhd, whose four-phase access it repeats).  NET = 1: with the card; NET = 0: the build without it.
// The last line says NET CARD PASS or FAIL.
`timescale 1ns/1ps
module tb_top #(parameter int NET = 1);
bit clk_114 = 0, clk_28 = 0, locked = 0;
bit [1:0] div = 0;
always #4.4077 begin
	clk_114 = ~clk_114;
	if (clk_114) begin div = div + 2'd1; if (!div[0]) clk_28 = div[1]; end
end

logic rxd = 1, loop = 0;
wire  txd, cs_n;
wire [15:0] vpos, vpos_rtg;
wire [15:0] dq;
minimig_virtual_top #(.havertg(0), .haveaudio(0), .havec2p(0), .havespirtc(0), .havei2c(0), .havevpos(1), .SD_ENGINE(1), .haveddr3(1),
	.z3ram3_size_log2(27), .ddr3_extra_boards(3), .RTG_DDR3(1), .NET_A2065(NET)) vt (
	.CLK_IN(1'b0), .RESET_N(locked), .MENU_BUTTON(1'b1), .RESET_BUTTON_N(1'b1), .CTRL_TX(txd), .CTRL_RX(loop ? txd : rxd),
	.AMIGA_RX(1'b1), .AMIGA_CTS(1'b0), .SDRAM_DQ(dq), .PS2_DAT_I(1'b1), .PS2_CLK_I(1'b1), .PS2_MDAT_I(1'b1), .PS2_MCLK_I(1'b1),
	.AMIGA_RESET_N(1'b1), .AMIGA_KEY(8'h00), .AMIGA_KEY_STB(1'b0), .C64_KEYS('1), .JOYA('1), .JOYB('1), .JOYC('1), .JOYD('1),
	.RTC_INT_N(1'b1), .RTC_SPI_DATA0(1'b0), .RTC_CLKOUT(1'b0), .SCL_I(1'b1), .SDA_I(1'b1), .I2C_INT(1'b0),
	.SD_MISO(1'b1), .SD_ACK(1'b1), .SD_CDET_N(1'b1), .SD_CS(cs_n), .VPOS_DATA(vpos), .VPOS_RTG_DATA(vpos_rtg),
	.DDR3_CLK_MEM(clk_114), .DDR3_INIT_DONE(1'b1), .DDR3_CAL('0), .DDR3_REQ_ACCEPT(1'b0), .DDR3_REQ_GO(2'b00), .DDR3_RESP_VALID(1'b0), .DDR3_RESP_RDATA('0),
	.DDR3_VID_REQ_ACCEPT(1'b0), .DDR3_VID_RESP_VALID(1'b0), .DDR3_RTG_REQ_ACCEPT(1'b0), .DDR3_RTG_RESP_VALID(1'b0),
	.DDR3_RTG_RESP_RD(1'b0), .DDR3_RTG_RESP_RDATA('0));

int errors = 0, checks = 0;
int F = 0;                                                // +F=<n>: a planted fault (run.sh, "hooks")
task automatic ck(input string what, input logic [31:0] got, want);
	checks++;
	if (got !== want) begin errors++; if (errors < 30) $display("%0t FAIL %s: %h, expected %h", $time, what, got, want); end
endtask
task automatic hw(input logic [31:0] a, input logic [15:0] d); logic [15:0] q; vt.hostcpu.access(1, a, d, q); endtask
task automatic hck(input string what, input logic [31:0] a, input logic [15:0] want);
	logic [15:0] q; vt.hostcpu.access(0, a, 0, q); ck(what, q, want);
endtask
// Amiga bytes and words
task automatic wrb(input logic [23:0] a, input logic [7:0] d);          // the CPU repeats a byte on both lanes, which only the chain may rely on
	logic [15:0] q; vt.tg68k.cycle(1, a, a[23:16] == 8'hE8 ? {d, d} : a[0] ? {8'h5a, d} : {d, 8'ha5}, a[0] ? 2'b01 : 2'b10, q);
endtask
task automatic wrw(input logic [23:0] a, input logic [15:0] d); logic [15:0] q; vt.tg68k.cycle(1, a, d, 2'b11, q); endtask
task automatic rdb(input logic [23:0] a, output logic [7:0] d);
	logic [15:0] q; vt.tg68k.cycle(0, a, 0, a[0] ? 2'b01 : 2'b10, q); d = a[0] ? q[7:0] : q[15:8];
endtask
task automatic ckb(input string what, input logic [23:0] a, input logic [7:0] want); logic [7:0] q; rdb(a, q); ck(what, q, want); endtask
task automatic ckw(input string what, input logic [23:0] a, input logic [15:0] want);
	logic [15:0] q; vt.tg68k.cycle(0, a, 0, 2'b11, q); ck(what, q, want);
endtask

// what leaves on the debug pin at 115,200 baud
string line = "";
bit    hear = 1;
initial forever begin
	automatic logic [7:0] b;
	@(negedge txd);
	if (hear) begin
		#(8680.6 * 1.5); for (int i = 0; i < 8; i++) begin b[i] = txd; #8680.6; end
		if (txd) line = {line, string'(b)}; else line = {line, "?"};
	end
end
task automatic log(input string s);                       // the firmware's putchar, a byte at a time
	foreach (s[i]) hw(32'hFFFFFFF0, {8'h00, s[i]});
	#200_000;
endtask

// nothing of the card's window may reach cfide: some of its registers do not look at req; ghdl's addr[21] is address bit 23
int leaks = 0;
always @(posedge clk_114) if (NET != 0 && vt.hostaddr[23] && !vt.hostaddr[20] && (vt.mycfide.req || vt.mycfide.addr[21])) leaks++;

// ------------------------------------------------------------------ expansion.library
int         nboard, net_at, toc_at;
logic [7:0] net_type, net_prod;
logic [15:0] net_man;
logic [31:0] net_ser;
task automatic reg8(input int r, output logic [7:0] v);
	logic [7:0] h, l; rdb(24'hE80000 + r, h); rdb(24'hE80002 + r, l); v = {h[7:4], l[7:4]}; if (r != 0) v = ~v;
endtask
task automatic chain(input bit shut_net);
	logic [7:0] ty, pr, m1, m0, s3, s2, s1, s0;
	logic [7:0] z2 = 8'hE9, z3 = 8'h40;
	logic [15:0] junk;
	nboard = 0; net_at = -1; toc_at = -1;
	forever begin
		reg8(0, ty); reg8(4, pr); reg8(16, m1); reg8(20, m0); reg8(24, s3); reg8(28, s2); reg8(32, s1); reg8(36, s0);
		if (ty == 8'hff || nboard > 12) break;
		$display("board %0d: type %h product %h manufacturer %h%h serial %h%h%h%h", nboard, ty, pr, m1, m0, s3, s2, s1, s0);
		if ({m1, m0} == 16'h4754) toc_at = nboard;
		if ({m1, m0} == 16'h0202) begin net_at = nboard; net_type = ty; net_prod = pr; net_man = {m1, m0}; net_ser = {s3, s2, s1, s0}; end
		if (shut_net && {m1, m0} == 16'h0202) wrb(24'hE8004C, 8'h00);
		else if (ty[7:6] == 2'b10) begin wrb(24'hE80048, 8'h00); wrw(24'hE80044, {z3, 8'h00}); z3 += 8'h10; end   // 48 first: after 44 it would be the next board's, z3_base_wr does not hold on the real bus
		else if (ty[5]) begin wrb(24'hE8004A, 8'h00); wrb(24'hE80048, 8'h20); end
		else begin
			wrb(24'hE8004A, {z2[3:0], 4'h0});
			if ({m1, m0} == 16'h0202) vt.tg68k.cycle(1, 24'hE80048, {z2, 8'hA5}, 2'b10, junk); else wrb(24'hE80048, z2);   // the card must take its own lane
			z2++;
		end
		nboard++;
	end
endtask
task automatic spi_osd(input logic [15:0] w);
	hw(32'hFFFFFFE4, 16'h0020); #300; hw(32'hFFFFFFE0, w[15:8]); #2000; hw(32'hFFFFFFE0, w[7:0]); #2000; hw(32'hFFFFFFE4, 16'h0021); #300;
endtask

logic [15:0] q;
logic  [7:0] b;
initial begin
	void'($value$plusargs("F=%d", F));
	#200 locked = 1;
	wait (vt.reset_out); #2000;
	// the firmware's start: the log, the card, the OSD's configuration
	hw(32'hFFFFFFD8, 0);
	log("Boot log\r\n"); ck("boot log", line == "Boot log\r\n", 1);
	if (NET != 0) begin
		hck("ID", 32'hFFEF0000, 16'hA265); hck("reset event", 32'hFFEF0004, 16'h0010); hw(32'hFFEF0004, 16'h001f);
		hw(32'hFFEF001C, 16'h3c5a); hw(32'hFFEF0020, 16'h0096);
	end else begin
		vt.hostcpu.access(0, 32'hFFEF0000, 0, q); $display("ID without the card reads %h", q); ck("no card", q != 16'hA265, 1);
	end
	hw(32'hFFFFFFE8, 16'h0008);
	spi_osd(16'h0418); spi_osd(16'h1403); spi_osd(16'h2433); spi_osd(16'h4400); spi_osd(16'h5400); spi_osd(16'h0800);
	@(posedge clk_28) vt.minimig.CONTROL1.rst_cnt = 3'd4;
	#2000; ck("out of reset", vt.minimig.reset, 0); ck("OSD configuration", vt.minimig.memory_config[5:4], 3);

	chain(0);
	ck("Toccata found", toc_at >= 0, 1);
	if (NET == 0) begin
		ck("no network card", net_at, -1); ck("done", vt.minimig.autoconfig_done, 1); ck("configured", vt.board_configured, 6'b011111);
		ckw("Toccata answers", 24'hE90000, 16'h8080);
		hw(32'hFFEE00F0, "x"); #200_000; ck("window as before: the UART", line == "Boot log\r\nx", 1);
	end else begin
		ck("card after the Toccata", net_at, toc_at + 1); ck("last", nboard, net_at + 1); ck("type", net_type, 8'hC1); ck("product", net_prod, 8'h70);
		ck("serial", net_ser, 32'h10963c5a); ck("configured", vt.board_configured, 6'b111111); ck("base", vt.minimig.net_base_addr, 8'hEA);
		ckw("Toccata still answers", 24'hE90000, 16'h8080);
		// not before the chain is through
		vt.minimig.autoconfig.autoconfig_done = 0; repeat (4) @(posedge clk_28); ckb("chain not done", 24'hEA0000, 8'h00); vt.minimig.autoconfig.autoconfig_done = 1;
		// card RAM: words, bytes, both sides
		wrw(24'hEA8000, 16'h1234); wrb(24'hEA8000, 8'hAB); wrb(24'hEA8003, 8'hCD); wrb(24'hEA8002, 8'hEF); wrw(24'hEAFFFE, 16'h5678);
		ckw("RAM word", 24'hEA8000, 16'hAB34); ckb("RAM byte", 24'hEA8003, 8'hCD); hck("RAM host", 32'hFFEE0004, 16'hEFCD); hck("RAM host end", 32'hFFEEFFFC, 16'h5678);
		ckw("RAM neighbour", 24'hEB8000, 16'h0000);
		// ROM copy: bytes only; the chip: words only
		ckb("ROM 00", 24'hEA0000, 8'hC0); ckb("ROM 02", 24'hEA0002, 8'h10); ckb("ROM 04", 24'hEA0004, 8'h8F); ckb("ROM 26", 24'hEA0026, 8'h5F); ckb("ROM 01", 24'hEA0001, 8'hFF);
		ckw("ROM word", 24'hEA0000, 16'h0000);
		wrw(24'hEA4002, 16'h0001); ckw("RAP", 24'hEA4002, 16'h0001); wrw(24'hEA4000, 16'hFFFF); ckw("CSR1", 24'hEA4000, 16'hFFFE); wrb(24'hEA4001, 8'h00);
		wrb(24'hEA4000, 8'h00); ckw("CSR1 after bytes", 24'hEA4000, 16'hFFFE); ckb("RDP byte", 24'hEA4000, 8'h00); ckb("RDP byte", 24'hEA4001, 8'h00);
		hck("CSR1 host", 32'hFFEF0010, 16'hFFFE);
		// INIT with INEA, the firmware's interrupt and its answer, INT2 through Paula
		hw(32'hFFFFFF3C, 16'h0020); hw(32'hFFFFFF34, 16'h0020); hw(32'hFFEF003C, 16'h0001); #1000 ck("no interrupt yet", vt.host_interrupt, 0);
		wrw(24'hDFF09A, 16'hC008); ck("IPL idle", vt.tg68_IPL, 3'b111);
		wrw(24'hEA4002, 16'h0000); wrw(24'hEA4000, 16'h0043); ckw("CSR0", 24'hEA4000, 16'h0044);
		#1000 ck("irq_src(5)", vt.host_interrupt, 1); hck("IRQ_PENDING", 32'hFFFFFF30, 16'h0020); hck("IRQPEND", 32'hFFEF0040, 16'h0005); hck("EVENT", 32'hFFEF0004, 16'h0003);
		hw(32'hFFEF0004, 16'h0003); hw(32'hFFEF000C, 16'h0004); hw(32'hFFEF0008, 16'h0133); #1000 ck("interrupt gone", vt.host_interrupt, 0);
		#2000 ck("INT2 reaches the CPU", vt.tg68_IPL, 3'b101); ckw("CSR0 IDON", 24'hEA4000, 16'h01F3);
		wrw(24'hEA4000, 16'h0140); wrw(24'hDFF09C, 16'h0008); #2000 ck("INT2 gone", vt.tg68_IPL, 3'b111);
		// the whole window, and cfide beside it: every register that would answer the same low address bits keeps its value
		hw(32'hFFFFFF50, 16'h1122); hw(32'hFFFFFF54, 16'h3344); q = {15'd0, vt._15khz};
		for (int i = 0; i < 64; i++) hw(32'hFFEE0000 + 4 * i, 16'hA500 + 16'(i));
		for (int i = 0; i < 18; i++) if (i != 13 && i != 9 && i != 10) hw(32'hFFEF0000 + 4 * i, 16'h0000);
		for (int i = 0; i < 64; i++) begin hck("window", 32'hFFEE0000 + 4 * i, 16'hA500 + 16'(i)); hck("IRQ_MASK between", 32'hFFFFFF34, 16'h0020); end
		ck("video position", {vpos, vpos_rtg}, 32'h11223344); ck("platform", vt._15khz, q[0]); hck("IRQ_MODE", 32'hFFFFFF3C, 16'h0020); ck("SPI_CS", vt.SPI_CS, 8'hFF); ck("SD_CS", cs_n, 1);
		ck("cfide saw the window", leaks, 0);
		#200_000 ck("no byte on the debug line", line == "Boot log\r\n", 1);
		// the line: switch over, a loop, back
		hear = 0; loop = 1; hw(32'hFFEF002C, 16'h0001); hw(32'hFFEF0034, 578 * 2 + 1); hw(32'hFFEF0028, 16'h7E10); hw(32'hFFEF0024, 16'h005A);
		hw(32'hFFFFFFF0, "z"); #20_000 hck("loop level", 32'hFFEF002C, 16'h0003); hck("loop", 32'hFFEF0028, 16'h7E10); hck("loop", 32'hFFEF0024, 16'h015A);
		#200_000 hw(32'hFFEF0034, 33 * 2); loop = 0; #20_000 hear = 1; log("again"); ck("log after the network", line == "Boot log\r\nagain", 1);
		// the Amiga's reset: event, chain from the start; then a card told to shut up stays silent
		hw(32'hFFEF0004, 16'h001f); vt.tg68k.reset_out(); hck("card reset event", 32'hFFEF0004, 16'h0010); ck("unconfigured", vt.board_configured, 0);
		ckw("silent", 24'hEA8000, 16'h0000);
		chain(1); ck("card there again", net_at, toc_at + 1); ck("shut up", vt.minimig.autoconfig_shutup, 6'b100000); ck("chain ends", nboard, net_at + 1);
		ckw("silent", 24'hEA8000, 16'h0000); ckw("Toccata", 24'hE90000, 16'h8080);
		// the OSD CPU's reset with the line given to the card: the pin goes back to the boot log
		hw(32'hFFEF0034, 578 * 2 + 1); hw(32'hFFEF003C, 16'h0007); locked = 0; wait (!vt.reset_out); #2000 locked = 1; wait (vt.reset_out); #20_000 line = "";
		log("second"); ck("log after a second OSD reset", line == "second", 1); hck("IRQEN", 32'hFFEF003C, 0); hck("ID", 32'hFFEF0000, 16'hA265);
	end
	$display("NET CARD %s: top NET_A2065=%0d fault %0d, %0d checks, %0d errors", errors == 0 && checks > 5 ? "PASS" : "FAIL", NET, F, checks, errors);
	$finish;
end
initial begin #8_000_000 $display("NET CARD FAIL: top hangs"); $finish; end
endmodule

// TG68K.vhd's chipset cycle (S_state), driven by hand
module net_cpu (input wire clk, ena7RDreg, ena7WRreg, dtack, input wire [15:0] data_read,
	output logic [31:0] addr, output logic [15:0] data_write, output logic as, uds, lds, uds2, lds2, rw, nResetOut);
initial begin as = 1; uds = 1; lds = 1; uds2 = 1; lds2 = 1; rw = 1; nResetOut = 1; addr = 0; data_write = 0; end
task automatic cycle(input bit w, input logic [23:0] a, input logic [15:0] d, input logic [1:0] bs, output logic [15:0] q);
	bit waitm = 1;
	do @(posedge clk); while (!ena7WRreg);
	as <= 0; rw <= !w; uds <= !bs[1]; lds <= !bs[0]; addr <= {8'h00, a}; data_write <= d;
	do @(posedge clk); while (!ena7WRreg);
	forever begin @(posedge clk); if (ena7WRreg) begin if (!waitm) break; end else if (ena7RDreg) waitm = dtack; end
	do @(posedge clk); while (!ena7RDreg);
	as <= 1; rw <= 1; uds <= 1; lds <= 1; q = data_read;
endtask
task automatic reset_out(); @(posedge clk) nResetOut <= 0; repeat (600) @(posedge clk); nResetOut <= 1; repeat (100) @(posedge clk); endtask
endmodule

// host_bridge.vhd's states hw and hw_release
module host_bridge #(parameter rv_debug = 0) (input wire clk, nReset, output logic [31:2] addr, output logic [31:0] q,
	output logic [3:0] sel, output logic wr, output wire ram_req, input wire ram_ack, input wire [15:0] ram_d, output logic hw_req,
	input wire hw_ack, input wire [15:0] hw_d, input wire interrupt);
assign ram_req = 0;
initial begin addr = 0; q = 0; sel = 0; wr = 0; hw_req = 0; end
task automatic access(input bit w, input logic [31:0] a, input logic [15:0] d, output logic [15:0] r);
	@(posedge clk); addr <= a[31:2]; q <= {d, d}; sel <= 4'hf; wr <= w; hw_req <= 1;
	do @(posedge clk); while (!hw_ack);
	r = hw_d; hw_req <= 0; wr <= 0;
	do @(posedge clk); while (hw_ack);
endtask
endmodule

module amiga_clk_xilinx #(parameter CPU_CLK_DIVIDE = 30, parameter integer SDRAM_CLK_LEAD_X10 = 1215)(
	input wire areset, inclk0, output wire c0, c1, c2, c3, locked);
assign c0 = tb_top.clk_114, c1 = tb_top.clk_28, c2 = tb_top.clk_114, c3 = tb_top.clk_114, locked = tb_top.locked;
endmodule
module fpga_temp(input wire clk, reset, output wire [11:0] temp_raw);
assign temp_raw = '0;
endmodule
module AudioMix(input wire clk, reset_n, input wire [15:0] audio_in_l1, audio_in_l2, audio_in_r1, audio_in_r2,
	output wire [15:0] audio_l, audio_r);
assign audio_l = audio_in_l1, audio_r = audio_in_r1;
endmodule
module VideoStream(input wire clk, reset_n, enable, input wire [24:0] baseaddr, output wire [24:0] a, output wire req,
	input wire [15:0] d, input wire fill, rdreq, output wire [15:0] q);
assign a = '0, req = 1'b0, q = '0;
endmodule
module audiofilter(input wire clk, filter_ena, input wire signed [15:0] audio_in_left, audio_in_right,
	output wire signed [15:0] audio_out_left, audio_out_right);
assign audio_out_left = audio_in_left, audio_out_right = audio_in_right;
endmodule
