// The whole Honig 3D unit in sim/rtg_ddr3/rtg_ddr3_tb.v (-DHONIG; M06, ../run.sh): takes the place of ../mem/mg_mem.vh.
// The work is a text stream made by gen.c, a command a line:  <letter> <hex address> <hex data>
//   I memory line at the start (or changed by the CPU)     M memory line expected from now on
//   L, W  register write, long or word                     T <clocks>  the CPU does something else
//   C  wait until the status says idle, compare all of the memory, bit 1 of the status with the data (2: not looked at)
//   D  wait until idle                                    R  a reset, at once
//   S  wait until idle, start measuring
//   N <number> a speed case's number                       E <pixels> <jobs>  wait until idle, print
//   G <1>  the Copper writes rubbish beside the CPU's, and Honig may write anywhere;  G 0  its last word, which starts a job
//   Z  blits beside the unit, checked, until the end
// Plusargs: +stream=<file> +lazy (random gaps between writes; without it the CPU writes as fast as reg_busy lets it) +cpu (CPU traffic on DDR3)
reg          rg_we = 1'b0, rg_long = 1'b0;
reg  [5:1]   rg_a = 5'h12;               // the status
reg  [31:0]  rg_d = 32'd0;
wire         rg_busy, un_busy;
wire [15:0]  rg_q;
// the Copper: a word every 64 clocks or later, for Honig or for another unit; it waits for nothing
reg          xt = 1'b0, xh = 1'b0, cop_on = 1'b0;
reg  [5:1]   xa = 5'd0;
reg  [15:0]  xd = 16'd0;
wire         xw;
honig `ifdef UNIT_PARAM #(`UNIT_PARAM) `endif mu (
  .clk(clk), .reset_n(mm_rst_n), .reg_we(rg_we), .reg_long(rg_long), .reg_a(rg_a), .reg_d(rg_d), .reg_busy(rg_busy), .reg_q(rg_q), .busy(un_busy),
  .x_tgl(xt), .x_hit(xh), .x_a(xa), .x_d(xd), .x_we(xw),
  .z3_base({8'h56, 8'h54, 8'h50, 8'h48}), .z3_ena(4'b1111), .rtg_ena(1'b1), .hold(vid_low),
  .b_req_valid(bp_valid), .b_req_wr(bp_wr), .b_req_addr(bp_addr), .b_req_wdata(bp_wdata), .b_req_accept(bp_accept),
  .b_resp_valid(bp_ack), .b_resp_rdata(bp_rdata),
  .req_valid(p2_valid), .req_wr(p2_wr), .req_addr(p2_addr), .req_wdata(p2_wdata), .req_accept(p2_accept),
  .resp_valid(p2_ack), .resp_rd(p2_ack_rd), .resp_rdata(rdata)
);

localparam [23:0] RL0 = 24'hF40000;      // the model's memory: $40400000, 4 MB
reg  [127:0] want [0:(1 << 18) - 1];
reg  [18:0]  top = 19'd0;                // lines of it in use
integer      mg_err = 0, n_check = 0, n_res = 0, n_job = 0, n_z = 0, n_cpu = 0;
reg          blits = 1'b0, lazy = 1'b0;

// what the blocks rely on
reg  [2:0]   mr_d = 3'd0;
reg          px_d = 1'b0;
always @(posedge clk) begin
  mr_d <= {mu.u_mem.d_resp_valid, mu.u_mem.z_resp_valid, mu.u_mem.t_resp_valid};
  if (({mu.u_mem.d_resp_valid, mu.u_mem.z_resp_valid, mu.u_mem.t_resp_valid} & mr_d) != 3'd0) begin
    mg_err = mg_err + 1; if (mg_err <= 10) $display("FAIL two answers in a row at %0t", $time);
  end
  px_d <= mm_rst_n && mu.px_valid && mu.px_ready;
  if (px_d && (mu.draw_idle || mu.px_idle)) begin mg_err = mg_err + 1; if (mg_err <= 10) $display("FAIL idle after a pixel at %0t", $time); end
end

// The Copper's word: taken in the first clock that is free, once, while it stands and not in the clock of the next one; then it is in the register.
// And no word of the two is lost behind that register: as many go in as come out.
integer      n_x = 0, n_xw = 0, n_xfree = 0, n_we = 0, n_put = 0;
reg          xt_q = 1'b0, xm = 1'b0, xw_q = 1'b0, bz_q = 1'b0;
reg  [20:0]  xq;
task xbad(input [8*30-1:0] s); begin mg_err = mg_err + 1; if (mg_err <= 10) $display("FAIL Copper: %0s at %0t", s, $time); end endtask
always @(posedge clk) begin
  xt_q <= xt; bz_q <= rg_busy;
  xm <= mm_rst_n && (xt != xt_q ? xh : xm && !xw);
  if (xw != (xm && xt == xt_q && !rg_busy && !rg_we)) xbad("taken or not at a wrong time");
  if (xw && !mm_rst_n) xw_q <= 1'b0; else xw_q <= xw;
  xq <= {xa, xd};
  if (xw_q && {mu.u_regs.w_v, mu.u_regs.w_long, mu.u_regs.w_a, mu.u_regs.w_d[15:0]} != {2'b10, xq}) xbad("the word is another one");
  if (rg_a == 5'h12 && (rg_q[15:2] != 0 || rg_q[0] != un_busy)) xbad("the CPU reads something else");
  if (xt != xt_q && xh) n_x = n_x + 1;
  if (xw) begin n_xw = n_xw + 1; if (bz_q) n_xfree = n_xfree + 1; end
  if (!mm_rst_n) begin n_we = 0; n_put = 0; end
  else begin n_we = n_we + rg_we + xw; n_put = n_put + mu.u_regs.put; end
  if (mm_rst_n && n_we != n_put + (mu.u_regs.w_v && mu.u_regs.job) + rg_we + xw) begin xbad("words in and out"); n_put = n_we; end
end
integer      x_n;
initial forever begin
  @(negedge clk);
  if (cop_on) begin
    if (($random & 3) == 0) begin x_n = 0; while (rg_busy && x_n < 5000) begin @(negedge clk); x_n = x_n + 1; end end      // about the clock in which the unit gets free
    xh = ($random & 7) != 0; xa = $random; xd = $random;
    if ($random & 1) begin xa = 5'b01111; if ($random & 7) xd[10:0] = 1 + ($random & 63); end      // $DFF25E
    else if (($random & 1) && xa[5:4] == 2'b01 && !xa[1]) xd = {8'h40, 8'h40 | xd[7:0]};              // an address in the card
    xt = !xt;
    repeat (63 + (($random & 3) == 0 ? {$random} % 200 : 0)) @(negedge clk);
  end
end

// where the clocks go, while measuring
reg     ms_on = 1'b0;
integer ms_t, ms_run, ms_load, ms_wait, ms_tex, ms_z, ms_d, ms_room, ms_held, ms_rt, ms_rz, ms_rd, ms_wr, ms_hz, ms_hd, ms_q, ms_nb, ms_wq;
reg [1:0] ms_st = 2'd0;
always @(posedge clk) if (ms_on) begin
  ms_t = ms_t + 1;
  if (mu.px_valid && mu.px_ready) ms_run = ms_run + 1;
  if (mu.u_span.k != 4'd15) ms_load = ms_load + 1;
  if (mu.job && !mu.px_valid && mu.u_span.k == 4'd15) ms_wait = ms_wait + 1;         // for idle
  if (mu.px_valid && !mu.u_draw.tex_room) ms_tex = ms_tex + 1;
  if (mu.px_valid && !mu.u_draw.pix_ready) begin
    if (!mu.u_draw.u_pix.z_ok) ms_z = ms_z + 1;
    if (!mu.u_draw.u_pix.d_ok) ms_d = ms_d + 1;
    if (!mu.u_draw.u_pix.p_room) ms_room = ms_room + 1;
  end
  // of these: a line whose hash is under way; the batches of honig_mem, how many of them a read forced, and their clocks
  if (mu.px_valid && !mu.px_ready && mu.u_draw.u_pix.a_v && mu.u_draw.u_pix.u_z.p_isnew && mu.u_draw.u_pix.u_z.busy) ms_hz = ms_hz + 1;
  if (mu.px_valid && !mu.px_ready && mu.u_draw.u_pix.a_v && mu.u_draw.u_pix.u_d.p_isnew && mu.u_draw.u_pix.u_d.busy) ms_hd = ms_hd + 1;
  ms_st <= mu.u_mem.st;
  if (mu.u_mem.st != 2'd0) ms_q = ms_q + 1;
  if (mu.u_mem.st == 2'd0 && ms_st != 2'd0) ms_nb = ms_nb + 1;
  if (mu.u_mem.st == 2'd0 && mu.u_mem.want_q) ms_wq = ms_wq + 1;
  if (mu.t_req_valid && mu.t_req_accept) ms_rt = ms_rt + 1;
  if (mu.z_req_valid && mu.z_req_accept) if (mu.z_req_wr == 0) ms_rz = ms_rz + 1; else ms_wr = ms_wr + 1;
  if (mu.d_req_valid && mu.d_req_accept) if (mu.d_req_wr == 0) ms_rd = ms_rd + 1; else ms_wr = ms_wr + 1;
end

integer un_n;
task un_idle;      // polls the status, as a program does
  begin
    un_n = 0;
    repeat (3) @(posedge clk);
    while (rg_q[0] && un_n < 500000) begin @(posedge clk); un_n = un_n + 1; end
    if (rg_q[0]) begin mg_err = mg_err + 100; $display("FAIL not idle at %0t", $time); end
  end
endtask
reg rg_busy_p = 1'b0;     // of the clock before: a strobe is allowed one clock late (README.md, reg_we), and this CPU makes use of it
always @(posedge clk) rg_busy_p <= rg_busy;
task un_write(input lng, input [23:0] a, input [31:0] v);   // changes at the falling edge: no doubt which clock's reg_busy it sees
  begin
    if (lazy && ($random & 3) == 0) repeat ({$random} % 40) @(posedge clk);
    if (clk) @(negedge clk);
    un_n = 0;
    while (rg_busy && rg_busy_p && un_n < 200000) begin un_n = un_n + 1; @(negedge clk); end
    if (ms_on) ms_held = ms_held + un_n;
    if (un_n == 200000) begin mg_err = mg_err + 100; $display("FAIL reg_busy hangs at %0t", $time); end
    rg_we = 1'b1; rg_long = lng; rg_a = a[5:1]; rg_d = lng ? v : {16'hDEAD, v[15:0]};
    @(negedge clk);
    rg_we = 1'b0; rg_a = 5'h12; rg_d = $random;
  end
endtask
task un_check(input [31:0] bad);
  integer q, n;
  begin
    un_idle;
    if (!bad[1] && rg_q[1] !== bad[0]) begin mg_err = mg_err + 1; $display("FAIL status bit 1 is %b at check %0d", rg_q[1], n_check); end
    // the status says that it is in the controller: from here only its write queue
    drain;
    n = 0;
    for (q = 0; q < top; q = q + 1) if (mrd(RL0 + q) !== want[q]) begin
      n = n + 1;
      if (n <= 3) $display("FAIL check %0d, job %0d: line $%h0 = %h, expect %h", n_check, n_job, RL0 + q, mrd(RL0 + q), want[q]);
    end
    if (n != 0) begin mg_err = mg_err + 1; $display("FAIL check %0d: %0d lines wrong", n_check, n); end
    n_check = n_check + 1;
  end
endtask

integer mg_f, mg_c, mg_case = 0;
reg [8*200-1:0] mg_name;
reg [7:0]   mg_l;
reg [31:0]  mg_a;
reg [127:0] mg_d;
real        mg_r;
integer     mg_seed;
task mg_legs;
  begin
    if (!$value$plusargs("stream=%s", mg_name)) begin $display("FAIL no stream"); $finish; end
    if ($value$plusargs("mgseed=%d", mg_seed)) mg_c = $random(mg_seed);
    lazy = $test$plusargs("lazy");
    mg_f = $fopen(mg_name, "r");
    if (mg_f == 0) begin $display("FAIL stream"); $finish; end
    keep = 1'b1;                         // the display goes on for the whole run
    for (li = 0; li < (1 << 18); li = li + 1) want[li] = mrd(RL0 + li);
    @(posedge clk); mm_rst_n <= 1'b1;
    fork
      begin
        while (mg_err < 5 && $fscanf(mg_f, " %c %h %h", mg_l, mg_a, mg_d) == 3) case (mg_l)
          "I", "M": begin
            if (mg_l == "I") mwr({4'hF, mg_a[23:4]}, mg_d);
            want[mg_a[21:4]] = mg_d;
            if (mg_a[21:4] >= top) top = mg_a[21:4] + 1;
          end
          "L", "W": begin
            un_write(mg_l == "L", mg_a[23:0], mg_d[31:0]);
            if (mg_a[7:0] == 8'h5E || mg_a[7:0] == 8'h5C) n_job = n_job + 1;
          end
          "T": repeat (mg_a) @(posedge clk);
          "D": un_idle;
          "C": un_check(mg_d[31:0]);
          "R": begin
            @(posedge clk); mm_rst_n <= 1'b0; repeat (1 + ({$random} % 3)) @(posedge clk); mm_rst_n <= 1'b1; n_res = n_res + 1;
          end
          "Z": blits = 1'b1;
          "G": begin
            cop_on = mg_a[0]; wild = 1'b1;
            if (!cop_on) begin repeat (400) @(negedge clk); xh = 1'b1; xa = 5'b01111; xd = 16'd5; xt = !xt; un_idle; wild = 1'b0; end
          end
          "N": mg_case = mg_a;
          "S": begin
            un_idle;
            ms_t = 0; ms_run = 0; ms_load = 0; ms_wait = 0; ms_tex = 0; ms_z = 0; ms_d = 0; ms_room = 0; ms_held = 0; ms_rt = 0; ms_rz = 0; ms_rd = 0; ms_wr = 0; ms_hz = 0; ms_hd = 0; ms_q = 0; ms_nb = 0; ms_wq = 0;
            ms_on = 1'b1;
          end
          "E": begin
            un_idle; ms_on = 1'b0;
            mg_r = ms_t;
            $display("CASE %0d pixels %0d jobs %0d clocks %0d Mpix %0.1f clk_job %0.1f held_job %0.1f | load %0.2f idlewait %0.2f tex %0.2f z %0.2f d %0.2f room %0.2f hash z %0.2f d %0.2f | lines t %0d z %0d d %0d w %0d batches %0d forced %0d (%0.2f)",
                     mg_case, mg_a, mg_d[31:0], ms_t, mg_a * 113.4375 / mg_r, mg_r / mg_d[31:0], 1.0 * ms_held / mg_d[31:0],
                     ms_load / mg_r, ms_wait / mg_r, ms_tex / mg_r, ms_z / mg_r, ms_d / mg_r, ms_room / mg_r, ms_hz / mg_r, ms_hd / mg_r, ms_rt, ms_rz, ms_rd, ms_wr, ms_nb, ms_wq, ms_q / mg_r);
          end
          default: begin mg_err = mg_err + 100; $display("FAIL stream letter %c", mg_l); end
        endcase
        blits = 1'b0; ms_on = 1'b0; done = 1'b1;
      end
      while (!done) begin                // the blitter beside it, its results checked
        @(posedge clk);
        if (blits) begin
          blit(1, 24'h980000 + ({$random} % 64), 24'h840000 + ({$random} % 64), 1 + ({$random} % 300), 20, 2560, 2560, 0, mbs);
          n_z = n_z + 1;
          repeat ({$random} % 3000) @(posedge clk);
        end
      end
      if ($test$plusargs("cpu"))         // the CPU writes and reads the DDR3 all the time
        for (i = 0; !done; i = i + 4) begin cpu_wr(24'hB80000 + i % 65536, i); cpu_rd(24'h840000 + i % 65536, v); n_cpu = n_cpu + 1; end
    join
    $display("RTG_DDR3 scan-out: %0d words, %0d underruns, FIFO lowest %0d, %0d wrong words", n_words, n_under, minlvl, n_bad);
    $display("HONIG unit: %0d jobs, %0d checks, %0d resets, %0d blits, %0d clocks, %0d errors", n_job, n_check, n_res, n_z, $time / T, mg_err);
    if (n_x != 0) $display("COPPER %0d words for the unit, %0d taken, %0d of them in the clock in which it got free", n_x, n_xw, n_xfree);
    if (n_cpu != 0) $display("CPU %0.1f clocks for a long written and one read", $time / T * 1.0 / n_cpu);
    if (mg_err == 0 && n_under == 0 && n_bad == 0 && n_blit_err == 0 && n_fold == 0 && n_bad_cpu == 0 && n_job != 0) $display("RTG_DDR3 TB: PASS");
    else $display("RTG_DDR3 TB: FAIL");
    $finish;
  end
endtask
task mg_finish; begin end endtask
