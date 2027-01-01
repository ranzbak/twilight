// wbank.sv - bound into sdram_ctrl (run.sh WC=0, EXTRA=wbank.sv): C02, writes of the CPU to another SDRAM bank than the write before.  Every 2**18 clocks:
// writes per bank, changes of the bank, the phase in which a request is there first (all, and those of another bank), and how often a slot took a bank on a check
// about the write before, and with what in the other slot: only "a bank that is open" harms.
module wb_tap(input logic sysclk, init_done, cc_clr, input logic [3:0] sdram_state, input logic [2:0] slot1_type, slot2_type, input logic [1:0] slot1_bank, slot2_bank,
	input logic writebuffer_req, input logic [26-1:1] writebufferAddr);
localparam logic [2:0] REFRESH = 0, CHIP = 1, WR = 3, IDLE = 7;
int wr [4], ph [16], phc [16], change = 0, in2_0 = 0, open2 = 0, open1 = 0, ty [8], n = 0, clears = 0, since = 9999, soon = 0, off = 0, chipn = 0; bit after = 0;
bit req_d = 0; logic [1:0] last = 0; logic [3:0] st_d = 0;
always_ff @(posedge sysclk) if (init_done) begin
	n <= n + 1; if (n[17:0] == 0 && n != 0) sums();                 // (kick.cpp ends the run without a final block: the last of these counts)
	since <= cc_clr ? 0 : since + 1; if (cc_clr) clears++;
	req_d <= writebuffer_req; st_d <= sdram_state;
	if (writebuffer_req && !req_d) begin
		if (since < 270) soon++; if (!(sdram_state[1:0] inside {0, 3})) off++;      // it waited for the clear; it is not on the sequencer's grid
		wr[writebufferAddr[24:23]]++; ph[sdram_state]++; last <= writebufferAddr[24:23];
		if (writebufferAddr[24:23] != last) begin change++; phc[sdram_state]++; end
	end
	if (st_d == 9 && slot2_type == WR) begin
		if (slot2_bank == 0) begin in2_0++; after <= 1;                                       // (never on a right check)
			if (in2_0 < 60) $display("WBANK: bank 0 in slot 2 for $%h, slot 1 has type %0d bank %0d, clears %0d", {writebufferAddr, 1'b0}, slot1_type, slot1_bank, clears); end
		if (slot1_type != IDLE && slot1_type != REFRESH && slot1_bank == slot2_bank) begin open2++; ty[slot1_type]++;
			if (open2 < 20) $display("WBANK: slot 2 opens bank %0d, which slot 1 (type %0d) has, for $%h", slot2_bank, slot1_type, {writebufferAddr, 1'b0}); end
	end
	if (st_d == 1) begin after <= 0; if (after && slot1_type != IDLE) $display("WBANK: and slot 1 of the next round has type %0d, bank %0d", slot1_type, slot1_bank); end
	if (st_d == 1 && slot1_type == CHIP) chipn++;
	if (st_d == 1 && slot1_type != IDLE && slot1_type != REFRESH && slot2_type != IDLE && slot1_bank == slot2_bank) begin open1++;
		if (open1 < 20) $display("WBANK: slot 1 (type %0d) opens bank %0d, which slot 2 (type %0d) has", slot1_type, slot1_bank, slot2_type); end
end
task sums;
	$display("WBANK writes: bank 0 %0d, 1 %0d, 2 %0d, 3 %0d; another bank than before %0d", wr[0], wr[1], wr[2], wr[3], change);
	$write("WBANK request first in phase (all / another bank):"); for (int i = 0; i < 16; i++) $write(" %0d:%0d/%0d", i, ph[i], phc[i]); $display("");
	$display("WBANK bank 0 in slot 2: %0d; slot 2 opened an open bank %0d times (chipset %0d, OSD CPU %0d, sound port %0d); slot 1 did %0d times", in2_0, open2, ty[1], ty[4], ty[6], open1);
	$display("WBANK clears of the tables: %0d, writes within 270 clocks %0d; requests off the grid %0d; chipset's rounds %0d of %0d", clears, soon, off, chipn, n / 16);
endtask
endmodule
bind sdram_ctrl wb_tap wb_tap_i(.cc_clr(cpu_cache.cc_clr), .*);
