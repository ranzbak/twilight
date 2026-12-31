//--------------------------------------------------------------------------//
// repairs.sv - the repairs of G03 on the whole Agnus alone, seconds to run: //
//   what the photos of real Amigas in vAmigaTS show (D1, D4, D5, D6), and   //
//   what the two demos need that brought the old lines in.                  //
// README.md has the command; it says PASS, or FAIL with each wrong value.   //
// Colour clocks as UAE counts them: our horizontal counter less 5.          //
//--------------------------------------------------------------------------//
`timescale 1ns/1ns
module repairs;
reg         clk = 0, clk7_en = 0, cck = 0, reset = 1, aen = 0, rd = 0, hwr = 0, lwr = 0, bls = 0, ecs = 1, aga = 1;
reg  [15:0] data_in = 0;
reg   [8:1] address_in = 0;
wire [15:0] data_out;
wire [22:1] address_out;
wire  [8:1] reg_address_out;
wire        dbr, dbwe;
agnus agnus(.clk(clk), .clk7_en(clk7_en), .cck(cck), .reset(reset), .aen(aen), .rd(rd), .hwr(hwr), .lwr(lwr), .data_in(data_in), .address_in(address_in),
	.audio_dmal(4'd0), .audio_dmas(4'd0), .disk_dmal(1'b0), .disk_dmas(1'b0), .bls(bls), .ntsc(1'b0), .a1k(1'b0), .ecs(ecs), .aga(aga), .floppy_speed(1'b0), .turbo(1'b0),
	.chip8m(1'b0), .data_out(data_out), .address_out(address_out), .reg_address_out(reg_address_out), .dbr(dbr), .dbwe(dbwe));

reg  [15:0] mem [0:65535];                     // 128 KB of chip RAM
reg [255:0] slots;                             // the colour clocks of this line with a bitplane fetch
reg  [15:0] last;                              // the last word the blitter wrote
integer     nwr, nbad, bad = 0, checks = 0, i, k, len = 227;      // len: colour clocks in a line
reg  [15:0] want;
wire  [7:0] cc = agnus.hpos[8:1];

// one 7 MHz cycle: the odd ones (cck high) are the chipset's
task slot;
	integer p;
	for (p = 0; p < 4; p = p + 1) begin
		#1 clk7_en = p == 3;
		if (p == 3) begin
			#1 if (dbr) data_in = mem[address_out[16:1]];
			#1 if (dbwe) begin mem[address_out[16:1]] = data_out; last = data_out; nwr = nwr + 1; if (data_out !== want) nbad = nbad + 1; end
			if (dbr && agnus.dma_bpl) slots[cc >= 5 ? cc - 5 : len - 5 + cc] = 1'b1;
		end
		#1 clk = 1; #1 clk = 0;
	end
endtask
task run(input integer n); integer j; for (j = 0; j < n; j = j + 1) begin cck = 1; slot; cck = 0; slot; end endtask
// an access by the CPU: a free odd cycle, then the transfer in the even one
task access(input [8:0] a, input [15:0] d, input wr);
	reg got;
	begin
		got = 0; bls = 1;
		while (!got) begin cck = 1; slot; got = !dbr; cck = 0; if (!got) slot; end
		bls = 0; aen = 1; address_in = a[8:1]; data_in = wr ? d : 16'hFFFF; rd = !wr; hwr = wr; lwr = wr;       // a read puts $FFFF on the bus: gary.v
		slot;
		aen = 0; rd = 0; hwr = 0; lwr = 0;
	end
endtask
task poke(input [8:0] a, input [15:0] d); access(a, d, 1'b1); endtask
task peek(input [8:0] a); access(a, 16'd0, 1'b0); endtask
task line; begin                                // to the start of the next line, as UAE counts
	while (cc == 8'd5) run(1);
	while (cc != 8'd5) run(1);
end endtask
task lines(input integer n); integer j; for (j = 0; j < n; j = j + 1) begin slots = 0; line; end endtask
task check(input [8*40:1] what, input integer x, input [255:0] got, input [255:0] exp); begin
	checks = checks + 1;
	if (got !== exp) begin bad = bad + 1; $display("  %0s, $%0h: %0h, wanted %0h", what, x, got, exp); end
end endtask
// one low resolution plane has the last slot of its unit of 8 colour clocks: units from a to b
function [255:0] units(input integer a, b); integer u; begin units = 0; for (u = a; u <= b; u = u + 8) units[u + 7] = 1'b1; end endfunction
task window(input integer strt, stop); begin poke(9'h092, strt); poke(9'h094, stop); end endtask
task visible; while (agnus.vpos < 40 || agnus.vpos > 260 || !agnus.bpd1.vdiwena) run(1); endtask     // away from the vertical blank
task clean; begin visible; window('h38, 'hD0); lines(3); end endtask
task blit(input [15:0] c0, input [15:0] sz); begin
	poke(9'h040, c0); poke(9'h054, 0); poke(9'h056, 16'h8000); poke(9'h066, 0);
	nwr = 0; nbad = 0; poke(9'h058, sz);
end endtask
task done; begin run(20); while (agnus.blit_busy) run(1); run(20); end endtask

integer res, fm, bpu, max, chip;
initial begin
	#1 run(40); reset = 0; run(40);
	poke(9'h096, 16'h7FFF); poke(9'h096, 16'h8340);           // bitplanes and blitter
	poke(9'h08E, 16'h0081); poke(9'h090, 16'h2CC1); poke(9'h1E4, 16'h2100);
	poke(9'h1FC, 0); poke(9'h100, 16'h1200);

	// D1: how many planes a mode has slots for; one more, and nothing at all is fetched (agaddf1 to 16)
	for (chip = 0; chip < 3; chip = chip + 1) for (fm = 0; fm < (chip == 2 ? 4 : 1); fm = fm + 1) begin
		ecs = chip > 0; aga = chip == 2; poke(9'h1FC, fm); clean;
		for (res = 0; res < (chip ? 3 : 2); res = res + 1) for (bpu = 0; bpu < (chip == 2 ? 16 : 8); bpu = bpu + 1) begin
			visible; max = res == 0 ? 8 : res == 1 ? (fm ? 8 : 4) : fm == 0 ? 2 : fm == 3 ? 8 : 4;
			poke(9'h100, bpu[2:0] << 12 | bpu[3] << 4 | (res == 1) << 15 | (res == 2) << 6);
			lines(2); k = 0; for (i = 0; i < 227; i = i + 1) k = k + slots[i];
			// 20 units a line; 160 colour clocks have 20, 10 or 5 passes of 8 slots
			i = bpu > max ? 0 : (chip < 2 && res == 0 && bpu == 7 ? 4 : bpu) * (res == 2 ? 80 : res == 1 ? 40 : 20) / (fm == 3 ? 4 : fm ? 2 : 1);
			check("D1: slots in a line, planes and mode", bpu | res << 4 | fm << 8 | chip << 12, k > 0, i > 0);
			if (fm == 0) check("D1: number of slots", bpu | res << 4 | chip << 12, k, i);
		end
	end
	ecs = 1; aga = 1; poke(9'h1FC, 0); poke(9'h100, 16'h1200); clean;

	// D4: BLTBDAT is shifted when it is written (undocumented1); D = B
	poke(9'h044, 16'hFFFF); poke(9'h046, 16'hFFFF);
	poke(9'h042, 16'h4000); poke(9'h072, 16'h0F0F); poke(9'h042, 16'h0000); want = 16'h00F0; blit(16'h01CC, 16'h0044); done;
	check("D4: words written", 0, nwr, 4); check("D4: wrong words", last, nbad, 0);
	poke(9'h042, 16'h8000); blit(16'h01CC, 16'h0044); done; check("D4: another shift, same value", last, nbad, 0);
	poke(9'h042, 16'h4002); poke(9'h072, 16'h0F0F); poke(9'h042, 16'h0000); want = 16'hF0F0; blit(16'h01CC, 16'h0044); done; check("D4: descending", last, nbad, 0);

	// A read of BLTCON1 writes $FFFF there for a moment (gary.v).  On a 68000 CLR.W BLTCON1 reads first, which is what broke Contraz "Domination" there;
	// our 68040 and 68080 do not read for CLR.W, so on our board only a program that reads on purpose does this.  The pattern has to live through the
	// read, between BLTBDAT and the blit, and inside a blit
	poke(9'h042, 16'h0000); want = 16'h1234; poke(9'h072, 16'h1234); peek(9'h042); poke(9'h042, 16'h0000); blit(16'h01CC, 16'h0044); done;
	check("D4: BLTCON1 read before the blit", last, nbad, 0);
	blit(16'h01CC, 16'h0410); for (i = 0; i < 12; i = i + 1) begin run(7 + i); peek(9'h042); run(i); poke(9'h042, 16'h0000); end done;
	check("D4: BLTCON1 read inside the blit, words", 0, nwr, 256); check("D4: BLTCON1 read inside the blit", last, nbad, 0);

	// D5: start = stop = S: the first line from S to $D8, the lines after it from $18 to S (single1, hwstop1)
	for (k = 'h20; k <= 'hD0; k = k + 8) begin
		clean; slots = 0; window(k, k); line;                  // (written before $18)
		check("D5: first line, S", k, slots, units(k, 'hD8));
		for (i = 0; i < 3; i = i + 1) begin lines(1); check("D5: line after it, S", k, slots, units('h18, k)); end
	end
	clean; window('h18, 'h18); lines(2); check("D5: S", 'h18, slots, units('h18, 'hD8));
	clean; window('h20, 'h18); lines(3); check("stop $18, start", 'h20, slots, units('h20, 'hD8));
	clean; window(0, 0); lines(2); check("D5: S", 0, slots, units('h18, 'hD8));
	clean; window('hFF, 'hFF); lines(2); check("D5: S", 'hFF, slots, 0);

	// D6: a start 0 to 8 colour clocks after a stop, while the fetch still runs, sets the latch only (single2, single4); 16 after it is a start (single5)
	for (k = 'h78; k <= 'h80; k = k + 2) begin clean; window('h80, k); lines(3); check("D6: start $80, stop", k, slots, units('h18, k > 'h78 ? 'h80 : 'h78)); end
	for (k = 'h82; k <= 'h88; k = k + 2) begin clean; window('h80, k); lines(3); check("start $80, stop", k, slots, units('h80, 'h88)); end
	for (k = 'h40; k <= 'hA0; k = k + 8) begin
		clean; window(k + 8, k); lines(3); check("D6: start 8 after the stop", k, slots, units('h18, k));
		clean; window(k + 16, k); lines(3); check("start 16 after the stop", k, slots, units('h18, k) | units(k + 16, 'hD8));
	end

	// a start right after the last slot (above) is lost, one that leaves a gap of two colour clocks is not ($2A/$1A, $82/$78, $A2/$94; as WinUAE 5.1, which
	// ends the line a unit earlier, at $D9)
	for (k = 'h1A; k <= 'hA0; k = k + 2) begin
		i = ((k + 7) & ~7) + 7; clean; window(i + 3, k); lines(3);
		check("start with a gap after the stopped fetch", k, slots & ((256'd1 << 'hDA) - 1), units('h18, i - 7) | units(i + 3, 'hD2));
		clean; window(i + 1, k); lines(3); check("D6: start right behind the stopped fetch", k, slots, units('h18, i - 7));
		clean; window(i - 5, k); lines(3); check("D6: start in the last unit", k, slots, units('h18, i - 7));
	end

	// a programmable line of 114 colour clocks without the hard limits: the fetch ends right before the next line's start, which counts in every line
	poke(9'h1C0, 16'd113); poke(9'h1C8, 16'd312); poke(9'h1CC, 16'd312); poke(9'h1CE, 16'd25); poke(9'h1DC, 16'h50A0); len = 114;
	for (k = 'h60; k <= 'h68; k = k + 2) begin
		visible; window(0, k); lines(4);
		for (i = 0; i < 4; i = i + 1) begin lines(1); check("line of 114, start 0, stop", k, slots, units(0, k > 'h60 ? 'h68 : 'h60)); end
	end
	for (k = 'h6A; k <= 'h70; k = k + 2) begin
		visible; window(8, k); lines(4);
		for (i = 0; i < 4; i = i + 1) begin lines(1); check("line of 114, start 8, stop", k, slots, units(8, 'h68) | 256'd1 << 5); end
	end
	poke(9'h1DC, 16'h0020); len = 227; lines(2);

	// Roots 2.0, sprites over a Copper picture: one plane, start = stop = $28 in all lines, modulos -4, FMODE $C, DIWSTRT $81.  Each line needs a fetch,
	// which opens Denise's window for the sprites, and all it fetches has to be left of the window: a word of slot s is at the pixels 2 s + $13 on
	clean; poke(9'h1FC, 16'h000C); poke(9'h108, 16'hFFFC); poke(9'h10A, 16'hFFFC); window('h28, 'h28); lines(3);
	for (i = 0; i < 20; i = i + 1) begin
		lines(1); k = 0; for (bpu = 0; bpu < 227; bpu = bpu + 1) if (slots[bpu]) k = bpu;
		check("Roots 2.0: a fetch in each line", i, slots != 0, 1);
		check("Roots 2.0: the last pixel fetched is behind the border", k, 2 * k + 'h13 <= 'h81 && k != 0, 1);
	end

	$display("%0s: %0d checks, %0d wrong", bad ? "FAIL" : "PASS", checks, bad);
	$finish;
end
endmodule
