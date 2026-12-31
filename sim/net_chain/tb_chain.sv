// tb_chain.sv -- the network card's whole chain (README.md): the real minimig_virtual_top with the real OSD CPU, boot ROM and firmware
// file from an SD card, sdram_ctrl with an SDRAM chip, cfide, a2065.v and its serial line.  Played here: the 68k's bus with the
// driver's part of a2065.device, a disk driver, other traffic to the SDRAM; a USB serial chip, behind which pcend.py runs the real openaars-net.
// A leg ends with "NET CHAIN PASS <leg>" or "NET CHAIN FAIL <leg>".
`timescale 1ns/1ps
`ifdef NOCARD
`define CARD nocard                                        // never clocked; only so that the names below exist
`else
`define CARD vt.minimig.g_net.A2065
`endif
module tb_chain #(parameter int NET = 1);
import "DPI-C" function void pc_dir(input string d);
import "DPI-C" function void pc_tick(input longint ns);
import "DPI-C" function void pc_set(input int i, input int v);
import "DPI-C" function int  pc_val(input int i);
import "DPI-C" function void pc_start(input string leg);
import "DPI-C" function void pc_kill();
import "DPI-C" function void pc_idle(input int ms);
import "DPI-C" function int  pc_baud();
import "DPI-C" function int  pc_get();
import "DPI-C" function void pc_put(input int b);
import "DPI-C" function void term_clear();
import "DPI-C" function int  term_len();
import "DPI-C" function int  term_find(input string s);
import "DPI-C" function int  pc_log_find(input string leg, input string s);
import "DPI-C" function void term_save(input string name);
import "DPI-C" function int  am_tx(input int seq, input int len, input int fill, input int kind);
import "DPI-C" function int  am_tx_w(input int i);
import "DPI-C" function void am_rx_w(input int w);
import "DPI-C" function int  am_rx_end(input int len);
import "DPI-C" function int  am_rx_stat(input int i);
import "DPI-C" function void am_rx_zero();
import "DPI-C" function void ser_open();
import "DPI-C" function int  ser_val(input int i);
import "DPI-C" function void leg_exit(input int bad);
import "DPI-C" context function string split();
import "DPI-C" function int  leg_ms();
localparam int S_LIMIT = 1, S_LEN = 2, S_FILL = 3, S_KIND = 4, S_UP = 5, S_SENT = 6, S_OK = 7, S_BAD = 8, S_LOST = 9, S_LATMAX = 10, S_LATSUM = 11, S_LAST = 12, S_SLIMIT = 13, S_SOUT = 14, S_SOK = 15, S_SBAD = 16;

bit clk_114 = 0, clk_28 = 0, locked = 0;
bit [1:0] div = 0;
int cyc = 0;
always #4.4077 begin
	clk_114 = ~clk_114;
	if (clk_114) begin div = div + 2'd1; cyc = cyc + 1; if (!div[0]) clk_28 = div[1]; end
end
initial forever begin #500; pc_tick(longint'($realtime)); end

int    F = 0;                                              // a planted fault (run.sh, "hook")
bit [5:0] gap5 = 6'd30;                                    // fault 5: clocks until EVENT is cleared again
string leg = "boot";
int    errors = 0;
task automatic fail(input string s); errors++; if (errors < 20) $display("  FAIL %s: %s, at %0.3f ms", leg, s, $realtime / 1e6); endtask
task automatic ck(input string s, input bit ok); if (!ok) fail(s); endtask
function automatic real ms(); return $realtime / 1e6; endfunction

