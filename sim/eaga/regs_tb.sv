// EAGA's registers (S05): honig_port and akiko (TG68K.vhd, akiko.vhd, ghdl's Verilog of them), eaga_tap, eaga_prog,
// eaga_regs, rtg_sprite and eaga_pixel's address decode together, driven as the CPU, the Copper and the raster would.
//   +test=rows      every row of the tables in eaga.md sections 2 and 6, the outcome written down by hand here
//   +test=riva      RiVA 0.55's own sequence, every clock looked at
//   +test=random    anything in any order against the model below, made from eaga.md and not from the RTL
//   +test=both      CPU and Copper at once at every distance; an address written as the raster takes it; $DFF204 as it moves
//   +test=pal       $DFF388 by the Copper (S09), alone and with the CPU writing colours beside it without a pause
`timescale 1ns/1ps
module regs_tb;
logic clk = 0, clk28 = 0, en7 = 0; int ph = 0;
always #4 clk = ~clk;
always @(posedge clk) begin ph <= (ph + 1) % 16; clk28 <= ph % 4 < 2; en7 <= ph / 4 == 2; end      // clk28 rises with clk; one of four with en7
logic rst = 0;
int errors = 0, checks = 0;
function int rnd(int n); return int'($urandom_range(n)); endfunction
task bad(string s); if (errors++ < 12) $display("FAIL %s at %0t", s, $time); endtask

// ---------------------------------------------------------------- the blocks
logic req = 0, cwe = 0; logic [1:0] csize = 0; logic [31:0] caddr = 0, cdata = 0; wire [31:0] prd;
wire sel, sel_ak, done, rd_stb, eg_we, eg_hold, reg_we, reg_long; wire [5:1] reg_a; wire [31:0] reg_d; wire [6:1] eg_ra; wire [15:0] eg_q;
honig_port port (.clk, .reset(rst), .req, .we(cwe), .size(csize), .addr(caddr), .wdata(cdata), .sel, .done, .rd_stb, .rdata(prd), .wr_idle(1'b1),
	.reg_we, .reg_long, .reg_a, .reg_d, .reg_busy(1'b0), .reg_q(16'hBAD0), .sel_ak, .eg_we, .eg_ra, .eg_hold, .eg_q,
	.np_we, .np_win, .nt_we, .nt_a, .nt_busy(1'b0), .nt_q(16'hBAD1));
wire np_we, np_win; wire [10:6] nt_a;
wire nt_we; always @(posedge clk) if (nt_we) bad("a write reaches Natty");        // (its own registers are not written here)

logic dbr = 0; logic [8:1] ra = 8'hFF; logic [15:0] rd = 0;
logic far_we = 0; logic [10:1] far_a = 10'h1C5;      // Agnus's words above $DFF1FF; at rest the address of a colour's low word
wire t_tgl, pal_tgl, x_tgl, x_hit; wire [5:1] t_a; wire [15:0] t_d; wire [31:0] pal_d;
eaga_tap tap (.clk(clk28), .clk7_en(en7), .dbr, .reg_address(ra), .reg_data(rd), .far_we, .far_a, .tgl(t_tgl), .a(t_a), .d(t_d), .pal_tgl, .pal(pal_d),
	.hn_tgl(x_tgl), .hn_hit(), .nt_hit(), .nt_a(), .pt_hit(x_hit), .cpu_we(1'b0), .cpu_lo(1'b0), .pl_we(), .pl());                   // Denise's table, Honig's and Natty's words: table_tb.sv

logic [10:0] ak_a = 0; logic [15:0] ak_d = 0; logic ak_req = 0, ak_wr = 0, ak_eg = 0; wire ak_ack, host_req; wire [15:0] ak_q;
wire [2:0] spr_we; wire [1:0] eg_spr; wire clut, f16; logic [7:0] idx = 0; wire [7:0] pr, pg, pb; wire crtc_we;
akiko ak (.clk, .reset_n(rst), .addr(ak_a), .req(ak_req), .wr(ak_wr), .ack(ak_ack), .eg(ak_eg), .eg_spr_we(eg_spr), .pal_tgl, .pal(pal_d), .d(ak_d), .q(ak_q), .host_req, .host_ack(host_req), .host_q(16'h1234),
	.rtg_addr(), .rtg_vbend(), .rtg_ext(), .rtg_pixelclock(), .rtg_clut(clut), .rtg_16bit(f16), .rtg_clut_idx(idx), .rtg_clut_r(pr), .rtg_clut_g(pg), .rtg_clut_b(pb),
	.rtg_spr_we(spr_we), .rtg_blt_we(), .rtg_blt_q(16'd0), .rtg_crtc_we(crtc_we), .rtg_crtc_q(16'd0), .audio_buf(1'b0), .audio_ena(), .audio_int());

wire [23:1] start, sbase; wire [15:1] stride; wire [11:0] words, split; wire fmt32;
eaga_regs drv (.clk, .reset_n(rst), .we(spr_we[2]), .a(ak_a[7:1]), .d(ak_d), .start, .sbase, .stride, .words, .split, .fmt32);

logic [4:0] cur = 0; logic [11:0] line = 0;
wire in_board, in_card, use_addr, scr, hold, ptr_we, ptr_y; wire [31:0] addr; wire [4:0] size; wire [2:0] fmt; wire [15:0] modulo; wire [13:0] ptr_d;
logic prog_n = 1, ena_mm = 0;                      // the chipset's reset alone; the driver's screen on the chipset's raster (NOCRTC)
eaga_prog dut (.clk, .reset_n(rst), .prog_n(rst && prog_n), .ena_mm, .p_we(eg_we), .p_a(reg_a), .p_d(reg_d[15:0]), .p_ra(eg_ra), .p_hold(eg_hold), .q(eg_q), .moving(), .t_tgl, .t_a, .t_d,
	.we(spr_we[2]), .a(ak_a[7:1]), .d(ak_d), .start, .clut, .f16, .fmt32, .cur, .line, .vt(12'd0), .va(12'd0), .width(12'd0), .stride, .n(), .all(), .in_board, .in_card, .addr, .use_addr, .size, .fmt, .modulo, .scr, .hold, .ptr_we, .ptr_y, .ptr_d);

logic take = 1;     // the raster's: the picture's address may change
eaga_pixel pix (.clk, .reset_n(!take), .z3_base(32'h1E1C1810), .z3_ena(4'hF), .card_ena(1'b1), .base({addr[31:24], use_addr ? addr[23:0] : {start, 1'b0}}), .in_drv(!use_addr), .in_board, .in_card,
	.fmt(fmt != 0 ? fmt : 3'd2), .dense(1'b0), .width(12'd64), .unit(2'd1), .step_own(1'b1), .step(16'd128), .split(12'hFFF), .sbase(24'd0), .twice(1'b0),
	.vreq(), .vaddr(), .vaccept(1'b0), .vvalid(1'b0), .vdata(128'd0), .low(), .aux_req(1'b0), .aux_addr(24'd0), .aux_accept(), .aux_valid(), .adv(1'b0), .line_end(1'b0), .rgb(), .black());

rtg_sprite #(.EAGA(1)) spr (.clk, .reset_n(rst), .reg_we(spr_we[0]), .img_we(spr_we[1]), .a(ak_a[7:1]), .d(ak_d), .col_we(eg_spr[0]), .pimg_we(eg_spr[1]), .pos_we(ptr_we), .pos_y(ptr_y), .pos_d(ptr_d),
	.app(1'b0), .rep(1'b0), .np_we, .np_win, .np_a({nt_a, reg_a}), .np_d(reg_d[15:0]), .x_tgl, .x_hit, .x_a(t_a), .x_d(t_d), .pix_adv(1'b0), .blank(1'b1), .vblank(1'b1), .clut(1'b0), .on(), .half(), .rgb());

// ---------------------------------------------------------------- the model: what has been written, word by word
typedef struct {int size, fmt; bit listed;} mode_t;           // fmt 7: listed, shown black
typedef enum {CHIPSET, P96, PROGRAM} who_t;
typedef struct {who_t who; int size, fmt; logic [31:0] addr; logic [15:0] mod;} pic_t;
logic [15:0] last [0:31];                                     // $1C0 + 2 n: the last value written
bit          m_on, m_drv_on, m_mm = 0; logic [23:0] m_start; logic [15:0] m_ctl, m_ctl2; logic [23:0] m_pal [0:255]; logic [7:0] m_no, m_red; logic [15:0] m_far;
bit          mode_wr, addr_wr;                                // a program has written its mode, its address, since the driver took the screen
logic [31:0] m_addr;
logic [15:0] m_img [0:3][0:31]; logic [23:0] m_c [1:3]; logic [13:0] m_x, m_y;
logic [8:0] m_new [0:1023]; logic [23:0] m_npal [0:255]; logic [8:0] m_at = 0; logic [7:0] m_nno = 0; bit m_np = 0;      // the new pointer: pixels {solid, colour}, colours; it is the one shown
initial begin foreach (m_new[i]) m_new[i] = 0; foreach (m_npal[i]) m_npal[i] = 0; end
function void m_newp(bit win, int o, logic [15:0] v);      // a word to $DFD000 + o (win), $DFF000 + o
	if (win) m_new[o[10:1]] = {v[7], v[15:8]};
	else case (o) 'h390: m_at = v[8:0]; 'h394: m_new[{m_at, 1'b0}] = {v[7], v[15:8]}; 'h396: begin m_new[{m_at, 1'b1}] = {v[7], v[15:8]}; m_at++; end
		'h3A8: m_nno = v[7:0]; 'h3AA: m_npal[m_nno][23:16] = v[7:0]; 'h3AC: m_npal[m_nno][15:0] = v; default: ; endcase
	if (win || o == 'h394 || o == 'h396) m_np = 1;
endfunction
bit m_half = 0;                                // the address's high word is written, the low word not
function void m_reset(); m_half = 0; m_np = 0; mode_wr = 0; addr_wr = 0; m_drv_on = 0; m_on = m_mm; m_ctl2[2] = 0; endfunction
function mode_t parse(logic [15:0] v);        // eaga.md section 1: size 0 to 21, a format of Apollo's list, else 0
	mode_t m; m.size = v >> 8; m.fmt = v & 255; m.listed = m.size <= 21 && (m.fmt inside {1, 2, 3, 4, 5, 6, 8, 9, 10, 11, 14});
	if (!m.listed) begin m.size = 0; m.fmt = 0; end
	else if (m.fmt > 6 || (m.size == 17 && m.fmt inside {4, 5})) m.fmt = 7;
	return m;
endfunction
function mode_t m_mode(); return parse(mode_wr ? last[26] : 16'd0); endfunction
function int m_dfmt(); return m_ctl[15] ? 1 : m_ctl2[2] ? 5 : m_ctl2[0] ? 2 : 3; endfunction
function logic [31:0] m_daddr(); return {8'h40, m_start}; endfunction
function bit can(logic [31:0] a); return a >= 32'h10000000 && a < 32'h1F000000 || a[31:30] == 1 && a[26:24] == 0; endfunction       // the boards of z3_base above, the card
function pic_t m_shown();
	mode_t m; pic_t p; logic [31:0] a;
	m = m_mode(); a = m_on && !addr_wr ? m_daddr() : m_addr;          // over the driver's screen its address stands in Apollo's register
	p.mod = last[19]; p.size = 0; p.fmt = 0; p.addr = 0;
	if (m.size != 0 && can(a)) begin p.who = PROGRAM; p.size = m.size; p.fmt = m.fmt; p.addr = a; end
	else if (m_on) begin
		p.who = P96; p.fmt = m_dfmt(); p.addr = m_daddr();
		if (m.size == 0 && can(a)) begin p.addr = a; if (m.listed) p.fmt = m.fmt; end
	end else p.who = CHIPSET;
	return p;
endfunction
function void m_prog(int n, logic [15:0] v);  // a word to $1C0 + 2 n by CPU or Copper
	last[n] = v;
	if (n == 23) begin m_addr = {last[22], v}; addr_wr = 1; end
	if (n == 22 || n == 23) m_half = n == 22;
	if (n == 26) begin mode_wr = 1; if (!parse(v).listed) begin addr_wr = 0; m_half = 0; end end            // given back
	if (n == 8) m_x = v[13:0];
	if (n == 9) m_y = v[13:0];
endfunction
function void m_take(); m_half = 0; mode_wr = 0; addr_wr = 0; endfunction
function void m_drv(int o, logic [15:0] v);   // a word to $B80000 + o
	if (o == 'h100) m_start[23:16] = v[7:0];
	if (o == 'h102) begin m_start[15:0] = v & 16'hFFFE; if (m_on) m_take(); end
	if (o == 'h104) m_ctl = v;
	if (o == 'h106) m_ctl2 = v;
	if (o == 'h178) begin m_drv_on = v[0]; m_on = m_drv_on || m_mm; if (v[0]) m_take(); end
	if (o >= 'h300 && o < 'h400) begin m_img[(o >> 1) & 3][(o >> 3) & 31] = v; m_np = 0; end
	if (o == 'h188 || o == 'h18C || o == 'h190) m_c[1 + (o - 'h188) / 4][23:16] = v[7:0];
	if (o == 'h18A || o == 'h18E || o == 'h192) m_c[1 + (o - 'h18A) / 4][15:0] = v;
	if (o >= 'h400 && (o & 2) != 0) m_pal[(o >> 2) & 255] = {m_red, v};
	if (o >= 'h400 && (o & 2) == 0) begin m_red = v[7:0]; m_no = v[15:8]; end
endfunction
function void m_eg(int o, logic [15:0] v);    // a word to $DFF000 + o, off the chipset
	if (o == 'h388) begin m_no = v[15:8]; m_red = v[7:0]; end
	if (o == 'h38A) m_pal[m_no] = {m_red, v};
	if (o inside {'h3A2, 'h3A4, 'h3A6}) m_c[(o - 'h3A0) / 2] = {{2{v[11:8]}}, {2{v[7:4]}}, {2{v[3:0]}}};
	if (o >= 'h800 && o < 'h840 || o inside {['h3A0:'h3A7]}) m_np = 0;
	if (o >= 'h800 && o < 'h840) m_img[(o & 2) != 0 ? 2 : 0][(o >> 2) & 15] = v;
endfunction
function void m_copfar(int o, logic [15:0] v);        // a word to $DFF000 + o by the Copper, o above $1FF: $388 with a high half of its own, and the pointers', which it shares with the CPU
	if ((o & 2) == 0) m_far = v;
	if (o == 'h38A) m_pal[m_far[15:8]] = {m_far[7:0], v};
	if (o inside {['h3A0:'h3A7]}) m_eg(o, v);
	if (o inside {['h390:'h397], ['h3A8:'h3AD]}) m_newp(0, o, v);
endfunction
function logic [15:0] m_read(int n);          // $DFE1C0 + 2 n
	if (n == 26 && (!mode_wr || (m_on && !m_mode().listed))) return m_on ? 16'(m_dfmt()) : 16'd0;
	if (n inside {22, 23} && m_on && !addr_wr) return n == 22 ? 16'(m_daddr() >> 16) : 16'(m_daddr());
	return last[n];
endfunction
// who answers an access that begins at a: 0 the chipset, 1 the port, 2 Akiko's sequencer
function int m_owner(logic [31:0] a, bit w, int n);
	if (a[31:12] == 20'h00DFD) return a[11:0] < 'h800 ? 1 : 0;
	if (a[31:12] == 20'h00DFE) return a[11:0] >= 'h1C0 && a[11:0] < 'h200 && !w ? 1 : 0;
	if (a[31:12] != 20'h00DFF) return 0;
	if (a[11:0] inside {['h204:'h207], ['h390:'h397], ['h3A8:'h3AB]}) return 1;
	if (a[11:0] inside {'h3AC, 'h3AD}) return w && n != 4 ? 1 : 0;       // the second word of a long at $3AA
	if (a[11:0] inside {['h388:'h38B], ['h3A2:'h3A7], ['h800:'h83F]}) return 2;
	return 0;
endfunction

// ---------------------------------------------------------------- the CPU
logic [31:0] got, rq;
always @(posedge clk) if (rd_stb) rq <= prd;
always @(posedge clk) if (host_req && ak_eg) bad("an access of ours at the RISC-V's door");
function bit honig(logic [31:0] a);           // touches the Honig registers or Natty's, which are not part of this
	return a + 3 >= 32'hDFF400 && a <= 32'hDFF4FF || a + 3 >= 32'hDFF202 && a <= 32'hDFF203 || a + 3 >= 32'hDFF21C && a <= 32'hDFF21F || a + 3 >= 32'hDFF294 && a <= 32'hDFF29F ||
		a + 3 >= 32'hDFF250 && a <= 32'hDFF28F || a + 3 >= 32'hDFF3EA && a <= 32'hDFF3EB || a + 3 >= 32'hDFF3FC && a <= 32'hDFF3FD;
endfunction
bit serial = 1;       // one thing at a time: the model follows, and the chipset's bus shows the CPU's cycles
// Each of the long tasks runs in a process of its own (Verilator copies a task into every place that calls it).
logic [10:0] k_a; logic [15:0] k_d; bit k_w, k_eg; int k_go = 0, k_fin = 0;
task ak_cycle(logic [10:0] a, logic [15:0] d, bit w, bit eg); k_a = a; k_d = d; k_w = w; k_eg = eg; k_go++; wait (k_fin == k_go); endtask
initial forever begin wait (k_fin != k_go); ak_body(k_a, k_d, k_w, k_eg); if (k_w && !k_eg) m_drv(int'(k_a), k_d); k_fin++; end
logic [31:0] c_a, c_v; int c_n; bit c_w; int c_go = 0, c_fin = 0;
task cpu(logic [31:0] a, int n, bit w, logic [31:0] v = 0); c_a = a; c_n = n; c_w = w; c_v = v; c_go++; wait (c_fin == c_go); endtask
initial forever begin wait (c_fin != c_go); cpu_body(c_a, c_n, c_w, c_v); c_fin++; end
logic [8:1] b_r; logic [15:0] b_v; int b_go = 0, b_fin = 0;
task dma(logic [8:1] r, logic [15:0] v); b_r = r; b_v = v; b_go++; wait (b_fin == b_go); endtask      // a cycle of the chipset's own
initial forever begin wait (b_fin != b_go); dma_body(b_r, b_v); if (serial && b_r >= 8'hE0 && b_r != 8'hFF) m_prog(int'(b_r[5:1]), b_v); b_fin++; end
logic [10:1] a_r; logic [15:0] a_v; int a_go = 0, a_fin = 0;
task copfar(int o, logic [15:0] v); a_r = 10'(o >> 1); a_v = v; a_go++; wait (a_fin == a_go); endtask      // the Copper: MOVE to $DFF000 + o above $DFF1FF
initial forever begin wait (a_fin != a_go); far_body(a_r, a_v); if (serial) m_copfar(int'({a_r, 1'b0}), a_v); a_fin++; end
string f_s; pic_t f_e; bit f_hand; int f_go = 0, f_fin = 0;
task frame(string s); f_s = s; f_hand = 0; f_go++; wait (f_fin == f_go); endtask
task want(string s, who_t w, int sz = 0, int f = 0, logic [31:0] a = 0, logic [15:0] m = 0);      // the outcome by hand
	f_e.who = w; f_e.size = sz; f_e.fmt = f; f_e.addr = a; f_e.mod = m; f_s = s; f_hand = 1; f_go++; wait (f_fin == f_go);
endtask
initial forever begin wait (f_fin != f_go); frame_body(f_s);
	if (f_hand && !same(now_shown(), f_e)) bad($sformatf("%s: %s, must be (by hand) %s", f_s, show(now_shown()), show(f_e)));
	f_fin++; end

task ak_body(logic [10:0] a, logic [15:0] d, bit w, bit eg);     // TG68K.vhd's Akiko sequencer
	@(posedge clk); ak_eg <= eg; ak_a <= a; ak_d <= d; ak_wr <= w;
	@(posedge clk); ak_req <= 1;
	do @(posedge clk); while (!ak_ack);
	ak_req <= 0; repeat (2) @(posedge clk);
endtask
task cpu_body(logic [31:0] a, int n, bit w, logic [31:0] v);
	automatic logic [31:0] sh = v << (32 - 8 * n), exp = 0, p = a; automatic int own = m_owner(a, w, n), left = n, t = 0;
	@(posedge clk); req <= 1; cwe <= w; csize <= n == 1 ? 0 : n == 2 ? 1 : 2; caddr <= a; cdata <= v;
	@(negedge clk);
	if (sel != (own != 0) || sel_ak != (own == 2)) bad($sformatf("%s %h: sel %b sel_ak %b, must be %0d", w ? "write" : "read", a, sel, sel_ak, own));
	// what must come of it, word by word, a byte in both halves
	while (left > 0) begin
		automatic int k = !p[0] && left >= 2 ? 2 : 1, o = p[11:0] & 'hFFE; automatic logic [15:0] x = k == 2 ? sh[31:16] : {2{sh[31:24]}}, r = 0;
		if (own == 0 && w && a[31:12] == 20'h00DFF && a[11:0] >= 'h1C0 && a[11:0] < 'h200 && o < 'h200) m_prog((o - 'h1C0) / 2, x);
		if (own == 2 && w) m_eg(o, x);
		if (own == 1 && w) m_newp(a[31:12] == 20'h00DFD, o, x);
		if (own == 1 && a[31:12] == 20'h00DFE && o < 'h200) r = m_read((o - 'h1C0) / 2);
		if (own == 1 && a[31:12] == 20'h00DFF && o == 'h204) r = 16'(line >> 8);
		if (own == 1 && a[31:12] == 20'h00DFF && o == 'h206) r = {line[7:0], 8'd0};
		exp = k == 2 ? {exp[15:0], r} : {exp[23:0], p[0] ? r[7:0] : r[15:8]};
		if (own == 2) ak_cycle(p[10:0], x, w, 1);
		if (own == 0 && serial && a[31:16] == 16'h00DF) begin          // the chipset's cycle: a read shows as $FFFF
			while (ph != 1) @(posedge clk);
			ra <= p[8:1]; rd <= w ? x : 16'hFFFF; repeat (16) @(posedge clk); ra <= 8'hFF;
		end
		sh <<= 8 * k; p += k; left -= k;
	end
	if (own == 1) begin
		while (!done && t < 40) begin @(negedge clk); t++; end
		if (!done) bad($sformatf("no answer at %h", a));
		@(posedge clk); got = rq;
		if (!w && a[31:12] != 20'h00DFD && got != exp) bad($sformatf("read %h: %h, must be %h", a, got, exp));
	end else repeat (rnd(8) + 8) begin @(negedge clk); if (done) begin bad("the port answered too"); break; end end
	@(posedge clk); req <= 0; @(posedge clk);
	if (rnd(1) != 0) repeat (rnd(9)) @(posedge clk);
endtask
task ww(logic [31:0] a, logic [15:0] v); cpu(a, 2, 1, v); endtask
task wl(logic [31:0] a, logic [31:0] v); cpu(a, 4, 1, v); endtask
task rw(logic [31:0] a, output logic [15:0] v); cpu(a, 2, 0); v = got[15:0]; endtask
task rl(logic [31:0] a, output logic [31:0] v); cpu(a, 4, 0); v = got; endtask
task drvw(int o, logic [15:0] v); ak_cycle(11'(o), v, 1, 0); endtask              // the driver's card, $B80000 + o
task drvl(int o, logic [31:0] v); drvw(o, v[31:16]); drvw(o + 2, v[15:0]); endtask
task mm(bit v); ena_mm <= v; repeat (4) @(posedge clk); if (v && !m_mm) m_take(); m_mm = v; m_on = m_drv_on || m_mm; endtask
task chip_reset(); prog_n <= 0; repeat (3) @(posedge clk); prog_n <= 1; m_take(); endtask      // the CPU's RESET instruction
task dma_body(logic [8:1] r, logic [15:0] v);
	while (ph != 1) @(posedge clk);
	dbr <= 1; ra <= r; rd <= v; repeat (16) @(posedge clk); dbr <= 0; ra <= 8'hFF; rd <= 16'hDEAD;
endtask
task far_body(logic [10:1] r, logic [15:0] v);
	while (ph != 1) @(posedge clk);
	dbr <= 1; far_we <= 1; far_a <= r; rd <= v; repeat (16) @(posedge clk); dbr <= 0; far_we <= 0; far_a <= 10'h1C5; rd <= 16'hDEAD;
endtask
task copfarl(int o, logic [31:0] v); copfar(o, v[31:16]); repeat (40) @(posedge clk); copfar(o + 2, v[15:0]); endtask     // (its slots are 64 clocks apart)
task cop(int n, logic [15:0] v); dma(8'(8'hE0 + n), v); endtask     // the Copper: MOVE to $1C0 + 2 n
task copl(int n, logic [31:0] v); cop(n, v[31:16]); cop(n + 1, v[15:0]); endtask

// ---------------------------------------------------------------- the check: the picture of the next frame
function string show(pic_t p); return $sformatf("%s size %0d format %0d at %h modulo %h", p.who.name(), p.size, p.fmt, p.addr, p.mod); endfunction
function bit same(pic_t a, pic_t b);
	if (a.who != b.who) return 0;
	if (a.who == CHIPSET) return 1;
	return a.size == b.size && a.fmt == b.fmt && a.addr == b.addr && (a.who == P96 || a.mod == b.mod);
endfunction
function pic_t now_shown();
	pic_t p; p.size = int'(cur); p.addr = use_addr ? addr : {8'h40, start, 1'b0}; p.mod = modulo;
	p.fmt = fmt != 0 || cur != 0 ? int'(fmt) : clut ? 1 : fmt32 ? 5 : f16 ? 2 : 3;
	p.who = cur != 0 ? PROGRAM : dut.on ? P96 : CHIPSET;
	return p;
endfunction
int seen [0:2]; int n_sz0 = 0;
task frame_body(string s);
	automatic pic_t p, e; automatic logic [31:0] a;
	repeat (4) @(posedge clk);
	// before the raster has changed: nothing half done
	if (cur != 0 && size != cur && fmt != 0) bad({s, ": not black before the change"});
	if (cur == 0 && size != 0 && (use_addr || fmt != 0)) bad({s, ": the driver's screen touched before the change"});
	cur <= size; repeat (3) @(posedge clk);
	p = now_shown(); e = m_shown(); checks++; seen[e.who]++;
	if (e.who == P96 && e.addr != m_daddr()) n_sz0++;
	if (!same(p, e)) bad($sformatf("%s: %s, must be %s", s, show(p), show(e)));
	if (e.who == P96 && e.addr == m_daddr() && use_addr) bad({s, ": the driver's picture as a program's: no split line"});
	a = m_on && !addr_wr ? m_daddr() : m_addr;
	if (scr != (m_on || m_mode().size != 0)) bad({s, ": scr"});
	if (hold != ((m_on || m_mode().size != 0) && (m_half || (a < 32'h1F000000 && a >= 32'h10000000)))) bad({s, ": hold"});
endtask
string q_s; int q_go = 0, q_fin = 0;
task pointer(string s); q_s = s; q_go++; wait (q_fin == q_go); endtask
initial forever begin wait (q_fin != q_go); pointer_body(q_s); q_fin++; end
task pointer_body(string s);
	repeat (4) @(posedge clk);
	for (int i = 0; i < 32; i++) if (spr.m0[i] != m_img[0][i] || spr.m1[i] != m_img[1][i] || spr.m2[i] != m_img[2][i] || spr.m3[i] != m_img[3][i]) begin bad($sformatf("%s: pointer image, row %0d", s, i)); break; end
	if (spr.c1 != m_c[1] || spr.c2 != m_c[2] || spr.c3 != m_c[3]) bad({s, ": pointer colours"});
	if (spr.ax != m_x[11:0] || spr.ay != m_y[11:0]) bad({s, ": pointer place"});
	for (int i = 0; i < 1024; i++) if (spr.g_new.mem[i / 4][9 * (i % 4) +: 9] != m_new[i]) begin bad($sformatf("%s: new pointer, pixel %0d: %h, must be %h", s, i, spr.g_new.mem[i / 4][9 * (i % 4) +: 9], m_new[i])); break; end
	for (int i = 0; i < 256; i++) begin automatic logic [35:0] c = spr.g_new.mem[256 + i];
		if ({c[7:0], c[16:9], c[25:18]} != m_npal[i]) begin bad($sformatf("%s: new pointer, colour %0d: %h, must be %h", s, i, {c[7:0], c[16:9], c[25:18]}, m_npal[i])); break; end end
	if (spr.np != m_np) bad({s, ": the new pointer is or is not the one shown"});
endtask
task palette(string s);
	for (int i = 0; i < 256; i++) begin
		idx <= 8'(i); repeat (2) @(posedge clk); @(negedge clk);
		if ({pr, pg, pb} != m_pal[i]) begin bad($sformatf("%s: colour %0d is %h, must be %h", s, i, {pr, pg, pb}, m_pal[i])); break; end
	end
endtask

// ---------------------------------------------------------------- programs, as their sources write
localparam [31:0] F0 = 32'h10200000, F1 = 32'h1A345678, F2 = 32'h1DFFFF00, C = 32'h40000000;
logic [31:0] oa; logic [15:0] om;
task p96_pan(logic [31:0] a); drvw('h108, 1280); drvw('h10A, 640); drvl('h100, 32'h01000000 | a[23:0]); endtask
task p96_open(logic [31:0] a, int f, bit first = 1);    // minimig.card 0.8: SetDAC, SetPanning, SetSwitch
	drvw('h106, f == 2 ? 1 : f == 5 ? 4 : 2); drvw('h104, f == 1 ? 16'h8003 : 16'h0003); p96_pan(a); if (first) drvw('h178, 1);
endtask
task p96_close(); drvw('h178, 0); endtask
task cube_begin(); rw(32'hDFE1F4, om); rl(32'hDFE1EC, oa); ww(32'hDFF1F4, 16'h0B05); endtask      // StaticCube: the mode first
task cube_end();   ww(32'hDFF1F4, om); wl(32'hDFF1EC, oa); endtask
task asm_begin(logic [31:0] a); rl(32'hDFE1EC, oa); rw(32'hDFE1F4, om); ww(32'hDFF1F4, 16'h0B05); wl(32'hDFF1EC, a); endtask
task asm_end();    wl(32'hDFF1EC, oa); ww(32'hDFF1F4, om); endtask
task flip(logic [31:0] a); wl(32'hDFF1EC, a); endtask
// vampiregfx.card 1.56
task card_open(int sz, int f, logic [31:0] a, logic [15:0] m); ww(32'hDFF1F4, 16'(sz << 8 | f)); wl(32'hDFF1EC, a); ww(32'hDFF1E6, m); endtask
task card_ptr(int x, int y); ww(32'hDFF1D0, 16'(x + 16)); ww(32'hDFF1D2, 16'(y + 8)); endtask
task card_image(); for (int i = 0; i < 16; i++) wl(32'hDFF800 + 4 * i, $urandom); for (int i = 0; i < 3; i++) ww(32'hDFF3A2 + 2 * i, 16'($urandom)); endtask
task fill(logic [15:0] v, int c); for (int i = 0; i < 31; i++) if (c != 0) cop(i, v); else ww(32'hDFF1C0 + 2 * i, v); endtask

task t_rows();
	logic [31:0] a; logic [15:0] m;
	want("reset", CHIPSET);
	rw(32'hDFE1F4, m); if (m != 0) bad("mode after a reset");
	// a program over AGA
	cube_begin(); want("mode without an address", CHIPSET);
	ww(32'hDFF1E6, 16'hFFF0);
	flip(F0); want("StaticCube over AGA", PROGRAM, 11, 5, F0, 16'hFFF0); flip(F1); want("flip", PROGRAM, 11, 5, F1, 16'hFFF0);
	cube_end(); want("StaticCube ends", CHIPSET);
	asm_begin(F2); want("AsmSample over AGA", PROGRAM, 11, 5, F2, 16'hFFF0); asm_end(); want("AsmSample ends", CHIPSET);
	// an address in two parts: the cache is held from the high word on (it pushed for that one; for a low word of 0 it does not)
	card_open(11, 5, C + 32'h100, 16'hFFF0); want("a picture in the card", PROGRAM, 11, 5, C + 32'h100, 16'hFFF0); if (hold) bad("hold in the card");
	ww(32'hDFF1EC, F0[31:16]); want("half an address", PROGRAM, 11, 5, C + 32'h100, 16'hFFF0); if (!hold) bad("half an address: no hold");
	ww(32'hDFF1EE, 0); want("and its low word", PROGRAM, 11, 5, {F0[31:16], 16'd0}, 16'hFFF0); if (!hold) bad("a low word of 0: no hold");
	flip(C); want("back in the card", PROGRAM, 11, 5, C, 16'hFFF0); if (hold) bad("hold back in the card"); ww(32'hDFF1F4, 0);
	// over a driver's screen
	ww(32'hDFF1E6, 0);
	p96_open(C + 32'h12340, 2); want("P96", P96, 0, 2, C + 32'h12340);
	rl(32'hDFE1EC, a); rw(32'hDFE1F4, m); if (a != C + 32'h12340 || m != 2) bad("a P96 screen read back");
	cube_begin(); want("StaticCube over P96, no address yet: the screen's own", PROGRAM, 11, 5, C + 32'h12340);
	flip(F0); want("StaticCube over P96", PROGRAM, 11, 5, F0); cube_end(); want("StaticCube ends with the old values", P96, 0, 2, C + 32'h12340);
	asm_begin(F1); want("AsmSample over P96", PROGRAM, 11, 5, F1); asm_end(); want("AsmSample ends", P96, 0, 2, C + 32'h12340);
	asm_begin(F1); ww(32'hDFF1F4, 0); want("a program over P96 ends with 0", P96, 0, 2, C + 32'h12340);
	// ZBuffer_v2: a P96 screen of its own, only the address
	rl(32'hDFE1EC, oa); flip(F0); want("ZBuffer_v2", P96, 0, 2, F0); flip(F2); want("ZBuffer_v2 flips", P96, 0, 2, F2); flip(oa); want("ZBuffer_v2 ends", P96, 0, 2, C + 32'h12340);
	flip(F0); p96_pan(C + 32'h20000); want("the driver moves its screen: its own", P96, 0, 2, C + 32'h20000); rl(32'hDFE1EC, a); if (a != C + 32'h20000) bad("its address read back");
	p96_open(C + 32'h40000, 1, 0); want("another screen, 8 bit", P96, 0, 1, C + 32'h40000); rw(32'hDFE1F4, m); if (m != 1) bad("8 bit read back");
	p96_open(C + 32'h50000, 5, 0); want("another screen, 32 bit", P96, 0, 5, C + 32'h50000); rw(32'hDFE1F4, m); if (m != 5) bad("32 bit read back");
	p96_open(C + 32'h50000, 3, 0); want("another screen, 15 bit", P96, 0, 3, C + 32'h50000);
	// RiVA on it, 500 wide or more, and its end
	p96_open(C + 32'h60000, 2, 0); ww(32'hDFF1F4, 6); flip(F1); want("RiVA on P96", P96, 0, 6, F1); ww(32'hDFF1F4, 6); flip(F0); want("RiVA's next picture", P96, 0, 6, F0);
	ww(32'hDFF1F4, 2); want("RiVA ends: its memory as 565", P96, 0, 2, F0); p96_pan(C); want("the next screen", P96, 0, 2, C);
	ww(32'hDFF1F4, 6); flip(F1); ww(32'hDFF1F4, 2); p96_close(); want("RiVA ends, the screen closes", CHIPSET);
	ww(32'hDFF1F4, 6); flip(F1); want("size 0 without a P96 screen", CHIPSET); ww(32'hDFF1F4, 0);
	p96_open(C, 2); ww(32'hDFF1F4, 16'h0306); flip(F1); want("RiVA on 320 x 240", PROGRAM, 3, 6, F1); ww(32'hDFF1F4, 2); p96_close(); want("its end", CHIPSET);
	// P96 opens over a program
	asm_begin(F0); want("program", PROGRAM, 11, 5, F0); p96_open(C + 32'h100, 2); want("P96 opens", P96, 0, 2, C + 32'h100);
	flip(F1); want("the program flips on: in the P96 raster", P96, 0, 2, F1); ww(32'hDFF1F4, 0); want("the program ends", P96, 0, 2, C + 32'h100);
	asm_begin(F0); p96_open(C + 32'h200, 2); ww(32'hDFF1F4, 0); want("the program ends without a flip", P96, 0, 2, C + 32'h200);
	// P96 closes under a program
	asm_begin(F0); p96_close(); want("P96 closes: still the program", PROGRAM, 11, 5, F0); p96_pan(C + 32'h300); want("P96 pans while off", PROGRAM, 11, 5, F0);
	ww(32'hDFF1F4, 0); want("and its end", CHIPSET);
	// reset
	asm_begin(F0); want("program", PROGRAM, 11, 5, F0); rst <= 0; m_reset(); repeat (5) @(posedge clk); rst <= 1; want("reset", CHIPSET);
	p96_open(C, 2); rst <= 0; m_reset(); repeat (5) @(posedge clk); rst <= 1; want("reset on P96", CHIPSET);
	// the RESET instruction: the driver's ON is not touched by it
	asm_begin(F0); want("program", PROGRAM, 11, 5, F0); chip_reset(); want("RESET", CHIPSET); if (scr || hold) bad("RESET: scr, hold");
	p96_open(C + 32'h900, 2); asm_begin(F0); want("program over P96", PROGRAM, 11, 5, F0); ww(32'hDFF1EC, F1[31:16]); chip_reset(); want("RESET", P96, 0, 2, C + 32'h900); if (!scr || hold) bad("RESET over P96: scr, hold");
	// half an address and the end: no hold
	ww(32'hDFF1EC, F1[31:16]); want("half an address over P96", P96, 0, 2, C + 32'h900); if (!hold) bad("half an address: no hold"); ww(32'hDFF1F4, 0); want("and the end", P96, 0, 2, C + 32'h900); if (hold) bad("half an address: hold after the end");
	// the driver's screen on the chipset's raster
	p96_close(); asm_begin(F0); ww(32'hDFF1F4, 0); want("a program's end", CHIPSET); mm(1); want("NOCRTC: the driver's address", P96, 0, 2, C + 32'h900); flip(F1); want("a program's over it", P96, 0, 2, F1);
	p96_pan(C + 32'hA00); want("NOCRTC: the driver moves its screen", P96, 0, 2, C + 32'hA00); asm_begin(F0); mm(0); want("NOCRTC off: still the program", PROGRAM, 11, 5, F0); mm(1); want("NOCRTC on: the driver's", P96, 0, 2, C + 32'hA00); mm(0);
	// addresses that cannot be shown
	ww(32'hDFF1F4, 16'h0505); flip(32'h00100000); want("chip RAM", CHIPSET); flip(32'h41000000); want("SDRAM board", CHIPSET); flip(0); want("address 0", CHIPSET);
	flip(C + 2); want("the card", PROGRAM, 5, 5, C + 2);
	p96_open(C + 32'h700, 2); ww(32'hDFF1F4, 16'h0505); flip(32'h00100000); want("chip RAM over P96", P96, 0, 2, C + 32'h700); ww(32'hDFF1F4, 6); want("and with a format", P96, 0, 2, C + 32'h700);
	// old software (section 6)
	flip(0); ww(32'hDFF1F4, 0);
	for (int c = 0; c < 2; c++) begin
		fill(0, c); want("cleared, over P96", P96, 0, 2, C + 32'h700); fill(16'hFFFF, c); want("filled, over P96", P96, 0, 2, C + 32'h700); fill(0, c);
		p96_close(); fill(0, c); want("cleared", CHIPSET); fill(16'hFFFF, c); want("filled", CHIPSET); fill(16'h0505, c); want("a valid mode by accident", CHIPSET); fill(0, c); p96_open(C + 32'h700, 2);
	end
	p96_close();
	// reads at $DFF1xx: the chipset takes them as writes of $FFFF, we do not
	asm_begin(F0); cpu(32'hDFF1F4, 2, 0); cpu(32'hDFF1EC, 4, 0); ww(32'hDFE1F4, 0); wl(32'hDFE1EC, 0); want("$DFF1F4 read, $DFE1F4 written: nothing", PROGRAM, 11, 5, F0);
	rl(32'hDFE1EC, a); if (a != F0) bad("the address read back");
	// half an address
	ww(32'hDFF1EC, 16'h1A00); want("half an address", PROGRAM, 11, 5, F0); ww(32'hDFF1EE, 16'h0040); want("the other half", PROGRAM, 11, 5, 32'h1A000040);
	ww(32'hDFF1EE, 16'h0080); want("the low word alone", PROGRAM, 11, 5, 32'h1A000080);
	// bytes: in both halves, as the chipset gets them
	cpu(32'hDFF1F4, 1, 1, 5); want("a byte", PROGRAM, 5, 5, 32'h1A000080); cpu(32'hDFF1F5, 1, 1, 3); want("the other byte", PROGRAM, 3, 3, 32'h1A000080);
	cpu(32'hDFF1F2, 4, 1, 32'h00000A02); want("a long at $1F2", PROGRAM, 10, 2, 32'h1A000080); cpu(32'hDFF1F3, 2, 1, 32'h00000404); want("a word at an odd address", PROGRAM, 4, 4, 32'h1A000080);
	// formats and sizes
	for (int s = 0; s < 24; s++) for (int f = 0; f < 17; f++) begin
		automatic bit l = s <= 21 && f inside {1, 2, 3, 4, 5, 6, 8, 9, 10, 11, 14};
		ww(32'hDFF1F4, 16'(s << 8 | f)); flip(F0);
		if (l && s != 0) want($sformatf("mode %0d %0d", s, f), PROGRAM, s, f > 6 || (s == 17 && f inside {4, 5}) ? 7 : f, F0); else want($sformatf("mode %0d %0d", s, f), CHIPSET);
	end
	for (int b = 0; b < 16; b++) begin ww(32'hDFF1F4, 16'h0502 ^ (16'd1 << b)); frame("one bit of the mode"); end
	// by the Copper
	ww(32'hDFF1F4, 0); cop(26, 16'h0A02); copl(22, F1); cop(19, 16'h0100); want("by the Copper", PROGRAM, 10, 2, F1, 16'h0100);
	rl(32'hDFE1EC, a); if (a != F1) bad("the Copper's address read back"); cop(26, 0); want("by the Copper: 0", CHIPSET);
	dma(8'h80, 16'h0A02); dma(8'hFF, 16'h0A02); dma(8'h3A, 16'h0A02); want("other DMA", CHIPSET);
	// Apollo's P96 driver: its screen is a program's picture; a program over it
	card_open(5, 2, F0, 16'h0010); card_image(); card_ptr(100, 50); want("vampiregfx.card", PROGRAM, 5, 2, F0, 16'h0010); pointer("vampiregfx.card");
	if (spr.ap !== 1 || spr.hid !== 0) bad("its pointer");
	asm_begin(F1); want("a program over it", PROGRAM, 11, 5, F1, 16'h0010); asm_end(); want("and its end", PROGRAM, 5, 2, F0, 16'h0010);
	ww(32'hDFF1D0, 16383); ww(32'hDFF1D2, 16383); repeat (4) @(posedge clk); if (spr.hid !== 1) bad("16383 hides the pointer");
	card_ptr(10, 5); if (spr.hid !== 0) bad("shown again"); pointer("moved"); card_ptr(-20, -30); repeat (4) @(posedge clk); if (spr.hid !== 0) bad("hidden at the left and the top"); pointer("half outside");
	for (int i = 0; i < 65536; i += 97) begin card_ptr(5, 5); ww(32'hDFF1D0 + 2 * (i % 2), 16'(i)); if (spr.hid !== !(i < 2048 || i >= 65536 - 2048)) begin bad($sformatf("hidden or not at %h", i)); break; end end
	for (int i = 0; i < 256; i++) wl(32'hDFF388, {8'(i), 24'($urandom)}); palette("$DFF388");
	for (int i = 0; i < 256; i++) drvl('h400 + 4 * i, {8'd0, 24'($urandom)}); palette("the driver's palette");
	ww(32'hDFF388, 16'h2A11); ww(32'hDFF38A, 16'h2233); palette("half a palette entry at a time");
	ww(32'hDFF1F4, 0); want("SetDisplay off", CHIPSET);
	// the driver's pointer again
	for (int i = 0; i < 128; i++) drvw('h300 + 2 * i, 16'($urandom));
	for (int i = 0; i < 6; i++) drvw('h188 + 2 * i, 16'($urandom));
	pointer("the driver's pointer"); if (spr.ap !== 0) bad("the driver's pointer is not back");
	ww(32'hDFF1D0, 16383); repeat (4) @(posedge clk); if (spr.hid !== 1) bad("the driver's hidden too"); drvw('h180, 5); repeat (3) @(posedge clk); if (spr.hid !== 0) bad("and back with its next place");
	// the new pointer, as ApolloLib writes it, now and before (it copies longs to $DFD000)
	for (int i = 0; i < 256; i++) begin ww(32'hDFF3A8, 16'(i)); wl(32'hDFF3AA, 32'($urandom_range(32'hFFFFFF))); end
	pointer("its palette"); ww(32'hDFF390, 0); for (int i = 0; i < 512; i++) wl(32'hDFF394, $urandom); pointer("its image"); if (spr.np !== 1) bad("the new pointer is not shown");
	ww(32'hDFF3A8, 16'd77); ww(32'hDFF3AA, 16'h00A1); ww(32'hDFF3AC, 16'hB2C3); pointer("a colour in two words");
	ww(32'hDFF390, 510); for (int i = 0; i < 4; i++) wl(32'hDFF394, $urandom); pointer("over its end");
	drvw('h300, 1); pointer("P96's again"); if (spr.np !== 0) bad("P96's image does not take over");
	for (int i = 0; i < 512; i++) wl(32'hDFD000 + 4 * i, $urandom); pointer("$DFD000"); if (spr.np !== 1) bad("$DFD000 does not take over");
	ww(32'hDFF3A2, 5); if (spr.np !== 0) bad("Apollo's old pointer does not take over");
	// none of it reaches the chipset or the other registers
	for (int i = 0; i < 8; i++) wl(32'hDFD000 + 256 * i, $urandom);
	ww(32'hDFF390, 0); wl(32'hDFF394, 1); ww(32'hDFF3A8, 0); wl(32'hDFF3AA, 5); pointer("swallowed"); want("swallowed", CHIPSET);
	flip(F0); for (int i = 0; i < 64; i++) begin wl(32'hDFD1C0 + i, 32'h0B050B05); cpu(32'hDFD1C0 + i, 1, 1, 5); end want("$DFD1F4 is not $DFF1F4", CHIPSET);
	pointer("$DFD1D0 is not $DFF1D0");
endtask

// RiVA 0.55-apollo (facts from its source, 2026-12-30): $DFF1F4 as a word, the same value again for every picture, $DFF1EC as one
// long; nothing else is written, nothing read.  Flips come from a timer, anywhere in the picture.  Watched on every clock: what goes to
// raster and pixel path may change with a flip only, and then from the one address to the other.
bit   watch = 0; logic [31:0] w_old, w_new; logic [4:0] w_size; logic [2:0] w_fmt; logic w_hold; logic [15:0] w_mod; int w_n = 0;
always @(negedge clk) if (watch) begin
	w_n++;
	if (size != w_size || fmt != w_fmt || !use_addr || modulo != w_mod || !scr) bad($sformatf("RiVA: size %0d format %0d own %b while running", size, fmt, use_addr));
	if (addr != w_old && addr != w_new) bad($sformatf("RiVA: address %h between %h and %h", addr, w_old, w_new));
	if (w_hold && !hold) bad("RiVA: hold");                  // (in the card: up between the halves of an address, frame() looks after them)
end
task riva_play(logic [15:0] mode, logic [31:0] buf0, int len, bit again, bit held);       // 16 buffers, from the last one on
	automatic int b = 15; automatic pic_t e;
	ww(32'hDFF1F4, mode); flip(buf0 + 15 * len); frame("RiVA's first picture");
	w_size = size; w_fmt = fmt; w_mod = modulo; w_hold = held; w_old = addr; w_new = addr; watch = 1;
	for (int i = 0; i < 80; i++) begin
		repeat (rnd(200)) @(posedge clk);
		if (again) ww(32'hDFF1F4, mode);
		if (i < 3) flip(buf0 + 15 * len);
		else begin b = (b + 1) % 16; w_new = buf0 + b * len; flip(w_new); repeat (4) @(posedge clk); w_old = w_new; end
		if (addr != (i < 3 ? buf0 + 15 * len : w_new)) bad("RiVA: its flip lost");
		if (again && rnd(1) != 0) ww(32'hDFF1F4, mode);       // and between a flip and the raster's address point
	end
	watch = 0; frame("RiVA's last picture");
endtask
// driver 0.8 opens a screen (16 bit) with these four calls; SetSwitch writes on a change only
task drv08(int call, logic [31:0] a, bit sw);
	case (call)
		0: begin drvw('h104, 16'h0B03); for (int i = 0; i < 8; i++) drvw('h168 + 2 * i, 16'(700 + i)); end     // SetGC
		1: drvw('h106, 1);                                                                                   // SetDAC
		2: p96_pan(a);                                                                                       // SetPanning
		default: if (sw) drvw('h178, 1);                                                                     // SetSwitch
	endcase
endtask
// after RiVA's $0002 (its last address, in Fast RAM, stays behind): how: 0 the next screen comes in front, 1 the chipset between them;
// ord: the order of the driver's four calls; then a program, mode first or address first
task riva_after(int how, int ord, bit adr_first);
	automatic logic [31:0] s = C + 32'h100 * (ord + 1); automatic int c[4], l[4] = '{0, 1, 2, 3}, o = ord; automatic string n = $sformatf("after RiVA, %0d, order %0d", how, ord);
	for (int i = 0; i < 4; i++) begin automatic int k = o % (4 - i); o /= 4 - i; c[i] = l[k]; for (int j = k; j < 3; j++) l[j] = l[j + 1]; end
	p96_open(C + 32'h10000, 2); ww(32'hDFF1F4, 6); flip(F1); want({n, ": RiVA"}, P96, 0, 6, F1); if (!hold) bad({n, ": hold while it plays"});
	ww(32'hDFF1F4, 2); want({n, ": its end"}, P96, 0, 2, F1);
	if (how == 1) begin p96_close(); want({n, ": ON = 0"}, CHIPSET); if (hold || scr) bad({n, ": hold with ON = 0"}); end
	for (int i = 0; i < 4; i++) begin
		drv08(c[i], s, how == 1);
		if (how == 1 && (c[i] == 3 || !m_on)) begin frame({n, ": on the way"}); if (hold) bad({n, ": the old address is back"}); if (!m_on && now_shown().who != CHIPSET) bad({n, ": shown while off"}); end
		else if (how == 0) begin frame({n, ": on the way"}); if (hold && c[i] == 2) bad({n, ": hold after SetPanning"}); end
	end
	want({n, ": the new screen"}, P96, 0, 2, s); if (hold || !scr) bad({n, ": hold on the new screen"});
	if (ord % 2 != 0) begin p96_close(); want({n, ": closed"}, CHIPSET); if (hold || scr) bad({n, ": hold after it"}); end
	if (adr_first) begin flip(F2); if (m_on) want({n, ": a program's address"}, P96, 0, 2, F2); else want({n, ": a program's address"}, CHIPSET); ww(32'hDFF1F4, 16'h0502); end
	else begin ww(32'hDFF1F4, 16'h0502); frame({n, ": a program's mode"}); flip(F2); end
	want({n, ": a program"}, PROGRAM, 5, 2, F2, 16'h0040); if (!hold) bad({n, ": hold for a program"});
	ww(32'hDFF1F4, 0); if (m_on) want({n, ": its end"}, P96, 0, 2, s); else want({n, ": its end"}, CHIPSET); if (hold) bad({n, ": hold after a program"});
	p96_close();
endtask
task t_riva();
	logic [31:0] a; logic [15:0] m;
	ww(32'hDFF1E6, 16'h0040);                                    // left over from another program
	for (int c = 0; c < 4; c++) begin
		automatic logic [31:0] s = C + 32'h10000 * (c + 1), last_a;
		automatic logic [15:0] mode = c == 1 ? 16'h0106 : c == 2 ? 16'h0306 : 16'h0006;
		automatic logic [31:0] bufs = c == 3 ? C + 32'h400000 : 32'h18100000;                 // 3: our own RiVA, in the card's memory
		p96_open(s, 2); want("RiVA: its screen before", P96, 0, 2, s); if (hold) bad("RiVA: hold on a P96 screen");
		riva_play(mode, bufs, 640 * 360 * 2, c != 3, c != 3);
		last_a = addr;
		if (mode[15:8] == 0) want("RiVA plays", P96, 0, 6, last_a, 0); else want("RiVA plays", PROGRAM, int'(mode[15:8]), 6, last_a, 16'h0040);
		ww(32'hDFF1F4, 2); want("RiVA ends: section 2, its memory as 565 for a moment", P96, 0, 2, last_a);
		p96_close(); want("the screen closes", CHIPSET); if (hold || scr) bad("RiVA: hold after its end");
		// the address was never cleared
		rl(32'hDFE1EC, a); if (a != last_a) bad("RiVA: the old address read back");
		if (c[0]) begin ww(32'hDFF1F4, 16'h0505); want("the next program: the old address until its own", PROGRAM, 5, 5, last_a, 16'h0040);
			flip(F2); want("its own", PROGRAM, 5, 5, F2, 16'h0040); ww(32'hDFF1F4, 0); want("its end", CHIPSET); end
		else begin p96_open(s + 32'h1000, 2); want("the next P96 screen: its own address", P96, 0, 2, s + 32'h1000); if (hold) bad("RiVA: hold on the next screen");
			ww(32'hDFF1F4, 16'h0505); want("a program over it: that screen's address, not RiVA's", PROGRAM, 5, 5, s + 32'h1000, 16'h0040);
			ww(32'hDFF1F4, 0); want("its end", P96, 0, 2, s + 32'h1000); p96_close(); want("closed", CHIPSET); end
	end
	for (int h = 0; h < 2; h++) for (int o = 0; o < 24; o++) for (int f = 0; f < 2; f++) riva_after(h, o, 1'(f));
	// the flip and the mode written again as the raster takes the address
	p96_open(C + 32'h10000, 2); ww(32'hDFF1F4, 6); flip(F0); repeat (4) @(posedge clk);
	for (int gap = 0; gap < 60; gap++) begin
		automatic logic [31:0] o = gap % 2 != 0 ? F1 : F0, n = gap % 2 != 0 ? F0 : F1; automatic logic [27:0] g;
		take = 1; flip(o); repeat (8) @(posedge clk);
		fork begin repeat (20) @(posedge clk); ww(32'hDFF1F4, 6); flip(n); end
			begin repeat (gap) @(posedge clk); take <= 0; @(posedge clk); @(negedge clk); g = pix.rows.base; end join
		checks++; if (g != ddr(o) && g != ddr(n)) bad($sformatf("RiVA, distance %0d: address %h of %h and %h", gap, g, ddr(o), ddr(n)));
	end
	take = 1;
	$display("RiVA: %0d clocks watched", w_n);
	if (w_n < 10000) bad("too little seen");
endtask

function logic [31:0] any_addr();
	case (rnd(9)) 0: return F0 + rnd(4095); 1: return F1; 2: return F2; 3: return C + rnd(32'hFFFFFF); 4: return $urandom; 5: return 0; 6: return 32'h00100000 + rnd(65535);
		7: return {4'h1, 28'($urandom)}; 8: return {2'b01, 30'($urandom)}; default: return 32'h1F000000 - rnd(2); endcase
endfunction
function logic [15:0] any_mode();
	case (rnd(5)) 0: return 0; 1: return 16'(rnd(6)); 2: return 16'($urandom); 3: return 16'h0B05; default: return {8'(rnd(22)), 8'(rnd(15))}; endcase
endfunction
function logic [31:0] any_or(); return rnd(9) == 0 ? m_daddr() : any_addr(); endfunction      // the driver's own too
task t_random(int n);
	for (int i = 0; i < n && errors < 12; i++) begin
		automatic int k = rnd(26); automatic logic [31:0] a;
		case (k)
			0, 1: ww(32'hDFF1F4, any_mode());
			2, 3: flip(any_or());
			4: cop(26, any_mode());
			5: copl(22, any_addr());
			6: cop(rnd(30), 16'($urandom));
			7: ww(32'hDFF1EC + 2 * rnd(1), 16'(any_addr() >> 16));
			8: drvw('h178, 16'(rnd(3) != 0));
			9: p96_pan(C + ($urandom & 24'hFFFFFE));
			10: p96_open(C + ($urandom & 24'hFFFFFE), 1 + rnd(1), 1'(rnd(1)));
			11: drvw('h106, 16'(1 << rnd(2)));
			12, 13: cpu(32'hDFF1C0 + rnd(63), 1 << rnd(2), 1, rnd(1) != 0 ? $urandom : {any_mode(), any_mode()});
			14, 15, 16: cpu(32'hDFE1C0 + (rnd(1) != 0 ? rnd(63) : 'h2C + 2 * rnd(5)), 1 << rnd(2), 0);
			17: begin a = 32'hDFF000 + (rnd(1) != 0 ? rnd(4095) : 'h380 + rnd(63)); if (!honig(a)) cpu(a, 1 << rnd(2), 1'(rnd(1)), $urandom); end
			18: begin a = {rnd(3) == 0 ? 8'h01 : 8'h00, 24'hDFC000 + 24'(rnd(16383))}; if (!honig(a)) cpu(a, 1 << rnd(2), 1'(rnd(1)), $urandom); end
			19: begin line <= 12'($urandom); repeat (4) @(posedge clk); cpu(32'hDFF204 + rnd(3), 1 << rnd(2), 0); end
			20: dma(8'(rnd(8'hDF)), 16'($urandom));
			21: begin wl(32'hDFF388, $urandom); if (rnd(1) != 0) drvl('h400 + 4 * rnd(255), $urandom); end
			26: case (rnd(6)) 0, 1: copfarl('h388, $urandom); 2: repeat (rnd(5)) copfarl('h394, $urandom); 3: copfar('h390 + 2 * rnd(3), 16'($urandom)); 4: copfar('h3A2 + 2 * rnd(5), 16'($urandom));
				default: copfar(rnd(3) == 0 ? 'h388 + 2 * rnd(1) : 'h200 + 2 * rnd('h2FF), 16'($urandom)); endcase
			24: case (rnd(3)) 0: ww(32'hDFF390, 16'($urandom)); 1: repeat (rnd(5)) wl(32'hDFF394, $urandom); 2: wl(32'hDFD000 + 4 * rnd(511), $urandom); default: begin if (rnd(1) != 0) ww(32'hDFF3A8, 16'($urandom)); wl(32'hDFF3AA, $urandom); end endcase
			22: if (rnd(1) != 0) wl(32'hDFF800 + rnd(60), $urandom); else drvw('h180 + 2 * rnd(9), 16'($urandom));
			23: if (rnd(4) == 0) mm(1'(rnd(1))); else if (rnd(4) == 0) chip_reset();
			default: if (rnd(20) == 0) begin rst <= 0; m_reset(); repeat (3) @(posedge clk); rst <= 1; end
		endcase
		if (rnd(3) != 0) frame($sformatf("step %0d (%0d)", i, k));
		if (i % 64 == 0) pointer($sformatf("step %0d", i));
		if (i % 512 == 0) palette($sformatf("step %0d", i));
	end
	$display("shown: chipset %0d, P96 %0d (a program's address %0d), program %0d", seen[CHIPSET], seen[P96], n_sz0, seen[PROGRAM]);
	if (seen[CHIPSET] < 100 || seen[P96] < 100 || seen[PROGRAM] < 100 || n_sz0 < 50) bad("too little seen");
endtask

// CPU and Copper at once: neither may be lost, whatever their distance; and what the raster and the reads see of a change
function logic [27:0] ddr(logic [31:0] a);
	return a >= 32'h1E000000 ? 28'hE000000 + 28'(a[23:0]) : a >= 32'h1C000000 ? 28'hC000000 + 28'(a[24:0]) : a >= 32'h18000000 ? 28'h8000000 + 28'(a[25:0]) : 28'(a[26:0]);
endfunction
task cpu_line(output logic [31:0] v);
	@(posedge clk); req <= 1; cwe <= 0; csize <= 2; caddr <= 32'hDFF204; @(negedge clk);
	while (!done) @(negedge clk);
	@(posedge clk); v = rq; req <= 0; @(posedge clk);
endtask
task t_both();
	logic [31:0] a;
	ww(32'hDFF1F4, 16'h0B05); flip(F0); ww(32'hDFF1E6, 0); serial = 0;
	for (int gap = 0; gap < 96 && errors < 12; gap++) for (int r = 0; r < 6; r++) begin
		automatic logic [31:0] ca = any_addr(), x = $urandom; automatic logic [15:0] cm = {8'(1 + rnd(20)), 8'(1 + rnd(2))};
		while (ph != 0) @(posedge clk);
		fork
			begin repeat (48 - gap / 2) @(posedge clk);
				case (r) 0, 1: wl(32'hDFF1EC, ca); 2: ww(32'hDFF1F4, cm); 3: ww(32'hDFF1E6, x[15:0]); 4: drvw('h108, 16'h1234); default: wl(32'hDFF1D0, x); endcase end
			begin repeat (gap - gap / 2) @(posedge clk);
				case (r) 0, 4: cop(26, cm); 1: cop(19, x[15:0]); 2, 3: copl(22, ca); default: begin cop(19, x[15:0]); cop(26, cm); end endcase end
		join
		repeat (12) @(posedge clk); checks++;
		if (r < 4 && addr != ca) bad($sformatf("distance %0d, %0d: the address lost", gap, r));
		if (r inside {0, 2, 4, 5} && (dut.last[26] != cm || {3'd0, dut.m_size, 5'd0, dut.m_fmt} != cm)) bad($sformatf("distance %0d, %0d: the mode lost", gap, r));
		if (r inside {1, 3, 5} && modulo != x[15:0]) bad($sformatf("distance %0d, %0d: the modulo lost", gap, r));
		if (r == 5 && {spr.ax, spr.ay} != {x[27:16], x[11:0]}) bad($sformatf("distance %0d: the pointer lost", gap));
	end
	// the driver takes the screen as the Copper sets a mode: either way round, but whole
	drvw('h178, 1);
	for (int gap = 0; gap < 64; gap++) begin
		cop(26, 0);
		while (ph != 0) @(posedge clk);
		fork begin repeat (32) @(posedge clk); drvw('h178, 1); end begin repeat (gap) @(posedge clk); cop(26, 16'h0B05); end join
		repeat (8) @(posedge clk); checks++;
		if (!(dut.m_size == 0 && dut.m_fmt == 0 && !dut.written || dut.m_size == 11 && dut.m_fmt == 5 && dut.written)) bad("half a change");
		if (gap > 50 && dut.m_size != 11) bad("the Copper's mode lost behind the driver");
	end
	drvw('h178, 0);
	// an address written as the raster takes it: the old one or the new one
	ww(32'hDFF1F4, 16'h0B02); flip(F0); repeat (4) @(posedge clk); cur <= 11;
	for (int gap = 0; gap < 40; gap++) begin
		automatic logic [31:0] o = gap % 2 != 0 ? F1 : F0, n = gap % 2 != 0 ? F0 : F1; automatic logic [27:0] t;
		take <= 1; flip(o); repeat (8) @(posedge clk);
		fork begin repeat (20) @(posedge clk); flip(n); end
			begin repeat (gap) @(posedge clk); take <= 0; @(posedge clk); @(negedge clk); t = pix.rows.base; end join
		checks++; if (t != ddr(o) && t != ddr(n)) bad($sformatf("distance %0d: address %h of %h and %h", gap, t, ddr(o), ddr(n)));
	end
	// $DFF204 while the line goes on: both words of one line
	for (int i = 0; i < 400; i++) begin
		line <= 12'h0FC; repeat (6) @(posedge clk);
		fork begin repeat (4) @(posedge clk); cpu_line(a); end begin repeat (12) begin @(posedge clk); if (rnd(2) == 0) line <= line + 1; end end join
		checks++; if (a[31:20] != 0 || a[7:0] != 0 || a[19:8] < 12'h0FC || a[19:8] > line) bad($sformatf("$DFF204 is %h", a));
	end
endtask

// $DFF388 by the Copper.  The colours go into one memory with the CPU's: every one of both must be there at the end
int n_late = 0, n_ptgl = 0;
logic pt_q = 0; int pt_n = 0;
always @(posedge clk) begin                    // clocks from the change to the memory's write
	pt_q <= pal_tgl; if (pt_q != pal_tgl) n_ptgl++;
	if (pal_tgl != ak.pal_seen) begin pt_n <= pt_n + 1; if (pt_n >= n_late) n_late <= pt_n + 1; end else pt_n <= 0;
end
task cpu_fast(logic [31:0] a, logic [31:0] v);        // the sequencer's two cycles, one straight behind the other
	@(posedge clk); ak_eg <= a[31:12] == 20'h00DFF; ak_wr <= 1; ak_a <= a[10:0]; ak_d <= v[31:16];
	@(posedge clk); ak_req <= 1; do @(posedge clk); while (!ak_ack);
	ak_req <= 0; ak_a <= a[10:0] + 11'd2; ak_d <= v[15:0];
	@(posedge clk); ak_req <= 1; do @(posedge clk); while (!ak_ack);
	ak_req <= 0;
endtask
task t_pal();
	automatic logic [31:0] v; automatic int n0;
	for (int i = 0; i < 256; i++) copfarl('h388, {8'(i), 24'($urandom)}); palette("the Copper's colours");
	copfar('h388, 16'h2A11); repeat (48) @(posedge clk); copfar('h38A, 16'h2233); palette("a colour in two words");
	copfar('h38A, 16'h4455); palette("the low word alone: the same colour again"); copfar('h388, 16'h2B66); palette("the high word alone: nothing");
	// each has a high half of its own
	ww(32'hDFF388, 16'h1177); copfarl('h388, 32'h12345678); ww(32'hDFF38A, 16'h8899); palette("the Copper between the CPU's halves");
	copfar('h388, 16'h139A); wl(32'hDFF388, 32'h14ABCDEF); repeat (48) @(posedge clk); copfar('h38A, 16'hBCDE); palette("the CPU between the Copper's halves");
	copfar('h388, 16'h15A5); drvl('h400 + 4 * 22, 32'h005A5A5A); repeat (48) @(posedge clk); copfar('h38A, 16'h5AA5); palette("the driver between them");
	// a MOVE to EAGA's own registers behind it, and before the low word
	copfar('h388, 16'h1611); repeat (48) @(posedge clk); cop(19, 16'h0040); repeat (48) @(posedge clk); copfar('h38A, 16'h2212); repeat (48) @(posedge clk); cop(19, 16'h0080); palette("a modulo between the halves and behind them");
	want("the modulo", CHIPSET); if (modulo != 16'h0080) bad("the modulo lost");
	// no other address above $1FF is one of ours, and none is one of $DFF1C0-1FE; the pointers have theirs
	for (int o = 'h200; o < 'h800; o += 2) begin n0 = n_ptgl; copfar(o, 16'h0B05 ^ 16'(o << 4)); repeat (8) @(posedge clk); if ((n_ptgl != n0) != (o == 'h38A)) bad($sformatf("a word to $%h by the Copper", o)); end
	palette("every other address"); pointer("every other address"); want("every other address", CHIPSET);
	// a reset leaves the memory, and the next colour comes as it should
	copfar('h388, 16'h1733); rst <= 0; m_reset(); repeat (5) @(posedge clk); rst <= 1; repeat (48) @(posedge clk); copfar('h38A, 16'h3334); palette("a reset between the halves");
	checks += 10;
	// both at once without a pause: the Copper's long in 128 clocks, the CPU's as fast as the sequencer goes, $DFF388 or the driver's palette
	serial = 0;
	for (int r = 0; r < 40 && errors < 12; r++) begin
		automatic logic [31:0] cv [0:63], pv [0:255]; automatic int np = 0; automatic bit stop = 0;
		for (int i = 0; i < 64; i++) cv[i] = {8'(2 * i + 1), 24'($urandom)};
		repeat (rnd(200)) @(posedge clk);
		fork
			begin for (int i = 0; i < 64; i++) begin copfar('h388, cv[i][31:16]); while (ph != 8) @(posedge clk); repeat (32) @(posedge clk); copfar('h38A, cv[i][15:0]); while (ph != 8) @(posedge clk); repeat (32) @(posedge clk); end stop = 1; end
			while (!stop) begin
				automatic logic [31:0] x = {8'(2 * np), 24'($urandom)};
				if (rnd(3) != 0) cpu_fast(32'hDFF388, x); else cpu_fast(32'h00B80400 + 4 * int'(x[31:24]), {8'd0, x[23:0]});
				m_pal[x[31:24]] = x[23:0]; np++;
				if (r % 4 == 3) repeat (rnd(5)) @(posedge clk);
			end
		join
		for (int i = 0; i < 64; i++) m_pal[cv[i][31:24]] = cv[i][23:0];
		palette("CPU and Copper without a pause"); checks++;
		if (np < 500) bad("the CPU was not at it");
	end
	// the same colour by both at once: one of them, whole
	for (int gap = 0; gap < 160 && errors < 12; gap++) begin
		automatic logic [31:0] x = {8'd7, 24'($urandom)}, y = {8'd7, 24'($urandom)};
		fork copfarl('h388, x); begin repeat (gap) @(posedge clk); cpu_fast(32'hDFF388, y); end join
		repeat (8) @(posedge clk); idx <= 7; repeat (3) @(posedge clk); checks++;
		if ({pr, pg, pb} != x[23:0] && {pr, pg, pb} != y[23:0]) bad($sformatf("one colour by both, distance %0d: %h of %h and %h", gap, {pr, pg, pb}, x, y));
	end
	$display("the Copper's colours: %0d, the longest wait %0d clocks", n_ptgl, n_late);
	if (n_late < 2 || n_late > 16) bad("the wait for the CPU's writes: not seen, or too long");
endtask

// The pointers by the Copper, alone and beside the CPU: every word of both must be there, and the one shown is the one written last
int n_wait = 0, n_held = 0, held = 0;
always @(posedge clk) if (spr.x_due && !spr.x_go) begin held <= held + 1; if (held == 0) n_held++; if (held >= n_wait) n_wait <= held + 1; end else held <= 0;
int w_o, w_go = 0, w_fin = 0; logic [15:0] w_v;
task cw(int o, logic [15:0] v); w_o = o; w_v = v; w_go++; wait (w_fin == w_go); endtask      // the Copper's words, one straight behind the other
initial forever begin wait (w_fin != w_go); cw_body(w_o, w_v); w_fin++; end
task cw_body(int o, logic [15:0] v); copfar(o, v); while (ph != 8) @(posedge clk); repeat (32) @(posedge clk); endtask
task cl(int o, logic [31:0] v); cw(o, v[31:16]); cw(o + 2, v[15:0]); endtask
task t_ptr();
	automatic logic [1:0] was, own_p, own_c; automatic int n = 0;
	for (int i = 0; i < 256; i++) begin cw('h3A8, 16'(i)); cl('h3AA, $urandom); end
	cw('h390, 0); for (int i = 0; i < 512; i++) cl('h394, $urandom); pointer("the Copper's new pointer");
	for (int i = 1; i < 4; i++) cw('h3A0 + 2 * i, 16'($urandom)); pointer("the Copper's colours of the old one");
	cw('h390, 16'hFE07); cw('h396, 16'h12FF); cw('h396, 16'h3400); cw('h394, 16'h56FF); pointer("half longs");
	cw('h390, 511); cl('h394, 32'h11FF2200); cl('h394, 32'h33FF4400); pointer("round the end");
	ww(32'hDFF390, 100); cl('h394, $urandom); wl(32'hDFF394, $urandom); cw('h3A8, 77); wl(32'hDFF3AA, $urandom); ww(32'hDFF3A8, 78); cl('h3AA, $urandom); pointer("one place and one number for both");
	cw('h3A8, 79); rst <= 0; m_reset(); repeat (5) @(posedge clk); rst <= 1; cl('h3AA, $urandom); pointer("a reset between");
	// the CPU without a pause at every door that uses neither the place nor the number
	for (int r = 0; r < 12 && errors < 12; r++) begin
		automatic bit stop = 0;
		fork
			begin
				cw('h390, 16'(r * 8));
				for (int i = 0; i < 40; i++) case (rnd(3)) 0, 1: cl('h394, $urandom); 2: begin cw('h3A8, 16'(rnd(255))); cl('h3AA, $urandom); end default: cw('h3A2, 16'($urandom)); endcase
				stop = 1;
			end
			while (!stop) begin
				automatic logic [31:0] x = $urandom; automatic int o = rnd(127);
				case (rnd(5))
				0, 1: wl(32'hDFD400 + 4 * rnd(255), x);
				2: begin cpu_fast(32'hDFF3A4, x); m_eg('h3A4, x[31:16]); m_eg('h3A6, x[15:0]); end
				3: begin cpu_fast(32'h00B8018C, x); m_drv('h18C, x[31:16]); m_drv('h18E, x[15:0]); end
				4: begin cpu_fast(32'hDFF800 + 4 * (o & 15), x); m_eg('h800 + 4 * (o & 15), x[31:16]); m_eg('h802 + 4 * (o & 15), x[15:0]); end
				default: begin cpu_fast(32'h00B80300 + 4 * (o & 63), x); m_drv('h300 + 4 * (o & 63), x[31:16]); m_drv('h302 + 4 * (o & 63), x[15:0]); end
				endcase
				n++;
			end
		join
		cw('h394, 16'h77FF); pointer("the CPU and the Copper without a pause");
	end
	if (n < 1000) bad("the CPU was not at it");
	// one word of each at every distance: the pointer is one of the two's
	for (int c = 0; c < 3; c++) for (int p = 0; p < 6; p++) for (int gap = 0; gap < 64 && errors < 12; gap++) if (c != 1 || p != 4) begin
		drvw('h300, 16'(gap)); repeat (4) @(posedge clk);
		while (ph != 0) @(posedge clk);
		fork
			copfar(c == 0 ? 'h3A2 : c == 1 ? 'h394 : 'h3AC, 16'($urandom));
			begin repeat (gap) @(posedge clk); case (p) 0: ww(32'hDFF804, 16'($urandom)); 1: ww(32'hDFD7F0, 16'($urandom)); 2: ww(32'hDFF3A4, 16'($urandom)); 3: drvw('h304, 16'($urandom)); 4: ww(32'hDFF394, 16'($urandom)); default: drvw('h18E, 16'($urandom)); endcase end
		join
		repeat (40) @(posedge clk); checks++;
		own_c = c == 0 ? 2'b10 : 2'b01; own_p = p == 0 || p == 2 ? 2'b10 : p == 1 || p == 4 ? 2'b01 : 2'b00;
		if (c == 2) own_c = own_p; if (c == 1 && p == 5) own_p = 2'b01;       // (the driver's registers leave the new pointer)
		was = {spr.ap, spr.np}; if (was != own_c && was != own_p) bad($sformatf("the Copper's word %0d and the CPU's %0d, distance %0d: old, new are %b", c, p, gap, was));
		m_np = spr.np; pointer($sformatf("the Copper's word %0d and the CPU's %0d, distance %0d", c, p, gap));
	end
	$display("the pointers: %0d words of the Copper's waited, %0d clocks at most", n_held, n_wait);
	if (n_held < 20 || n_wait > 16) bad("the wait for the CPU's writes: not seen, or too long");
endtask

// critic: every word of the Copper's in $DFF380-3BF goes in once, whole, within 64 clocks, whatever the CPU does at every door, the shared place and number too; none of another address
int s_in = 0, s_out = 0, s_max = 0, s_t = 0, s_same = 0; bit s_v = 0; logic [5:1] s_a; logic [15:0] s_d; logic s_q = 0; bit s_on = 0; int c_np = 0, c_ak = 0; logic s_wq = 0;
always @(posedge clk) begin
	s_q <= x_tgl; s_t <= s_t + 1; s_wq <= |{spr_we[1:0], eg_spr};
	if (s_on) begin
		c_np += int'(np_we); c_ak += int'(|{spr_we[1:0], eg_spr} && !s_wq);
		if (spr.x_go) begin
			if (!s_v) bad("a word that is not there, or twice");
			else if (spr.x_a != s_a || spr.x_d != s_d) bad("another word");
			if (np_we || spr.col_we_r || spr.reg_we_r || spr.pimg_we_r) bad("with the CPU's");
			s_v = 0; s_out++; if (s_t > s_max) s_max = s_t;
		end
		if (x_tgl != s_q) begin
			if (s_v) bad("a word of the Copper's lost");
			s_v = x_hit; s_t <= 1; s_a = t_a; s_d = t_d; s_in += int'(x_hit);
		end
	end
end
int far_in = 0;
task t_crit();
	automatic bit stop = 0; automatic int n = 0;
	// $DFF3A0: no register of the pointer's in eaga.md; what does the Copper's word there do, and the CPU's?
	ww(32'hDFF390, 0); wl(32'hDFF394, 32'h42FF42FF); repeat (8) @(posedge clk);
	$display("CRIT new pointer written: old %b new %b", spr.ap, spr.np);
	cw('h3AE, 16'h1234); cw('h392, 16'h1234); cw('h398, 16'h1234); cw('h3B0, 1); cw('h380, 1); $display("CRIT after $3AE, $392, $398, $3B0, $380 by the Copper: old %b new %b", spr.ap, spr.np);
	ww(32'hDFF3A0, 16'h0F0); repeat (8) @(posedge clk); $display("CRIT after $DFF3A0 by the CPU:    old %b new %b", spr.ap, spr.np);
	cw('h3A0, 16'h0F0); $display("CRIT after $DFF3A0 by the Copper: old %b new %b", spr.ap, spr.np);
	s_on = 1; serial = 0;
	fork
		begin
			for (int i = 0; i < 60000; i++) begin
				automatic int o = rnd(3) != 0 ? 'h380 + 2 * rnd(31) : rnd(1) != 0 ? 'h200 + 2 * rnd('h2FF) : 'h1C0 + 2 * rnd(30);
				if (o == 'h1DC || o == 'h1FC) o = 'h1D0;
				far_in += int'(o >= 'h380 && o < 'h3C0);
				if (o < 'h200) begin dma(8'(o >> 1), 16'($urandom)); while (ph != 8) @(posedge clk); repeat (32) @(posedge clk); end else cw(o, 16'($urandom));
			end
			stop = 1;
		end
		while (!stop) begin
			automatic logic [31:0] x = $urandom; automatic int o = rnd(127);
			case (rnd(9))
			0: wl(32'hDFD000 + 4 * rnd(511), x);
			1: wl(32'hDFF394, x);
			2: wl(32'hDFF3AA, x);
			3: ww(rnd(1) != 0 ? 32'hDFF390 : 32'hDFF3A8, x[15:0]);
			4, 5: repeat (rnd(12)) cpu_fast(32'hDFF3A4, x);
			6: repeat (rnd(12)) cpu_fast(32'h00B80188 + 4 * rnd(2), x);
			7: repeat (rnd(16)) cpu_fast(32'hDFF800 + 4 * (o & 15), x);
			8: repeat (rnd(16)) cpu_fast(32'h00B80300 + 4 * (o & 63), x);
			default: cpu_fast(32'hDFF388, x);
			endcase
			n++;
		end
	join
	repeat (64) @(posedge clk); checks += s_out;
	if (s_in != far_in || s_out != far_in || s_v) bad($sformatf("%0d of the list, %0d at the unit, %0d taken", far_in, s_in, s_out));
	$display("CRIT %0d words of the Copper's for $380-3BF, %0d taken, longest %0d clocks from the toggle; the CPU: %0d words at the new pointer's port, %0d at Akiko's doors", far_in, s_out, s_max, c_np, c_ak);
endtask

initial begin
	automatic string t = "rows"; automatic int n = 20000;
	void'($value$plusargs("test=%s", t)); void'($value$plusargs("n=%d", n));
	for (int i = 0; i < 32; i++) last[i] = 0;
	m_ctl = 0; m_ctl2 = 0; m_far = 0; m_start = 0; m_reset();
	repeat (8) @(posedge clk); rst <= 1; repeat (4) @(posedge clk);
	// what a reset leaves as it was, set once
	drvl('h100, 0); drvw('h104, 0); drvw('h106, 2);
	for (int i = 0; i < 128; i++) drvw('h300 + 2 * i, 0);
	for (int i = 0; i < 6; i++) drvw('h188 + 2 * i, 0);
	for (int i = 0; i < 256; i++) drvl('h400 + 4 * i, 0);
	wl(32'hDFF1D0, 0); flip(0); ww(32'hDFF1E6, 0); ww(32'hDFF388, 0);
	case (t) "rows": t_rows(); "riva": t_riva(); "random": t_random(n); "pal": t_pal(); "ptr": t_ptr(); "crit": t_crit(); default: t_both(); endcase
	$display("REGS %s: %0d checks, %0d errors", t, checks, errors);
	$display("REGS TB: %s", errors == 0 && checks > 0 ? "PASS" : "FAIL");
	$finish;
end
initial begin #400ms; $display("ph %0d req %b sel %b done %b ak_req %b ak_ack %b rst %b dbr %b", ph, req, sel, done, ak_req, ak_ack, rst, dbr); bad("no end"); $display("REGS TB: FAIL"); $finish; end
endmodule
