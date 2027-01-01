// Critic's bench of 73303c1d: the whole crt_post before and after, every menu mode, extreme and random pixels and weights, a strobe with
// gaps; the output in every clock.  hcov counts clipped values of h on both sides, so the clip has been used.
module crt_tb;
  logic clk = 0; always #1 clk = !clk;
  logic stb = 0, ls = 0; logic [71:0] cur, nxt; logic [15:0] w0, w2, lw0, lw1;
  logic [1:0] hb = 0, mk = 0, bl = 0, lu = 0, kn = 0; logic [7:0] vp = 0; logic [23:0] o, n;
  crt_old a (.clk, .i_stb(stb), .i_line_start(ls), .i_cur(cur), .i_nxt(nxt), .i_w0(w0), .i_w2(w2), .i_hblur(hb), .i_mask(mk), .i_bloom(bl),
             .i_lut(lu), .i_kern(kn), .i_vphase(vp), .i_lw0(lw0), .i_lw1(lw1), .o_rgb(o));
  crt_new b (.clk, .i_stb(stb), .i_line_start(ls), .i_cur(cur), .i_nxt(nxt), .i_w0(w0), .i_w2(w2), .i_hblur(hb), .i_mask(mk), .i_bloom(bl),
             .i_lut(lu), .i_kern(kn), .i_vphase(vp), .i_lw0(lw0), .i_lw1(lw1), .o_rgb(n));
  function automatic logic [7:0] px(); case ($urandom_range(3)) 0: px = 0; 1: px = 255; default: px = 8'($urandom); endcase endfunction
  function automatic logic [15:0] wt(input int m);
    case ($urandom_range(7)) 0: wt = 0; 1: wt = 16'h8000; 2: wt = 16'hffff; 3: wt = 1; default: wt = 16'($urandom_range(m)); endcase
  endfunction
  int bad = 0, N = 2000000, seed = 1, lo = 0, hi = 0, seen = 0;
  initial begin
    void'($value$plusargs("n=%d", N)); void'($value$plusargs("s=%d", seed)); void'($urandom(seed));
    for (int i = 0; i < N; i++) begin
      @(negedge clk);
      if (o !== n || a.g_v[0].l_c !== b.g_v[0].l_c || a.g_v[1].l_n !== b.g_v[1].l_n || a.g_v[2].l_c !== b.g_v[2].l_c) begin
        if (bad < 5) $display("clock %0d: %h, not %h", i, n, o); bad++; end
      if (b.g_v[0].l_c == 0) lo++; if (b.g_v[0].l_c == 18'h3ffff) hi++;
      if (n != 0) seen++;
      if (i % 4000 == 0) begin {hb, mk, bl, lu, kn} = 10'($urandom); vp = 8'($urandom); lw0 = wt(65535); lw1 = wt(65535); end
      stb = (i % 50000) < 30000 ? i[0] : $urandom_range(2) == 0;
      ls = $urandom_range(700) == 0;
      for (int k = 0; k < 9; k++) begin cur[8*k +: 8] = px(); nxt[8*k +: 8] = px(); end
      w0 = wt(65535); w2 = wt(i[12] ? 65535 : 32768);
    end
    $display("%s crt: %0d clocks, %0d differences, h at 0 %0d times, at the top %0d, output not black %0d", bad ? "FAIL" : "PASS", N, bad, lo, hi, seen);
    $finish;
  end
endmodule
