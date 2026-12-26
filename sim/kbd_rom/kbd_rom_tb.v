// The key table as Vivado built it (kmap_net, a netlist) against the RTL (ciaa_ps2keyboard_map):
// every code with and without E0, press and release, Num Lock on and off, then random bytes and gaps.
`timescale 1ns/1ps
module kbd_rom_tb;
	reg clk = 0, en7 = 0, reset = 1, enable = 0;
	reg [7:0] key = 0;
	always #17 clk = ~clk;
	reg [1:0] c = 0;
	always @(posedge clk) begin c <= c + 1; en7 <= c == 2; end
	wire [42:0] a, b;
	`define PORTS(o) .clk(clk), .clk7_en(en7), .reset(reset), .enable(enable), .ps2key(key), .valid(o[0]), .akey(o[8:1]), .ctrl(o[9]), .aleft(o[10]), .aright(o[11]), \
		.caps(o[12]), .numlock(o[13]), .osd_ctrl(o[21:14]), .osd_strobe(o[22]), ._lmb(o[23]), ._rmb(o[24]), ._joy2(o[30:25]), .freeze(o[31]), .mou_emu(o[37:32])
	ciaa_ps2keyboard_map rtl (`PORTS(a));
	kmap_net             net (`PORTS(b));
	assign a[42:38] = 0, b[42:38] = 0;
	integer bad = 0, n = 0, i, k, seen = 0;
	reg check = 0;
	always @(negedge clk) if (check) begin
		n = n + 1; seen = seen + a[0];
		if (a !== b) begin bad = bad + 1; if (bad < 10) $display("%t key %h: rtl %h netlist %h", $time, key, a, b); end
	end
	task send(input [7:0] v, input integer gap);
		begin
			@(posedge clk); while (!en7) @(posedge clk);
			#1 key = v; enable = 1;
			@(posedge clk); while (!en7) @(posedge clk);
			#1 enable = 0; key = $random;
			repeat (gap * 4) @(posedge clk);
		end
	endtask
	initial begin
		#2000 repeat (20) @(posedge clk);
		reset = 0; send(8'h00, 2); check = 1;
		for (k = 0; k < 2; k = k + 1) begin
			for (i = 0; i < 256; i = i + 1) if (i != 8'he1 && i != 8'hf0 && i != 8'he0 && i != 8'h77) begin
				send(i, 3); send(8'hf0, 2); send(i, 3);
				send(8'he0, 2); send(i, 3); send(8'he0, 2); send(8'hf0, 2); send(i, 3);
			end
			send(8'h77, 3); send(8'hf0, 2); send(8'h77, 3);     // Num Lock
			if (a[13] !== (k == 0)) begin bad = bad + 1; $display("Num Lock did not change"); end
		end
		repeat (20000) send($random, $unsigned($random) % 3 + 1);
		if (bad || seen < 1000) $display("FAIL (%0d differences, %0d clocks, %0d with a key)", bad, n, seen);
		else $display("PASS (%0d clocks, %0d with a key)", n, seen);
		$finish;
	end
endmodule
