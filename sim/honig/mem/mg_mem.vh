// The Honig 3D unit's memory side in rtg_ddr3_tb.v (-DHONIG; run.sh here):
// honig_mem between the blitter and p2, its three clients (mg_client: random;
// mg_span: the speed of spans), and their legs.
reg  [31:0]  mg_base = {8'h56, 8'h54, 8'h50, 8'h48};   // as the OS packs the boards from $48000000
reg  [3:0]   mg_ena = 4'b1111;
reg          mg_run = 1'b0, sp_run = 1'b0, bad_clr = 1'b0, wr_stop = 1'b0;
wire         bad_addr;
wire [2:0]   mv, mv_r, mv_s, ma, mr, mi;       // {d, z, t}
wire [15:0]  mw [0:2], mw_r [0:2], mw_s [0:2];
wire [31:0]  mad [0:2], mad_r [0:2], mad_s [0:2];
wire [127:0] mwd [0:2], mwd_r [0:2], mrdat [0:2];
genvar mg;
generate for (mg = 0; mg < 3; mg = mg + 1) begin : c
  mg_client #(.ID(mg)) m (.clk(clk), .rst_n(mm_rst_n && !sp_run && (mg == 0 || !wr_stop)), .run(mg_run), .base(mg_base), .ena(mg_ena), .rtg(1'b1),
    .req_valid(mv_r[mg]), .req_wr(mw_r[mg]), .req_addr(mad_r[mg]), .req_wdata(mwd_r[mg]),
    .req_accept(ma[mg]), .resp_valid(mr[mg]), .resp_rdata(mrdat[mg]), .idle(mi[mg]));
  assign mv[mg] = sp_run ? mv_s[mg] : mv_r[mg], mw[mg] = sp_run ? mw_s[mg] : mw_r[mg];
  assign mad[mg] = sp_run ? mad_s[mg] : mad_r[mg], mwd[mg] = sp_run ? {4{mad_s[mg]}} : mwd_r[mg];
end endgenerate
mg_span sp (.clk(clk), .run(sp_run), .v(mv_s), .wr0(mw_s[0]), .wr1(mw_s[1]), .wr2(mw_s[2]),
            .a0(mad_s[0]), .a1(mad_s[1]), .a2(mad_s[2]), .acc(ma), .resp(mr));
