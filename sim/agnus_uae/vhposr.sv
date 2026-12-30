// vhposr.sv - what VPOSR and VHPOSR return in every colour clock around the end of a line, against UAE (custom.cpp, VHPOSR) and vAmiga, which agree:
// the horizontal value is 4 ahead of the DMA slot (our hpos is 5 ahead), and the new line number shows only from horizontal value 2 on.
// This is what the MiSTer fixes 1.13 and 1.14 (findings/aga-chipset/mister-fixes.md) set right.  Programs that read the beam with the CPU are not in the
// slot by slot comparison, so it is checked here.
//   iverilog -g2012 -o build/vhposr vhposr.sv ../../rtl/minimig/agnus_beamcounter.v && vvp build/vhposr
`timescale 1ns/1ns
module vhposr;
reg clk = 0, reset = 1, cck = 0; reg [1:0] ph = 0; reg [8:1] ra = 0;
wire [15:0] d; wire [8:0] hpos; wire [10:0] vpos;
always #5 clk = !clk;
wire en = ph == 3;
always @(posedge clk) begin ph <= ph + 1; if (en) cck <= !cck; end
agnus_beamcounter b(.clk(clk), .clk7_en(en), .reset(reset), .cck(cck), .ntsc(1'b0), .aga(1'b1), .ecs(1'b1), .a1k(1'b0), .data_in(16'h0), .data_out(d), .reg_address_in(ra), .hpos(hpos), .vpos(vpos));
integer n = 0, bad = 0, line = 0, h, v; reg seen = 0;
always @(negedge clk) if (en && cck && !reset) begin            // once a colour clock, at its end, where the CPU takes the data
	h = (hpos[8:1] + 226) % 227;                                  // slot + 4
	if (h == 0 && seen) line = (line + 1) % (b.long_frame ? 313 : 312);
	if (h == 100 && !seen) begin seen = 1; line = vpos; end
	v = h >= 2 ? line : line == 0 ? 'h138 : line - 1;              // $138: line 312, the frames are long
	if (seen && line > 1) begin
		ra = 9'h006 >> 1; #1; if (d !== {v[7:0], h[7:0]}) begin bad++; if (bad < 9) $display("VHPOSR %h, expected %h%h (hpos %h)", d, v[7:0], h[7:0], hpos); end
		ra = 9'h004 >> 1; #1; if (d[2:0] !== v[10:8]) begin bad++; if (bad < 9) $display("VPOSR %h, line %0d, h %0d", d, v, h); end
		ra = 0; n++;
	end
end
initial begin b.hpos = 0; b.vpos = 0; b.end_of_line = 0; b.vpos_inc = 0; b.ersy = 0;   // as the FPGA powers up
	#200 reset = 0; #(80 * 227 * 700); $display("%0d colour clocks, %0d wrong: %s", n, bad, bad == 0 && n > 100000 ? "PASS" : "FAIL"); $finish; end
endmodule