// ------------------------------------------------------------------ the machine
logic        rxd = 1;
wire         txd, sd_cs, sd_clk, sd_mosi, sd_miso, we_n, cas_n, ras_n, cs_n;
wire [15:0]  dq;
wire [12:0]  sa;
wire  [1:0]  ba, dqm;
bit          tick_fast = 0;                                // TIMER 40 times as fast, for the waits of seconds
minimig_virtual_top #(.havertg(0), .haveaudio(0), .havec2p(0), .havespirtc(0), .havei2c(1), .havevpos(1), .SD_ENGINE(1), .haveddr3(1),
	.z3ram3_size_log2(27), .ddr3_extra_boards(3), .RTG_DDR3(1), .NET_A2065(NET)) vt (
	.CLK_IN(1'b0), .RESET_N(locked), .MENU_BUTTON(1'b1), .RESET_BUTTON_N(1'b1), .CTRL_TX(txd), .CTRL_RX(rxd),
	.AMIGA_RX(1'b1), .AMIGA_CTS(1'b0), .SDRAM_DQ(dq), .SDRAM_A(sa), .SDRAM_DQML(dqm[0]), .SDRAM_DQMH(dqm[1]), .SDRAM_nWE(we_n),
	.SDRAM_nCAS(cas_n), .SDRAM_nRAS(ras_n), .SDRAM_nCS(cs_n), .SDRAM_BA(ba),
	.PS2_DAT_I(1'b1), .PS2_CLK_I(1'b1), .PS2_MDAT_I(1'b1), .PS2_MCLK_I(1'b1),
	.AMIGA_RESET_N(1'b1), .AMIGA_KEY(8'h00), .AMIGA_KEY_STB(1'b0), .C64_KEYS('1), .JOYA('1), .JOYB('1), .JOYC('1), .JOYD('1),
	.RTC_INT_N(1'b1), .RTC_SPI_DATA0(1'b0), .RTC_CLKOUT(1'b0), .SCL_I(1'b1), .SDA_I(1'b1), .I2C_INT(1'b0),
	.SD_MISO(sd_miso), .SD_MOSI(sd_mosi), .SD_CLK(sd_clk), .SD_CS(sd_cs), .SD_ACK(1'b1), .SD_CDET_N(1'b0),
	.DDR3_CLK_MEM(clk_114), .DDR3_INIT_DONE(1'b1), .DDR3_CAL('0), .DDR3_REQ_ACCEPT(1'b0), .DDR3_REQ_GO(2'b00), .DDR3_RESP_VALID(1'b0), .DDR3_RESP_RDATA('0),
	.DDR3_VID_REQ_ACCEPT(1'b0), .DDR3_VID_RESP_VALID(1'b0), .DDR3_RTG_REQ_ACCEPT(1'b0), .DDR3_RTG_RESP_VALID(1'b0),
	.DDR3_RTG_RESP_RD(1'b0), .DDR3_RTG_RESP_RDATA('0));
sd_spi_model #(.IMG_SECTORS(65536)) card (.cs_n(sd_cs), .sck(sd_clk), .mosi(sd_mosi), .miso(sd_miso));

// the SDRAM chip (sim/kick): CL 3, read bursts of 8, single writes
bit   [15:0] mem [1 << 24];
logic [12:0] row [4];
logic [23:0] raddr;
logic  [3:0] rleft = 0;
logic [15:0] q1, q2, q3;
logic        v1 = 0, v2 = 0, v3 = 0;
assign dq = v3 ? q3 : 16'hzzzz;
always @(posedge clk_114) begin
	v1 <= 1'b0;
	if (!cs_n && !ras_n && cas_n && we_n) row[ba] <= sa;
	if (!cs_n && ras_n && !cas_n && we_n) begin
		q1 <= mem[{ba, row[ba], sa[8:0]}]; v1 <= 1'b1;
		raddr <= {ba, row[ba], sa[8:3], sa[2:0] + 3'd1}; rleft <= 4'd7;
	end else if (!cs_n && ras_n && !cas_n && !we_n) begin
		if (!dqm[1]) mem[{ba, row[ba], sa[8:0]}][15:8] <= dq[15:8];
		if (!dqm[0]) mem[{ba, row[ba], sa[8:0]}][7:0]  <= dq[7:0];
		rleft <= 0;
	end else if (rleft != 0) begin
		q1 <= mem[raddr]; v1 <= 1'b1; raddr[2:0] <= raddr[2:0] + 3'd1; rleft <= rleft - 4'd1;
	end
	q2 <= q1; v2 <= v1; q3 <= q2; v3 <= v2;
end

// ------------------------------------------------------------------ the USB serial chip, at the speed the program has set
real t_first, t_end, t_tx1, t_tx2;                         // the last Ethernet frame on each line: its first and last bit
real rx_ends [$];                                          // ends of frames the Amiga has not been told of yet
int  n_in = 0, n_out = 0, frames_out = 0;                  // content bytes of the frame under way
bit  eth_in = 0, eth_out = 0;
real t_last = 0;                                           // the end of the last byte from the card
real st_in, st_out;
initial forever begin : to_card
	automatic int b = pc_get();
	automatic real bt, t0;
	if (b < 0) #2000;
	else begin
		bt = 1e9 / pc_baud(); t0 = $realtime;
		rxd = 0; #(bt); for (int i = 0; i < 8; i++) begin rxd = b[i]; #(bt); end rxd = 1; #(bt);
		if (b == 8'h7E) begin
			if (n_in > 5 && eth_in) begin t_first = st_in; t_end = $realtime; rx_ends.push_back(t_end); end
			n_in = 0; st_in = t0;
		end else begin if (n_in == 0) eth_in = b == 8'h10; n_in++; end
	end
end
initial forever begin : from_card
	automatic logic [7:0] b;
	automatic real bt, t0;
	@(negedge txd);
	bt = 1e9 / pc_baud(); t0 = $realtime;
	#(bt * 1.5); for (int i = 0; i < 8; i++) begin b[i] = txd; #(bt); end
	if (!txd) begin b = 0; pc_put(0); wait (txd); end      // no stop bit: the driver gives a zero
	else pc_put(int'(b));
	t_last = $realtime + bt / 2;
	if (b == 8'h7E) begin
		if (n_out > 5 && eth_out) begin t_tx1 = st_out; t_tx2 = $realtime + bt / 2; frames_out++; end
		n_out = 0; st_out = t0;
	end else begin if (n_out == 0) eth_out = b == 8'h10; n_out++; end
end
// what a terminal at 115,200 reads on the same pin
string spy = "";
bit    spy_on = 0;
real   spy_t [$];                                          // when each character ended
initial forever begin
	automatic logic [7:0] b;
	@(negedge txd);
	if (spy_on) begin
		#(8680.6 * 1.5); for (int i = 0; i < 8; i++) begin b[i] = txd; #8680.6; end
		if (txd) begin spy = {spy, string'(b)}; spy_t.push_back($realtime); end else wait (txd);
	end
end

// ------------------------------------------------------------------ what is measured
int     pc_trap, pc_mret, pc_netirq, pc_poll, pc_loop, pc_send, pc_wait;           // addresses in the firmware
int     cut = 0;                                           // sectors of the Kickstart that are copied, 0 = all
bit     in_trap = 0, was_net = 0, in_poll = 0;
int     tr_t = 0, m_irq = 0, m_oth = 0, m_poll = 0, m_loops = 0, m_gap = 0, m_trapmax = 0, m_n = 0, last_loop = 0, all_loops = 0;
logic [31:0] pc_prev = 0;
int     prof [65536];                                      // clocks of the network code by instruction (run.sh prof)
wire        f_fire = vt.hostcpu.myrv.g_core.u_core.writeBack_arbitration_isFiring;
wire [31:0] f_pc   = vt.hostcpu.myrv.g_core.u_core.writeBack_PC;
always @(posedge clk_114) begin
	if (cut != 0 && vt.hostcpu.myrv.g_core.u_core.decode_PC == pc_send) vt.hostcpu.myrv.g_core.u_core.RegFilePlugin_regFile[14] <= cut;
	// WaitTimer (the count is a0, read by its third instruction): the splash screen's 50, 100 and 1000 steps of 5.8 ms become 10
	if (fw_runs && vt.hostcpu.myrv.g_core.u_core.decode_PC - pc_wait < 7 && vt.hostcpu.myrv.g_core.u_core.RegFilePlugin_regFile[10] > 10) vt.hostcpu.myrv.g_core.u_core.RegFilePlugin_regFile[10] <= 10;
	if (f_pc < 32'h20000 && (in_trap ? was_net : in_poll)) prof[f_pc[16:1]] <= prof[f_pc[16:1]] + 1;
	if (in_trap) tr_t <= tr_t + 1;
	else if (in_poll) m_poll <= m_poll + 1;
	if (f_fire) begin
		if (f_pc == pc_trap) begin in_trap <= 1; was_net <= 0; tr_t <= 1; end
		if (f_pc == pc_netirq) was_net <= 1;
		if (f_pc == pc_mret) begin
			in_trap <= 0;
			if (was_net) begin m_irq <= m_irq + tr_t; m_n <= m_n + 1; if (tr_t > m_trapmax) m_trapmax <= tr_t; end else m_oth <= m_oth + tr_t;
		end
		if (!in_trap) begin
			pc_prev <= f_pc;
			if (f_pc == pc_poll) in_poll <= 1;
			else if (in_poll && (f_pc == poll_ret + 2 || f_pc == poll_ret + 4)) in_poll <= 0;
			if (f_pc == pc_poll) poll_ret <= pc_prev;
		end
		if (f_pc == pc_loop) begin
			m_loops <= m_loops + 1; all_loops <= all_loops + 1; last_loop <= cyc;
			if (last_loop > m_t0 && cyc - last_loop > m_gap) m_gap <= cyc - last_loop;
		end
	end
end
logic [31:0] poll_ret = 0;
int m_t0 = 0;
real m_ms;

// the OSD CPU's accesses to the SDRAM: clocks from the request at sdram_ctrl to its answer
int lt = 0, lr_n = 0, lr_s = 0, lr_x = 0, lw_n = 0, lw_s = 0, lw_x = 0;
int lh [8];                                                // reads by length: 0-7, 8-15 ... 56 and more
bit lreq = 0;
always @(posedge clk_114) begin
	lreq <= vt.host_ramreq && !vt.host_ramack;
	if (vt.host_ramreq) begin
		lt <= lreq ? lt + 1 : 1;
		if (vt.host_ramack) begin
			if (vt.host_we) begin lw_n <= lw_n + 1; lw_s <= lw_s + lt; if (lt > lw_x) lw_x <= lt; end
			else begin lr_n <= lr_n + 1; lr_s <= lr_s + lt; if (lt > lr_x) lr_x <= lt; lh[lt > 63 ? 7 : lt / 8] <= lh[lt > 63 ? 7 : lt / 8] + 1; end
		end
	end
end
// the OSD CPU's accesses to the card's window, and whether cfide sees any of them
int win_rd = 0, win_wr = 0, win_first = 0, sdc_before = 0, leaks = 0;
bit hwq = 0;
always @(posedge clk_114) begin
	hwq <= vt.host_hwreq;
	if (vt.host_hwreq && !hwq && fw_runs) begin
		if (!vt.hostaddr[20]) begin
			if (win_rd + win_wr == 0) win_first <= {vt.hostaddr, 2'b00};
			if (vt.host_we) win_wr <= win_wr + 1; else win_rd <= win_rd + 1;
		end else if (vt.hostaddr[7:2] < 6'h0C && win_rd + win_wr == 0) sdc_before <= sdc_before + 1;
	end
	if (NET != 0 && vt.hostaddr[23] && !vt.hostaddr[20] && (vt.mycfide.req || vt.mycfide.addr[21])) leaks <= leaks + 1;
end
bit fw_runs = 0;                                           // the boot ROM has jumped to the firmware
always @(posedge clk_114) if (!vt.reset_out) fw_runs <= 0; else if (f_fire && f_pc == 32'h2000) fw_runs <= 1;

// in the card
`ifdef NOCARD
a2065 nocard();
`endif
int  td_t0 = 0, td_max = 0, fill_max = 0;
real rint_max = 0;
bit  td = 0;
bit  mac_checked = 0;
generate if (NET != 0) begin : g_mon
	always @(posedge clk_28) begin
		td <= `CARD.ev[3];
		if (`CARD.ev[3] && !td) td_t0 <= cyc;
		if (!`CARD.ev[3] && td && cyc - td_t0 > td_max) td_max <= cyc - td_t0;
		if (`CARD.err_frame) $display("    framing error at the card at %0.3f ms, step %h, the PC at %0d baud", ms(), `CARD.step, pc_baud());
		if (int'(`CARD.rx_lvl) > fill_max) fill_max <= int'(`CARD.rx_lvl);
		if (`CARD.fw_set && `CARD.hd[10] && rx_ends.size() != 0) begin
			automatic real t = rx_ends.pop_front();
			t_rint = $realtime;
			if (t_rint - t > rint_max) rint_max = t_rint - t;
		end
	end
	always @(`CARD.step) if (fw_runs) $display("    %0.3f ms: the card's step is %0d, %0.3f ms after the line's last byte", ms(), `CARD.step, ($realtime - t_last) / 1e6);
	// the MAC address is there each time the firmware lets the 68k go (before it, the boot ROM runs its own little program there)
	initial begin
		forever begin
			@(posedge vt.tg68_rst iff fw_runs);
			mac_checked = 1;
			ck($sformatf("MAC address when the Amiga leaves reset: %h", `CARD.mac), `CARD.mac == 24'h4F4101);
			$display("  the Amiga leaves reset at %0.1f ms, MAC %h", ms(), `CARD.mac);
		end
	end
end endgenerate
real t_rint;

// ------------------------------------------------------------------ the Amiga
task automatic wrb(input logic [23:0] a, input logic [7:0] d);
	logic [15:0] q; vt.tg68k.cycle(1, a, a[23:16] == 8'hE8 || a[23:16] == 8'hDA ? {d, d} : a[0] ? {8'h5a, d} : {d, 8'ha5}, a[0] ? 2'b01 : 2'b10, q);
endtask
task automatic wrw(input logic [23:0] a, input logic [15:0] d); logic [15:0] q; vt.tg68k.cycle(1, a, d, 2'b11, q); endtask
task automatic rdw(input logic [23:0] a, output logic [15:0] q); vt.tg68k.cycle(0, a, 0, 2'b11, q); endtask
task automatic rdb(input logic [23:0] a, output logic [7:0] d);
	logic [15:0] q; vt.tg68k.cycle(0, a, 0, a[0] ? 2'b01 : 2'b10, q); d = a[0] ? q[7:0] : q[15:8];
endtask

// expansion.library, as sim/net_card/tb_top.sv
logic [23:0] nb;                                           // the card's address
int          net_found = 0;
task automatic reg8(input int r, output logic [7:0] v);
	logic [7:0] h, l; rdb(24'hE80000 + r, h); rdb(24'hE80002 + r, l); v = {h[7:4], l[7:4]}; if (r != 0) v = ~v;
endtask
task automatic chain();
	logic [7:0] ty, m1, m0, s3, s2, s1, s0, z2 = 8'hE9, z3 = 8'h40;
	net_found = 0;
	for (int n = 0; n < 12; n++) begin
		reg8(0, ty); reg8(16, m1); reg8(20, m0);
		if (ty == 8'hff) break;
		if ({m1, m0} == 16'h0202) begin
			reg8(24, s3); reg8(28, s2); reg8(32, s1); reg8(36, s0);
			ck($sformatf("serial number %h", {s3, s2, s1, s0}), {s3, s2, s1, s0} == 32'h104F4101);
			net_found = 1; nb = {z2, 16'h0};
		end
		if (ty[7:6] == 2'b10) begin wrb(24'hE80048, 8'h00); wrw(24'hE80044, {z3, 8'h00}); z3 += 8'h10; end
		else if (ty[5]) begin wrb(24'hE8004A, 8'h00); wrb(24'hE80048, 8'h20); end
		else begin wrb(24'hE8004A, {z2[3:0], 4'h0}); wrb(24'hE80048, z2); z2++; end
	end
	ck($sformatf("network card found: %0d", net_found), net_found == NET);
endtask

// a2065.device 2.16's use of the card (sim/net_uae/scripts/driver.txt): 4 transmit and 16 receive descriptors, buffers of 1,536 bytes
int  rp = 0, tp = 0, tc = 0, tx_want = 0, tx_seq = 0, tx_len = 1514, tx_done = 0, rx_n = 0, rx_bad = 0, n_miss = 0, tx_err = 0, n_idon = 0;
int  echo_len = 0;
bit  ser = 0, ser_more = 0, ser_turn = 0;                  // oaserial.device is open; its program writes; it goes next
bit  [3:0] ser_slot = 0;                                   // transmit descriptors with its frames
int  ser_n = 0;
real ser_t = 0;                                            // when to ask it again
bit  drv = 0, copy = 1;                                    // copy = 0: buffers by the back door, without the 68k's bus
real t_int, t_tdmd;
task automatic csrw(input logic [15:0] v); wrw(nb + 24'h4000, v); endtask
task automatic ramw(input int a, input logic [15:0] v); wrw(nb + 24'h8000 + 24'(a), v); endtask
task automatic ramr(input int a, output logic [15:0] v); rdw(nb + 24'h8000 + 24'(a), v); endtask
task automatic net_open();
	drv = 0; rp = 0; tp = 0; tc = 0; echo_len = 0;
	wrw(24'hDFF09A, 16'hC008);
	wrw(nb + 24'h4002, 0); csrw(16'h0004);
	wrw(nb + 24'h4002, 3); csrw(16'h0004); wrw(nb + 24'h4002, 1); csrw(16'h8000); wrw(nb + 24'h4002, 2); csrw(16'h0000);
	ramw(0, 0); ramw(2, 16'h8000); ramw(4, 16'h4F10); ramw(6, 16'h0141);
	for (int i = 8; i < 16; i += 2) ramw(i, 0);
	ramw(16, 16'h8038); ramw(18, 16'h8000); ramw(20, 16'h8018); ramw(22, 16'h4000);
	for (int i = 0; i < 20; i++) begin
		ramw(24 + 8 * i, 16'h80B8 + 16'(1536 * i)); ramw(26 + 8 * i, i < 4 ? 16'h0300 : 16'h8000); ramw(28 + 8 * i, 16'hFA00); ramw(30 + 8 * i, 0);
	end
	n_idon = 0; drv = 1;
	wrw(nb + 24'h4002, 0); csrw(16'h0041);
	for (int i = 0; i < 400 && n_idon == 0; i++) #50_000;
	ck("no IDON 20 ms after INIT", n_idon != 0);
endtask
task automatic rx_frame();                                 // one receive descriptor that has come back
	logic [15:0] st, n, w; int r, b = 16'hB8 + 1536 * (4 + rp);
	ramr(26 + 8 * (4 + rp), st);
	if (st[15] || !drv) return;                            // !drv: the Amiga is in reset, its card has no address any more
	ramr(30 + 8 * (4 + rp), n);
	if (!drv) return;
	if (st[14:8] != 7'h03) begin rx_bad++; fail($sformatf("receive descriptor %h, length %0d", st, n)); end
	for (int i = 0; i < int'(n); i += 2) begin
		if (copy) ramr(b + i, w);
		else w = {`CARD.ram_h.mem[(b + i) >> 1], `CARD.ram_l.mem[(b + i) >> 1]};
		am_rx_w(int'(w));
	end
	r = am_rx_end(int'(n));
	if (!drv) return;
	if (r < 0) begin rx_bad++; fail($sformatf("frame %0d received wrong, length %0d", rx_n, n)); end
	if (r == 1) echo_len = 1;
	if (r == 2) begin ser_n++; ser_t = 0; end else rx_n++;
	ramw(26 + 8 * (4 + rp), 16'h8000); rp = (rp + 1) % 16;
	rx_frame();
endtask
task automatic isr();
	logic [15:0] q, st;
	rdw(nb + 24'h4000, q);
	csrw((q & 16'h7F00) | 16'h0040);
	if (q[8]) begin n_idon++; csrw(16'h0140); csrw(16'h0042); end
	if (q[12]) n_miss++;
	if (q[15] && !q[12]) fail($sformatf("CSR0 %h", q));
	if (q[10]) rx_frame();
	if (q[9]) while (tc != tp) begin
		ramr(26 + 8 * (tc % 4), st);
		if (st[15]) break;
		if (st[14]) begin tx_err++; fail($sformatf("transmit descriptor %h", st)); end
		if (!ser_slot[tc % 4]) tx_done++;
		tc++;
	end
	wrw(24'hDFF09C, 16'h0008);
endtask
task automatic tx_frame(input int kind);
	int n = am_tx(tx_seq, kind == 3 ? int'(ser_more) : tx_len, pc_val(S_FILL), kind), b = 16'hB8 + 1536 * (tp % 4);
	ser_turn = kind != 3;
	if (n == 0) begin ser_t = $realtime + 50e3; return; end
	ser_slot[tp % 4] = kind == 3;
	for (int i = 0; i < n; i += 2)
		if (copy) ramw(b + i, 16'(am_tx_w(i / 2)));
		else begin {`CARD.ram_h.mem[(b + i) >> 1], `CARD.ram_l.mem[(b + i) >> 1]} = 16'(am_tx_w(i / 2)); end
	ramw(28 + 8 * (tp % 4), 16'(-n)); ramw(30 + 8 * (tp % 4), 0); ramw(26 + 8 * (tp % 4), 16'h8300);
	tp++;
	if (kind == 1) begin tx_seq++; tx_want--; end
	csrw(16'h0048);
	t_tdmd = $realtime;
endtask
generate if (NET != 0) initial forever begin
	@(posedge clk_28);
	if (drv && vt.tg68_IPL == 3'b101 && vt.minimig.int2_net) begin if (t_int < t_rint) t_int = $realtime; isr(); end
	else if (drv && n_idon != 0 && tp - tc < 4 && echo_len != 0) begin echo_len = 0; tx_frame(2); end
	else if (drv && ser && n_idon != 0 && tp - tc < 4 && $realtime >= ser_t && (ser_turn || tx_want == 0)) tx_frame(3);
	else if (drv && n_idon != 0 && tp - tc < 4 && tx_want > 0) tx_frame(1);
end endgenerate

// an Amiga that writes CSR0 without end
int flood = 0;                                             // 1 TDMD, 2 STOP, 3 STOP, INIT, STRT in turn
initial forever begin
	@(posedge clk_28);
	if (flood == 1) csrw(16'h0048);
	else if (flood == 2) csrw(16'h0004);
	else if (flood == 3) begin csrw(16'h0004); csrw(16'h0041); csrw(16'h0042); end
end

// scsi.device: READ MULTIPLE, blocks of 16, from the second hard disk (sim/l3/gen/mkhdf.py: block n holds 'H', 2, n)
int  disk_n = 0;                                           // sectors read
real disk_wait = 0;                                        // the longest wait for a block
bit  disk_on = 0;
task automatic ata_cmd(input logic [7:0] c, input int lba, input int n);
	logic [7:0] s;
	do rdb(24'hDA201C, s); while (s[7]);
	wrb(24'hDA2008, 8'(n)); wrb(24'hDA200C, 8'(lba % 32 + 1)); wrb(24'hDA2010, 8'(lba / 32)); wrb(24'hDA2014, 8'((lba / 32) >> 8));
	wrb(24'hDA2018, 8'hB0); wrb(24'hDA201C, c);
endtask
task automatic ata_irq(input bit drq);
	logic [7:0] s; real t0 = $realtime;
	while (!vt.minimig.gayle_irq) begin @(posedge clk_28); if ($realtime - t0 > 200e6) begin fail("the disk does not answer"); return; end end
	if ($realtime - t0 > disk_wait) disk_wait = $realtime - t0;
	rdb(24'hDA201C, s); wrw(24'hDA9000, 0);
	ck($sformatf("disk status %h", s), !s[7] && !s[0] && s[3] == drq);
endtask
task automatic disk_open(); wrw(24'hDAA000, 16'h8000); ata_cmd(8'hC6, 0, 16); ata_irq(0); endtask
task automatic disk_read(input int lba, input int n);     // n: 16 to 256
	logic [15:0] w;
	ata_cmd(8'hC4, lba, n);
	for (int i = 0; i < n; i++) begin
		if (i % 16 == 0) ata_irq(1);
		for (int j = 0; j < 256; j++) begin
			rdw(24'hDA2000, w);
			if (j == 0) ck($sformatf("disk block %0d word %h", lba + i - 32, w), w == 16'h4802);
			if (j == 1) ck($sformatf("disk block %0d word %h", lba + i - 32, w), w == 16'(lba + i - 32));
		end
		disk_n++;
	end
endtask
int disk_lba = 64;
initial forever begin
	@(posedge clk_28);
	if (disk_on) begin disk_read(disk_lba, 64); disk_lba = 64 + (disk_lba) % 7000; end
end

// other traffic: a screen that takes every chip RAM cycle (hires, 4 bitplanes), the 68k in chip RAM when its bus is free, and its SDRAM port
task automatic screen();
	wrw(24'hDFF08E, 16'h2C81); wrw(24'hDFF090, 16'h2CC1); wrw(24'hDFF092, 16'h003C); wrw(24'hDFF094, 16'h00D4);
	wrw(24'hDFF108, 0); wrw(24'hDFF10A, 0); wrw(24'hDFF100, 16'hC200); wrw(24'hDFF096, 16'h8300);
endtask
task automatic no_screen(); wrw(24'hDFF096, 16'h0100); endtask

// ------------------------------------------------------------------ a measurement
real a_ms;
int  a_disk, a_rx, a_tx, a_ok, a_out, a_sin, a_sok, a_sn;
task automatic begin_m();
	repeat (2) @(posedge clk_114);
	{m_irq, m_oth, m_poll, m_loops, m_gap, m_trapmax, m_n} = '0;
	{lr_n, lr_s, lr_x, lw_n, lw_s, lw_x, td_max, fill_max} = '0; lh = '{default: 0}; rint_max = 0; disk_wait = 0;
	pc_set(S_LATMAX, 0); am_rx_zero(); prof = '{default: 0};
	m_t0 = cyc; a_ms = ms(); a_disk = disk_n; a_rx = rx_n; a_tx = tx_done; a_ok = pc_val(S_OK); a_out = frames_out; a_sin = ser_val(1); a_sok = pc_val(S_SOK); a_sn = ser_n;
endtask
real left, dspeed;
task automatic end_m();
	automatic int f = $fopen({dir, "/", leg, ".prof"}, "w");
	automatic real t = real'(cyc - m_t0), dt = ms() - a_ms;
	for (int i = 0; i < 65536; i++) if (prof[i] != 0) $fdisplay(f, "%x %0.0f", 2 * i, 1e6 * prof[i] / t);
	$fclose(f);
	left = 100.0 - 100.0 * real'(m_irq + m_poll) / t; dspeed = (disk_n - a_disk) * 0.512 / dt * 1000;
	$display("  %s: %0.1f ms; to the Amiga %0.1f KB/s (%0d frames), from it %0.1f KB/s (%0d)", leg, dt,
		(rx_n - a_rx) * pc_val(S_LEN) / dt, rx_n - a_rx, (frames_out - a_out) * tx_len / dt, frames_out - a_out);
	if (ser) $display("    serial port: to the Amiga %0.1f KB/s (%0d frames with the acknowledgements), from it %0.1f KB/s", (ser_val(1) - a_sin) / dt, ser_n - a_sn, (pc_val(S_SOK) - a_sok) / dt);
	$display("    OSD CPU: network interrupt %0.1f %%, net_poll %0.1f %%, other interrupts %0.1f %%, left %0.1f %%; %0d interrupts, longest %0.2f ms; main loop %0d passes, longest %0.2f ms",
		100.0 * m_irq / t, 100.0 * m_poll / t, 100.0 * m_oth / t, left, m_n, m_trapmax / 113437.5, m_loops, m_gap / 113437.5);
	$display("    main loop %0.2f passes a ms", m_loops / dt);
	$display("    longest wait: TDMD %0.2f ms, end of a frame to RINT %0.2f ms; receive FIFO at most %0d; delay from program to program at most %0.1f / %0.1f ms",
		td_max / 113437.5, rint_max / 1e6, fill_max, am_rx_stat(1) / 1000.0, pc_val(S_LATMAX) / 1e6);
	$display("    SDRAM, clocks: read %0.1f on average, %0d at most; write %0.1f, %0d; reads by length (steps of 8): %0d %0d %0d %0d %0d %0d %0d %0d",
		real'(lr_s) / lr_n, lr_x, real'(lw_s) / lw_n, lw_x, lh[0], lh[1], lh[2], lh[3], lh[4], lh[5], lh[6], lh[7]);
	if (disk_n != a_disk) $display("    disk %0.0f KB/s, longest wait for a block of 16 sectors %0.2f ms", dspeed, disk_wait / 1e6);
endtask
task automatic no_loss();
	if (NET != 0) begin
		ck($sformatf("line errors %0d framing, %0d FIFO full", `CARD.n_frame, `CARD.n_full), {`CARD.n_frame, `CARD.n_full} == 0);
		ck($sformatf("%0d frames lost to the Amiga, %0d missed", am_rx_stat(0), n_miss), am_rx_stat(0) == 0 && n_miss == 0);
		ck($sformatf("%0d frames lost, %0d wrong at the PC", pc_val(S_LOST), pc_val(S_BAD)), pc_val(S_LOST) == 0 && pc_val(S_BAD) == 0);
	end
endtask
task automatic connect();
	real t0 = ms();
	pc_start(leg);
	for (int i = 0; i < 1500 && pc_val(S_UP) == 0; i++) #100_000;
	ck("no connection", pc_val(S_UP) == 1);
	ck($sformatf("speed %0d", pc_baud()), pc_baud() == 2000000);
	$display("  connected %0.1f ms after the program's start", ms() - t0);
	#5_000_000;                                            // until the card hears the PC it throws the Amiga's frames away
endtask
task automatic traffic(input int rxl, input int txl, input int fil, input real warm, input real len);
	pc_set(S_LEN, rxl == 0 ? 60 : rxl); pc_set(S_FILL, fil); tx_len = txl == 0 ? 60 : txl;
	if (rxl != 0) pc_set(S_LIMIT, 1 << 30);
	if (txl != 0) tx_want = 1 << 30;
	#(warm * 1e6); begin_m(); #(len * 1e6); end_m();
	pc_set(S_LIMIT, 0); tx_want = 0; #10_000_000;
	for (int i = 0; i < 300 && (pc_val(S_SENT) != rx_n || tx_done != tx_seq || pc_val(S_OK) != tx_seq); i++) #1_000_000;   // the queues run empty
	#5_000_000;
endtask
task automatic settle();                                   // nothing under way any more
	ck($sformatf("frames from the PC: %0d sent, %0d here", pc_val(S_SENT), rx_n), pc_val(S_SENT) == rx_n);
	ck($sformatf("frames to the PC: %0d sent, %0d there", tx_done, pc_val(S_OK)), tx_done == pc_val(S_OK) && tx_done == tx_seq);
endtask
task automatic verdict();
	ck($sformatf("cfide saw the window %0d times", leaks), leaks == 0);
	$display("NET CHAIN %s %s", errors == 0 ? "PASS" : "FAIL", leg);
	pc_kill();
	leg_exit(errors != 0);
endtask

// the serial port over the card (amiga_sw/OaSerial), to and from the Amiga, with whatever else the leg has going
task automatic serial(input bit to, input bit from, input int net);
	connect(); ser_open(); ser = 1;
	for (int i = 0; i < 300 && ser_val(3) == 0; i++) #1_000_000;
	ck("openaars-net does not answer the serial driver", ser_val(3) == 1);
	if (to) pc_set(S_SLIMIT, 1 << 30);
	ser_more = from;
	traffic(net, net, 0, 20, dur);
	pc_set(S_SLIMIT, 0); ser_more = 0;
	for (int i = 0; i < 1000 && (ser_val(1) != pc_val(S_SOUT) || ser_val(0) != pc_val(S_SOK)); i++) #1_000_000;
	ck($sformatf("serial to the Amiga: %0d written, %0d there, %0d wrong", pc_val(S_SOUT), ser_val(1), ser_val(2)), ser_val(1) == pc_val(S_SOUT) && ser_val(2) == 0 && (ser_val(1) > 0) == to);
	ck($sformatf("serial from the Amiga: %0d written, %0d there, %0d wrong pieces", ser_val(0), pc_val(S_SOK), pc_val(S_SBAD)), ser_val(0) == pc_val(S_SOK) && pc_val(S_SBAD) == 0 && (ser_val(0) > 0) == from);
	ser = 0; #20_000_000; no_loss(); if (net != 0) settle();
endtask

// ------------------------------------------------------------------ the legs
string legs, dir, what;
int    dur = 40;
task automatic term_wait(); int n = -1; while (n != term_len()) begin n = term_len(); #2_000_000; end endtask   // the log has ended
task automatic boot(input bit with_pc);
	real t_fw;
	if (with_pc) begin pc_start(leg); pc_idle(700); end        // its second HELLO comes while the firmware writes its boot log
	#200 locked = 1;
	fork begin #800_000_000; if (!fw_runs) begin fail("the boot ROM does not start the firmware"); verdict(); end end join_none
	wait (fw_runs); t_fw = ms(); $display("  the boot ROM starts the firmware at %0.1f ms", t_fw);
	if (NET != 0) begin wait (vt.net_txd_ena); $display("  the card has the serial pin at %0.1f ms", ms()); end
	while (all_loops < 3) begin #100_000; if (ms() > 4000) begin fail("no main loop"); verdict(); return; end end
	$display("  main loop at %0.1f ms, %0d characters of log", ms(), term_len());
	wait (!vt.minimig.reset); #100_000;
	term_save("boot.txt");
	if (NET != 0) begin
		ck("the card was not looked at", win_rd + win_wr > 0);
		ck($sformatf("first access of the window at %h", win_first), win_first == 32'hFFEF0000);
		ck("MAC address not checked", mac_checked);
	end else begin
		ck($sformatf("%0d reads and %0d writes in the window, the first at %h", win_rd, win_wr, win_first), win_rd == 1 && win_wr == 0 && win_first == 32'hFFEF0000);
	end
	ck($sformatf("%0d accesses to the SD engine before the card's ID", sdc_before), sdc_before == 0);
	if (!with_pc) begin
		if (NET != 0) ck("40 line feeds before the log", term_find("\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\nPlatform") >= 0);
		ck("log: Platform", term_find("Platform lacks SPI RTC support\n") >= 0);
		ck("log: Kickstart", term_find("Uploading 256Kb Kickstart") >= 0);
		ck("log: end", term_find("##End result : 1") >= 0);
	end
	chain();
	disk_open();
	if (NET != 0) begin net_open(); screen(); end else screen();
endtask

initial begin
	int k;
	if (!$value$plusargs("DIR=%s", dir)) dir = "build";
	if (!$value$plusargs("LEGS=%s", legs)) legs = "nopc";
	void'($value$plusargs("F=%d", F)); void'($value$plusargs("CUT=%d", cut)); void'($value$plusargs("MS=%d", dur));
	void'($value$plusargs("TRAP=%h", pc_trap)); void'($value$plusargs("MRET=%h", pc_mret)); void'($value$plusargs("NETIRQ=%h", pc_netirq));
	void'($value$plusargs("POLL=%h", pc_poll)); void'($value$plusargs("LOOP=%h", pc_loop)); void'($value$plusargs("SEND=%h", pc_send)); void'($value$plusargs("WAIT=%h", pc_wait));
	pc_dir(dir);
	if (legs == "power") begin                             // the PC program is there from the start
		leg = "power"; boot(1);
		ck("no connection", pc_val(S_UP) == 1);
		ck("log over the link: end", pc_log_find(leg, "##End result : 1") >= 0);
		traffic(1514, 1514, 0, 5, dur); no_loss(); settle(); verdict();
	end else begin
		boot(0);
		term_wait(); leg = split(); dur = leg_ms();
		for (k = 0; k < leg.len(); k++) if (leg[k] == "@") break;
		what = leg.substr(0, k - 1);
		if (k < leg.len()) begin automatic string s = leg.substr(k + 1, leg.len() - 1); F = s.atoi(); end
		if (what != "boot") errors = 0;                    // a fault of the boot itself is the leg "boot"
		run();
		verdict();
	end
end
function automatic int ram_sum();
	ram_sum = 0;
	for (int i = 0; i < 16384; i++) ram_sum = {ram_sum[30:0], ram_sum[31]} ^ {16'd0, `CARD.ram_h.mem[i], `CARD.ram_l.mem[i]};
endfunction
task automatic run();
	int n, sum;
	case (what)
	"boot": ;
	"idle":  begin #(1e6); begin_m(); #(dur * 1e6); end_m(); end                                   // no PC, no traffic
	"load":  begin vt.tg68k.load = 1; #(1e6); begin_m(); #(dur * 1e6); end_m(); end                 // the SDRAM as busy as it can be
	"nopc": begin                                                                              // the Amiga sends, nobody is there
		term_clear(); tx_want = 20; #70_000_000;
		ck($sformatf("%0d of 20 frames reported as sent", tx_done), tx_done == 20); ck("bytes on the line", term_len() == 0);
	end
	"rx":      begin connect(); traffic(1514, 0, 0, 5, dur); no_loss(); settle(); end
	"tx":      begin connect(); traffic(0, 1514, 0, 5, dur); no_loss(); settle(); end
	"both":    begin connect(); traffic(1514, 1514, 0, 5, dur); no_loss(); settle(); end
	"rx64":    begin connect(); traffic(60, 0, 0, 5, dur); no_loss(); settle(); end
	"tx64":    begin connect(); traffic(0, 60, 0, 5, dur); no_loss(); settle(); end
	"both64":  begin connect(); traffic(60, 60, 0, 5, dur); no_loss(); settle(); end
	"esc":     begin connect(); traffic(1514, 1514, 8'h7E, 5, dur); no_loss(); settle(); end         // every byte escaped
	"busy":    begin connect(); vt.tg68k.load = 1; traffic(1514, 1514, 0, 5, dur); vt.tg68k.load = 0; no_loss(); settle(); end
	"busy64":  begin connect(); vt.tg68k.load = 1; traffic(60, 60, 0, 5, dur); vt.tg68k.load = 0; no_loss(); settle(); end
	"flood64": begin connect(); vt.tg68k.load = 1; flood = 1; traffic(60, 60, 0, 5, dur); flood = 0; vt.tg68k.load = 0; no_loss(); end
	"tdmd", "stop", "init": begin                                                              // nothing but CSR0 writes, as fast as the bus goes
		connect(); drv = 0; flood = what == "tdmd" ? 1 : what == "stop" ? 2 : 3; pc_set(S_LEN, 60);
		#5_000_000; begin_m(); #(dur * 1e6); end_m(); flood = 0; #20_000_000;
		net_open(); traffic(60, 60, 0, 1, 5);
		ck($sformatf("after it: %0d to the Amiga, %0d from it", rx_n, tx_done), rx_n > 0 && tx_done > 0);
	end
	"reinit": begin                                                                            // a driver's start, over and over, at any moment of the firmware
		connect(); drv = 0; pc_set(S_LEN, 60);
		for (int i = 0; i < 100; i++) begin
			logic [15:0] q; real t0;
			csrw(16'h0004); #($urandom % 40000); csrw(16'h0041); t0 = $realtime;
			do rdw(nb + 24'h4000, q); while (!q[8] && $realtime - t0 < 20e6);
			ck($sformatf("start %0d: no IDON, CSR0 %h", i, q), q[8]);
			if (!q[8]) break;
			csrw(16'h0142); #($urandom % 40000);
		end
		net_open(); traffic(60, 60, 0, 1, 5);
		ck($sformatf("after it: %0d to the Amiga, %0d from it", rx_n, tx_done), rx_n > 0 && tx_done > 0);
	end
	"disk":    begin disk_on = 1; #10_000_000; begin_m(); #(dur * 1e6); end_m(); disk_on = 0; #50_000_000; end
	"diskrx":  begin connect(); copy = 0; disk_on = 1; traffic(1514, 0, 0, 10, dur); disk_on = 0; #20_000_000; no_loss(); settle(); end
	"disktx":  begin connect(); copy = 0; disk_on = 1; traffic(0, 1514, 0, 10, dur); disk_on = 0; #20_000_000; no_loss(); settle(); end
	"diskboth": begin connect(); copy = 0; disk_on = 1; traffic(1514, 1514, 0, 10, dur); disk_on = 0; #20_000_000; no_loss(); settle(); end
	"disk64":  begin connect(); copy = 0; disk_on = 1; traffic(60, 60, 0, 10, dur); disk_on = 0; #20_000_000; no_loss(); settle(); end
	"diskreal": begin connect(); disk_on = 1; traffic(1514, 1514, 0, 10, dur); disk_on = 0; #20_000_000; no_loss(); settle(); end   // the 68k copies the frames too
	"serrx":   serial(1, 0, 0);
	"sertx":   serial(0, 1, 0);
	"serboth": serial(1, 1, 0);
	"sernet":  serial(1, 1, 1514);                                                             // frames of TCP/IP's size both ways beside it
	"serdisk": begin disk_on = 1; serial(1, 1, 0); disk_on = 0; #20_000_000; end               // the 68k copies the frames and reads the disk
	"ping":    begin connect(); ping(60); ping(1514); no_loss(); end
	"areset":  begin                                                                            // the Amiga's reset in the middle of traffic
		connect(); pc_set(S_LEN, 1514); pc_set(S_LIMIT, 1 << 30); tx_want = 1 << 30; #40_000_000;
		ck($sformatf("before the reset: %0d to the Amiga, %0d from it", rx_n, tx_done), rx_n > 2 && tx_done > 2);
		drv = 0; tx_want = 0; #20_000; vt.tg68k.reset_out(); #6_000_000;
		sum = ram_sum(); #30_000_000;                      // four frames of time: nothing of them may reach the card's RAM
		ck("the card receives after the Amiga's reset", ram_sum() == sum);
		chain(); net_open(); rx_n = 0; tx_seq = tx_seq + 100; tx_done = 0; tx_want = 1 << 30; #40_000_000;
		ck($sformatf("after it: %0d to the Amiga, %0d from it", rx_n, tx_done), rx_n > 3 && tx_done > 3);
		ck("the link broke", pc_val(S_UP) == 1); ck($sformatf("%0d wrong at the PC", pc_val(S_BAD)), pc_val(S_BAD) == 0);
	end
	"gone":    begin                                                            // the PC goes away and comes back
		connect();
		traffic(1514, 1514, 0, 1, 10); no_loss(); settle();
		pc_kill(); term_clear(); tick_fast = 1; #120_000_000; tick_fast = 0; disk_open(); #20_000_000;
		term_save("gone.txt");
		ck("40 line feeds and the log as text", term_find("\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\nSet Multiple Mode") >= 0);
		n = rx_n; leg = {leg, "2"}; connect(); leg = what; pc_set(S_LEN, 1514); pc_set(S_LIMIT, 10); #120_000_000;
		ck($sformatf("%0d of 10 frames after the PC's return", rx_n - n), rx_n - n == 10);
	end
	"restart", "reboot": begin                                                                 // FPGA and firmware start again, PC connected: in the middle of a frame; line idle
		real t0;
		connect(); pc_set(S_LEN, 1514); #20_000_000;
		if (what == "restart") begin tx_want = 1 << 30; wait (n_out > 500); end
		t0 = ms(); drv = 0; tx_want = 0; spy = ""; spy_t.delete(); spy_on = 1; all_loops = 0;
		locked = 0; wait (!vt.reset_out); #2000 locked = 1;
		wait (spy.len() > 1); $display("  first character of the boot ROM %0.2f ms after the reset", spy_t[1] / 1e6 - t0);
		wait (fw_runs); $display("  the firmware starts after %0.1f ms", ms() - t0);
		wait (vt.net_txd_ena); $display("  the card has the pin after %0.1f ms, %0d characters from the boot ROM", ms() - t0, spy.len()); n = spy.len();
		wait (spy.len() > n + 45); $display("  the firmware's first word of log ends after %0.1f ms", spy_t[n + 45] / 1e6 - t0);
		while (spy.len() < 1500 && (pc_log_find(leg, "back to 115200") < 0 || spy.len() < n + 300)) #1_000_000;
		$display("  after %0.0f ms and %0d characters; build/m1/pc_%s.txt has what the PC shows", ms() - t0, spy.len(), leg);
		ck("the PC still waits for frames", pc_log_find(leg, "back to 115200") >= 0);
		if (what == "reboot") ck("the PC has the firmware's log", pc_log_find(leg, "Platform lacks") >= 0);
	end
	default: fail("no such leg");
	endcase
endtask
task automatic ping(input int len);
	real a = 0, b = 0, c = 0, d = 0, e = 0, x = 0; int n = 8, r0 = pc_val(S_OK);
	pc_set(S_LEN, len); pc_set(S_KIND, 2);
	for (int i = 1; i <= n; i++) begin
		pc_set(S_LIMIT, pc_val(S_SENT) + 1);
		for (int j = 0; j < 4000 && pc_val(S_OK) != r0 + i; j++) #10_000;
		ck("no answer to an echo", pc_val(S_OK) == r0 + i);
		a += t_end - t_first; b += t_rint - t_end; c += t_int - t_end; d += t_tx1 - t_tdmd; e += t_tx2 - t_tdmd; x += pc_val(S_LAST);
		#(1_000_000 + 137_000 * i);
	end
	$display("  echo, %0d bytes, average of %0d: on the line %0.3f ms; its end to RINT %0.3f, to the 68k's interrupt %0.3f; TDMD to the first bit %0.3f, to the last %0.3f; round trip for the program %0.3f ms",
		len, n, a / n / 1e6, b / n / 1e6, c / n / 1e6, d / n / 1e6, e / n / 1e6, x / n / 1e6);
endtask
initial forever #100_000_000 $display("# %0.0f ms, pc %h, %0d characters", ms(), f_pc, term_len());
endmodule

// TG68K.vhd's chipset cycle, driven by hand (sim/net_card/tb_top.sv), and its SDRAM port
module net_cpu (input wire clk, ena7RDreg, ena7WRreg, dtack, nreset, input wire [15:0] data_read,
	output logic [31:0] addr, output logic [15:0] data_write, output logic as, uds, lds, uds2, lds2, rw, output wire nResetOut,
	output logic ram_req, ram_we, output logic [25:1] ram_wadr, output logic [3:0] ram_bs, input wire ram_ack);
semaphore bus = new(1);
bit load = 0;                                              // chip RAM reads whenever the bus is free, SDRAM port busy all the time
logic rst_n = 1;
assign nResetOut = rst_n;
initial begin as = 1; uds = 1; lds = 1; uds2 = 1; lds2 = 1; rw = 1; addr = 0; data_write = 0; ram_req = 0; ram_we = 0; ram_wadr = 0; ram_bs = 4'hF; end
task automatic raw(input bit w, input logic [23:0] a, input logic [15:0] d, input logic [1:0] bs, output logic [15:0] q);
	bit waitm = 1;
	do @(posedge clk); while (!ena7WRreg);
	as <= 0; rw <= !w; uds <= !bs[1]; lds <= !bs[0]; addr <= {8'h00, a}; data_write <= d;
	do @(posedge clk); while (!ena7WRreg);
	forever begin @(posedge clk); if (ena7WRreg) begin if (!waitm) break; end else if (ena7RDreg) waitm = dtack; end
	do @(posedge clk); while (!ena7RDreg);
	as <= 1; rw <= 1; uds <= 1; lds <= 1; q = data_read;
endtask
task automatic cycle(input bit w, input logic [23:0] a, input logic [15:0] d, input logic [1:0] bs, output logic [15:0] q);
	bus.get(1); raw(w, a, d, bs, q); bus.put(1); @(posedge clk);     // another task that waits has the next cycle
endtask
task automatic reset_out(); bus.get(1); @(posedge clk) rst_n <= 0; repeat (600) @(posedge clk); rst_n <= 1; repeat (100) @(posedge clk); bus.put(1); endtask
initial forever begin
	automatic logic [15:0] q;
	@(posedge clk);
	if (load && bus.try_get(1) != 0) begin raw(0, {4'h0, 19'($urandom), 1'b0}, 0, 2'b11, q); bus.put(1); end
end
initial forever begin
	@(posedge clk);
	if (load) begin
		ram_wadr <= {1'b0, 2'(1 + $urandom % 3), 22'($urandom)} & ~25'd1; ram_we <= $urandom % 4 == 0; ram_req <= 1;
		do @(posedge clk); while (!ram_ack);
		ram_req <= 0;
	end
end
endmodule

module amiga_clk_xilinx #(parameter CPU_CLK_DIVIDE = 30, parameter integer SDRAM_CLK_LEAD_X10 = 1215)(
	input wire areset, inclk0, output wire c0, c1, c2, c3, locked);
assign c0 = tb_chain.clk_114, c1 = tb_chain.clk_28, c2 = tb_chain.clk_114, c3 = tb_chain.clk_114, locked = tb_chain.locked;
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
