// $DFF380 (S09): 24 bits for a colour of the chipset's, by the Copper and by the CPU.  eaga_tap and the whole denise, both tables read out and compared with a model in every clock of
// clk28, in the clock of the write too.  And the tap's words for Honig, Natty and the pointers (hn_*, nt_*, pt_hit, S09 steps 3, 2 and 4).  Colours by the registers, BPLCON2's RDRAM, BPLCON3's bank and LOCT, with and without AGA, and the two ways of $DFF380 come in any order.
//   regs.sh table [seed]
`timescale 1ns/1ps
module table_tb;
logic clk = 0; int ph = 0; always #18 clk = ~clk;
wire en7 = ph == 3;
int errors = 0, checks = 0, n_reg = 0, n_cop = 0, n_cpu = 0, n_over = 0, n_hon = 0, n_nat = 0, n_poi = 0, n_low = 0;
bit m_tgl = 0, m_hn = 0, m_hit = 0; bit m_pt = 0; bit [1:0] m_nt = 0; logic [7:1] m_a; logic [15:0] m_d;      // the tap
function int rnd(int n); return int'($urandom_range(n)); endfunction
task bad(string s); if (errors++ < 12) $display("FAIL %s at %0t", s, $time); endtask

bit started = 0, rst = 1;
logic dbr = 0, far_we = 0, cpu_we = 0, cpu_lo = 0, aga = 1; logic [8:1] ra = 8'hFF; logic [10:1] far_a = 10'h1C1; logic [15:0] rd = 0;
wire pl_we; wire [31:0] pl; wire tgl, hn_tgl, hn_hit; wire pt_hit; wire [1:0] nt_hit; wire [7:6] nt_a; wire [5:1] a; wire [15:0] d;
eaga_tap tap (.clk, .clk7_en(en7), .dbr, .reg_address(ra), .reg_data(rd), .far_we, .far_a, .cpu_we, .cpu_lo, .tgl, .a, .d, .pal_tgl(), .pal(), .hn_tgl, .hn_hit, .nt_hit, .nt_a, .pt_hit, .pl_we, .pl);
denise den (.clk, .clk7_en(en7), .c1(1'b0), .c3(1'b0), .cck(1'b0), .reset(rst), .strhor(1'b0), .reg_address_in(ra), .data_in(rd), .chip48(48'd0), .data_out(), .pl_we, .pl, .blank(1'b0),
	.red(), .green(), .blue(), .a1k(1'b0), .ecs(1'b1), .aga, .hires(), .shres_out());

logic [23:0] col [0:255], ham [0:255];                     // the tables that sprites, playfields and EHB use, and HAM's
logic [15:0] con2 = 0, con3 = 0, hc = 0, hp = 0;           // the high word of the Copper's and of the CPU's
function logic [23:0] low(logic [23:0] was, logic [11:0] d, logic loct);
	return loct ? {was[23:20], d[11:8], was[15:12], d[7:4], was[7:4], d[3:0]} : {{2{d[11:8]}}, {2{d[7:4]}}, {2{d[3:0]}}};
endfunction
function logic [31:0] raw(logic [23:0] c); return {4'd0, c[23:20], c[15:12], c[7:4], 4'd0, c[19:16], c[11:8], c[3:0]}; endfunction
always @(posedge clk) begin
	ph <= (ph + 1) % 4;
	if (en7) begin
		if (ra[8:6] == 3'b110) begin
			automatic logic [7:0] n = {aga ? con3[15:13] : 3'd0, ra[5:1]}; automatic logic loct = aga && con3[9];
			if (!(aga && con2[8])) begin ham[n] = low(ham[n], rd[11:0], loct); col[n] = low(col[n], rd[11:0], loct); end
			n_reg++;
		end
		if (ra == 8'(9'h104 >> 1)) con2 = rd;
		if (ra == 8'(9'h106 >> 1)) con3 = rd;
		if (far_we || (dbr && ra[8:6] == 3'b111 && ra != 8'hFF)) begin
			m_hn = !m_hn; m_d = rd; m_a = far_we ? far_a[7:1] : {m_a[7:6], ra[5:1]}; m_hit = far_we && {far_a, 1'b0} >= 11'h250 && {far_a, 1'b0} < 11'h290;
			m_nt = !far_we ? 2'b00 : {far_a, 1'b0} >= 11'h400 && {far_a, 1'b0} < 11'h500 ? 2'b10 : {1'b0, {far_a, 1'b0} >= 11'h290 && {far_a, 1'b0} < 11'h2A0}; n_nat += int'(m_nt != 0);
			m_pt = far_we && {far_a, 1'b0} >= 11'h380 && {far_a, 1'b0} < 11'h3C0; n_poi += int'(m_pt);
			if (!far_we) begin m_tgl = !m_tgl; n_low++; end
			n_hon += int'(m_hit);
		end
		if (far_we) begin
			if (far_a == 10'(11'h382 >> 1)) begin col[hc[15:8]] = {hc[7:0], rd}; ham[hc[15:8]] = {hc[7:0], rd}; n_cop++; n_over += int'(con2[8] || con3[9] || con3[15:13] != hc[15:13]); end
			if (!far_a[1]) hc = rd;
		end
		if (cpu_we && !cpu_lo) hp = rd;
		if (cpu_we && cpu_lo) begin col[hp[15:8]] = {hp[7:0], rd}; ham[hp[15:8]] = {hp[7:0], rd}; n_cpu++; end
	end
end
always @(negedge clk) if (started && ({tgl, hn_tgl, hn_hit, nt_hit, pt_hit, a, d} !== {m_tgl, m_hn, m_hit, m_nt, m_pt, m_a[5:1], m_d} || (nt_hit != 0 && nt_a !== m_a[7:6]))) begin bad("the tap's word"); $finish; end
always @(negedge clk) if (started) for (int i = 0; i < 256; i++) begin
	checks++;
	if (den.clut0.clut.colortable_ram.ram_block[i] !== raw(col[i])) begin bad($sformatf("colour %0d is %h, must be %h", i, den.clut0.clut.colortable_ram.ram_block[i], raw(col[i]))); $finish; end
	if (den.ham0.clut.colortable_ram.ram_block[i] !== raw(ham[i])) begin bad($sformatf("HAM's colour %0d is %h, must be %h", i, den.ham0.clut.colortable_ram.ram_block[i], raw(ham[i]))); $finish; end
end

task cyc(); @(posedge clk); while (!en7) @(posedge clk); #1; dbr = 0; far_we = 0; cpu_we = 0; ra = 8'hFF; cpu_lo = 1'(rnd(1)); far_a = rnd(7) == 0 ? 10'(11'h400 >> 1) + 10'(rnd(127)) : rnd(3) == 0 ? 10'(11'h250 >> 1) + 10'(rnd(39)) : 10'(11'h380 >> 1) + 10'(rnd(1)); rd = 16'($urandom); endtask
initial begin
	automatic int far_reg [0:24] = '{'h37E, 'h3BE, 'h3C0, 'h390, 'h28C, 'h296, 'h29E, 'h2A0, 'h3FE, 'h4FE, 'h500, 'h24E, 'h250, 'h28E, 'h290, 'h380, 'h382, 'h380, 'h382, 'h384, 'h386, 'h388, 'h38A, 'h580, 'h782};
	cyc(); cyc(); rst = 0;
	// every entry of both once, by the registers
	for (int b = 0; b < 8; b++) begin
		ra = 8'(9'h106 >> 1); dbr = 1; rd = 16'(b << 13); cyc();
		for (int i = 0; i < 32; i++) begin ra = 8'(8'hC0 + i); dbr = 1'(i); cyc(); end
	end
	@(negedge clk); started = 1; @(posedge clk); cyc();
	repeat (160000) begin
		case (rnd(9))
		0, 1: begin ra = 8'(8'hC0 + rnd(31)); dbr = 1'(rnd(1)); end
		2: begin ra = rnd(2) == 0 ? 8'(9'h104 >> 1) : 8'(9'h106 >> 1); dbr = 1'(rnd(1)); end
		3, 4, 5: begin far_we = 1; dbr = 1; far_a = rnd(15) == 0 ? 10'(256 + rnd(767)) : 10'(far_reg[rnd(24)] >> 1); end      // $DFF200 and up
		6, 7: cpu_we = 1;
		8: if (rnd(200) == 0) aga = ~aga;
		9: if (rnd(1) == 0) begin ra = 8'(8'hE0 + rnd(31)); dbr = 1'(rnd(3) != 0); end
		default: ;
		endcase
		cyc();
	end
	$display("REGS table: %0d checks, %0d errors; %0d colours by a register, %0d by the Copper, %0d by the CPU, %0d with RDRAM, LOCT or another bank; %0d words for Honig, %0d for Natty, %0d for the pointers, %0d below $1FF", checks, errors, n_reg, n_cop, n_cpu, n_over, n_hon, n_nat, n_poi, n_low);
	if (n_reg < 5000 || n_cop < 2000 || n_cpu < 2000 || n_over < 1000 || n_hon < 1000 || n_nat < 1000 || n_poi < 1000 || n_low < 1000) bad("hardly anything happened");
	$finish;
end
final $display("%s", errors == 0 && started ? "TABLE TB: PASS" : "TABLE TB: FAIL");
endmodule
