// slots.sv - bound into sdram_ctrl (run.sh ROM=slots, EXTRA=slots.sv, +slots=<file>): a letter for what slot 1 did in every round of 16 clocks,
// a line end after each 2048; a step of the ROM (a long word stored at $400) is a line "=<number>".  slots_fit.c reads it.
//   .  free    D  Agnus's DMA    P  the CPU on the chip bus    R  refresh    a  the sound port    h  the OSD's CPU
//   r w  the CPU's line read or write (ROM with Turbo Kickstart, SDRAM Fast RAM)
module slot_tap(input logic sysclk, at_ph1, init_done, chipRW, input logic [2:0] slot1_type, input logic slot1_write, input logic [23:1] chipAddr, input logic [15:0] chipWR, chipWR2);
int    f = 0, n = 0;
bit    d1 = 0, d2 = 0, dma = 0;
string name, k = "RDrwhta.";       // REFRESH, CHIP, CPU_READCACHE, CPU_WRITECACHE, HOST, RTG, AUDIO, IDLE
initial if ($value$plusargs("slots=%s", name)) f = $fopen(name, "w");
always_ff @(posedge sysclk) if (f != 0 && init_done) begin
	d1 <= at_ph1; d2 <= d1;
	if (at_ph1) dma <= tb_kick.vt.minimig.dbr;
	if (d2) begin
		if (slot1_type == 3'd1 && slot1_write && chipAddr == 23'h200) $fwrite(f, "\n=%0d\n", chipWR2);
		$fwrite(f, "%s", slot1_type == 3'd1 && !dma ? "P" : k.substr(int'(slot1_type), int'(slot1_type)));
		n <= n + 1;
		if (&n[10:0]) $fwrite(f, "\n");
	end
end
final if (f != 0) $fclose(f);
endmodule
bind sdram_ctrl slot_tap slot_tap_i(.*);
