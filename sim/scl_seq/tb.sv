// F01: scl_seq beside the sequencer it replaces (run.sh)
module tb;
logic clk = 0, start = 0, hz60, m31, rtg; always #1 clk = ~clk;
logic [13:0] tlen, p0; logic [11:0] wm, hm; logic [10:0] hh; logic signed [7:0] voff; logic signed [11:0] topm; logic signed [10:0] lc; logic [2:0] ws;
logic [25:0] d; logic signed [37:0] vs, va; logic [19:0] gs, ga; logic signed [35:0] y; logic signed [12:0] top; logic [10:0] l; logic val, idle;
logic [245:0] a, b; assign b = {d, vs, va, gs, ga, y, top, l, val};
seq_old x (.clk_in(clk), .start, .w_hz60_in(hz60), .r_qm31(m31), .r_qmrtg(rtg), .r_tlen(tlen), .r_vp_p0(p0), .r_wm(wm), .r_hm(hm), .hh, .voff, .r_topm(topm), .r_qlc(lc), .r_ws(ws), .o(a), .idle);
scl_seq #(.KM50(1279 + 2 * 198), .KM60(1279 + 2 * 196)) u (.clk, .start, .hz60, .m31, .valid(rtg || m31), .tlen, .p0, .wm, .hm, .hh, .voff, .topm, .lc, .ws,
  .o_d(d), .o_vs(vs), .o_va(va), .o_gs(gs), .o_ga(ga), .o_y(y), .o_top(top), .o_l(l), .o_val(val));
int runs = 300000, bad = 0, nval = 0, clks, most = 0, nmin = 0, nmax = 0, nband = 0, nin = 0;
function automatic int pick(int lo, int hi); pick = lo + int'($urandom % (hi - lo + 1)); endfunction
initial begin
  void'($value$plusargs("runs=%d", runs));
  repeat (3) @(posedge clk);
  for (int i = 0; i < runs; i++) begin
    {hz60, m31, rtg} = $urandom;
    ws = pick(0, 5);
    if (i % 4 == 0) begin      // anything
      tlen = $urandom; p0 = $urandom; wm = $urandom; hm = $urandom; hh = $urandom; voff = $urandom; topm = $urandom; lc = $urandom;
      if (i % 64 == 0) tlen = pick(0, 3); if (i % 64 == 4) p0 = tlen; if (i % 64 == 8) tlen = 14'h3FFF; if (i % 64 == 12) wm = 0; if (i % 64 == 16) hm = 4095;
    end else begin             // pictures
      tlen = pick(1500, 7300); p0 = pick(0, tlen); wm = pick(160, 2048); hm = pick(100, 1200); hh = hm / 2; voff = pick(-40, 40); topm = pick(-20, 60); lc = pick(-30, 120);
      ws = wm > 1664 ? 5 : wm > 1024 ? 4 : wm > 816 ? 3 : wm > 512 ? 2 : wm > 384 ? 1 : 0;
      if (i % 2 == 0) begin d_near(); end
    end
    @(negedge clk) start = 1; @(negedge clk) start = 0; clks = 0;
    while (!(idle && u.ir.op == 4'd13) && clks < 1000) begin @(negedge clk); clks++; end
    if (clks > most) most = clks;
    // once more with the move it asked for: the flag must come on
    if (i % 3 == 0 && (rtg || m31) && a === b) begin
      lc = l; @(negedge clk) start = 1; @(negedge clk) start = 0; clks = 0;
      while (!(idle && u.ir.op == 4'd13) && clks < 1000) begin @(negedge clk); clks++; end
    end
    if (a !== b || clks == 1000) begin bad++; if (bad < 4) $display("DIFF run %0d: old %h new %h (tlen %0d p0 %0d w %0d h %0d ws %0d m31 %b)", i, a, b, tlen, p0, wm, hm, ws, m31); end
    nval += val; nmin += d == 26'd4194304; nmax += d == 26'd33554432; nin += d != 26'd4194304 && d != 26'd33554432;
  end
  $display("%s: %0d runs, %0d different; flag on %0d, d at 0.25 %0d, at 2 %0d, between %0d; at most %0d clocks", bad == 0 && nval > runs / 10 && nmin > 0 && nmax > 0 && nin > runs / 2 ? "PASS" : "FAIL", runs, bad, nval, nmin, nmax, nin, most);
  $finish;
end
// a line time at which q is near the picture's own d, so that the band does not decide
// (4'd13: FIN)
task d_near(); real q; q = (real'(wm) / 1280 > real'(hm) / 720) ? real'(wm) / 1280 : real'(hm) / 720;
  tlen = int'((hz60 ? 2518.4 : 3022.1) / q) + pick(-60, 60); p0 = pick(0, tlen); endtask
endmodule
