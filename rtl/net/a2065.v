// a2065 -- the FPGA part of a Commodore A2065 network card (plan/complete/net-contract.md, sections 1, 2 and 6).
//
// The Am7990's CSR0 to CSR3 and RAP, the card's 32 KB RAM and a serial port are logic; what the chip does with them is
// firmware on the OSD's RISC-V (fw/ctrl/net), which sees the "host" port.  All of it runs on clk (clk_28).
// Bench: sim/net_card/run.sh.  Plain Verilog-2005, no vendor primitives.
//
// Host port: h_req, h_wr, h_addr and h_d are clk_114 registers of host_bridge.vhd, stable from h_req's rise to its fall,
// which follows h_ack; clk_114 and clk_28 are phase-aligned and timed as one clk_114 cycle (wizard.xdc).  They are taken into registers of clk first (s1), the access
// happens in s1, h_q is loaded in s2 (UDATA2: its second byte in s3), h_ack rises with the last of h_q and falls after h_req.
module a2065 (
	input             clk,
	// Amiga side
	input             rst,          // the Amiga's reset; the serial port, the MAC address and IRQEN live through it
	input      [15:1] addr,
	input      [15:0] data_in,
	output     [15:0] data_out,     // 0 when not selected: it is ORed onto the bus
	input             rd,
	input             hwr,
	input             lwr,
	input             uds,          // the byte strobes as the CPU gives them, one clk before rd: rd alone does not tell bytes from words
	input             lds,
	input             sel,
	output            irq,          // INT2
	output reg  [3:0] rom_nib,      // the autoconfig ROM at addr[6:1] (minimig_autoconfig.v), no clock of delay
	// host side
	input             h_rst_n,
	input             h_req,
	input             h_wr,
	input      [16:2] h_addr,       // [16] 0: card RAM, 1: registers
	input      [15:0] h_d,
	output reg [15:0] h_q,
	output reg        h_ack,
	output reg        h_irq,
	// the line
	input             rxd,
	output            txd,
	output reg        txd_ena       // UCFG bit 0: txd has the pin, else the old debug UART
);

localparam [4:0] R_ID = 5'h00, R_EVENT = 5'h01, R_CSR0 = 5'h02, R_CSR0C = 5'h03, R_CSR1 = 5'h04, R_CSR2 = 5'h05, R_CSR3 = 5'h06,
                 R_MACLO = 5'h07, R_MACHI = 5'h08, R_UDATA = 5'h09, R_UDATA2 = 5'h0a, R_RXLVL = 5'h0b, R_TXFREE = 5'h0c,
                 R_UCFG = 5'h0d, R_UERR = 5'h0e, R_IRQEN = 5'h0f, R_IRQPEND = 5'h10, R_RXMARK = 5'h11;
localparam E_INIT = 0, E_STRT = 1, E_STOP = 2, E_TDMD = 3, E_RESET = 4;

// ------------------------------------------------------------------ host access
reg         h_seen = 1'b0, s1 = 1'b0, s2 = 1'b0, s3 = 1'b0, hrst = 1'b1;
reg         hw;
reg  [16:2] ha;
reg  [15:0] hd;
wire        two_rd = ha[16] && !hw && ha[6:2] == R_UDATA2;
wire        reg_wr = s1 && hw && ha[16];

always @(posedge clk) begin
	hrst   <= !h_rst_n;
	hw     <= h_wr;
	ha     <= h_addr;
	hd     <= h_d;
	h_seen <= h_req;
	s1     <= h_req && !h_seen;
	s2     <= s1;
	s3     <= s2 && two_rd;
	h_ack  <= h_req && (h_ack || (s2 && !two_rd) || s3);
end

// ------------------------------------------------------------------ Amiga access: it lasts several clocks and counts once, at its start
reg  hwr_last = 1'b0, lwr_last = 1'b0, one_strobe = 1'b0;
wire hw_start = sel && hwr && !hwr_last;
wire lw_start = sel && lwr && !lwr_last;
wire chip     = addr[15:2] == 14'h1000;                    // $4000 RDP, $4002 RAP
wire chip_wr  = hw_start && lw_start && chip;              // words only, as UAE
always @(posedge clk) begin
	hwr_last   <= sel && hwr;
	lwr_last   <= sel && lwr;
	one_strobe <= uds ^ lds;
end

// ------------------------------------------------------------------ card RAM, a byte lane each
wire [15:0] am_ram, h_ram;
a2065_ram ram_h (.clk(clk),
	.a_en(sel), .a_we(hw_start && addr[15]), .a_addr(addr[14:1]), .a_d(data_in[15:8]), .a_q(am_ram[15:8]),
	.b_en(s1), .b_we(hw && !ha[16]), .b_addr(ha[15:2]), .b_d(hd[15:8]), .b_q(h_ram[15:8]));
