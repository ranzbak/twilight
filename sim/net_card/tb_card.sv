// tb_card.sv -- rtl/net/a2065.v alone: what plan/complete/net-contract.md says of the registers, the races and the serial port.
//   +T=regs    registers and card RAM from both sides
//   +T=race    an Amiga write and a firmware write, every distance in clocks, then at random, against a model of the contract
//   +T=uart    the line at 114 k and 2 M with a clock 2 % off either way, both FIFOs full, errors, interrupts
//   +SKEW=<ps> clk_28 that much behind clk_114
// The last line says NET CARD PASS or FAIL.
`timescale 1ns/1ps
module tb_card;

// ------------------------------------------------------------------ clocks, the bridge's four-phase access (host_bridge.vhd hw, hw_release)
real skew = 0.0;
reg  c114 = 0, clk = 0;
reg  [1:0] div = 0;
always #4.4077 c114 = ~c114;
always @(posedge c114) begin
	div = div + 2'd1;
	if (!div[0]) begin if (skew == 0.0) clk = div[1]; else clk <= #(skew) div[1]; end
end

reg         rst = 1, h_rst_n = 0, rd = 0, hwr = 0, lwr = 0, uds = 0, lds = 0, sel = 0;
reg  [15:1] addr = 0;
reg  [15:0] din = 0;
wire [15:0] dout;
wire        irq, h_ack, h_irq, txd, txd_ena;
wire  [3:0] nib;
reg         h_req = 0, h_wr = 0;
reg  [16:2] h_addr = 0;
reg  [15:0] h_d = 0;
wire [15:0] h_q;
reg         rxd = 1;

a2065 dut (.clk(clk), .rst(rst), .addr(addr), .data_in(din), .data_out(dout), .rd(rd), .hwr(hwr), .lwr(lwr), .uds(uds), .lds(lds),
	.sel(sel), .irq(irq), .rom_nib(nib), .h_rst_n(h_rst_n), .h_req(h_req), .h_wr(h_wr), .h_addr(h_addr), .h_d(h_d), .h_q(h_q),
	.h_ack(h_ack), .h_irq(h_irq), .rxd(rxd), .txd(txd), .txd_ena(txd_ena));

integer errors = 0, checks = 0, seed = 1;
task ck(input [8*40-1:0] what, input [31:0] got, input [31:0] want);
	begin
		checks = checks + 1;
		if (got !== want) begin
			errors = errors + 1;
			if (errors < 30) $display("%0t FAIL %0s: %h, expected %h", $time, what, got, want);
		end
	end
endtask

reg host_busy = 0, am_busy = 0;
task host(input w, input [16:0] a, input [15:0] d, output [15:0] q);
	begin
		wait (!host_busy); host_busy = 1;
		@(posedge c114); h_req <= 1; h_wr <= w; h_addr <= a[16:2]; h_d <= d;
		@(posedge c114); while (!h_ack) @(posedge c114);
		q = h_q; h_req <= 0; h_wr <= 0;
		@(posedge c114); h_addr <= $random(seed); h_d <= $random(seed);
		while (h_ack) @(posedge c114);
		host_busy = 0;
	end
endtask
reg [15:0] junk;
localparam REG = 17'h10000;
task hw(input [16:0] a, input [15:0] d); host(1, a, d, junk); endtask
task hr(input [16:0] a, output [15:0] q); host(0, a, 0, q); endtask
reg [15:0] hv;
task hck(input [8*40-1:0] what, input [16:0] a, input [15:0] want); begin hr(a, hv); ck(what, hv, want); end endtask

// the Amiga: strobes a clock after uds / lds (minimig_m68k_bridge.v), four clocks long, read data taken at the third
task am(input w, input [15:0] a, input [15:0] d, input [1:0] ub, output [15:0] q);
	begin
		wait (!am_busy); am_busy = 1;
		@(negedge clk); sel = 1; addr = a[15:1]; din = d; {uds, lds} = ub;
		@(negedge clk); if (w) {hwr, lwr} = ub; else rd = 1;
		repeat (3) @(negedge clk);
		q = dout;
		@(negedge clk); {hwr, lwr, rd, uds, lds} = 0;
		@(negedge clk); sel = 0; addr = $random(seed); din = $random(seed);
		am_busy = 0;
	end
endtask
reg [15:0] junk2;
task aw(input [15:0] a, input [15:0] d); am(1, a, d, 2'b11, junk2); endtask
task ar(input [15:0] a, output [15:0] q); am(0, a, 0, 2'b11, q); endtask
reg [15:0] av;
task ack(input [8*40-1:0] what, input [15:0] a, input [15:0] want); begin ar(a, av); ck(what, av, want); end endtask
task acsr(input [1:0] n, input [15:0] d); begin aw(16'h4002, n); aw(16'h4000, d); end endtask

localparam [16:0] ID = REG, EV = REG+4, CSR0 = REG+8, CSR0C = REG+'hc, CSR1 = REG+'h10, CSR2 = REG+'h14, CSR3 = REG+'h18, MACLO = REG+'h1c,
	MACHI = REG+'h20, UDATA = REG+'h24, UDATA2 = REG+'h28, RXLVL = REG+'h2c, TXFREE = REG+'h30, UCFG = REG+'h34, UERR = REG+'h38,
	IRQEN = REG+'h3c, IRQPEND = REG+'h40, RXMARK = REG+'h44;
localparam RDP = 16'h4000, RAP = 16'h4002;

task reset;
	begin
		rst = 1; h_rst_n = 0; repeat (20) @(posedge c114);
		h_rst_n = 1; repeat (20) @(posedge c114);
		@(negedge clk) rst = 0; repeat (4) @(negedge clk);
	end
endtask

// data_out must be 0 when the card is not read: it is ORed onto the CPU's data bus
reg [2:0] was = 0;
always @(posedge clk) begin
	was <= {was[1:0], sel && rd};
	if (was == 0 && !(sel && rd) && $time > 1000) if (dout !== 16'd0) begin errors = errors + 1; $display("%0t FAIL data_out %h without a read", $time, dout); end
end

// an Amiga write counts once, however long its strobe is
reg cw_last = 0;
always @(posedge clk) begin
	cw_last <= dut.chip_wr;
	if (dut.chip_wr && cw_last) begin errors = errors + 1; if (errors < 30) $display("%0t FAIL a write that counts twice", $time); end
end

// ------------------------------------------------------------------ registers
integer i, j, k, off;
reg [31:0] w;
integer same [0:5];
reg mix = 0;
always @(posedge clk) if (mix && dut.ram_h.a_en && dut.ram_h.b_en && dut.ram_h.a_addr == dut.ram_h.b_addr) begin
	if (dut.ram_h.a_we && !dut.ram_h.b_we) same[4] = same[4] + 1;
	if (dut.ram_h.b_we && !dut.ram_h.a_we && rd) same[5] = same[5] + 1;
end
reg [15:0] shadow [0:16383];
reg [15:0] r, r2;
task t_regs;
	begin
		hck("ID", ID, 16'ha265);
		hck("EVENT after reset", EV, 16'h0010);
		hck("CSR0 after reset", CSR0, 16'h0004);
		ack("RAP after reset", RAP, 0); ack("RDP after reset", RDP, 16'h0004);
		hw(EV, 16'h001f); hck("EVENT taken", EV, 0);
		// reset values of the serial part
		hck("RXLVL", RXLVL, 0); hck("TXFREE", TXFREE, 16'h0800); hck("UERR", UERR, 0); hck("IRQEN", IRQEN, 0); ck("txd_ena", txd_ena, 0);
		// CSR1-3: masks, only while STOP
		acsr(1, 16'hffff); acsr(2, 16'hffff); acsr(3, 16'hffff);
		hck("CSR1 mask", CSR1, 16'hfffe); hck("CSR2 mask", CSR2, 16'h00ff); hck("CSR3 mask", CSR3, 16'h0007);
		ack("CSR3", RDP, 16'h0007); aw(RAP, 2); ack("CSR2", RDP, 16'h00ff); aw(RAP, 16'hfffd); ack("RAP 2 bits", RAP, 1); ack("CSR1", RDP, 16'hfffe);
		acsr(1, 16'h1234); acsr(2, 16'hab56);
		// bytes to the chip do nothing and read 0
		am(1, RDP, 16'hffff, 2'b10, junk); am(1, RDP, 16'hffff, 2'b01, junk); am(1, RAP, 0, 2'b01, junk); am(1, RAP, 0, 2'b10, junk);
		ack("RAP after bytes", RAP, 2); hck("CSR2 after bytes", CSR2, 16'h0056);
		am(0, RDP, 0, 2'b10, av); ck("RDP byte read", av, 0); am(0, RAP, 0, 2'b01, av); ck("RAP byte read", av, 0);
		am(1, 16'h0000, 16'hffff, 2'b11, junk); aw(16'h4004, 16'hffff); aw(16'h2000, 16'hffff); hck("other addresses", CSR2, 16'h0056);
		ack("$4004", 16'h4004, 0); ack("$2000", 16'h2000, 0); ack("$7FFE", 16'h7ffe, 0);
		// INIT + STRT, the firmware's answer, the interrupt
		acsr(0, 16'h0043);
		ack("CSR0, INIT not taken yet", RDP, 16'h0044);
		hck("EVENT INIT STRT", EV, 16'h0003); hw(EV, 16'h0003);
		hw(CSR0C, 16'h0004); hw(CSR0, 16'h0133); ck("INT2", irq, 1);
		ack("CSR0 IDON", RDP, 16'h01f3); hck("CSR0 IDON", CSR0, 16'h01f3);
		// STOP is off: CSR1 to 3 keep
		acsr(1, 16'hffff); acsr(2, 16'hffff); acsr(3, 0); hck("CSR1 running", CSR1, 16'h1234); hck("CSR2 running", CSR2, 16'h0056); hck("CSR3 running", CSR3, 7);
		aw(RAP, 0);
		aw(RDP, 16'h0140); ack("IDON cleared", RDP, 16'h0073); ck("INT2 off", irq, 0);
		// each flag: ERR, INTR, INT2, write 1 to clear
		for (i = 8; i < 15; i = i + 1) begin
			hw(CSR0, 1 << i);
			r = 16'h0073 | (1 << i) | (i >= 11 ? 16'h8000 : 0) | (i != 13 ? 16'h0080 : 0);
			ack("flag", RDP, r); ck("flag INT2", irq, i != 13);
			aw(RDP, 16'h7f40 & ~(1 << i)); ack("flag, others written", RDP, r);
			aw(RDP, 1 << i); ack("flag cleared, INEA off", RDP, 16'h0033); ck("INT2 off", irq, 0);
			hw(CSR0, 1 << i); ck("INT2 masked", irq, 0); hw(CSR0C, 1 << i); aw(RDP, 16'h0040); ack("CSR0C", RDP, 16'h0073);
		end
		hw(CSR0, 16'h80cc); ack("CSR0 bits the firmware has not", RDP, 16'h0073);
		// STRT again and TDMD; STOP takes the events back, clears CSR3, keeps RAP
		aw(RDP, 16'h004a); hck("EVENT TDMD STRT", EV, 16'h000a); ack("TDMD reads 0", RDP, 16'h0073);
		hw(CSR0, 16'h7f00);
		aw(RDP, 16'h004f); ack("STOP", RDP, 16'h0004); hck("EVENT STOP", EV, 16'h0004); hck("CSR3 after STOP", CSR3, 0); hck("CSR1 after STOP", CSR1, 16'h1234); hck("CSR2 after STOP", CSR2, 16'h0056);
		// the firmware is behind: nothing of it arrives until it takes the STOP
		hw(CSR0, 16'h7f33); hw(CSR0C, 16'h0004); ack("late CSR0 write", RDP, 16'h0004);
		aw(RDP, 16'h0001); hck("INIT behind STOP", EV, 16'h0005); hw(EV, 16'h0004); hw(CSR0C, 16'h0004); hw(CSR0, 16'h0101); ack("after the STOP", RDP, 16'h0181);
		hw(EV, 16'h001f);
		aw(RDP, 16'h0104); hw(EV, 16'h0004); ack("STOP with IDON", RDP, 16'h0004);
		aw(RDP, 16'h0047); hck("STOP INIT STRT when stopped", EV, 16'h0004); ack("INEA with STOP when stopped", RDP, 16'h0044);
		// STOP when stopped takes back a pending INIT, STRT and TDMD
		hw(EV, 16'h0004); aw(RDP, 16'h000b); hck("pending, stopped", EV, 16'h000b); aw(RDP, 16'h0004); hck("second STOP takes them back", EV, 16'h0004); hw(EV, 16'h0004);
		// the firmware has read INIT; STOP and a new INIT, STRT, TDMD come; its late clear must not take the new ones
		aw(RDP, 16'h0001); hck("INIT read", EV, 16'h0001); aw(RDP, 16'h0004); aw(RDP, 16'h0001); hw(EV, 16'h0001); hck("new INIT stays", EV, 16'h0005);
		aw(RDP, 16'h000a); hw(EV, 16'h000b); hck("new STRT TDMD stay", EV, 16'h000f); hw(EV, 16'h001f); hck("only STOP taken", EV, 16'h000b); hw(EV, 16'h000b); hck("then the others", EV, 0);
		@(negedge clk) rst = 1; repeat (4) @(negedge clk); rst = 0; repeat (2) @(negedge clk);
		aw(RDP, 16'h000b); hw(EV, 16'h000b); hck("behind a card reset", EV, 16'h001b); hw(EV, 16'h0010); hck("card reset taken", EV, 16'h000b);
		// only the STOP that goes from 0 to 1 clears CSR3
		acsr(3, 5); aw(RAP, 0); aw(RDP, 16'h0004); hck("CSR3, STOP when stopped", CSR3, 5); hw(EV, 16'h0004);
		// the chip and the ROM at their own addresses only
		acsr(1, 16'h1234);
		for (i = 2; i < 15; i = i + 1) begin
			k = RDP ^ (1 << i); if (k >= 64) begin ack("RDP elsewhere", k, 0); aw(k, 16'hffff); ack("RAP elsewhere", k + 2, 0); aw(k + 2, 3); end
			if (i > 5 && i != 14) begin am(0, 1 << i, 0, 2'b10, av); ck("ROM elsewhere", av, 0); end
		end
		am(0, RDP, 0, 2'b10, av); ck("RDP byte", av, 0); ack("RAP kept", RAP, 1); hck("CSR1 kept", CSR1, 16'h1234);
		// INIT does not touch CSR3
		hw(EV, 16'h001f); acsr(3, 5); acsr(0, 1); hck("CSR3 after INIT", CSR3, 5);
		// card reset: registers, one event; MAC, IRQEN, UCFG and card RAM stay
		hw(MACLO, 16'h3c5a); hw(MACHI, 16'hff96); hw(IRQEN, 16'hfff8); hck("IRQEN 3 bits", IRQEN, 0); hw(IRQEN, 1); hw(UCFG, 16'h0043);
		aw(16'h8000, 16'hcafe); aw(RAP, 3); hw(EV, 16'h001f);
		@(negedge clk) rst = 1; repeat (10) @(negedge clk);
		hck("EVENT in reset", EV, 16'h0010); ck("h_irq", h_irq, 1); hw(EV, 16'h0010); hck("event once per reset", EV, 0); hw(CSR0, 16'h7f00); hck("CSR0 in reset", CSR0, 4);
		@(negedge clk) rst = 0; repeat (4) @(negedge clk);
		hck("EVENT after reset", EV, 0); ack("RAP reset", RAP, 0); hck("CSR1 reset", CSR1, 0); hck("CSR2 reset", CSR2, 0); hck("CSR3 reset", CSR3, 0);
		hck("IRQEN stays", IRQEN, 1); ck("UCFG stays", txd_ena, 1); ack("RAM stays", 16'h8000, 16'hcafe);
		// the ROM copy: UAE's config[], bytes only
		for (i = 0; i < 64; i = i + 1) begin
			case (i)
				0: r = 'hc0; 2: r = 'h10; 4: r = 'h8f; 'h12: r = 'hdf; 'h16: r = 'hdf; 'h18: r = 'hef;
				'h1c: r = 'h6f; 'h1e: r = 'h9f; 'h20: r = 'hcf; 'h22: r = 'h3f; 'h24: r = 'haf; 'h26: r = 'h5f; default: r = 'hff;
			endcase
			am(0, i, 0, i[0] ? 2'b01 : 2'b10, av); ck("ROM byte", i[0] ? av[7:0] : av[15:8], r);
			ack("ROM word", i & ~1, 0);
		end
		am(0, 16'h0040, 0, 2'b10, av); ck("$40", av, 0);
		// card RAM: every address line, bytes, both sides at once
		for (i = 0; i < 16384; i = i + 1) begin shadow[i] = 0; dut.ram_h.mem[i] = 0; dut.ram_l.mem[i] = 0; end   // as the FPGA starts it
		for (i = 0; i < 15; i = i + 1) begin k = i ? 1 << (i-1) : 0; shadow[k] = $random(seed); if (i[0]) aw(16'h8000 + 2*k, shadow[k]); else hw(4*k, shadow[k]); end
		for (i = 0; i < 15; i = i + 1) begin k = i ? 1 << (i-1) : 0; ack("RAM address lines", 16'h8000 + 2*k, shadow[k]); hck("RAM address lines", 4*k, shadow[k]); end
		am(1, 16'h8000, 16'h1122, 2'b10, junk); am(1, 16'hfffe, 16'h3344, 2'b11, junk); am(1, 16'hfffe, 16'h5566, 2'b01, junk);
		hck("RAM high byte", 0, {8'h11, shadow[0][7:0]}); hck("RAM low byte", 17'hfffc, 16'h3366); shadow[0][15:8] = 8'h11; shadow[16383] = 16'h3366;
		fork
			for (i = 0; i < 3000; i = i + 1) begin       // even words the Amiga's, odd ones the firmware's; each reads the other's too
				k = ($random(seed) & 62); r = $random(seed);
				if (r[0]) begin shadow[k] = r; aw(16'h8000 + 2*k, r); end
				ar(16'h8000 + 2*k, av); if (av !== shadow[k]) ck("RAM Amiga", av, shadow[k]);
			end
			for (j = 0; j < 3000; j = j + 1) begin
				r2 = $random(seed);
				if (r2[15]) hr({r2[5:1], 1'b0, 2'b00}, hv);
				else begin
					shadow[{r2[5:1], 1'b1}] = r2; hw({r2[5:1], 1'b1, 2'b00}, r2); hr({r2[5:1], 1'b1, 2'b00}, hv); ck("RAM host", hv, r2);
				end
			end
		join
		for (i = 0; i < 16384; i = i + 1) begin hr(4*i, hv); if (hv !== shadow[i]) ck("RAM, all of it", hv, shadow[i]); end
		// one side reads a word while the other writes it: the old or the new value
		for (i = 0; i < 6; i = i + 1) same[i] = 0;
		mix = 1; aw(16'h9000, 16'h5555);
		for (j = 0; j < 400; j = j + 1) begin
			r = $random(seed); r2 = shadow[2048]; shadow[2048] = r; k = $random(seed) & 63;
			fork
				if (j[0]) begin repeat (32) @(posedge c114); aw(16'h9000, r); end else begin repeat (32) @(posedge c114); ar(16'h9000, av); end
				begin repeat (k) @(posedge c114); if (j[0]) hr(17'h2000, hv); else hw(17'h2000, r); end
			join
			if (j == 0) r2 = 16'h5555;
			w = j[0] ? hv : av; if (w[15:0] !== r && w[15:0] !== r2) ck("read beside a write", w[15:0], r); 
			ack("written", 16'h9000, r);
		end
		mix = 0; ck("same clock, host reads", same[4] > 2, 1); ck("same clock, Amiga reads", same[5] > 2, 1);
	end
endtask

// ------------------------------------------------------------------ races, against the contract as rules in order
reg  [15:0] m = 16'h0004, mev = 0;
reg         mon = 0, mrst = 0, held;
reg  [15:0] fs, fc, n;
wire        a_wr = dut.chip_wr && !addr[1] && dut.rap == 0;                         // when it happens: the design's strobes; what happens: the ports
wire        f_wr = dut.reg_wr;
always @(negedge clk) if (mon) begin
	#10;                                                                            // the strobes for the coming edge are up
	ck("model CSR0", dut.csr0 & 16'h7f7f, m);
	ck("model EVENT", dut.ev, mev);
	// the coming clock
	held = mev[2] || mev[4];
	fs = f_wr && h_addr[6:2] == 2 && !held ? h_d & 16'h7f33 : 0;
	fc = f_wr && h_addr[6:2] == 3 && !held ? h_d & 16'h7f37 : 0;
	n = m & ~fc;
	if (a_wr) n = (n & ~(din & 16'h7f00) & ~16'h0040) | (din & 16'h0040);
	n = n | fs;
	if (a_wr && din[2]) n = m[2] ? n | 4 : 4;
	if (f_wr && h_addr[6:2] == 1) mev = mev & ~(held ? h_d & 16'h0014 : h_d);
	if (a_wr) mev = din[2] ? (mev & 16) | 4 : mev | (din & 11);
	if (a_wr && f_wr) case (h_addr[6:2])
		1: same[din[2] ? 0 : 1] = same[din[2] ? 0 : 1] + 1;
		2: same[din[2] ? 2 : 3] = same[din[2] ? 2 : 3] + 1;
		3: same[din[2] ? 4 : 5] = same[din[2] ? 4 : 5] + 1;
	endcase
	if (rst) begin n = 4; mev = mev & 16; if (!mrst) mev = 16; end
	mrst = rst;
	m = n;
end
// one pair: a firmware write <off> clk_114 after an Amiga write of CSR0 began
task pair(input [15:0] ad, input [16:0] ha, input [15:0] hd);
	fork
		begin repeat (40) @(posedge c114); aw(RDP, ad); end
		begin repeat (off) @(posedge c114); hw(ha, hd); end
	join
endtask
task prepare(input [15:0] e);                                                      // running, no event but e
	begin
		hw(EV, 16'h14); hw(EV, 16'h1f); hw(CSR0C, 16'h7f37); hw(CSR0, 16'h0033); aw(RDP, 16'h0040 | e);
	end
endtask
task t_race;
	begin
		for (i = 0; i < 6; i = i + 1) same[i] = 0;
		hw(EV, 16'h1f); aw(RAP, 0);
		@(posedge clk); m = 4; mev = 0; mon = 1;
		for (off = 20; off < 72; off = off + 1) begin
			// point 1 of section 6: the firmware takes a STOP while the Amiga stops again
			prepare(16'h0004); hw(CSR0C, 16'h0004);
			pair(16'h0004, EV, 16'h0004);
			hr(EV, hv);
			if (dut.ev[2]) begin hw(CSR0, 16'h0100); hw(CSR0C, 16'h0004); ack("firmware behind a second STOP", RDP, 16'h0004); end
			// section 6, 8: INIT read; STOP, a new INIT, and the firmware's clear of the first at every distance
			prepare(16'h0000); aw(RDP, 16'h0041);
			fork
				begin repeat (40) @(posedge c114); aw(RDP, 16'h0004); aw(RDP, 16'h0001); end
				begin repeat (2*off - 20) @(posedge c114); hw(EV, 16'h0001); end
			join
			hck("INIT behind a STOP", EV, 16'h0005);
			// a STOP against the end of an INIT
			prepare(16'h0000);
			pair(16'h0004, CSR0, 16'h0133); ack("STOP against IDON", RDP, 16'h0004); hck("STOP seen", EV, 16'h0004);
			prepare(16'h0004); hw(EV, 4); hck("stopped", CSR0, 16'h0004);
			pair(16'h0004, CSR0C, 16'h0004); hr(CSR0, hv); ck("STOP against its clearing", hv[2], 1);
			// events against being taken: none is lost
			prepare(16'h0000); pair(16'h0048, EV, 16'h0008); hr(EV, hv);
			// flags: the Amiga clears one while the firmware sets it and another
			prepare(16'h0000); hw(CSR0, 16'h0200);
			pair(16'h0240, CSR0, 16'h0600); ar(RDP, av); ck("RINT beside TINT cleared", av & 16'h0400, 16'h0400);
			prepare(16'h0000); hw(CSR0, 16'h0600);
			pair(16'h0240, CSR0C, 16'h0400); ack("both clear", RDP, 16'h0073);
			prepare(16'h0000); pair(16'h0000, CSR0, 16'h0100); ack("INEA off beside IDON", RDP, 16'h01b3);
		end
		fork
			for (i = 0; i < 6000; i = i + 1) begin
				w = $random(seed); r = $random(seed);
				if (w[7:0] == 0) begin @(negedge clk) rst = 1; repeat (3) @(negedge clk); rst = 0; end
				else aw(w[10:8] == 0 ? 16'h4004 : RDP, w[11] ? r : r & ~16'h0004);
				repeat (w[15:12]) @(posedge c114);
			end
			for (j = 0; j < 9000; j = j + 1) begin
				k = $random(seed);
				if (k[1:0] == 0) begin hr(EV, hv); hw(EV, hv); end else hw(k[1:0] == 3 ? EV : k[1:0] == 2 ? CSR0 : CSR0C, k[31:16]);
				repeat (k[6:2]) @(posedge c114);
			end
		join
		mon = 0;
		$display("in one clock: STOP and EVENT %0d, other and EVENT %0d, STOP and CSR0 %0d, other and CSR0 %0d, STOP and CSR0C %0d, other and CSR0C %0d",
			same[0], same[1], same[2], same[3], same[4], same[5]);
		for (i = 0; i < 6; i = i + 1) ck("race covered", same[i] > 10, 1);
	end
endtask

// ------------------------------------------------------------------ serial line
real        rbit = 500.0, tbit = 500.0;                                             // a bit of the far side's, sending and receiving, ns
reg   [7:0] sent [0:8191], got [0:8191];
integer     ngot = 0, nwrong = 0;
task sbyte(input [7:0] b, input stop);
	integer q;
	begin
		rxd = 0; #(rbit);
		for (q = 0; q < 8; q = q + 1) begin rxd = b[q]; #(rbit); end
		rxd = stop; #(rbit); 
	end
endtask
reg listen = 0;
reg [7:0] rb;
integer rk;
initial forever begin                                                              // the far side's receiver
	wait (listen); @(negedge txd);
	#(tbit * 0.5); if (txd !== 0) nwrong = nwrong + 1;
	for (rk = 0; rk < 8; rk = rk + 1) begin #(tbit); rb[rk] = txd; end
	#(tbit); if (txd !== 1) nwrong = nwrong + 1;
	got[ngot & 8191] = rb; ngot = ngot + 1;
end

task line(input [10:0] step, input real err, input integer count);                 // both ways at once, back to back
	integer a, b, c, lv;
	real    t0, t1;
	begin
		hw(UCFG, {4'd0, step, 1'b1}); hw(RXLVL, 1); hw(UERR, 0);
		rbit = 8192.0 / step * 35.2616 * (1.0 + err); tbit = rbit; ngot = 0; nwrong = 0; listen = 1;
		for (a = 0; a < count; a = a + 1) sent[a] = $random(seed);
		b = 0; c = 0;
		fork
			begin for (a = 0; a < count; a = a + 1) sbyte(sent[a], 1); end
			while (c < count) begin
				hr(TXFREE, hv);
				if (c[0] || c + 1 == count) begin if (hv[11:0] >= 1) begin hw(UDATA, {8'h55, sent[c] ^ 8'h3c}); c = c + 1; end end
				else if (hv[11:0] >= 2) begin hw(UDATA2, {sent[c] ^ 8'h3c, sent[c+1] ^ 8'h3c}); c = c + 2; end
				// receive, by two or by one, also when there is nothing
				hr(RXLVL, hv); lv = hv;
				if (lv >= 2) begin hr(UDATA2, hv); ck("received, two", hv, {sent[b], sent[b+1]}); b = b + 2; end
				else begin hr(UDATA, hv); if (hv[8]) begin ck("received, one", hv[7:0], sent[b]); b = b + 1; end else if (lv != 0) ck("byte lost", 0, 1); end
			end
		join
		while (b < count) begin hr(UDATA, hv); if (hv[8]) begin ck("received", hv[7:0], sent[b]); b = b + 1; end else if (!hv[8] && dut.rx_lvl == 0 && dut.uart.rx_idle) begin ck("bytes missing", b, count); b = count; end end
		wait (!dut.tx_busy); #(3 * tbit);
		listen = 0;
		ck("bytes sent", ngot, count); ck("start and stop bits", nwrong, 0);
		for (a = 0; a < count; a = a + 1) if (got[a] !== (sent[a] ^ 8'h3c)) ck("sent", got[a], sent[a] ^ 8'h3c);
		hck("UERR", UERR, 0);
		$display("line: step %0d, far side %0.1f %% slower, %0d bytes both ways, errors %0d", step, err * 100.0, count, errors);
	end
endtask

real ta, tb;
task t_uart;
	begin
		hw(EV, 16'h1f);
		// as after reset: 115,200 baud comes in, the sender is off and the pin the debug UART's
		rbit = 8680.6; sbyte(8'h7e, 1); sbyte(8'ha5, 1); hck("two at 115200", UDATA2, 16'h7ea5); hw(UDATA, 8'h11);
		hck("sender off", TXFREE, 16'h0800); ck("txd idle", {txd, txd_ena}, 2'b10);
		hr(UDATA, hv); ck("UDATA empty", hv[15:8], 0);
		// the bit length
		hw(UCFG, 16'h0043); fork hw(UDATA, 8'h55); begin @(negedge txd) ta = $realtime; repeat (4) @(negedge txd); tb = $realtime; end join
		$display("33: %0.0f baud", 8.0e9 / (tb - ta)); ck("115,200 within 1 %", 8.0e9 / (tb - ta) > 114048 && 8.0e9 / (tb - ta) < 116352, 1);
		hr(TXFREE, hv); ck("busy", hv[15], 1); wait (!dut.tx_busy); ck("stop bit whole", $realtime - tb > 1.95 * 8680, 1); hck("line free", TXFREE, 16'h0800);
		hw(UCFG, 578 * 2 + 1); fork hw(UDATA, 8'h55); begin @(negedge txd) ta = $realtime; repeat (4) @(negedge txd); tb = $realtime; end join
		$display("578: %0.0f baud", 8.0e9 / (tb - ta)); ck("2 M within 1 %", 8.0e9 / (tb - ta) > 1.98e6 && 8.0e9 / (tb - ta) < 2.02e6, 1);
		wait (!dut.tx_busy);
		line(578, 0.0, 600); line(578, 0.02, 600); line(578, -0.02, 600); line(33, 0.02, 40); line(33, -0.02, 40);
		// interrupts: level, idle line, send FIFO below half, enable
		hw(UCFG, 578 * 2 + 1); rbit = 499.8; hw(IRQEN, 2); hw(RXMARK, 3);
		sbyte(1, 1); #(rbit * 15); hck("idle too early", IRQPEND, 4); ck("h_irq", h_irq, 0); #(rbit * 8); hck("idle line", IRQPEND, 6); ck("h_irq", h_irq, 1);
		sbyte(2, 1); hck("a byte ends idle", IRQPEND, 4); sbyte(3, 1); hck("RXMARK", IRQPEND, 6); hck("three", RXLVL, 3);
		hck("two of three", UDATA2, 16'h0102); hck("under the mark", IRQPEND, 4); hck("UDATA2 with one takes none", RXLVL, 1); hr(UDATA2, hv); hck("still there", RXLVL, 1);
		hck("one", UDATA, 16'h0103); #(rbit * 30); hck("idle and empty", IRQPEND, 4);
		hw(IRQEN, 4); ck("h_irq send", h_irq, 1); hw(IRQEN, 0); repeat (4) @(posedge clk); ck("h_irq off", h_irq, 0);
		hw(RXMARK, 0); hck("mark 0 and empty", IRQPEND, 4);
		// errors: no stop bit, a long break, a spike
		sbyte(8'hff, 1); sbyte(8'h42, 0); rxd = 0; #(rbit * 40); rxd = 1; #(rbit * 3); hck("framing error once", UERR, 16'h0100); hck("byte dropped", RXLVL, 1);
		rxd = 0; #(rbit * 0.25); rxd = 1; #(rbit * 12); hck("spike", RXLVL, 1); hck("spike no error", UERR, 16'h0100); sbyte(8'h43, 1); hck("after it", RXLVL, 2);
		hw(RXLVL, 0); hck("RXLVL written 0", RXLVL, 2); hw(RXLVL, 1); hck("flush", RXLVL, 0); hw(UERR, 0); hck("UERR cleared", UERR, 0);
		// full FIFOs, at seven megabaud
		hw(UCFG, 2047 * 2 + 1); rbit = 8192.0 / 2047 * 35.2616;
		for (i = 0; i < 4096 + 300; i = i + 1) begin sent[i] = $random(seed); sbyte(sent[i], 1); if (i == 4105) begin #100 hck("10 lost", UERR, 16'h000a); end end
		hck("full", RXLVL, 16'h1000); hck("lost, saturated", UERR, 16'h00ff);
		for (i = 0; i < 4096; i = i + 2) hck("full, content", UDATA2, {sent[i], sent[i+1]});
		hck("empty", RXLVL, 0);
		for (i = 0; i < 300; i = i + 1) begin sbyte(8'h80, 0); rxd = 1; #(rbit * 2); end hck("framing errors saturate", UERR, 16'hffff);
		hw(UCFG, 1); hw(UDATA, 8'hee);                                                  // step 0: the line stands still
		for (i = 0; i < 2046; i = i + 1) begin hw(UDATA, i * 7); if (i == 1022) hck("half", IRQPEND & 'h1ffff, 0); if (i == 1021) hck("below half", IRQPEND, 4); end
		hck("one free", TXFREE, 16'h8001); hw(UDATA2, {8'(2046 * 7), 8'hdd});               // the first byte goes in, the second is lost
		hck("send full", TXFREE, 16'h8000); hw(UDATA2, 16'hdead); hck("send full", TXFREE, 16'h8000);
		tbit = rbit; ngot = 0; nwrong = 0; listen = 1; hw(UCFG, 2047 * 2 + 1); wait (!dut.tx_busy); #(tbit * 3) listen = 0;
		ck("sent from full", ngot, 2048); ck("first", got[0], 8'hee); for (i = 0; i < 2047; i = i + 1) if (got[i+1] !== ((i * 7) & 255)) ck("sent content", got[i+1], (i * 7) & 255);
		// off: what waits is thrown away
		hw(UCFG, 1); hw(UDATA2, 0); hw(UCFG, 0); hck("off empties", TXFREE, 16'h0800); ck("txd high", txd, 1);
	end
endtask

reg [8*8-1:0] t;
integer sk;
initial begin
	if ($value$plusargs("SKEW=%d", sk)) skew = sk / 1000.0;
	if (!$value$plusargs("T=%s", t)) t = "regs";
	repeat (4) @(posedge clk);
	reset;
	case (t) "regs": t_regs; "race": t_race; "uart": t_uart; default: errors = 1; endcase
	$display("NET CARD %0s: %0s, %0d checks, %0d errors", errors == 0 && checks > 50 ? "PASS" : "FAIL", t, checks, errors);
	$finish;
end
initial begin #60_000_000; $display("NET CARD FAIL: %0s hangs", t); $finish; end
endmodule
