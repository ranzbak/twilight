// eaga_prog's n and all, for the marks of the CPU's cache (H01): words by the CPU, the Copper and the driver in any order, against
// rules written from eaga.md section 4 and not from the RTL.  Every clock, with all = 0:
//   1  n is ceil(lines x bytes from line to line / 65536) of the registers as written, the driver's screen's too
//   2  that length can be had: the raster has the size, 1 to 127 blocks, no skipping back, no picture on the chipset's lines
//   3  the CPU has written the address's upper half since the driver, a reset or the Copper changed something, and a line or more after it
//   4  grace: 16 clocks for a mode or modulo of the CPU's, 9 for one of the Copper's, 1 for the driver's word
// and  5  it does fall, and rises for no word that changes nothing;  6  nor for the Copper's.
// The raster is eaga_raster with its size taken when the bench says (run by regs.sh reach); its lines are the bench's.
`timescale 1ns/1ps
module reach_tb;
logic clk = 0; always #4 clk = ~clk;
int errors = 0, now = 0, falls = 0, quiet = 0, own_n = 0, drv_n = 0, seen[7];
function int rnd(int n); return int'($urandom_range(n)); endfunction
task bad(string s); if (errors++ < 12) $display("FAIL %s at clock %0d", s, now); endtask

logic rst = 0, prog_n = 0, ena_mm = 0, p_we = 0, t_tgl = 0, we = 0, pic = 0, board = 1;
logic [5:1] p_a = 0, t_a = 0; logic [15:0] p_d = 0, t_d = 0, d = 0; logic [7:1] a = 0; logic [11:0] line = 0;
wire [23:1] start; wire [15:1] stride; wire fmt32; wire [4:0] size, cur; wire [11:0] vt, va, width; wire [6:0] n; wire all, scr, hold;
eaga_regs regs (.clk, .reset_n(rst), .we, .a, .d, .start, .sbase(), .stride, .words(), .split(), .fmt32);
eaga_raster ras (.clk, .reset_n(rst), .we(we && a[7:5] == 3'b011), .a(a[4:1]), .d, .q(), .size, .vbl(1'b0), .cur, .pw(), .width, .twice(), .line(), .vt, .va,
	.on(), .disp(), .hs(), .vs(), .hblank(), .vblank(), .frame_n(), .irq());
eaga_prog dut (.clk, .reset_n(rst), .prog_n, .p_we, .p_a, .p_d, .p_ra(6'd0), .p_hold(1'b0), .q(), .t_tgl, .t_a, .t_d, .we, .a, .d, .start, .clut(1'b0), .f16(1'b1), .fmt32, .ena_mm,
	.cur, .line, .vt, .va, .width, .stride, .in_board(board), .in_card(1'b0), .addr(), .use_addr(), .size, .fmt(), .modulo(), .moving(), .scr, .hold, .n, .all, .ptr_we(), .ptr_y(), .ptr_d());

// ---- the model: what is written
int W[0:21] = '{0, 320, 320, 320, 640, 640, 640, 960, 480, 304, 1280, 640, 800, 1024, 720, 848, 640, 1920, 1280, 1280, 1440, 720};
int H[0:21] = '{0, 200, 240, 256, 400, 480, 512, 540, 270, 224, 720, 360, 600, 768, 576, 480, 400, 1080, 1024, 800, 900, 405};      // 16: as shown, each row twice
int  m_size = 0, m_fmt = 0, m_mod = 0, m_vt = 0, m_va = 0, m_str = 0, m_ah = 0;
bit  m_on = 0, m_mm = 0, seen_cpu = 0;
bit  vague = 0; int t_list = -99, v_lines = 0;             // the Copper wrote, changing nothing, just when the CPU did or before the raster had the size for a line: it may count as the Copper's
int  t_other = 0, t_lines = 0, t_cpu = -99, t_cop = -99, t_any = 0, t_ah = 0, sl = 0;      // the clock of the last naming by others, lines since; the last new mode or modulo; the last word that may raise all; the CPU's last upper half; lines since the raster has the size
function automatic longint len();
	int by;
	if (m_size == 0) return longint'(m_vt - m_va) * m_str;
	by = m_fmt == 1 ? 1 : m_size == 17 && m_fmt == 4 ? 4 : m_fmt == 4 ? 3 : m_fmt inside {2, 3, 6} ? 2 : 4;
	return longint'(H[m_size]) * (W[m_size] * by + m_mod);
endfunction
function bit counts();
	if (cur != m_size) return 0;
	if (m_size == 0 ? !m_on : m_mod < 0) return 0;
	return len() >= 0 && len() <= 127 * 65536;
endfunction
function void other(); t_other = now; t_lines = 0; seen_cpu = 0; t_any = now; endfunction
function automatic void word(bit cop, int r, int v);     // a word of a program's
	int s = m_size, f = m_fmt, o = m_mod, was = int'(counts()); longint l = len();
	if (r == 'h16) begin
		if (cop) other(); else begin t_ah = now; if (t_lines >= 2) begin seen_cpu = 1; if (v_lines >= 3) vague = t_lines == 2; end end
		m_ah = v;
	end
	if (r == 'h17 && cop) other();
	if (cop && r inside {'h13, 'h1A}) t_list = now;
	if (r == 'h13) m_mod = v >= 32768 ? v - 65536 : v;
	if (r == 'h1A) begin
		m_size = v >> 8; m_fmt = v & 255;
		if (m_size > 21 || !(m_fmt inside {1, 2, 3, 4, 5, 6, 8, 9, 10, 11, 14})) begin m_size = 0; m_fmt = 0; end
		if (cop && s == 0 && !(m_on || m_mm)) other();                       // the first mode
	end
	if (m_size != s || m_fmt != f || m_mod != o) begin
		t_any = now;
		if (cop) t_cop = now; else t_cpu = now;
		if (cop && (len() + 65535) / 65536 != (l + 65535) / 65536) begin other(); end
		if (cop && (m_size != s || int'(counts()) != was)) other();
	end
endfunction
function void driver(int r, int v);
	if (r == 'h3F) return;
	other();
	if (r == 4) m_str = v & 'hFFFE;
	if (r == 'h38) m_vt = v & 4095;
	if (r == 'h39) m_va = v & 4095;
	if (r == 'h3C) m_on = v & 1;
	if ((r == 1 && (m_on || m_mm)) || (r == 'h3C && (v & 1) != 0)) begin m_size = 0; m_fmt = 0; end
endfunction

// ---- each clock: the words of the clock before are in
logic board_d = 1, all_d = 1, tq = 0, take_mm = 0; logic [11:0] line_d = 0; logic [4:0] cur_d = 0;
bit good; int still = 0;
always @(negedge clk) begin
	now++;
	if (p_we) word(0, int'(p_a), int'(p_d));
	if (t_tgl != tq && !p_we) begin tq = t_tgl; word(1, int'(t_a), int'(t_d)); end
	if (we) driver(int'(a), int'(d));
	if (!prog_n || take_mm) begin other(); m_size = 0; m_fmt = 0; end
	take_mm = 0;
	if (ena_mm != m_mm) begin m_mm = ena_mm; other(); take_mm = ena_mm; end
	if (line[0] != line_d[0]) begin t_lines++; sl++; v_lines++; end
	line_d = line;
	if (cur != cur_d) begin t_any = now; sl = 0; end
	cur_d = cur;
	good = counts();
	if (!good || !board) sl = 0;      // (an address outside the memory: no liveness asked)
	if (board != board_d) t_any = now;
	board_d = board;
	if (now - t_list < 8 && (now - t_any < 8 || cur != m_size || !board || sl < 3)) begin vague = 1; v_lines = 0; end
	still = good ? still + 1 : 0;
	if (now > 40) begin
		if (!all) begin
			quiet++;
			if (now - t_cpu > 16 && now - t_cop > 9 && now - t_other > 1) begin
				if (len() <= 0) ;                    // (a raster without a picture)
				else if (!good) bad($sformatf("2: it counts, size %0d (raster %0d) modulo %0d on %0d length %0d", m_size, cur, m_mod, m_on, len()));
				else if (int'(n) != int'((len() + 65535) / 65536)) bad($sformatf("1: n = %0d for size %0d format %0d modulo %0d stride %0d lines %0d", n, m_size, m_fmt, m_mod, m_str, m_vt - m_va));
				else if (m_size == 0) drv_n++; else own_n++;
			end
			if (!seen_cpu && now - t_cop > 9 && now - t_other > 1) bad($sformatf("3: it counts, others named it %0d clocks ago, %0d lines", now - t_other, t_lines));
		end
		else if (seen_cpu && !vague && still > 40 && sl > 3 && now - t_any > 40 && now - t_ah > 3) begin bad("5: it does not fall"); seen_cpu = 0; end
		if (all && !all_d && now - t_any > 10) bad($sformatf("5, 6: it rises for nothing; the last word that changes something %0d clocks ago", now - t_any));
		if (!all && all_d) falls++;
	end
	all_d = all;
end

// ---- the words
int FM[0:15] = '{1, 2, 3, 4, 5, 6, 2, 2, 4, 5, 8, 14, 0, 7, 12, 1};
int DR[0:13] = '{0, 1, 4, 5, 'h34, 'h38, 'h39, 'h3C, 'h3F, 'h3F, 'h3F, 'h3F, 'h3F, 'h3F};
int kmode = 0, kmod = 0, kah = 16'h1200;                   // what a list repeats
function logic [15:0] val(int r);
	case (r)
	'h1A: begin if (rnd(3) == 0) kmode = rnd(5) == 0 ? rnd(65535) : ((rnd(2) == 0 ? 0 : rnd(21)) << 8) | FM[rnd(15)]; return 16'(kmode); end
	'h13: begin if (rnd(3) == 0) kmod = rnd(9) == 0 ? rnd(65535) : rnd(1) * 2 * rnd(700); return 16'(kmod); end
	'h16: begin if (rnd(1) == 0) kah = 16'h1000 | rnd(4095); return 16'(kah); end
	default: return 16'(rnd(65535));
	endcase
endfunction
int RG[0:7] = '{'h1A, 'h13, 'h16, 'h17, 'h16, 'h16, 'h08, 'h1A};
task cpu(int r, int v); @(posedge clk); p_we <= 1; p_a <= 5'(r); p_d <= 16'(v); @(posedge clk); p_we <= 0; endtask
task cop(int r, int v); @(posedge clk); t_a <= 5'(r); t_d <= 16'(v); t_tgl <= !t_tgl; endtask
task drv(int r, int v); @(posedge clk); we <= 1; a <= 7'(r); d <= 16'(v); @(posedge clk); we <= 0; endtask
task pause(int n); repeat (n) @(posedge clk); endtask
int LN = 60;
initial forever begin repeat (20 + rnd(LN)) @(posedge clk); line <= line == 12'd400 ? 12'd0 : line + 12'd1; end
initial forever begin repeat (100 + rnd(500)) @(posedge clk); pic <= 1; @(posedge clk); pic <= 0; end
int r, mix, steps;
initial begin
	if (!$value$plusargs("steps=%d", steps)) steps = 400000;
	pause(5); rst <= 1; pause(3); prog_n <= 1;
	drv('h38, 624); drv('h39, 23); drv(4, 1600); drv('h3C, 1);
	for (int i = 0; i < steps; i++) begin
		if (i % 60 == 0) mix = rnd(5);          // who is busy for a while
		r = rnd(99);
		if (mix == 0) begin                     // a list repeats itself, the CPU flips
			if (r < 60) begin cop('h1A, kmode); pause(20); cop('h13, kmod); end else cpu('h16, kah);
		end
		else if (r < 2) begin prog_n <= 0; pause(1 + rnd(9)); prog_n <= 1; end
		else if (r < 4 && mix == 1) ena_mm <= !ena_mm;
		else if (r < 8 && mix < 3) begin
			r = DR[rnd(13)];
			drv(r, r == 'h38 ? 200 + rnd(rnd(9) == 0 ? 3000 : 900) : r == 'h39 ? rnd(rnd(9) == 0 ? 4000 : 60) : r == 'h3C ? int'(rnd(4) != 0) : r == 4 ? rnd(rnd(5) == 0 ? 65535 : 5120) : rnd(65535));
		end
		else if (r < 12) begin drv('h3F, 1); end
		else if (r < (mix > 3 ? 14 : 40)) begin r = RG[rnd(7)]; cop(r, int'(val(r))); if (rnd(1) == 0) pause(8 + rnd(20)); else pause(2); end
		else if (r < 90) begin r = RG[rnd(7)]; cpu(r, int'(val(r))); end
		else if (r < 92) begin @(posedge clk); board <= 0; pause(rnd(300)); board <= 1; end
		else pause(rnd(9) == 0 ? 3000 : 300);
		pause(rnd(3) == 0 ? rnd(200) : rnd(6));
	end
	$display("REACH: %0d clocks, all 0 in %0d of them, %0d falls; n compared in %0d of a program's sizes, %0d of the driver's", now, quiet, falls, own_n, drv_n);
	if (falls < 1000 || own_n < 100000 || drv_n < 100000) bad("too little seen");
	$display("REACH TB: %s", errors == 0 ? "PASS" : "FAIL"); $finish;
end
endmodule