a2065_ram ram_l (.clk(clk),
	.a_en(sel), .a_we(lw_start && addr[15]), .a_addr(addr[14:1]), .a_d(data_in[7:0]), .a_q(am_ram[7:0]),
	.b_en(s1), .b_we(hw && !ha[16]), .b_addr(ha[15:2]), .b_d(hd[7:0]), .b_q(h_ram[7:0]));

// ------------------------------------------------------------------ Am7990 registers
reg   [1:0] rap;
reg  [14:8] flags;                                         // BABL CERR MISS MERR RINT TINT IDON
reg         inea, rxon, txon, stop, strt, init;
reg  [15:1] csr1;
reg   [7:0] csr2;
reg   [2:0] csr3;
reg   [4:0] ev;
reg         rst_last = 1'b0;
reg  [23:0] mac;
wire        intr = flags[14] | (|flags[12:8]);             // not CERR
wire [15:0] csr0 = {|flags[14:11], flags, intr, inea, rxon, txon, 1'b0, stop, strt, init};
assign      irq  = intr & inea;

wire am_csr0 = chip_wr && !addr[1] && rap == 2'd0;
wire am_stop = am_csr0 && data_in[2];
wire fw_ok   = !ev[E_STOP] && !ev[E_RESET];                // what the firmware writes before it has taken a STOP is out of date
wire fw_set  = reg_wr && ha[6:2] == R_CSR0  && fw_ok;
wire fw_clr  = reg_wr && ha[6:2] == R_CSR0C && fw_ok;

always @(posedge clk) begin
	// set by the firmware wins over clear by the Amiga
	flags <= (flags & ~({7{am_csr0}} & data_in[14:8]) & ~({7{fw_clr}} & hd[14:8])) | ({7{fw_set}} & hd[14:8]);
	{rxon, txon, strt, init} <= ({rxon, txon, strt, init} & ~({4{fw_clr}} & {hd[5:4], hd[1:0]})) | ({4{fw_set}} & {hd[5:4], hd[1:0]});
	if (am_csr0) inea <= data_in[6];
	if (fw_clr && hd[2] && !am_stop) stop <= 1'b0;
	if (chip_wr && addr[1]) rap <= data_in[1:0];
	if (chip_wr && !addr[1] && stop) case (rap)
		2'd1: csr1 <= data_in[15:1];
		2'd2: csr2 <= data_in[7:0];
		2'd3: csr3 <= data_in[2:0];
		default: ;
	endcase
	if (rst || (am_stop && !stop)) begin
		{flags, inea, rxon, txon, strt, init, csr3} <= 15'd0;
		stop <= 1'b1;
	end
	if (rst) begin
		rap  <= 2'd0;
		csr1 <= 15'd0;
		csr2 <= 8'd0;
	end

	// events: a new one wins over the firmware taking the old one.  With STOP or a card reset pending the firmware can take only
	// those two: an INIT that is pending now is not the one it has read, a STOP came in between.
	rst_last <= rst;
	ev <= ev & ~({5{reg_wr && ha[6:2] == R_EVENT}} & hd[4:0] & {1'b1, fw_ok, 1'b1, fw_ok, fw_ok});
	if (am_stop)      ev[3:0] <= 4'b0100;                  // STOP takes back the others
	else if (am_csr0) begin
		if (data_in[0]) ev[E_INIT] <= 1'b1;
		if (data_in[1]) ev[E_STRT] <= 1'b1;
		if (data_in[3]) ev[E_TDMD] <= 1'b1;
	end
	if (rst) ev[3:0] <= 4'd0;
	if (rst && !rst_last) ev[E_RESET] <= 1'b1;             // once, not for as long as the reset lasts
end

// ------------------------------------------------------------------ autoconfig ROM: a nibble per word, inverted but for register 00
always @* case (addr[6:1])
	6'h00: rom_nib = 4'hc;                                  // $C1: Zorro II, I/O, 64 KB
	6'h01: rom_nib = 4'h1;
	6'h02: rom_nib = ~4'h7;                                 // product $70
	6'h09: rom_nib = ~4'h2;                                 // manufacturer $0202
	6'h0b: rom_nib = ~4'h2;
	6'h0c: rom_nib = ~4'h1;                                 // serial number $10xxxxxx: bytes 2 to 5 of the MAC address
	6'h0e: rom_nib = ~mac[23:20];
	6'h0f: rom_nib = ~mac[19:16];
	6'h10: rom_nib = ~mac[15:12];
	6'h11: rom_nib = ~mac[11:8];
	6'h12: rom_nib = ~mac[7:4];
	6'h13: rom_nib = ~mac[3:0];
	default: rom_nib = 4'hf;
endcase

// ------------------------------------------------------------------ Amiga reads
reg  [15:0] am_reg;
reg         am_ram_rd = 1'b0;
always @(posedge clk) begin
	am_ram_rd <= sel && rd && addr[15];
	am_reg    <= 16'd0;
	if (sel && rd) begin
		if (chip && !one_strobe)
			case ({addr[1], rap})
				3'd0: am_reg <= csr0;
				3'd1: am_reg <= {csr1, 1'b0};
				3'd2: am_reg <= {8'd0, csr2};
				3'd3: am_reg <= {13'd0, csr3};
				default: am_reg <= {14'd0, rap};
			endcase
		if (addr[15:6] == 10'd0 && one_strobe)             // the ROM copy, bytes only, as UAE
			am_reg <= {rom_nib, {4{|addr[5:2]}}, 8'hff};
	end
end
assign data_out = am_reg | (am_ram & {16{am_ram_rd}});

// ------------------------------------------------------------------ serial port
reg  [11:1] step = 11'd33;                          // here too: the phase counters add it from the first clock on
reg  [12:0] rx_mark;
reg   [2:0] irqen;
reg   [7:0] n_frame, n_full;
reg         rx_ok;
wire  [7:0] rx_q;
wire [12:0] rx_lvl;
wire [11:0] tx_free;
wire        rx_idle, tx_busy, err_frame, err_full;
wire        is_rx1  = ha[16] && !hw && ha[6:2] == R_UDATA;
wire        lvl_ok  = |rx_lvl[12:1] || (rx_lvl[0] && !two_rd);
wire        rx_pop  = (s1 && lvl_ok && (is_rx1 || two_rd)) || (s2 && rx_ok && two_rd);
wire        tx_two  = ha[16] && hw && ha[6:2] == R_UDATA2;
wire        tx_push = (reg_wr && (ha[6:2] == R_UDATA || tx_two)) || (s2 && tx_two);
wire  [2:0] pend    = {tx_free[11] | (tx_free[10] & |tx_free[9:0]),
                       |rx_lvl && (rx_lvl >= rx_mark || rx_idle),
                       |ev};

a2065_uart uart (
	.clk(clk), .rst(hrst), .rxd(rxd), .txd(txd), .tx_ena(txd_ena), .step(step),
	.rx_pop(rx_pop), .rx_flush(reg_wr && ha[6:2] == R_RXLVL && hd[0]), .rx_q(rx_q), .rx_lvl(rx_lvl), .rx_idle(rx_idle),
	.err_frame(err_frame), .err_full(err_full),
	.tx_push(tx_push), .tx_d(s1 && tx_two ? hd[15:8] : hd[7:0]), .tx_free(tx_free), .tx_busy(tx_busy)
);

always @(posedge clk) begin
	rx_ok <= lvl_ok;                                       // as it was in s1
	h_irq <= |(pend & irqen);
	if (err_frame && !(&n_frame)) n_frame <= n_frame + 8'd1;
	if (err_full  && !(&n_full))  n_full  <= n_full  + 8'd1;
	if (reg_wr) case (ha[6:2])
		R_MACLO:  mac[15:0]       <= hd;
		R_MACHI:  mac[23:16]      <= hd[7:0];
		R_UCFG:   {step, txd_ena} <= hd[11:0];
		R_UERR:   {n_frame, n_full} <= 16'd0;
		R_IRQEN:  irqen           <= hd[2:0];
		R_RXMARK: rx_mark         <= hd[12:0];
		default: ;
	endcase
	if (hrst) begin
		mac     <= 24'h000001;
		step    <= 11'd33;                                 // 114.2 kbaud: the PC's HELLO comes in while the debug UART sends the boot log
		txd_ena <= 1'b0;
		{n_frame, n_full} <= 16'd0;
		irqen   <= 3'd0;
		rx_mark <= 13'd0;
	end
end

// ------------------------------------------------------------------ host reads
always @(posedge clk) begin
	if (s2) begin
		if (!ha[16]) h_q <= h_ram;
		else case (ha[6:2])
			R_ID:      h_q <= 16'ha265;
			R_EVENT:   h_q <= {11'd0, ev};
			R_CSR0:    h_q <= csr0;
			R_CSR1:    h_q <= {csr1, 1'b0};
			R_CSR2:    h_q <= {8'd0, csr2};
			R_CSR3:    h_q <= {13'd0, csr3};
			R_UDATA:   h_q <= {7'd0, rx_ok, rx_q};
			R_UDATA2:  h_q <= {rx_q, 8'd0};
			R_RXLVL:   h_q <= {3'd0, rx_lvl};
			R_TXFREE:  h_q <= {tx_busy, 3'd0, tx_free};
			R_UERR:    h_q <= {n_frame, n_full};
			R_IRQEN:   h_q <= {13'd0, irqen};
			R_IRQPEND: h_q <= {13'd0, pend};
			default:   h_q <= 16'd0;
		endcase
	end
	if (s3) h_q[7:0] <= rx_q;
end

endmodule