integer mg_err = 0, n_mg_wr = 0, n_batch = 0, mg_i, mg_n;
honig_mem mm (
  .clk(clk), .reset_n(mm_rst_n), .z3_base(mg_base), .z3_ena(mg_ena), .rtg_ena(1'b1), .hold(vid_low), .hurry(n_batch[0]),   // every second batch
  .bad_addr(bad_addr), .bad_clr(bad_clr),
  .t_req_valid(mv[0]), .t_req_wr(mw[0]), .t_req_addr(mad[0]), .t_req_wdata(mwd[0]), .t_req_accept(ma[0]),
  .t_resp_valid(mr[0]), .t_resp_rdata(mrdat[0]), .t_idle(mi[0]),
  .z_req_valid(mv[1]), .z_req_wr(mw[1]), .z_req_addr(mad[1]), .z_req_wdata(mwd[1]), .z_req_accept(ma[1]),
  .z_resp_valid(mr[1]), .z_resp_rdata(mrdat[1]), .z_idle(mi[1]),
  .d_req_valid(mv[2]), .d_req_wr(mw[2]), .d_req_addr(mad[2]), .d_req_wdata(mwd[2]), .d_req_accept(ma[2]),
  .d_resp_valid(mr[2]), .d_resp_rdata(mrdat[2]), .d_idle(mi[2]),
  .b_req_valid(bp_valid), .b_req_wr(bp_wr), .b_req_addr(bp_addr), .b_req_wdata(bp_wdata), .b_req_accept(bp_accept),
  .b_resp_valid(bp_ack), .b_resp_rdata(bp_rdata),
  .req_valid(p2_valid), .req_wr(p2_wr), .req_addr(p2_addr), .req_wdata(p2_wdata), .req_accept(p2_accept),
  .resp_valid(p2_ack), .resp_rd(p2_ack_rd), .resp_rdata(rdata)
);

reg     sp_bad = 1'b0, bad_seen = 1'b0;
reg [1:0] mm_st = 2'd0;
reg [2:0] mr_d = 3'd0;
reg       hold_d = 1'b0, o_v_d = 1'b0;
integer   n_hold = 0;
always @(posedge clk) begin
  // the interface: never two answers to one client in two clocks in a row (M02 relies on it)
  mr_d <= mr;
  if ((mr & mr_d) != 3'd0) begin mg_err = mg_err + 1; if (mg_err <= 10) $display("FAIL two answers in a row, clients %b, at %0t", mr & mr_d, $time); end
  if (p2_valid && p2_accept && p2_wr != 0 && mm.o_id != 2'd3) n_mg_wr = n_mg_wr + 1;
  // hold: at most the request that was on its way
  hold_d <= vid_low;
  if (vid_low) n_hold = n_hold + 1;
  if (hold_d && vid_low && mm.o_v && !o_v_d && mm.o_id != 2'd3) begin
    mg_err = mg_err + 1; if (mg_err <= 10) $display("FAIL a client's request under hold at %0t", $time);
  end
  o_v_d <= mm.o_v;
  mm_st <= mm.st;
  if (mm_st == 2'd2 && mm.st == 2'd0) n_batch = n_batch + 1;
  if (mm.ids_w - mm.ids_r == 4'd15) begin mg_err = mg_err + 1; $display("FAIL 15 reads under way"); end
end

// what each client's copy says against the memory (nothing under way)
task mg_cmp(input integer c, input integer wh);
  reg [127:0] r;
  reg [23:0]  l;
  reg         w;
  begin
    case (c) 1: begin w = c_ref_w(1, wh); l = tb_l; r = tb_r; end default: begin w = c_ref_w(2, wh); l = tb_l; r = tb_r; end endcase
    if (w && mrd(l) !== r) begin
      mg_err = mg_err + 1;
      if (mg_err <= 10) $display("FAIL client %0d: DDR3 %h0 = %h, expect %h", c, l, mrd(l), r);
    end
  end
endtask
reg [127:0] tb_r;
reg [23:0]  tb_l;
function c_ref_w(input integer c_, input integer wh);
  if (c_ == 1) begin c_ref_w = c[1].m.ref_w[wh]; tb_l = c[1].m.ref_l[wh]; tb_r = c[1].m.ref_d[wh]; end
  else         begin c_ref_w = c[2].m.ref_w[wh]; tb_l = c[2].m.ref_l[wh]; tb_r = c[2].m.ref_d[wh]; end
endfunction
task mg_check;     // all of it, the clients stopped
  begin
    mg_run = 1'b0;
    mg_n = 0;
    while ((mv != 0 || mi != 3'b111) && mg_n < 50000) begin @(posedge clk); mg_n = mg_n + 1; end
    if (mg_n >= 50000) begin mg_err = mg_err + 1; $display("FAIL not idle: valid %b idle %b", mv, mi); end
    drain;
    for (mg_i = 0; mg_i < 131072; mg_i = mg_i + 1) begin mg_cmp(1, mg_i); mg_cmp(2, mg_i); end
    if (bad_addr !== (c[0].m.n_bad + c[1].m.n_bad + c[2].m.n_bad != 0) && !bad_seen) begin
      mg_err = mg_err + 1; $display("FAIL bad_addr %b", bad_addr);
    end
  end
endtask
// a reset in the middle: the lines of the last writes may be old or new, all
// others must be right; the clients' copies then follow the memory
task mg_reset;
  integer k, n, u;
  reg [23:0] l;
  begin
    @(posedge clk); mm_rst_n <= 1'b0; wr_stop <= 1'b1;
    repeat (1 + ({$random} % 3)) @(posedge clk);
    mm_rst_n <= 1'b1;        // the texture client goes on at once, old answers still to come
    // the writers' copies: the memory as it is when their last writes are in it
    @(posedge clk); while (mm.o_v && !mm.o_rd) @(posedge clk);
    drain;
    for (u = 1; u < 3; u = u + 1) begin
      n = u == 1 ? c[1].m.nlog : c[2].m.nlog;
      for (k = n - 1; k >= 0 && k > n - 60; k = k - 1) begin
        l = u == 1 ? c[1].m.log[k % 4096] : c[2].m.log[k % 4096];
        if (k >= n - 18) begin   // 16 queued, one in a, one in o
          if (u == 1) c[1].m.ref_d[c[1].m.ix(l)] = mrd(l); else c[2].m.ref_d[c[2].m.ix(l)] = mrd(l);
        end else mg_cmp(u, u == 1 ? c[1].m.ix(l) : c[2].m.ix(l));
      end
    end
    @(posedge clk); wr_stop <= 1'b0;
  end
endtask

integer mg_req, mg_cfg, mg_seed, mg_total;
task mg_sum;
  begin
    mg_total = c[0].m.n_acc + c[1].m.n_acc + c[2].m.n_acc;
    mg_err = mg_err + c[0].m.n_err + c[1].m.n_err + c[2].m.n_err + n_fold;
    $display("HONIG random: %0d requests (t %0d, z %0d, d %0d), %0d writes, %0d in %0d batches, %0d outside the DDR3, %0d reads of written lines, %0d errors",
             mg_total, c[0].m.n_acc, c[1].m.n_acc, c[2].m.n_acc, c[1].m.n_good_wr + c[2].m.n_good_wr, n_mg_wr, n_batch,
             c[0].m.n_bad + c[1].m.n_bad + c[2].m.n_bad, c[1].m.n_hit + c[2].m.n_hit, mg_err);
  end
endtask
task mg_start;
  begin
    c[0].m.sd = 32'h9E3779B9 * (mg_seed * 3 + 1); c[1].m.sd = 32'h9E3779B9 * (mg_seed * 3 + 2); c[2].m.sd = 32'h9E3779B9 * (mg_seed * 3 + 3);
    c[0].m.dens = mg_seed; c[1].m.dens = mg_seed; c[2].m.dens = mg_seed;
    mg_run = 1'b1;
  end
endtask
task mg_end_run;   // the run ends here
  begin
    $display("RTG_DDR3 scan-out: %0d words, %0d underruns, FIFO lowest %0d, %0d wrong words", n_words, n_under, minlvl, n_bad);
    if (mg_err == 0 && n_fold == 0 && n_under == 0 && n_bad == 0) $display("RTG_DDR3 TB: PASS"); else $display("RTG_DDR3 TB: FAIL");
    $finish;
  end
endtask
task mg_finish;    // after the blitter's tests
  begin mg_check; if (n_mg_wr != c[1].m.n_good_wr + c[2].m.n_good_wr) begin mg_err = mg_err + 1; $display("FAIL %0d writes went out", n_mg_wr); end mg_sum; end
endtask

// +mgidle: the blitter's tests with honig_mem there and no client
// (default): the clients' random traffic under the blitter's and the CPU's tests
// +mgonly +mgn=<requests>: random traffic, the blitter copying unchecked beside it;
//   +mgcfg=1: the boards elsewhere and board 2 off; +mgreset: a reset every few thousand clocks
// +span ..: speed (mg_span.v)
integer sp_b = 0, sp_bd = 0;     // blits begun, done
integer rs, sp_t0, sp_g0, sp_clk, sp_l0, sp_l;
task mg_legs;
  begin
    if (!$value$plusargs("mgn=%d", mg_req)) mg_req = 100000;
    if (!$value$plusargs("mgcfg=%d", mg_cfg)) mg_cfg = 0;
    if (!$value$plusargs("mgseed=%d", mg_seed)) mg_seed = 1;
    if (mg_cfg == 1) begin mg_base = {8'h41, 8'h42, 8'h44, 8'h48}; mg_ena = 4'b1011; end
    if (mg_cfg == 2) begin mg_base = {8'h60, 8'h7C, 8'h78, 8'h68}; mg_ena = 4'b1111; end
    if ($test$plusargs("mgidle")) mm_rst_n = 1'b1;
    else if ($test$plusargs("span")) begin
      mm_rst_n = 1'b1;
      sp.setup;
      @(posedge clk); sp_run <= 1'b1;
      if (!$value$plusargs("clocks=%d", sp_clk)) sp_clk = 40000;
      repeat (3000) @(posedge clk);
      sp_g0 = sp.done; sp_l0 = sp.lines; n_batch = 0;
      st_clk = 0; st_rd0 = 0; st_rd1 = 0; st_rd2 = 0; st_wr = 0; st_w2r = 0; st_low = 0; st_lvl = 2047; st_on = 1'b1;
      if ($test$plusargs("blits"))   // the CPU and the blitter, both all the time
        fork
          for (i = 0; st_clk < sp_clk; i = i + 4) begin cpu_wr(24'hB80000 + i % 65536, i); cpu_rd(24'h840000 + i % 65536, v); end
          while (st_clk < sp_clk) begin
            sp_b = sp_b + 1;
            bl_reg(4'h0, 16'h0098); bl_reg(4'h1, 16'h0000); bl_reg(4'h2, 16'h0084); bl_reg(4'h3, 16'h0006);
            bl_reg(4'h4, 2560); bl_reg(4'h5, 2560); bl_reg(4'h6, 2560); bl_reg(4'h7, 16); bl_reg(4'hA, sp_b % 2);   // copies and fills
            while (bl_busy !== 1'b0 && st_clk < sp_clk) @(posedge clk);
            if (bl_busy === 1'b0) sp_bd = sp_bd + 1;
          end
        join
      else if ($test$plusargs("cpu"))     // the CPU writes and reads all the time
        fork
          for (i = 0; st_clk < sp_clk; i = i + 4) begin cpu_wr(24'hB80000 + i % 65536, i); cpu_rd(24'h840000 + i % 65536, v); end
          repeat (sp_clk) @(posedge clk);
        join
      else repeat (sp_clk) @(posedge clk);
      st_on = 1'b0;
      sp_l = sp.lines - sp_l0;
      $display("HONIG span: %0.1f M lines/s, %0.1f MB/s, %0.1f M pixels/s | display %0.1f MB/s, bus %0.1f %%, %0d turns, %0d batches, low %0.1f %%",
               sp_l * 113.4375 / st_clk, sp_l * 16 * 113.4375 / st_clk, (sp.done - sp_g0) * 8 * 113.4375 / st_clk,
               st_rd1 * 16 * 113.4375 / st_clk, 400.0 * (st_rd0 + st_rd1 + st_rd2 + st_wr) / st_clk, st_w2r, n_batch, 100.0 * st_low / st_clk);
      if (sp_b != 0) $display("HONIG span: %0d fills and copies of 2560 x 16 beside it, %0.1f MB/s", sp_bd, sp_bd * 40960 * 113.4375 / st_clk);
      // the display must not hold them for good, a black picture above all
      if (sp_l * 16 * 113.4375 / st_clk < 10.0) begin mg_err = mg_err + 1; $display("FAIL the spans stand still"); end
      if (sp_b != 0 && sp_bd * 40960 * 113.4375 / st_clk < 10.0) begin mg_err = mg_err + 1; $display("FAIL the blitter stands still"); end
      mg_end_run;
    end else begin
      keep = $test$plusargs("mgonly");   // the display goes on for the whole run
      mm_rst_n = 1'b1;
      mg_start;
      if ($test$plusargs("mgonly")) begin
        rs = 0;
        while (c[0].m.n_acc + c[1].m.n_acc + c[2].m.n_acc < mg_req && mg_err + c[0].m.n_err + c[1].m.n_err + c[2].m.n_err < 20) begin
          // the blitter beside it: many short rows (its turns from writing to reading), now and then
          // long ones; with resets it is cut off, so nobody looks at the result
          if ($test$plusargs("mgreset")) begin
            if (!bl_busy) begin
              bl_reg(4'h0, 16'h0098); bl_reg(4'h1, 16'h0000); bl_reg(4'h2, 16'h0084); bl_reg(4'h3, 16'h0006);
              bl_reg(4'h4, 2560); bl_reg(4'h5, 2560); bl_reg(4'h6, 1000); bl_reg(4'h7, 4); bl_reg(4'hA, {$random} % 2);
            end
          end else if ($random & 3)
            blit(1, 24'h980000 + ({$random} % 64), 24'h840000 + ({$random} % 64), 1 + ({$random} % 50), 60, 2560, 2560, 0, mbs);
          else blit({$random} % 2, 24'h980000, 24'h840003, 2560, 4, 2560, 2560, 32'h01020304, mbs);
          repeat (200 + ({$random} % 2000)) @(posedge clk);
          if ($test$plusargs("mgreset")) begin mg_reset; rs = rs + 1; bad_seen = 1'b1; end
        end
        while (bl_busy) @(posedge clk);
        mg_check;
        if (!$test$plusargs("mgreset") && n_mg_wr != c[1].m.n_good_wr + c[2].m.n_good_wr) begin
          mg_err = mg_err + 1; $display("FAIL %0d writes went out, %0d came in", n_mg_wr, c[1].m.n_good_wr + c[2].m.n_good_wr);
        end
        @(posedge clk); bad_clr <= 1'b1; @(posedge clk); bad_clr <= 1'b0; @(posedge clk); #1;
        if (bad_addr) begin mg_err = mg_err + 1; $display("FAIL bad_addr after bad_clr"); end
        blit(1, 24'h980000, 24'h840003, 2560, 4, 2560, 2560, 0, mbs);   // the blitter still works
        mg_err = mg_err + n_blit_err;
        mg_sum;
        $display("HONIG resets: %0d, %0d clocks of hold", rs, n_hold);
        mg_end_run;
      end
    end
  end
endtask
