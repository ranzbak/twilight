// F01 critic: when is each input of the sequencer taken?  One input changes u clocks after the start; printed are the clocks at which
// moving that change by one clock gives another result (old, new).  A change between the two makes the designs differ for one frame.
module tb;
logic clk = 0, start = 0; always #1 clk = ~clk;
logic hz60, m31 = 0, rtg = 1; logic [13:0] tlen, p0; logic [11:0] wm, hm; logic [10:0] hh; logic signed [7:0] voff; logic signed [11:0] topm; logic signed [10:0] lc; logic [2:0] ws = 3;
logic [25:0] d; logic signed [37:0] vs, va; logic [19:0] gs, ga; logic signed [35:0] y; logic signed [12:0] top; logic [10:0] l; logic val, idle;
logic [245:0] a, b; assign b = {d, vs, va, gs, ga, y, top, l, val};
seq_old x (.clk_in(clk), .start, .w_hz60_in(hz60), .r_qm31(m31), .r_qmrtg(rtg), .r_tlen(tlen), .r_vp_p0(p0), .r_wm(wm), .r_hm(hm), .hh, .voff, .r_topm(topm), .r_qlc(lc), .r_ws(ws), .o(a), .idle);
scl_seq #(.KM50(1279 + 2 * 198), .KM60(1279 + 2 * 196)) u (.clk, .start, .hz60, .m31, .valid(rtg || m31), .tlen, .p0, .wm, .hm, .hh, .voff, .topm, .lc, .ws,
  .o_d(d), .o_vs(vs), .o_va(va), .o_gs(gs), .o_ga(ga), .o_y(y), .o_top(top), .o_l(l), .o_val(val));
task base; hz60 = 0; tlen = 3600; p0 = 3200; wm = 800; hm = 600; hh = 300; voff = 3; topm = 27; lc = 5; endtask
task change(int k); case (k) 0: hz60 = 1; 1: tlen = 3300; 2: p0 = 1000; 3: hm = 480; 4: hh = 240; 5: topm = 33; 6: voff = -9; 7: wm = 640; 8: lc = 9; endcase endtask
string nm[9] = '{"60 Hz", "line time", "P0", "H", "H / 2", "TOP", "VPOS", "W (restart only)", "move (restart only)"};
task go(int k, int t); base(); @(negedge clk) start = 1; @(negedge clk) start = 0; for (int i = 0; i < 1000; i++) begin if (i == t) change(k); @(negedge clk); end endtask
initial begin
  for (int k = 0; k < 9; k++) begin logic [245:0] pa, pb; string so, sn; so = ""; sn = "";
    for (int t = 0; t < 400; t++) begin go(k, t); if (t > 0 && a != pa) so = {so, $sformatf(" %0d", t)}; if (t > 0 && b != pb) sn = {sn, $sformatf(" %0d", t)}; pa = a; pb = b; end
    $display("%s: taken at clock%s (old), clock%s (new)", nm[k], so, sn); end
  $finish; end
endmodule
