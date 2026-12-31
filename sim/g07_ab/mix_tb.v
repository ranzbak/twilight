// The sum behind P4: Paula (old and new volume) and a quiet second source (CD, Toccata) in natty_mix (= AudioMix.vhd clock for clock), which gives 0 or -1 at an overflow.
// The filter between them (audiofilter.vhd) passes a held value on as it is.  All pairs of samples at volume 64 are counted, for each size of the second source.
`timescale 1ns/1ps
module mix_tb;
reg clk = 0; always #5 clk = ~clk;
reg signed [7:0] a = 0, b = 0; reg [6:0] v = 64; wire signed [14:0] lo, ln, ro, rn; reg signed [15:0] cd = 0; wire signed [15:0] xo, xn;
paula_audio_mixer_old o(.clk(clk), .clk7_en(1'b1), .sample0(a), .sample3(b), .sample1(a), .sample2(b), .vol0(v), .vol1(v), .vol2(v), .vol3(v), .ldatasum(lo), .rdatasum(ro));
paula_audio_mixer     n(.clk(clk), .clk7_en(1'b1), .sample0(a), .sample3(b), .sample1(a), .sample2(b), .vol0(v), .vol1(v), .vol2(v), .vol3(v), .ldatasum(ln), .rdatasum(rn));
natty_mix mo(.clk(clk), .l1({lo, 1'b0}), .r1({ro, 1'b0}), .l2(cd), .r2(cd), .l3(20'd0), .r3(20'd0), .audio_l(xo), .audio_r());
natty_mix mn(.clk(clk), .l1({ln, 1'b0}), .r1({rn, 1'b0}), .l2(cd), .r2(cd), .l3(20'd0), .r3(20'd0), .audio_l(xn), .audio_r());
integer i, j, k, m, bad = 0, w, wo, wn;
initial begin
  for (k = 0; k < 128; k = k + 1) for (i = -128; i < 128; i = i + 1) begin
    v = k; a = i; b = -1 - i; repeat (2) @(posedge clk); #1; m = k > 64 ? 64 : k;
    if (ln !== i * m + b * m) begin bad = bad + 1; if (bad < 4) $display("volume %0d samples %0d %0d: %0d", k, i, b, ln); end
    if (m < 64 && lo !== ln) begin bad = bad + 1; if (bad < 4) $display("old and new differ at volume %0d", k); end
  end
  $display("all volumes and samples: %0d wrong", bad);
  v = 64;
  for (j = 0; j < 7; j = j + 1) begin
    cd = j == 0 ? -1 : j == 1 ? -100 : j == 2 ? -500 : j == 3 ? -1000 : j == 4 ? 256 : j == 5 ? 700 : 1000; wo = 0; wn = 0;
    for (i = -128; i < 128; i = i + 1) for (k = -128; k < 128; k = k + 1) if (i + k < -240 || i + k > 240) begin a = i; b = k; repeat (5) @(posedge clk); #1;
      wo = wo + (xo == 0 || xo == -1); wn = wn + (xn == 0 || xn == -1);
      if (j == 0 && xn == -1) $display("Paula %0d %0d at volume 64, the other source %0d: old %0d, new %0d", a, b, cd, xo, xn); end
    $display("second source %0d: sample pairs that break to 0 or -1: old %0d, new %0d", cd, wo, wn);
  end
  $finish;
end
endmodule
