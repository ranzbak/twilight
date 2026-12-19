// tb_crt_post_unit.v -- crt_post alone: the identity (all controls 0,
// kernel sharp at phase 0, one tap at weight 1.0: out == that tap, delayed)
// for all 256 values and each tap; bloom alone (no beam) the identity too;
// the phosphor mask (column pattern per mode) and bloom (scanline gap
// filled on bright pixels only); the linear-light blend: "lin K P C N O S"
// lines for scl_check.py lin -- per {hz60, kernel} K and phase P a block of
// pixels with all taps C on the cur line and N on the next in every
// channel, the output O once the pipeline holds the block, S: the three
// channels equal (bit-exact model: scl_mkroms.py rtl_blend; kernels 0 / 1
// with i_lw0 / i_lw1 from pal_to_hd_upsample's formula at the chipset's
// Gy, scl_mkroms.py rtl_vweights, the beams from SWROM) -- and the
// horizontal blend: "hlin W0 W2 C0 C1 C2 O" (taps C0..C2, weights W0 / W2,
// the vertical at weight 1.0; model: nat_model.py's horizontal step).
`timescale 1ns/1ps
module tb_crt_post_unit #(
	parameter LUT  = "../../rtl/openaars/adv7511/crt_lut.mem",
	parameter BLM  = "../../rtl/openaars/adv7511/crt_bloom.mem",
	parameter SDEC = "../../rtl/openaars/adv7511/crt_sdec.mem",
	parameter SENC = "../../rtl/openaars/adv7511/crt_senc.mem",
	parameter SWROM = "../../rtl/openaars/adv7511/crt_swrom.mem"
);
localparam LAT = 15;   // crt_post latency, pixels
reg clk = 0; always #3.367 clk = ~clk;
reg stb = 0, ls = 0; reg [71:0] cur = 0, nxt = 0; reg [15:0] w0 = 16'd32768, w2 = 0;
reg [1:0] hblur = 0, mask = 0, lutp = 0, bloom = 0;
reg [1:0] kern = 0; reg [7:0] vph = 0; reg hz60 = 0;
// kernels 0 / 1: pal_to_hd_upsample's weights at the chipset's bucket centre
// (wires, not always @*: they must hold at time 0, before any input changes)
wire        [19:0] gy  = hz60 ? (kern[0] ? 20'd196608 : 20'd393216) : (kern[0] ? 20'd163840 : 20'd327680);
wire signed [38:0] vm  = ($signed({1'b0, vph, 1'b1, 8'd0}) - 18'sd65536) * $signed({1'b0, gy});
wire signed [21:0] vq  = 22'((vm + 39'sd131072) >>> 18) + 22'sd16384;
wire        [15:0] lw1 = vq[21] ? 16'd0 : (vq > 22'sd32768) ? 16'd32768 : vq[15:0];
wire [23:0] o;
crt_post #(.HAS_MASK(1), .LUT_FILE(LUT), .BLOOM_FILE(BLM),
           .SDEC_FILE(SDEC), .SENC_FILE(SENC), .SWROM_FILE(SWROM)) dut (
	.clk(clk), .i_stb(stb), .i_line_start(ls), .i_cur(cur), .i_nxt(nxt), .i_w0(w0), .i_w2(w2),
	.i_lw0(16'd32768 - lw1), .i_lw1(lw1), .i_hblur(hblur), .i_mask(mask), .i_bloom(bloom), .i_lut(lutp),
	.i_kern(kern), .i_vphase(vph), .o_rgb(o));
always @(posedge clk) stb <= ~stb;
integer i, n, t, err = 0, k, gi, gw, c0, c1, c2;
reg [23:0] cap [0:5];
reg [7:0] g0, g1, g2, d0, d1, d2;
reg ok;
// one pixel: all three taps x on the cur line, y on the next
task px(input [23:0] x, input [23:0] y); begin cur = {3{x}}; nxt = {3{y}}; @(posedge clk); while (!stb) @(posedge clk); end endtask
// one pixel: tap tt holds x, the others its complement
task pxt(input integer tt, input [23:0] x); begin
	cur = {3{~x}}; cur[24*tt +: 24] = x; nxt = 72'd0; @(posedge clk); while (!stb) @(posedge clk); end endtask
initial begin
	// identity: value v on tap t at weight 1.0, after LAT pixels the same value out
	for (t = 0; t < 3; t = t + 1) begin
		w0 = (t == 0) ? 16'd32768 : 16'd0; w2 = (t == 2) ? 16'd32768 : 16'd0;
		for (i = 0; i < 256 + LAT; i = i + 1) begin
			pxt(t, {i[7:0], ~i[7:0], i[7:0] ^ 8'h5A});
			if (i >= LAT && o !== {i[7:0] - LAT[7:0], ~(i[7:0] - LAT[7:0]), (i[7:0] - LAT[7:0]) ^ 8'h5A}) err = err + 1;
		end
	end
	$display("bypass identity: %0d mismatches (latency %0d pixels, each tap)", err, LAT);
	w0 = 16'd32768; w2 = 0;
	// bloom alone (no scanlines: no beam kernel): nothing to fill, identity
	err = 0; bloom = 2;
	for (i = 0; i < 256 + LAT; i = i + 1) begin
		px({i[7:0], ~i[7:0], i[7:0] ^ 8'h5A}, 24'h0);
		if (i >= LAT && o !== {i[7:0] - LAT[7:0], ~(i[7:0] - LAT[7:0]), (i[7:0] - LAT[7:0]) ^ 8'h5A}) err = err + 1;
	end
	$display("bloom alone identity: %0d mismatches", err);
	bloom = 0;
	// phosphor mask on a flat grey: per mode the column pattern of the
	// channels (1, 2: R G B stripes, 3: R+B / G alternating)
	for (n = 1; n < 4; n = n + 1) begin
		mask = n;
		repeat (24) px(24'h808080, 24'h808080);
		for (k = 0; k < 6; k = k + 1) begin cap[k] = o; px(24'h808080, 24'h808080); end
		ok = 1;
		for (k = 0; k < 6; k = k + 1) begin
			if (cap[k] !== cap[(k + ((n == 3) ? 2 : 3)) % 6]) ok = 0;   // the period
			if (n != 3 && ((cap[k][7:0] > cap[k][15:8]) + (cap[k][15:8] > cap[k][23:16]) + (cap[k][23:16] > cap[k][7:0])) == 0) ok = 0;
		end
		if (n != 3) begin   // each of the 3 columns lights another channel
			for (k = 0; k < 3; k = k + 1) begin
				g0 = cap[k][7:0]; g1 = cap[k][15:8]; g2 = cap[k][23:16];
				if (!((g0 > g1 && g0 > g2) || (g1 > g0 && g1 > g2) || (g2 > g0 && g2 > g1))) ok = 0;
			end
			if (cap[0] == cap[1] || cap[1] == cap[2] || cap[0] == cap[2]) ok = 0;
		end else begin       // R and B together, G in the other column
			if (cap[0][7:0] !== cap[0][23:16] || cap[0][7:0] == cap[0][15:8] ||
			    (cap[0][7:0] > cap[0][15:8]) == (cap[1][7:0] > cap[1][15:8])) ok = 0;
		end
		$display("mask=%0d: %06x %06x %06x %06x  %0s", n, cap[0], cap[1], cap[2], cap[3], ok ? "OK" : "FAIL");
	end
	mask = 0;
	// bloom: scanlines dim (beam kernel 2, LUT page 2), at the phase with the
	// deepest gap (the least total beam weight): white is filled more with
	// more bloom, a dark grey is not touched
	kern = 2; lutp = 2; gw = 1 << 20; gi = 0;
	for (i = 0; i < 256; i = i + 1) begin
		vph = i; repeat (4) @(posedge clk);
		if (dut.lw0 + dut.lw1 < gw) begin gw = dut.lw0 + dut.lw1; gi = i; end
	end
	vph = gi;
	for (n = 0; n < 3; n = n + 1) begin
		bloom = n;
		repeat (LAT + 4) px(24'hFFFFFF, 24'hFFFFFF);
		if (n == 0) g0 = o[7:0]; else if (n == 1) g1 = o[7:0]; else g2 = o[7:0];
		repeat (LAT + 4) px(24'h202020, 24'h202020);
		if (n == 0) d0 = o[7:0]; else if (n == 1) d1 = o[7:0]; else d2 = o[7:0];
	end
	bloom = 0; kern = 0; lutp = 0; vph = 0;
	$display("bloom gap (phase %0d, lw0 + lw1 %0d): white off %0d low %0d high %0d, grey 20 off %0d low %0d high %0d  %0s",
		gi, gw, g0, g1, g2, d0, d1, d2, (g2 > g1 && g1 > g0 && d0 == d1 && d1 == d2) ? "OK" : "FAIL");
	// the vertical linear-light blend: kernel x phase x value pairs, LUT page 0
	for (n = 0; n < 8; n = n + 1) begin
		kern = n[1:0]; hz60 = n[2];
		for (k = 0; k < 256; k = k + 17) begin
			vph = k;
			for (gi = 0; gi < 6; gi = gi + 1) begin
				g0 = (gi * 53 + k) & 255; g1 = (gi * 97 + 3 * k + 11) & 255;
				repeat (LAT + 4) px({g0, g0, g0}, {g1, g1, g1});
				$display("lin %0d %0d %0d %0d %0d %0d", n, k, g0, g1, o[7:0], (o[23:16] == o[7:0] && o[15:8] == o[7:0]));
			end
		end
	end
	// the horizontal blend: weights x tap triples, the vertical at weight 1.0
	kern = 0; hz60 = 0; vph = 0;
	for (n = 0; n < 40; n = n + 1) begin
		w0 = (n * 4099) % 32769; w2 = (n * 2311 + 7) % (32769 - w0);
		for (gi = 0; gi < 6; gi = gi + 1) begin
			c0 = (gi * 53 + n * 7) & 255; c1 = (gi * 97 + n * 29 + 11) & 255; c2 = (gi * 31 + n * 61 + 5) & 255;
			repeat (LAT + 4) begin
				cur = {{3{c2[7:0]}}, {3{c1[7:0]}}, {3{c0[7:0]}}}; nxt = 0;
				@(posedge clk); while (!stb) @(posedge clk);
			end
			$display("hlin %0d %0d %0d %0d %0d %0d", w0, w2, c0, c1, c2, (o[23:16] == o[7:0] && o[15:8] == o[7:0]) ? o[7:0] : -1);
		end
	end
	$finish;
end
endmodule
