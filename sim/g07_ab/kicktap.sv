// Bound into every CIA clock of sim/kick (EXTRA=../g07_ab/kicktap.sv): each write to the clock or its alarm, each alarm, and a write
// strobe whose data moves while it is held (an edge detector sees that, the old comparison at a count did not).
module g07_tap(input logic clk, clk7_en, reset, wr, tlo, tme, thi, tcr, count, irq, crb7, count_ena, input logic [7:0] data_in, input logic [23:0] tod, alarm);
int t = 0; logic w1 = 0; logic [3:0] s1 = 0; logic [7:0] d1 = 0; int n = 0; logic b = 0;
wire [3:0] s = {tcr, thi, tme, tlo};
initial b = 1'b1;
always_ff @(posedge clk) if (clk7_en) begin
	t <= t + 1;
	w1 <= wr && s != 0; s1 <= s; d1 <= data_in;
	if (wr && s != 0 && !(w1 && s1 == s && d1 == data_in)) begin
		if (w1 && s1 == s) $display("TAP %m %0d MOVED data %02x -> %02x in one write", t, d1, data_in);
		$display("TAP %m %0d write %s%s%s%s=%02x crb7=%b run=%b tod=%06x alarm=%06x", t, tcr ? "CRB" : "", thi ? "HI" : "", tme ? "MID" : "", tlo ? "LO" : "", data_in, crb7, count_ena, tod, alarm);
	end
	if (irq) begin n <= n + 1; $display("TAP %m %0d ALARM %0d tod=%06x alarm=%06x", t, n, tod, alarm); end
	if (reset && tod != 0) $display("TAP %m %0d reset, tod was %06x", t, tod);
end
endmodule
bind cia_timerd g07_tap g07(.clk, .clk7_en, .reset, .wr, .tlo, .tme, .thi, .tcr, .count, .irq, .crb7, .count_ena, .data_in, .tod, .alarm);
module g07_icr(input logic clk, clk7_en, wr, icrs, irq, input logic [7:0] data_in, data_out, input logic [4:0] icr, icrmask);
int t = 0; logic i1 = 0, r1 = 0; logic [4:0] m1 = 0;
always_ff @(posedge clk) if (clk7_en) begin
	t <= t + 1; i1 <= irq; m1 <= icrmask; r1 <= icrs && !wr;
	if (m1 != icrmask) $display("TAP %m %0d mask %02x", t, icrmask);
	if (icrs && !wr && !r1 && icr[2]) $display("TAP %m %0d ICR read %02x", t, data_out);
	if (irq && !i1 && icr[2] && icrmask[2]) $display("TAP %m %0d interrupt by the alarm", t);
end
endmodule
bind cia_int g07_icr g07(.clk, .clk7_en, .wr, .icrs, .irq, .data_in, .data_out, .icr, .icrmask);
module g07_aud(input logic clk, clk7_en, cck, datwrite, dmaena, pbufld1, intreq, intpen, input logic [2:0] audio_state, input logic [15:0] data, auddat);
int t = 0; logic e1 = 0;
always_ff @(posedge clk) if (clk7_en) begin
	t <= t + 1; e1 <= dmaena;
	if (datwrite && !dmaena) $display("TAP %m %0d AUDxDAT by hand %04x cck=%b state=%0d", t, data, cck, audio_state);
	if (pbufld1 && cck) $display("TAP %m %0d plays %04x", t, auddat);
	if (intreq && !intpen) $display("TAP %m %0d interrupt, state %0d", t, audio_state);
	if (e1 != dmaena) $display("TAP %m %0d dma %b", t, dmaena);
end
endmodule
bind paula_audio_channel g07_aud g07(.clk, .clk7_en, .cck, .datwrite, .dmaena, .pbufld1, .intreq, .intpen, .audio_state, .data, .auddat);
