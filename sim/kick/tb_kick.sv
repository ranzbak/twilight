//--------------------------------------------------------------------------//
// tb_kick.sv - the real minimig_virtual_top (chipset, TG68K.vhd with its   //
// core, sdram_ctrl) boots a Kickstart.  Around it: an SDRAM chip on the    //
// controller's pins, the DDR3 island's request port, and stubs in place of //
// the PLL, the OSD host CPU and its cfide (here a small sequencer that     //
// sends the OSD's configuration bytes over the real SPI), the XADC and the //
// audio output.  Memory, milestones, watchdogs and the trace: kick.cpp,    //
// which also makes the clocks.  See README.md.                             //
//--------------------------------------------------------------------------//
`timescale 1ns/1ps
module tb_kick #(
	parameter int AP080 = 0,
	parameter int DDR3  = 0,
	parameter int POST  = 0,                   // DDR3_POST
	parameter int LINE64 = 0,                  // DDR3_LINE64
	parameter int LINEW = 0,                   // DDR3_LINEW
	parameter int L2    = 1,                   // SDRAM_L2
	parameter int WCOMB = 1,                   // SDRAM_WCOMB
	parameter int CHIP8M = 0,                  // the core can have 8 MB of chip RAM (+chip8m switches it on)
	parameter int HONIG = 0,                  // the span unit, the RTG blitter and the real DDR3 scheduler (with AP080, DDR3)
	parameter int NATTY = 0,                  // the audio unit (with HONIG, and EAGA for its reader of the DDR3)
	parameter int NCOH = 0,                   // NATTY_COH: Natty asks the data cache (with NATTY)
	parameter int EAGA = 0,                    // Apollo's screen (with HONIG)
	parameter int ECHIP = 0                    // EAGA_CHIP: its pictures in chip RAM too (with NATTY)
)(
	input logic clk_114, clk_cpu, clk_28,      // rising edges aligned, as the MMCM's
	input logic locked,
	input logic f_dtack,                       // planted fault: no DTACK from the chipset any more
	input logic f_vbl,                         // planted fault: vertical blank interrupts never reach the CPU
	input logic own, r_kbd, r_hard             // memtest: its own ROM; Ctrl-Amiga-Amiga; the board's hard reset (RESET_N)
);
wire [15:0] dq;
wire [12:0] sa;
wire  [1:0] ba, dqm;
wire        we_n, cas_n, ras_n, cs_n;

wire          d_accept, d_valid, d_init, d_req;
wire    [1:0] d_go;
wire  [15:0]  d_wr;
wire  [31:0]  d_addr;
wire  [127:0] d_wdata;
wire  [127:0] d_rdata;
wire          v_req, v_accept, v_valid, r_req, r_accept, r_valid, r_rd;     // DDR3 ports of the scan-out and of the blitter and the span unit
wire  [15:0]  r_wr;
wire  [31:0]  v_addr, r_addr;
wire  [127:0] r_wdata, r_rdata;

minimig_virtual_top #(
	.havertg(HONIG), .HONIG(HONIG), .NATTY(NATTY), .EAGA(EAGA), .EAGA_CHIP(ECHIP), .haveaudio(0), .havec2p(0), .havespirtc(0), .havei2c(0), .SD_ENGINE(0), .CHIP8M(CHIP8M),
	.haveddr3(DDR3), .z3ram3_size_log2(DDR3 ? 27 : 24), .ddr3_extra_boards(DDR3 ? 3 : 0), .RTG_DDR3(DDR3), .DDR3_L2(0), .DDR3_POST(POST), .DDR3_LINE64(LINE64), .DDR3_LINEW(LINEW), .SDRAM_L2(L2), .SDRAM_WCOMB(WCOMB),
	.ap040_has_mmu(AP080 ? 0 : 1), .ap040_free_core(1), .ap040_faster(AP080 ? 0 : 1), .ap080(AP080), .cpu_clk_divide(AP080 ? 10 : 20)
) vt (
	.CLK_IN(1'b0), .RESET_N(locked && !r_hard), .MENU_BUTTON(1'b1), .RESET_BUTTON_N(1'b1),
	.CTRL_RX(1'b1), .AMIGA_RX(1'b1), .AMIGA_CTS(1'b0),
	.SDRAM_DQ(dq), .SDRAM_A(sa), .SDRAM_DQML(dqm[0]), .SDRAM_DQMH(dqm[1]), .SDRAM_nWE(we_n), .SDRAM_nCAS(cas_n),
	.SDRAM_nRAS(ras_n), .SDRAM_nCS(cs_n), .SDRAM_BA(ba),
	.PS2_DAT_I(1'b1), .PS2_CLK_I(1'b1), .PS2_MDAT_I(1'b1), .PS2_MCLK_I(1'b1),
	.AMIGA_RESET_N(1'b1), .AMIGA_KEY(8'h00), .AMIGA_KEY_STB(1'b0), .C64_KEYS('1),
	.JOYA('1), .JOYB('1), .JOYC('1), .JOYD('1),
	.RTC_INT_N(1'b1), .RTC_SPI_DATA0(1'b0), .RTC_CLKOUT(1'b0),
	.SCL_I(1'b1), .SDA_I(1'b1), .I2C_INT(1'b0),
	.SD_MISO(1'b1), .SD_ACK(1'b1), .SD_CDET_N(1'b1),
	.DDR3_CLK_MEM(clk_114), .DDR3_INIT_DONE(d_init), .DDR3_CAL('0),
	.DDR3_REQ_VALID(d_req), .DDR3_REQ_WR(d_wr), .DDR3_REQ_ADDR(d_addr), .DDR3_REQ_WDATA(d_wdata),
	.DDR3_REQ_ACCEPT(d_accept), .DDR3_REQ_GO(d_go), .DDR3_RESP_VALID(d_valid), .DDR3_RESP_RDATA(d_rdata),
	.DDR3_VID_REQ_VALID(v_req), .DDR3_VID_REQ_ADDR(v_addr), .DDR3_VID_REQ_ACCEPT(v_accept), .DDR3_VID_RESP_VALID(v_valid),
	.DDR3_RTG_REQ_VALID(r_req), .DDR3_RTG_REQ_WR(r_wr), .DDR3_RTG_REQ_ADDR(r_addr), .DDR3_RTG_REQ_WDATA(r_wdata),
	.DDR3_RTG_REQ_ACCEPT(r_accept), .DDR3_RTG_RESP_VALID(r_valid), .DDR3_RTG_RESP_RD(r_rd), .DDR3_RTG_RESP_RDATA(r_rdata)
);

//--------------------------------------------------------------------------
// The SDRAM: CL 3, read bursts of 8, single writes (sdram_ctrl's mode word).
// The data lives in kick.cpp (byte address {ba, row, col, 0}).
//--------------------------------------------------------------------------
import "DPI-C" function void sd_read(input int wadr, output bit [127:0] line);     // the aligned 8 words, word 0 in [15:0]
import "DPI-C" function void sd_write(input int wadr, input int data, input int dqm);
logic  [12:0] row [0:3];
logic [127:0] line;
logic   [2:0] bcol;
logic   [3:0] bleft = 0;                   // words of the burst still to come
logic  [15:0] q1, q2, q3;
logic         v1 = 0, v2 = 0, v3 = 0;
wire          rd_now = !cs_n && ras_n && !cas_n && we_n;
wire          wr_now = !cs_n && ras_n && !cas_n && !we_n;
assign dq = v3 ? q3 : 16'hzzzz;
always_ff @(posedge clk_114) begin
	if (!cs_n && !ras_n && cas_n && we_n) row[ba] <= sa;
	v1 <= 1'b0;
	if (rd_now) begin
		bit [127:0] l;
		sd_read({8'd0, ba, row[ba], sa[8:3], 3'd0}, l);
		line <= l; bcol <= sa[2:0] + 3'd1; bleft <= 4'd7;
		q1 <= l[{sa[2:0], 4'd0} +: 16]; v1 <= 1'b1;
	end
	else if (wr_now) begin
		sd_write({8'd0, ba, row[ba], sa[8:0]}, {16'd0, dq}, {30'd0, dqm});
		bleft <= 0;
	end
	else if (bleft != 0) begin
		q1 <= line[{bcol, 4'd0} +: 16]; v1 <= 1'b1; bcol <= bcol + 3'd1; bleft <= bleft - 4'd1;
	end
	q2 <= q1; v2 <= v1;
	q3 <= q2; v3 <= v2;
end

//--------------------------------------------------------------------------
// The DDR3 island's CPU port: one request at a time, read data 24 clocks
// after it (the board's controller answers in 20 to 30)
//--------------------------------------------------------------------------
import "DPI-C" function void dd_read(input int addr, output bit [127:0] line);
import "DPI-C" function void dd_write(input int addr, input bit [127:0] line, input int be);
generate if (HONIG == 0) begin : g_port
int           d_cnt = 0;
logic [127:0] d_next = 0, d_q = 0;
logic         d_v = 0;
assign d_valid = d_v, d_rdata = d_q, d_init = locked, v_accept = 1'b0, v_valid = 1'b0, r_accept = 1'b0, r_valid = 1'b0, r_rd = 1'b0, r_rdata = d_q;
assign d_accept = d_req && d_cnt == 0;
assign d_go = 2'b11;
always_ff @(posedge clk_114) begin
	d_v <= d_cnt == 1;
	if (d_cnt == 1) d_q <= d_next;           // held until the next answer
	if (d_accept) begin
		if (d_wr != 0) begin dd_write(d_addr, d_wdata, {16'd0, d_wr}); d_cnt <= 4; end
		else begin bit [127:0] l; dd_read(d_addr, l); d_next <= l; d_cnt <= 24; end
	end
	else if (d_cnt != 0) d_cnt <= d_cnt - 1;
end
end else begin : g_sched
// The real scheduler, and behind its DFI side the memory (as sim/rtg_ddr3/rtg_ddr3_tb.v: no timing checks, reads 4 clocks after rddata_en)
wire  [14:0] fa;
wire   [2:0] fba;
wire         fcs_n, fras_n, fcas_n, fwe_n, f_wen, f_ren;
wire  [31:0] f_wd;
wire   [3:0] f_wm;
logic [31:0] f_rd = 0;
logic        f_rv = 0;
// +dstall=<n>: the CPU's port is now and then not served for up to n clocks, as beside a busy screen and engines
int          stall_n = 0, stall = 0;
wire         sch_acc;
initial void'($value$plusargs("dstall=%d", stall_n));
assign d_accept = sch_acc && stall == 0;
always_ff @(posedge clk_114) stall <= stall != 0 ? stall - 1 : stall_n != 0 && d_req && d_accept && $urandom_range(3) == 0 ? $urandom_range(stall_n) : 0;
ddr3_sched sch (
	.clk_i(clk_114), .rst_i(!locked), .init_done_o(d_init),
	.p0_valid_i(d_req && stall == 0), .p0_wr_i(d_wr), .p0_addr_i(d_addr), .p0_wdata_i(d_wdata), .p0_accept_o(sch_acc), .p0_ack_o(d_valid), .p0_rdata_o(d_rdata), .p0_go_o(d_go),
	.p1_valid_i(v_req), .p1_addr_i(v_addr), .p1_accept_o(v_accept), .p1_ack_o(v_valid),
	.p2_valid_i(r_req), .p2_wr_i(r_wr), .p2_addr_i(r_addr), .p2_wdata_i(r_wdata), .p2_accept_o(r_accept), .p2_ack_o(r_valid), .p2_ack_rd_o(r_rd),
	.rdata_o(r_rdata), .dfi_address_o(fa), .dfi_bank_o(fba), .dfi_cas_n_o(fcas_n), .dfi_cke_o(), .dfi_cs_n_o(fcs_n), .dfi_odt_o(),
	.dfi_ras_n_o(fras_n), .dfi_reset_n_o(), .dfi_we_n_o(fwe_n), .dfi_wrdata_o(f_wd), .dfi_wrdata_en_o(f_wen), .dfi_wrdata_mask_o(f_wm),
	.dfi_rddata_en_o(f_ren), .dfi_rddata_i(f_rd), .dfi_rddata_valid_i(f_rv), .dfi_rddata_dnv_i(2'b00)
);
logic  [13:0] mrow [0:7];
logic  [31:0] wq [0:63];                   // addresses of the writes whose data is still to come
logic [127:0] rq [0:63];                   // lines read, as they were at the command
logic   [5:0] wq_w = 0, wq_r = 0, rq_w = 0, rq_r = 0;
logic   [1:0] wbeat = 0, rbeat = 0;
logic   [3:0] ren = 0;
wire   [31:0] la = {4'd0, mrow[fba], fba, fa[9:3], 4'd0};
always_ff @(posedge clk_114) if (locked) begin
	if ({fcs_n, fras_n, fcas_n, fwe_n} == 4'b0011) mrow[fba] <= fa[13:0];
	if ({fcs_n, fras_n, fcas_n, fwe_n} == 4'b0101) begin bit [127:0] l; dd_read(la, l); rq[rq_w] <= l; rq_w <= rq_w + 6'd1; end
	if ({fcs_n, fras_n, fcas_n, fwe_n} == 4'b0100) begin wq[wq_w] <= la; wq_w <= wq_w + 6'd1; end
	if (f_wen) begin
		dd_write(wq[wq_r], {4{f_wd}}, {16'd0, 16'({12'd0, ~f_wm} << {wbeat, 2'b00})});
		wbeat <= wbeat + 2'd1; if (wbeat == 2'd3) wq_r <= wq_r + 6'd1;
	end
	ren <= {ren[2:0], f_ren};
	f_rv <= ren[3];
	if (ren[3]) begin
		f_rd <= rq[rq_r][32 * rbeat +: 32];
		rbeat <= rbeat + 2'd1; if (rbeat == 2'd3) rq_r <= rq_r + 6'd1;
	end
end
end endgenerate

`ifdef STORE_RULES                             // run.sh: AP080=1 DDR3=1 (TG68K has no such address without the DDR3)
store_rules stores (.clk(clk_114), .on(d_init && vt.sdctl_rst), .nreset(vt.cpu_rst), .wr_idle(vt.ddr3_wr_idle),
	.s_ack((vt.tg68k.x_ack_r && vt.tg68k.x_we && vt.tg68k.x_ddr) || vt.tg68k.m_wv), .s_size(vt.tg68k.m_wv ? 2'd2 : vt.tg68k.x_size), .s_addr(vt.tg68k.ddraddr), .s_data(vt.tg68k.x_wdata),
	.w_ack(d_req && d_accept && d_wr != 0), .w_be(d_wr), .w_addr(d_addr), .w_data(d_wdata));
`endif

generate if (HONIG != 0) begin : g_bltf       // the RTG blitter waits for the CPU's stores before its start, not for a pause in them
int bf = 0, bf_max = 0;
always @(posedge clk_114) begin
	bf <= vt.g_blit2.myblit2.st == 3'd1 ? bf + 1 : 0;       // S_FENCE
	if (bf > bf_max && vt.g_blit2.myblit2.st != 3'd1) begin bf_max <= bf; $display("the RTG blitter has waited %0d clocks for the CPU's stores", bf); end
	if (bf == 1000) begin $display("KICK FAIL: the RTG blitter waits 1000 clocks for the CPU's stores"); $fatal(1); end
end
`ifdef STORE_RULES
longint bf_t = 0;                              // ... and goes when they are in the controller
always @(posedge clk_114) begin
	if (vt.g_blit2.myblit2.st == 3'd0) bf_t <= stores.t;
	if (bf != 0 && vt.g_blit2.myblit2.st != 3'd1) foreach (stores.at[i]) if (stores.at[i] < bf_t) begin $display("KICK FAIL: the RTG blitter goes before the store to %h is written", i); $fatal(1); end
end
`endif
end endgenerate

//--------------------------------------------------------------------------
// What kick.cpp watches in the chipset
//--------------------------------------------------------------------------
import "DPI-C" function void kick_ovl(input bit ovl);
import "DPI-C" function void kick_int(input int intena, input int intreq);
import "DPI-C" function void kick_prb(input int prb);                      // CIA-B port B: {/MTR, /SEL3-0, SIDE, DIR, /STEP}
import "DPI-C" function void kick_ide(input int addr);                     // the CPU reads Gayle's task file, $DA0000-$DA3FFF
import "DPI-C" function void kick_hi(input int addr, input int wr);        // the CPU in chip RAM above 2 MB; wr 2: a long word written in one cycle
import "DPI-C" function void kick_reg(input int r, input int d);           // COLOR00, COP1LCH/L, BPLCON0 written
import "DPI-C" function void kick_frame(input int bpl, input int cop, input int dmacon);  // DMA cycles in the frame
logic [14:0] intena_q = '0, intreq_q = '0;
logic  [7:0] prb_q = 8'hFF;
logic        ovl_q = 1'b0, ide_q = 1'b0, hi_q = 1'b0, hi32_q = 1'b0;
int          nbpl = 0, ncop = 0;
wire   [7:0] prb = {vt.minimig._motor, vt.minimig._sel3, vt.minimig._sel2, vt.minimig._sel1, vt.minimig._sel0, vt.minimig.side,
                    vt.minimig.direc, vt.minimig._step};
wire  [23:1] ca  = vt.minimig.cpu_address_out;
wire         ide = vt.minimig.cpu_rd && ca[23:16] == 8'hDA && ca[15:14] == 2'b00;   // the task file only: $DA8000 up are Gayle's own registers
wire         hi  = vt.chip8m && !ca[23] && ca[22:21] != 2'b00 && (vt.minimig.cpu_rd || vt.minimig.cpu_hwr || vt.minimig.cpu_lwr);
wire         hi32 = hi && vt.minimig.cpu_hwr2 && vt.minimig.cpu_lwr && vt.minimig.cpu_lwr2 && vt.minimig.cpu_hwr;
wire   [8:0] ra  = {vt.minimig.reg_address, 1'b0};
always_ff @(posedge clk_28) if (vt.clk7_en) begin
	ovl_q <= vt.minimig.ovl;                   if (ovl_q != vt.minimig.ovl) kick_ovl(vt.minimig.ovl);
	prb_q <= prb;                              if (prb_q != prb) kick_prb({24'd0, prb});
	ide_q <= ide;                              if (ide && !ide_q) kick_ide({8'd0, ca, 1'b0});
	hi_q  <= hi;                               if (hi && !hi_q) kick_hi({8'd0, ca, 1'b0}, {31'd0, !vt.minimig.cpu_rd});
	hi32_q <= hi32;                            if (hi32 && !hi32_q) kick_hi({8'd0, ca, 1'b0}, 32'd2);
	intena_q <= vt.minimig.PAULA1.pi1.intena;  intreq_q <= vt.minimig.PAULA1.pi1.intreq;
	if (intena_q != vt.minimig.PAULA1.pi1.intena || intreq_q != vt.minimig.PAULA1.pi1.intreq)
		kick_int({17'd0, vt.minimig.PAULA1.pi1.intena}, {17'd0, vt.minimig.PAULA1.pi1.intreq});
	if (own && ra == 9'h180) kick_reg(32'h1FC, {16'd0, vt.minimig.AGNUS1.bpd1.fmode});    // before the verdict: what FMODE holds
	if (ra == 9'h180 || ra == 9'h080 || ra == 9'h082 || ra == 9'h100) kick_reg({23'd0, ra}, {16'd0, vt.minimig.custom_data_in});
	if (vt.minimig.sof) begin
		kick_frame(nbpl, ncop, {19'd0, vt.minimig.AGNUS1.dmacon});
		nbpl <= 0; ncop <= 0;
	end
	else begin
		nbpl <= nbpl + 32'(vt.minimig.AGNUS1.dma_bpl); ncop <= ncop + 32'(vt.minimig.AGNUS1.dma_cop);
	end
end

// The chipset's buses in every cycle of clk7_en.  The data bus is an OR of all units: with the register bus at rest ($1FE) nobody may drive it, and beside a word that the
// blitter or the disk writes nobody else.  At a word that the Copper has for $DFF200-7FE (S09) the register bus rests, so that no unit takes it for its own, and the word is the list's
// (not when a hard reset has stopped the SDRAM within the Copper's fetch: Agnus follows a moment later)
import "DPI-C" function int kick_chip(input int addr);         // the word that the SDRAM has there
wire [15:0] cb_or  = vt.minimig.custom_data_out;
wire        cb_far = vt.minimig.far_we;
logic [1:0] cb_bad;
int         n_far = 0;
always_comb begin
	cb_bad = 2'd0;
	if (cb_far && (ra != 9'h1FE || !vt.minimig.dbr || vt.minimig.dbwe)) cb_bad = 2'd1;
	if (vt.minimig.pl_cpu && !vt.minimig.dbr && ra != 9'h1FE) cb_bad = 2'd1;       // the CPU's to $DFF380
	if (ra == 9'h1FE && cb_or != 16'd0) cb_bad = 2'd2;
	if (vt.minimig.dbr && vt.minimig.dbwe && cb_or != (ra == 9'h008 ? vt.minimig.paula_data_out : vt.minimig.agnus_data_out)) cb_bad = 2'd3;
end
always @(posedge clk_28) if (vt.clk7_en && locked) begin
	n_far <= n_far + 32'(cb_far);
	if (cb_bad != 2'd0 || (cb_far && vt.sdctl_rst && 16'(kick_chip({8'd0, vt.minimig.ram_address_out, 1'b0})) != vt.minimig.custom_data_in)) begin
		$display("KICK FAIL: %s: register $%h, bus %h: Agnus %h Paula %h Denise %h userio %h, in %h",
			cb_bad == 0 ? "not the list's word" : cb_bad == 1 ? "a word above $1FF is not alone" :
			cb_bad == 2 ? "somebody drives the data bus while no register is named" : "somebody drives the data bus beside a word for the chip RAM",
			ra, cb_or, vt.minimig.agnus_data_out, vt.minimig.paula_data_out, vt.minimig.denise_data_out, vt.minimig.user_data_out, vt.minimig.custom_data_in);
		$fatal(1);
	end
end
// The CPU's words on the register bus: a register's own address, or a mirror of it, but for two lists: $DFF380/382 (S09) and, while the screen unit has a picture, the overlay windows' (X01, pip.c)
function logic overlay(logic [15:0] a); return a inside {[16'hF3B0:16'hF3C2], [16'hF3D0:16'hF3E2], 16'hF37C, 16'hF37E, 16'hF38C, 16'hF38E}; endfunction
logic [2:0] scr_q = 0;
logic       nowatch = $test$plusargs("nowatch");
wire        cpu28 = vt.minimig.sel_reg && !vt.minimig.dbr && (vt.minimig.cpu_rd || vt.minimig.cpu_hwr || vt.minimig.cpu_lwr);
wire        kept  = EAGA != 0 && &scr_q && overlay({ca[15:1], 1'b0});
always @(posedge clk_28) begin      // (+nowatch: pip.c has to find it)
	scr_q <= {scr_q[1:0], EAGA != 0 && vt.eaga_scr};
	if (vt.clk7_en && locked && !nowatch && cpu28 && !vt.minimig.pl_cpu && (&scr_q || !(|scr_q)) &&      // (not in the clocks where it changes)
	    ra != (kept ? 9'h1FE : {ca[8:1], 1'b0})) begin
		$display("KICK FAIL: the CPU's word for $%h is at register $%h, a picture %s", {8'd0, ca, 1'b0}, ra, scr_q[0] ? "on" : "off");
		$fatal(1);
	end
end
final if (n_far != 0) $display("%0d words of the Copper's above $1FF", n_far);

// critic: each of the Copper's words above $1FF is taken once, whole, by the unit that has the address, and before the next one comes.  Honig's may
// wait for a job; then it has to be taken in the first clock in which the registers are free.  A unit forgets its word at its own reset only, and the
// RESET instruction is none for Honig: a word that waits is taken behind it.  The pointers have none at all.  (FAULT=hxdrop, hxtwice)
generate if (NATTY != 0 && HONIG != 0 && EAGA != 0) begin : g_all
int put [0:2], got [0:2], far [0:2]; int t = 0, dropped = 0, skipped = 0; logic [10:1] fa; logic [15:0] fd; int cls = 3; logic tq = 0;
int ct = 0;
wire tk0 = vt.g_blit2.g_honig.myhonig.u_regs.x_we, tk1 = vt.g_natty.mynatty.x_reg || vt.g_natty.mynatty.x_ch, tk2 = vt.myspr.x_go;
function int class_of(logic [10:0] a); return a >= 11'h250 && a < 11'h290 ? 0 : a >= 11'h290 && a < 11'h2A0 || (a >= 11'h400 && a < 11'h500 && (a[3] || a[1])) ? 1 : a >= 11'h380 && a < 11'h3C0 ? 2 : 3; endfunction
logic near = 0;
always @(posedge clk_28) if (vt.clk7_en) begin near <= !vt.minimig.far_we; if (vt.minimig.far_we) begin fa <= vt.minimig.far_a; fd <= vt.minimig.custom_data_in; end end
always @(posedge clk_114) if (locked) begin
	tq <= vt.eaga_hn_tgl; t <= t + 1;
	ct <= ct + 1; if (ct[23:0] == 0) $display("CRITIC Honig %0d of %0d, longest %0d; Natty %0d of %0d, %0d; pointers %0d of %0d, %0d; Honig with a job waiting %0d", got[0], put[0], far[0], got[1], put[1], far[1], got[2], put[2], far[2], skipped);
	if (tk0 || tk1 || tk2) begin
		automatic int c = tk0 ? 0 : tk1 ? 1 : 2;
		if (32'(tk0) + 32'(tk1) + 32'(tk2) != 1 || cls != c) begin $display("KICK FAIL: critic: unit %b takes a word of class %0d ($%h)", {tk2, tk1, tk0}, cls, {fa, 1'b0}); $fatal(1); end
		if ({vt.eaga_t_a, vt.eaga_t_d} != {fa[5:1], fd}) begin $display("KICK FAIL: critic: not the word"); $fatal(1); end
		cls = 3; got[c]++; if (t > far[c]) far[c] = t;
	end
	else if (cls == 0 && tq == vt.eaga_hn_tgl && !vt.g_blit2.g_honig.myhonig.u_regs.reg_we && !vt.g_blit2.g_honig.myhonig.u_regs.reg_busy) begin
		$display("KICK FAIL: critic: Honig is free and has lost the word ($%h)", {fa, 1'b0}); $fatal(1); end
	if (tq != vt.eaga_hn_tgl) begin
		if (cls == 0) skipped++;                 // Honig with a job that waits: doc/honig.md, gaps between jobs
		else if (cls != 3) begin $display("KICK FAIL: critic: a word for unit %0d is lost behind %0d clocks", cls, t); $fatal(1); end
		cls = near ? 3 : class_of({fa, 1'b0}); t <= 1; if (cls != 3) put[cls]++;
	end
	if ((cls == 0 && !vt.tg68_rst_114) || (cls == 1 && !vt.g_natty.nt_reset_n)) begin dropped++; cls = 3; end
end
final $display("CRITIC words: Honig %0d of %0d, longest %0d clocks; Natty %0d of %0d, %0d; the pointers' range %0d of %0d, %0d; %0d dropped by a reset, %0d of Honig's while a job waited", got[0], put[0], far[0], got[1], put[1], far[1], got[2], put[2], far[2], dropped, skipped);
end endgenerate

// The SDRAM controller opens a bank that the other slot has: slot 1 in ph1 (sim/natty/port_tb.sv), slot 2 in ph9 (C02, sim/sdram_bank).  +banks_go: say it and go on
always @(posedge clk_114) if ((vt.sdram.sdram_state == vt.sdram.ph2 || vt.sdram.sdram_state == vt.sdram.ph10) && vt.sdram.slot1_type != vt.sdram.IDLE && vt.sdram.slot1_type != vt.sdram.REFRESH &&
		vt.sdram.slot2_type != vt.sdram.IDLE && vt.sdram.slot1_bank == vt.sdram.slot2_bank) begin
	$display("%s the SDRAM's slot %0d opens bank %0d, which the other one has (types %0d and %0d)", $test$plusargs("banks_go") ? "BANKS:" : "KICK FAIL:", vt.sdram.sdram_state == vt.sdram.ph2 ? 1 : 2,
		vt.sdram.slot1_bank, vt.sdram.slot1_type, vt.sdram.slot2_type);
	if (!$test$plusargs("banks_go")) $fatal(1);
end

// The strobe for the CPU's data cache comes every second clock at most (doc/MEMORY.md section 4 of the core, T088): with two in clocks one behind the other
// a line may stay in the cache that the unit has written.  In every leg with HONIG=1, the cache listening or not
logic ext_q = 1'b0;
always @(posedge clk_114) begin
	ext_q <= vt.mg_ext_stb;
	if (ext_q && vt.mg_ext_stb) begin $display("KICK FAIL: mg_ext_stb in two clocks running"); $fatal(1); end
end

//--------------------------------------------------------------------------
// eaga.c: the CPU or the Copper has written a mode or an address for EAGA
//--------------------------------------------------------------------------
import "DPI-C" function void kick_scr();
always_ff @(posedge clk_28) if (own && vt.clk7_en && (ra == 9'h1F4 || ra == 9'h1EC || ra == 9'h1EE)) kick_scr();

//--------------------------------------------------------------------------
// eagatest.c: the pictures of the screen unit, where the scaler takes them: the colour a clock after the strobe VGA_PIXEL
//--------------------------------------------------------------------------
import "DPI-C" function void kick_pix(input int rgb, input bit row);      // row: the first of a row, not of the picture
import "DPI-C" function void kick_picture();
import "DPI-C" function void kick_screen(input int cur, input bit on);
bit         sh_on = 1'b0;
logic       sh_q = 1'b0, sh_gap = 1'b0, sh_any = 1'b0, sh_ena = 1'b0, sh_b = 1'b0;
logic [4:0] sh_cur = '0;
logic [7:0] sh_f = '1;
initial sh_on = $test$plusargs("shots") || $test$plusargs("pix");
always_ff @(posedge clk_114) if (sh_on) begin
	sh_q <= vt.rtg_ena && vt.VGA_PIXEL && (vt.eaga_cur != 0 || !vt.rtg_blank_d2);     // (the driver's rtg_ext gives one strobe behind a row)
	sh_b <= vt.rtg_blank; if (sh_b && !vt.rtg_blank) sh_gap <= 1'b1;        // (not _d2: the first strobe comes before that falls)
	if (sh_q) begin kick_pix({8'd0, vt.red_reg[7:0], vt.green_reg[7:0], vt.blue_reg[7:0]}, sh_gap && sh_any); sh_gap <= 1'b0; sh_any <= 1'b1; end
	sh_f <= {sh_f[6:0], vt.rtg_frame_n};                 // (late: a picture's last pixel is still on its way as this falls)
	if (sh_f[7] && !sh_f[6]) begin kick_picture(); sh_any <= 1'b0; end
	sh_cur <= vt.eaga_cur; sh_ena <= vt.rtg_ena;
	if (sh_cur != vt.eaga_cur || sh_ena != vt.rtg_ena) kick_screen({27'd0, vt.eaga_cur}, vt.rtg_ena);
end
// +bus=1: a sum over the chipset's bus, its picture and the SDRAM's pins, every 2**20 clocks, to compare two builds clock for clock
bit          bus = 1'b0;
int          bus_n = 0;
logic [63:0] bus_28 = '0, bus_114 = '0;
initial bus = $test$plusargs("bus=1");
always_ff @(posedge clk_28) if (bus) bus_28 <= ({bus_28[62:0], ^{bus_28[63], bus_28[62], bus_28[60], bus_28[59]}} ^
	{ra, vt.minimig.custom_data_in, vt.minimig._cpu_ipl, vt.minimig._cpu_dtack, vt.minimig._hsync, vt.minimig._vsync, vt.minimig.dbr, vt.minimig._ram_we}) +
	{40'd0, vt.minimig.red, vt.minimig.green, vt.minimig.blue} + {17'd0, 23'(vt.minimig.ram_address), 24'd0};
always_ff @(posedge clk_114) if (bus) begin
	bus_n <= bus_n + 1;
	bus_114 <= {bus_114[62:0], ^{bus_114[63], bus_114[62], bus_114[60], bus_114[59]}} ^ {dq, sa, ba, dqm, we_n, cas_n, ras_n, cs_n};
	if (bus_n[19:0] == '1) $display("BUS %0d %h %h", bus_n + 1, bus_28, bus_114);
end

// what Natty gives to the mixer
generate if (NATTY != 0) begin : g_nt
logic [39:0] nt_o = 0;
bit  fill = 1'b0;
initial fill = $test$plusargs("fill");
always @(posedge clk_114) begin
	nt_o <= {vt.nt_left, vt.nt_right};
	if (!fill && nt_o != {vt.nt_left, vt.nt_right}) $display("NATTY %0d %0d", $signed(vt.nt_left), $signed(vt.nt_right));
end
// nattyfill.c (+fill), steps 10 to 3F: each sample that a channel takes, but channel 15, is 16 times the number of its frame from the start on, modulo 2039, right
// the negative of it
int  f_n = 0, f_bad = 0, f_next[16], f_off[16];       // f_off: by how much the last one was wrong; only a change is printed
logic [7:0] f_step = '0;
wire [3:0] f_ch = vt.g_natty.mynatty.ch;
always @(posedge clk_114) if (fill) begin
	if (vt.g_natty.mynatty.t == 4'd10 && vt.g_natty.mynatty.step && f_ch != 4'd15 && f_step >= 8'h10 && f_step < 8'h40) begin
		f_n <= f_n + 1;
		f_next[f_ch] <= f_next[f_ch] == 2038 ? 0 : f_next[f_ch] + 1;
		f_off[f_ch] <= 32'(vt.g_natty.mynatty.smp) - {16'(16 * f_next[f_ch]), -16'(16 * f_next[f_ch])};
		if (vt.g_natty.mynatty.smp != {16'(16 * f_next[f_ch]), -16'(16 * f_next[f_ch])}) begin
			f_bad <= f_bad + 1;
			if (f_off[f_ch] != 32'(vt.g_natty.mynatty.smp) - {16'(16 * f_next[f_ch]), -16'(16 * f_next[f_ch])}) $display("FILL step %h channel %0d frame %0d: heard %h", f_step, f_ch, f_next[f_ch], vt.g_natty.mynatty.smp);
		end
	end
	if (own && ra == 9'h180 && vt.clk7_en && f_step != vt.minimig.custom_data_in[7:0]) begin
		if (f_n != 0) $display("FILL step %h samples %0d wrong %0d", f_step, f_n, f_bad);
		f_step <= vt.minimig.custom_data_in[7:0]; f_n <= 0; f_bad <= 0;
		for (int i = 0; i < 16; i++) begin f_next[i] <= 0; f_off[i] <= 0; end
	end
end
// NATTY_COH, a line at every write of COLOR00: the clocks from Natty's question to the core's answer, from there until it may read, for a whole line of any
// memory; the lines read without an answer because of the time limit (LIMIT); the samples that were late by a pass (LATE)
if (NCOH != 0) begin : g_ask
int  a_n = 0, a_sum = 0, a_max = 0, a_t = 0, f_max = 0, f_t = 0, l_n = 0, l_sum = 0, l_max = 0, l_t = 0, late = 0, over = 0, limit = 0;
logic a_ok = 1'b0, go_q = 1'b0;
wire  rd = vt.g_natty.mynatty.rd_req, free = vt.g_natty.mynatty_mem.free;
always @(posedge clk_114) begin
	a_ok <= vt.snd_ok; go_q <= free;
	a_t  <= vt.snd_req && !vt.snd_ok ? a_t + 1 : 0;
	f_t  <= vt.g_natty.mynatty_mem.out != 0 && !free ? f_t + 1 : 0;
	l_t  <= rd ? l_t + 1 : 0;
	if (vt.snd_ok && !a_ok) begin a_n <= a_n + 1; a_sum <= a_sum + a_t; if (a_t > a_max) a_max <= a_t; if (a_t > 750) over <= over + 1; end
	if (f_t > f_max) f_max <= f_t;
	if (!rd && l_t != 0) begin l_n <= l_n + 1; l_sum <= l_sum + l_t; if (l_t > l_max) l_max <= l_t; end
	limit <= limit + 32'(free && !go_q && vt.g_natty.mynatty_mem.out != 2'd3);
	late <= late + 32'(vt.g_natty.mynatty.late && vt.g_natty.mynatty.t == 4'd4);
	if (own && ra == 9'h180 && vt.clk7_en && l_n + a_n != 0) begin
		$display("ASK n %0d avg %0d max %0d over_750 %0d FENCE max %0d LINE n %0d avg %0d max %0d LIMIT %0d LATE %0d", a_n, a_sum / (a_n + 32'(a_n == 0)), a_max, over,
			f_max, l_n, l_sum / (l_n + 32'(l_n == 0)), l_max, limit, late);
		{a_n, a_sum, a_max, f_max, l_n, l_sum, l_max, late, over, limit} <= '0;
	end
end
end
end endgenerate

// critpic.c: pixels for which the picture's FIFO had nothing, since the last write of COLOR00
int dry_q = 0;
always @(posedge clk_114) if (fill_on && EAGA != 0 && own && ra == 9'h180 && vt.clk7_en && g_dry.n != dry_q) begin $display("DRY %0d", g_dry.n - dry_q); dry_q <= g_dry.n; end
bit fill_on = 1'b0;
initial fill_on = $test$plusargs("fill");
generate if (EAGA != 0) begin : g_dry int n = 0;
	always @(posedge clk_114) if (vt.g_eaga.mypixel.unpack.reset_n && vt.g_eaga.mypixel.unpack.st == vt.g_eaga.mypixel.unpack.RUN && vt.g_eaga.mypixel.unpack.shift && !vt.g_eaga.mypixel.unpack.ready) n <= n + 1; end else begin : g_dry wire [31:0] n = 0; end endgenerate

// earegs.c: each line of 16 bytes that the scan-out asks for, and the pointer's pixels: row, clocks after the blank, colour (bit 24: half transparent)
import "DPI-C" function void kick_vid(input int addr);
import "DPI-C" function void kick_ptr(input int row, input int clock, input int rgb);
int          p_row = 0, p_clk = 0;
logic        p_blank = 1'b0;
always_ff @(posedge clk_114) if (own && EAGA != 0) begin
	p_blank <= vt.rtg_blank;
	p_clk   <= vt.rtg_blank ? 0 : p_clk + 1;
	p_row   <= vt.rtg_vbl ? 0 : p_row + 32'(vt.rtg_blank && !p_blank);
	if (v_req && v_accept) kick_vid(v_addr);
	if (vt.crtc_on && vt.spr_on) kick_ptr(p_row, p_clk, {7'd0, vt.spr_half, vt.spr_rgb});
end

// Shortcut: one frame of reset instead of four (minimig_syscontrol counts frames)
int n28 = 0;
always @(posedge clk_28) begin
	if (locked && n28 < 64) n28 <= n28 + 1;
	if (n28 == 63) vt.minimig.CONTROL1.rst_cnt <= 3'd3;
end

//--------------------------------------------------------------------------
// memtest: the three keys down (the PS/2 decoder's result), and the end of
// the chipset's reset 256 clk_28 after the CPU's began, not four frames
//--------------------------------------------------------------------------
int n_cpu = 0;
bit ran = 1'b0;                              // (the first time the OSD's configuration has to come first)
always @(posedge clk_28) if (own) begin
	if (r_kbd) vt.minimig.kbd.kbd1.kbdrststatus <= 3'b000;
	if (n28 == 64 && !vt.minimig.cpurst) ran <= 1'b1;
	n_cpu <= !ran || vt.tg68_rst_114 || r_hard ? 0 : n_cpu + 1;
	if (n_cpu >= 256 && !vt.minimig.CONTROL1.smrst1) vt.minimig.CONTROL1.rst_cnt <= 3'd4;
end
// a write to the SDRAM that the CPU has been told is done waits for its slot, over a reset of the CPU too (C03)
logic        wb_q = 1'b0;
logic [25:1] wb_a;
always @(posedge clk_114) begin
	wb_q <= vt.sdctl_rst && vt.sdram.writebuffer_req && !vt.sdram.writebuffer_hold;
	wb_a <= vt.sdram.writebufferAddr;
	if (wb_q && (!vt.sdram.writebuffer_req || vt.sdram.writebufferAddr != wb_a)) begin $display("KICK FAIL: a write to the SDRAM (%h) is dropped", {wb_a, 1'b0}); $fatal(1); end
end
// what the reset waited for
import "DPI-C" function void kick_flush(input int clocks, input bit acked, input bit hurry);
int  n_fl = 0;
bit  acked = 1'b0, hurried = 1'b0;
always @(posedge clk_114) begin
	if (vt.cpu_rst_req) begin n_fl <= n_fl + 1; acked <= vt.cpu_rst_ack; hurried <= vt.cpu_rst_hurry; end
	else if (n_fl != 0) begin kick_flush(n_fl, acked, hurried); n_fl <= 0; end
end
endmodule

//--------------------------------------------------------------------------
// Stubs
//--------------------------------------------------------------------------
module amiga_clk_xilinx #(parameter CPU_CLK_DIVIDE = 30, parameter integer SDRAM_CLK_LEAD_X10 = 1215)(
	input wire areset, inclk0, output wire c0, c1, c2, c3, locked);
assign c0 = tb_kick.clk_114, c1 = tb_kick.clk_28, c2 = tb_kick.clk_114, c3 = tb_kick.clk_cpu, locked = tb_kick.locked;
endmodule

module fpga_temp(input wire clk, reset, output wire [11:0] temp_raw);
assign temp_raw = '0;
endmodule

module VideoStream(input wire clk, reset_n, enable, input wire [24:0] baseaddr, output wire [24:0] a, output wire req,
	input wire [15:0] d, input wire fill, rdreq, output wire [15:0] q);
assign a = '0, req = 1'b0, q = '0;
endmodule

module AudioMix(input wire clk, reset_n, input wire [15:0] audio_in_l1, audio_in_l2, audio_in_r1, audio_in_r2,
	output wire [15:0] audio_l, audio_r);
assign audio_l = audio_in_l1, audio_r = audio_in_r1;
endmodule

module audiofilter(input wire clk, filter_ena, input wire signed [15:0] audio_in_left, audio_in_right,
	output wire signed [15:0] audio_out_left, audio_out_right);
assign audio_out_left = audio_in_left, audio_out_right = audio_in_right;
endmodule

module toccata #(parameter int CLK_FREQUENCY = 0)(input wire clk, rst, hsync, input wire [15:0] data_in, output wire [15:0] data_out,
	input wire [15:1] addr, input wire rd, hwr, lwr, sel, output wire toc_int, output wire [15:0] out_left, out_right);
assign data_out = '0, toc_int = 1'b0, out_left = '0, out_right = '0;
endmodule

module host_bridge #(parameter rv_debug = 0)(input wire clk, nReset, output wire [31:2] addr, output wire [31:0] q,
	output wire [3:0] sel, output wire wr, ram_req, input wire ram_ack, input wire [15:0] ram_d, output wire hw_req,
	input wire hw_ack, input wire [15:0] hw_d, input wire interrupt);
assign addr = '0, q = '0, sel = '0, wr = 1'b0, ram_req = 1'b0, hw_req = 1'b0;
endmodule

// cfide with the firmware behind it: the configuration bytes over SPI to the
// real userio_osd, then the release of the CPU; and Akiko's host side.
module cfide #(parameter spimux = 0, havespirtc = 0, havei2c = 0, havevpos = 0)(
	input wire sysclk, n_reset, input wire [15:0] xadc_temp, input wire [31:2] addr, input wire [15:0] d, input wire req, wr,
	output wire ack, output wire [15:0] q, input wire sd_di, output reg [7:0] sd_cs, output reg sd_clk, output reg sd_do,
	input wire sd_dimm, sd_ack, output wire debugTxD, input wire debugRxD, menu_button, reset_button, output wire scandoubler,
	audio_ena, audio_clear, input wire audio_buf, audio_amiga, vbl_int, output wire interrupt, input wire [15:4] irq_src,
	input wire [7:0] amiga_addr, input wire [15:0] amiga_d, output wire [15:0] amiga_q, input wire amiga_req, amiga_wr,
	output wire amiga_ack, output wire [63:0] rtc_q, input wire scl_i, output wire scl_o, scl_t, input wire sda_i,
	output wire sda_o, sda_t, input wire i2c_ext_int, output wire [15:0] pos_data_q, pos_rtg_q, input wire [1:0] osd_rx_seq,
	output wire ext_wstb, ext_rstb, output wire [5:2] ext_addr, output wire [15:0] ext_d, input wire [15:0] ext_q,
	input wire clk_28, tick_in);
assign ack = req, q = '0, debugTxD = 1'b1, scandoubler = 1'b0, audio_ena = 1'b0, audio_clear = 1'b0, interrupt = 1'b0;
assign amiga_q = '0, amiga_ack = amiga_req, rtc_q = '0, scl_o = 1'b1, scl_t = 1'b1, sda_o = 1'b1, sda_t = 1'b1;
assign pos_data_q = '0, pos_rtg_q = '0, ext_wstb = 1'b0, ext_rstb = 1'b0, ext_addr = '0, ext_d = '0;

import "DPI-C" function int kick_cfg(input int i);   // the next SPI frame {command, byte}, or {1, command, byte, byte}; -1: that was all; -2: none now
int          i = 0, cnt = 0;
logic [23:0] sh = '0;
int          f = 0;
wire  [31:0] n = f[24] && f != -1 && f != -2 ? 128 : 0;    // clocks of a second byte
initial begin sd_cs = 8'hFF; sd_clk = 1'b1; sd_do = 1'b1; end
always_ff @(posedge clk_28) if (f != -1 && tb_kick.locked) begin
	// 16 or 24 bits of 16 clocks each, chip select 32 clocks before and after
	cnt <= cnt + 1;
	if (cnt == 0) begin f <= kick_cfg(i); i <= i + 1; end
	if (f == -2 && cnt == 1) cnt <= 0;
	else if (cnt == 1) begin sh <= n != 0 ? f[23:0] : {f[15:0], 8'hFF}; sd_cs <= 8'hDF; end   // SPI_CS[5] = SPI_SS3: userio
	if (cnt >= 32 && cnt < 288 + n) begin
		if (cnt[3:0] == 4'd0) begin sd_clk <= 1'b0; sd_do <= sh[23]; end
		if (cnt[3:0] == 4'd8) begin sd_clk <= 1'b1; sh <= {sh[22:0], 1'b1}; end
	end
	if (cnt == 320 + n) sd_cs <= 8'hFF;
	if (cnt == 352 + n) cnt <= 0;
end
endmodule
