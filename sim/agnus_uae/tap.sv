//--------------------------------------------------------------------------//
// tap.sv - bound into Agnus on sim/kick's bench: writes what every DMA slot //
// did, a line each, as uae.patch makes FS-UAE write it:                     //
//   frame line colour-clock kind register address data                      //
// Agnus's horizontal counter runs 5 colour clocks ahead of UAE's; here a    //
// line begins at $05.  +dma=<file>, +dmafrom=<n>, +dmamax=<n>: ends the run //
// when the last two frames are like the two before them, or after dmamax.   //
// Before the frames count, only the blitter's slots are written, as BLT.    //
//--------------------------------------------------------------------------//
module dma_tap(input logic clk, clk7_en, dbr, dbwe, input logic [6:0] who, input logic [8:0] hpos, input logic [10:0] vpos, input logic [22:1] address_out,
	input logic [8:1] reg_address, input logic [15:0] data_in, data_out);
int          f = 0, frame = 0, from = 2, max = 12;
int          line = -1;
bit          seen = 0;
string       n;
logic [63:0] h = 0, h1 = 0, h2 = 1, h3 = 2;
wire   [7:0] cc = hpos[8:1];
wire         start = hpos == 9'd10;            // the even half of colour clock $05
initial begin
	if ($value$plusargs("dma=%s", n)) f = $fopen(n, "w");
	void'($value$plusargs("dmafrom=%d", from)); void'($value$plusargs("dmamax=%d", max));
end
always_ff @(posedge clk) if (clk7_en && f != 0) begin
	seen <= seen | (who[5] && address_out[22:16] != 0);     // frames count from the program's own Copper list on; the loader's is at $6100
	if (start) begin
		line <= int'(vpos);
		if (vpos == 0 && seen) begin
			frame <= frame + 1; h <= 64'd0; h1 <= h; h2 <= h1; h3 <= h2;
			if ((frame >= from + 3 && h == h2 && h1 == h3) || frame >= max) begin $fdisplay(f, "end %0d", frame); $fclose(f); $finish; end
		end
	end
	else if (dbr && line >= 0 && (seen || who[6])) begin
		automatic string k = who[0] ? "dsk" : who[1] ? "ref" : who[2] ? "aud" : who[3] ? "bpl" : who[4] ? "spr" : who[5] ? "cop" : seen ? "blt" : "BLT";
		$fdisplay(f, "%0d %0d %0d %s %03x %06x %04x", frame, line, cc >= 8'd5 ? cc - 8'd5 : 9'd222 + cc, k, {reg_address, 1'b0}, {address_out, 1'b0}, dbwe ? data_out : data_in);
		// the sprites' addresses are left out: a pointer that nobody sets goes on from frame to frame
		if (seen) h <= {h[62:0], h[63]} ^ {h[50:0], 13'd0} ^ {hpos, vpos, reg_address, who[4] ? 22'd0 : address_out};
	end
end
endmodule
bind agnus dma_tap dma_tap_i(.clk(clk), .clk7_en(clk7_en), .dbr(dbr), .dbwe(dbwe), .who({ack_blt, ack_cop, ack_spr, dma_bpl, dma_aud, dma_ref, dma_dsk}), .hpos(hpos), .vpos(vpos),
	.address_out(address_out), .reg_address(reg_address), .data_in(data_in), .data_out(data_out));
