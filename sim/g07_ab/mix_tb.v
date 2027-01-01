// The sum behind P4: Paula (old and new volume) and a quiet second source (CD, Toccata) in natty_mix (= AudioMix.vhd clock for clock), whose output must be the exact sum, or the largest value when it does not fit.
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
function signed [15:0] want(input integer s); want = s > 32767 ? 32767 : s < -32768 ? -32768 : s; endfunction
reg signed [15:0] c1, c2, c3, c4; reg signed [19:0] n3, n4; wire signed [15:0] yl, yr;
natty_mix all(.clk(clk), .l1(c1), .l2(c2), .r1(c3), .r2(c4), .l3(n3), .r3(n4), .audio_l(yl), .audio_r(yr));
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
      wo = wo + (xo !== want(lo * 2 + cd)); wn = wn + (xn !== want(ln * 2 + cd));
      if (j == 0 && a == -128 && b == -128) $display("Paula %0d %0d at volume 64, the other source %0d: old %0d, new %0d", a, b, cd, xo, xn); end
    $display("second source %0d: sample pairs with a wrong sum: old volume %0d, new %0d", cd, wo, wn); bad = bad + wo + wn;
  end
  wo = 0;
  for (i = 0; i < 100000; i = i + 1) begin                          // three sources, both sides, all sizes
    c1 = $random >>> ($random & 7); c2 = $random >>> ($random & 7); c3 = $random; c4 = $random; n3 = $random >>> ($random & 15); n4 = $random; repeat (3) @(posedge clk); #1;
    wo = wo + (yl !== want(c1 + c2 + n3)) + (yr !== want(c3 + c4 + n4)); end
  $display("three sources: %0d wrong", wo); bad = bad + wo;
  if (bad) $display("TB: FAIL"); else $display("TB: PASS");
  $finish;
end
endmodule
