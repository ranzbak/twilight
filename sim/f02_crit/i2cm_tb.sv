// Critic's bench of 8edf6679: one i2c_master_mmio with the firmware's call sequences (fw/ctrl/i2c.c, audio.c, adv7511.c, cec.c) in random order, on a
// bus with some devices, some absent addresses and, +other, a second master.  What is on the bus is written to stdout as text, one transfer a line, and
// what the reads return; i2cm.sh compares the texts of the old and the new module.  Timing (smallest values in clocks) goes to the last line.
`timescale 1ns/1ps
module i2cm_tb;
	logic clk = 0, rst = 1; always #5 clk = !clk;
	logic [15:0] d = 0, q; logic req = 0, wr = 0, sel = 0, isel = 0; logic [31:2] addr = 0; wire scl_o, scl_t, sda_o, sda_t, irq;
	logic s_sda = 0, s_scl = 0, o_sda = 0, o_scl = 0;
	wire scl = (scl_t || scl_o) && !s_scl && !o_scl && e_scl, sda = (sda_t || sda_o) && !s_sda && !o_sda && e_sda;
	wire e_scl, e_sda; logic e_rst = 1; i2c_sender boot (.clk, .rst(e_rst), .scl_i(scl), .sda_i(sda), .scl_t(e_scl), .sda_t(e_sda));      // +sender: the start-up table
	i2c_master_mmio dut (.clk, .rst, .d, .q, .interrupt(irq), .addr, .i2c_select(sel), .interrupt_select(isel), .req, .wr,
		.scl_i(scl), .scl_o, .scl_t, .sda_i(sda), .sda_o, .sda_t, .ext_int(1'b0));
	logic [31:0] rng; int seed = 1, ops = 300; logic stretch = 0, other = 0;
	function automatic int rnd(int n); rng = rng * 32'd1664525 + 32'd1013904223; return int'(rng[31:8] % n); endfunction

	// devices: 72/7E/78 (HDMI), 20 (audio); 40 and A0 are absent.  Register files with an increasing pointer
	logic [7:0] mem [0:3][0:255]; logic [7:0] sh = 0, ptr = 0, tx = 0; int n = 0, dev = 0; logic bus = 0, rdm = 0, adr = 0, ok = 0, fst = 0, pc = 1, pd = 1; string line = "";
	int t = 0, tfall = 0, trise = 0, tsda = 0, tstop = -100000, tstart = 0, mlo = 999999, mhi = 999999, msu = 999999, mhd = 999999, mst = 999999, msp = 999999, mfree = 999999, per = 999999, pr = 0;
	function automatic int which(logic [7:0] a); case (a[7:1]) 7'h39: return 0; 7'h3f: return 1; 7'h3c: return 2; 7'h10: return 3; default: return -1; endcase endfunction
	int bt = -9999, ft = -9999; logic pe = 1, pf = 1;
	always @(negedge clk) begin      // two STARTs: how far apart
		if (scl && pe && !e_sda && !bus) bt = t; if (scl && pf && !sda_t && !bus) ft = t; pe = e_sda; pf = sda_t;
	end
	always @(negedge clk) if (!e_rst && bt > 0 && ft > 0 && bt - ft < 50 && ft - bt < 50) begin $display("NEAR %0d", bt - ft); bt = -9999; end
	always @(negedge clk) begin
		t++;
		if (pc && scl && pd && !sda) begin if (!bus && t - tstop < mfree) mfree = t - tstop; if (!bus) line = ""; line = {line, bus ? " Sr" : "S"}; bus = 1; n = 0; adr = 1; rdm = 0; tstart = t; s_sda = 0; end
		else if (pc && scl && !pd && sda) begin $display("BUS %s%s P", line, n > 1 ? " ?" : ""); line = ""; bus = 0; n = 0; tstop = t; if (t - trise < msp) msp = t - trise; rdm = 0; s_sda = 0; end
		else if (!pc && scl) begin
			if (bus) begin if (t - tfall < mlo) mlo = t - tfall; if (t - tsda < msu) msu = t - tsda; if (pr != 0 && n > 0 && t - pr < per) per = t - pr; end
			trise = t; pr = t;
			if (bus) begin n++; if (n <= 8) sh = {sh[6:0], sda}; else line = {line, sda ? "n" : "a"}; end
		end else if (pc && !scl) begin
			if (bus) begin if (n > 0 && t - trise < mhi) mhi = t - trise; if (n == 0 && t - tstart < mst) mst = t - tstart; end
			tfall = t;
			if (bus) begin
				s_sda = 0;
				if (n == 8) begin
					line = {line, $sformatf(" %h", sh)};
					if (adr) begin dev = which(sh); ok = dev >= 0; fst = 1; rdm = sh[0]; s_sda = ok; end
					else if (!rdm) begin s_sda = ok; if (ok) begin if (fst) ptr = sh; else begin mem[dev][ptr] = sh; ptr++; end fst = 0; end end
				end else if (n == 9) begin n = 0; adr = 0; if (rdm && sda) ok = 0; end
				if (rdm && ok && !adr && n < 8) begin if (n == 0) begin tx = mem[dev][ptr]; ptr++; end s_sda = !tx[7 - n]; end
			end
			if (stretch && $urandom_range(3) == 0) fork begin s_scl = 1; repeat ($urandom_range(300) + 1) @(negedge clk); s_scl = 0; end join_none
		end
		if (pd != sda) begin if (!scl && bus && t - tfall < mhd && t != tfall) mhd = t - tfall; tsda = t; end
		pc = scl; pd = sda;
	end

	task acc(input logic w, input logic [1:0] a, input logic [15:0] v, output logic [15:0] r);
		int h; h = $urandom_range(3); @(posedge clk) #1; addr = a; wr = w; d = v; sel = 1; req = 1; repeat (1 + h) @(posedge clk) #1; if (h == 0) begin req = 0; @(posedge clk) #1; end r = q; req = 0; sel = 0; wr = 0;
		repeat (2 + $urandom_range(12)) @(posedge clk) #1;
	endtask
	logic [15:0] x; task cmd(input logic [4:0] c, input logic [7:0] v); acc(1, 0, {3'd0, c, v}, x); endtask
	int late = 0, g1, g2;
	task idle; int g; g = 0; do begin acc(0, 1, 0, x); g++; end while (x[4] && g < 20000); if (g >= 20000) begin late++; $display("TIMEOUT"); end endtask
	task rd(input logic [7:0] dv, r); int g; cmd('h0b, dv); cmd('h02, r); cmd('h11, 0); idle; g = 0; do begin acc(0, 1, 0, x); g++; end while (x[2] && g < 2000); acc(0, 0, 0, x); $display("READ %h %h = %h%s", dv, r, x[7:0], g >= 2000 ? " none" : ""); acc(0, 1, 0, x); if (!x[2]) $display("STILL A BYTE"); endtask
	logic [7:0] dl [0:5] = '{8'h72, 8'h7e, 8'h78, 8'h20, 8'h40, 8'ha0}; logic [7:0] a, r, v;
	// the second master: START, one byte's clocks, STOP, when it sees the bus free
	task second; int c; begin c = 0; while (c < 140) begin @(negedge clk); c = scl && sda && !bus ? c + 1 : 0; end o_sda = 1; for (int i = 0; i < 130; i++) begin if (!sda_t) begin $display("BOTH their STARTs are %0d clocks apart", i); break; end @(negedge clk); end
		for (int i = 0; i < 9; i++) begin o_scl = 1; repeat (30) @(negedge clk); o_sda = i[0]; repeat (30) @(negedge clk); o_scl = 0; repeat (70) @(negedge clk); end
		o_scl = 1; repeat (30) @(negedge clk); o_sda = 1; repeat (30) @(negedge clk); o_scl = 0; repeat (70) @(negedge clk); o_sda = 0; end endtask
	initial begin
		void'($value$plusargs("s=%d", seed)); void'($value$plusargs("ops=%d", ops)); stretch = $test$plusargs("stretch"); other = $test$plusargs("other"); rng = seed; void'($urandom(seed));
		for (int i = 0; i < 4; i++) for (int j = 0; j < 256; j++) mem[i][j] = 8'(j * 7 + i * 31 + 1);
		repeat (20) @(posedge clk) #1; rst = 0; repeat (20) @(posedge clk) #1;
		cmd('h0c, 'h20); cmd('h0d, 0);
		if ($test$plusargs("sender")) begin   // both real masters at once: the firmware writes and reads 7E while the table goes out
			e_rst = 0;
			for (int k = 0; k < ops; k++) begin
				repeat (rnd(6000)) @(posedge clk) #1; r = 8'(rnd(256)); v = 8'(k);
				cmd('h0b, 'h7e); cmd('h02, r); cmd('h02, v); cmd('h05, 0); idle; rd('h7e, r); if (x[7:0] !== x[7:0]) $stop;
			end
			$display("END"); $finish;
		end
		if ($test$plusargs("cut")) begin      // resets in the middle of a transfer, then the firmware's recovery (every second time), a write and a read
			int bad [0:2], stuck, over; bad = '{0, 0, 0}; stuck = 0; over = 0;
			for (int k = 0; k < ops; k++) begin
				a = dl[rnd(4)]; r = 8'(rnd(256)); v = 8'(rnd(256)); cmd('h0b, a); cmd('h02, r);
				if (rnd(2) == 0) cmd('h11, 0); else begin cmd('h02, v); cmd('h02, ~v); cmd('h05, 0); end
				repeat (rnd(5200)) @(posedge clk) #1; rst = 1; repeat (4) @(posedge clk) #1; rst = 0; repeat (4) @(posedge clk) #1; if (s_sda) stuck++;
				cmd('h0c, 'h20); cmd('h0d, 0);
				if (k[0]) begin
					if (k % 8 == 1) begin over++; for (int j = 0; j < 5; j++) begin cmd('h0b, a); cmd('h02, r); cmd('h11, 0); end end   // more than the queue takes
					cmd('h0f, 0); idle; idle;
				end
				cmd('h0b, a); cmd('h02, r); cmd('h02, v); cmd('h05, 0); idle; repeat (1200) @(posedge clk) #1;
				cmd('h0b, a); cmd('h02, r); cmd('h11, 0); idle; acc(0, 0, 0, x);
				if (x[7:0] != v || mem[which(a)][r] != v) begin bad[k % 8 == 1 ? 2 : k & 1]++; if (k[0] && k % 8 != 1) $display("BAD k %0d: %h %h <= %h, read %h, holds %h", k, a, r, v, x[7:0], mem[which(a)][r]); cmd('h0f, 0); idle; end
			end
			$display("CUT %0d resets, SDA held at %0d of them; write and read behind it wrong: %0d without, %0d with the recovery, %0d of %0d with a recovery behind a queue that ran over; timeouts %0d", ops, stuck, bad[0], bad[1], bad[2], over, late); $finish;
		end
		for (int k = 0; k < ops; k++) begin
			a = dl[rnd(6)]; r = 8'(rnd(256)); v = 8'(rnd(256));
			g1 = rnd(3); g2 = rnd(200); if (other && g1 == 0) fork second; join_none
			if (other) repeat (g2) @(posedge clk) #1;
			case (rnd(8))
				0: begin cmd('h0c, 'h20); cmd('h0d, 0); cmd('h0b, 'h20); cmd('h02, r); cmd('h02, v); cmd('h05, 0); if (rnd(2) == 0) rd(a, v); else idle; end   // audio_volume, and a poll behind it without a wait
				1, 2: begin cmd('h0b, a); cmd('h02, r); cmd('h02, v); cmd('h05, 0); idle; end
				3: begin cmd('h0b, a); cmd('h02, r); cmd('h02, v); cmd('h02, ~v); cmd('h05, 0); idle; end
				4: begin if ($test$plusargs("reset")) cmd('h0f, 0); idle; end
				default: rd(a, r);
			endcase
			if (rnd(4) == 0) repeat (rnd(1500)) @(posedge clk) #1;
			wait fork;
		end
		repeat (3000) @(posedge clk); acc(0, 1, 0, x); $display("END status %h, timeouts %0d", x & 16'h00f7 & ~16'h0020, late);
		for (int i = 0; i < 4; i++) begin v = 0; for (int j = 0; j < 256; j++) v = {v[6:0], v[7]} ^ mem[i][j]; $display("device %0d: %h", i, v); end
		$display("TIMING bit %0d low %0d high %0d, data: setup %0d hold %0d, START hold %0d, STOP setup %0d, free %0d", per, mlo, mhi, msu, mhd, mst, msp, mfree);
		$finish;
	end
endmodule
