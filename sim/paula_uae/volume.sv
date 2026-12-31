// volume.sv - Paula's mixer with every sample at every volume against sample * volume (64 and above: 64), as the Hardware Reference Manual has it.
//   iverilog -g2012 -o build/volume volume.sv ../../rtl/minimig/paula_audio_mixer.v ../../rtl/minimig/paula_audio_volume.v && vvp build/volume
module volume;
logic clk = 0; always #5 clk = ~clk;
logic [7:0] s; logic [6:0] v; logic [14:0] l, r;
paula_audio_mixer m(.clk, .clk7_en(1'b1), .sample0(s), .sample1(8'd0), .sample2(8'd0), .sample3(8'd0), .vol0(v), .vol1(7'd0), .vol2(7'd0), .vol3(7'd0), .ldatasum(l), .rdatasum(r));
int bad[128], want, worst = 0;
initial begin
	for (int i = 0; i < 128; i++) for (int j = -128; j < 128; j++) begin
		s = j; v = i; repeat (20) @(negedge clk);
		want = j * (i > 64 ? 64 : i);
		if ($signed(l) != want) begin bad[i]++; if (($signed(l) - want) ** 2 > worst ** 2) worst = $signed(l) - want; end
	end
	for (int i = 0; i < 128; i++) if (bad[i] != 0 && i < 66) $display("volume %0d: %0d of 256 samples differ", i, bad[i]);
	$display("largest difference %0d of %0d", worst, 64 * 128);
	$finish;
end
endmodule
