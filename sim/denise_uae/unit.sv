//--------------------------------------------------------------------------//
// unit.sv - Denise alone, seconds to run: what the programs of vAmigaTS     //
//   do not show of the repairs of G06.  L6: the CPU reads the colours while //
//   the picture stays whole, and RDRAM locks both tables.  L3: sprites      //
//   directly side by side, and a word that comes too late.                  //
// README.md has the command; it says PASS, or FAIL with each wrong value.   //
//--------------------------------------------------------------------------//
`timescale 1ns/1ns
module unit;
reg         clk = 0, clk7_en = 0, c1 = 0, c3 = 0, reset = 1, strhor = 0, aga = 1;
reg   [8:1] ra = 8'hFF;
reg  [15:0] d = 0;
wire [15:0] q;
wire  [7:0] r, g, b;
denise dut(.clk(clk), .clk7_en(clk7_en), .c1(c1), .c3(c3), .cck(1'b0), .reset(reset), .strhor(strhor), .reg_address_in(ra), .data_in(d), .chip48(48'd0),
	.data_out(q), .pl_we(1'b0), .pl(32'd0), .blank(1'b0), .red(r), .green(g), .blue(b), .a1k(1'b0), .ecs(1'b1), .aga(aga), .hires(), .shres_out());

integer     bad = 0, checks = 0, i, j, x = 0;
reg  [23:0] seen [0:511];                     // the picture of this line, by our horizontal counter
reg  [47:0] got;
task tick; integer p; begin                   // one lores pixel
	for (p = 0; p < 4; p = p + 1) begin
		clk7_en = p == 3; c1 = p < 2; c3 = p == 1 || p == 2;
		#1 clk = 1; #1 clk = 0;
	end
	x = strhor ? 0 : x + 1; if (x < 512) seen[x] = {r, g, b};
end endtask
task poke(input [8:0] a, input [15:0] v); begin ra = a[8:1]; d = v; tick; ra = 8'hFF; d = 16'h5AA5; end endtask
task check(input [8*40:1] what, input integer n, input [47:0] is, input [47:0] want); begin
	checks = checks + 1;
	if (is !== want) begin bad = bad + 1; $display("FAIL %0s %0d: %h, must be %h", what, n, is, want); end
end endtask
task newline; begin strhor = 1; tick; strhor = 0; end endtask
task until_x(input integer n); while (x < n) tick; endtask
function [11:0] col(input integer n); col = 12'h123 * (n % 32) + 12'h0F0; endfunction

initial begin
	tick; tick; reset = 0;
	// L6: 32 colours of bank 2, high and low halves; colour 0 of bank 0 is the border
	for (j = 0; j < 2; j = j + 1) begin
		poke(9'h106, 16'h0000 | j << 9); poke(9'h180, 16'h0ABC);
		poke(9'h106, 16'h4000 | j << 9); for (i = 0; i < 32; i = i + 1) poke(9'h180 + 2 * i, {4'd0, col(i + 7 * j)});
	end
	poke(9'h104, 16'h0100);
	for (j = 0; j < 2; j = j + 1) begin
		poke(9'h106, 16'h0000 | j << 9); poke(9'h180, 16'h0555);            // locked
		poke(9'h106, 16'h4000 | j << 9);
		for (i = 0; i < 32; i = i + 1) begin
			ra = 8'hC0 + i; d = 16'hFFFF; tick; check("read colour", i, q, col(i + 7 * j)); check("border meanwhile", i, {r, g, b}, 24'hAABBCC);
			ra = 8'hFF; tick;
		end
	end
	poke(9'h104, 16'h0000);
	ra = 8'hC0; #1 check("no read without RDRAM", 0, q, 0); ra = 8'hFF;
	poke(9'h106, 16'h0000); poke(9'h180, 16'h0000); poke(9'h1A2, 16'h0FFF);
	// L3: sprite 0 three times side by side, each time new words; the last one also written in the pixel that is too late
	for (i = 0; i < 2; i = i + 1) begin
		aga = i;
		poke(9'h08E, 16'h2C40); poke(9'h090, 16'h2CC0);
		newline; poke(9'h110, 16'h0000);
		poke(9'h142, 16'h0000); poke(9'h140, 100 / 2); poke(9'h144, 16'hA5C2);
		until_x(104); poke(9'h140, 116 / 2); poke(9'h144, 16'h9669);
		until_x(121); poke(9'h140, 132 / 2); poke(9'h144, 16'hF00E);
		while (dut.hpos != 9'd133) tick; poke(9'h144, 16'h0000);            // the pixel after the match
		until_x(200);
		for (j = 0; j < 512 && seen[j] !== 24'hFFFFFF; j = j + 1);
		got = 0; for (x = 0; x < 48; x = x + 1) got = got << 1 | (seen[j + x] === 24'hFFFFFF);
		check("three sprites side by side, aga", i, got, 48'hA5C2_9669_F00E);
	end
	$display("%0s: %0d of %0d checks wrong", bad ? "FAIL" : "PASS", bad, checks);
	$finish;
end
endmodule
