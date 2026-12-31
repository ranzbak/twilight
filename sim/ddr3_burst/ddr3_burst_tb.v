// H02: what a line of 64 bytes costs at ddr3_sched's CPU port (p0): four reads of 16 bytes one after the other, each asked
// for when the one before is back and GAP clocks have gone by (today), or four in a row (a burst); before them W writes of
// 16 bytes in a row (a dirty line) or none.  Clocks from the first request.  The scheduler is the real one, with its own
// timings and refresh; the memory behind it answers DLAT clocks after dfi_rddata_en (as in ../rtg_ddr3).
// +rule: with +burst, the second to fourth read wait for p0_go_o, as ddr3_fastram's LINE64 does (+age=<n>: its time limit, 32)
// +burst  +w=<0-4>  +gap=<n>  +scan: the display reads 1280x720 in 32 bit through p1  +blit: a blitter writes through p2 without a pause, +blr: it reads
// +pause=<n>: clocks between two lines of the CPU.  Every read is checked.
`timescale 1ps / 1ps
`ifndef DLAT
`define DLAT 9
`endif
module ddr3_burst_tb;
reg clk = 0, rst = 1;
always #4408 clk = !clk;
integer w = 0, gap = 17, pause = 40, n = 500, seed = 1;
reg burst, scan, blit, blr, rule; integer age = 32, aged = 0; wire [1:0] go;
integer x1 = 0, x2 = 0, m1 = 0, m2 = 0;      // clocks a request of the display and of the blitter has waited, and the most
initial begin
  burst = $test$plusargs("burst"); scan = $test$plusargs("scan"); blit = $test$plusargs("blit"); blr = $test$plusargs("blr"); rule = $test$plusargs("rule"); if ($value$plusargs("age=%d", age)) ;
  if ($value$plusargs("w=%d", w)) ; if ($value$plusargs("gap=%d", gap)) ; if ($value$plusargs("pause=%d", pause)) ; if ($value$plusargs("n=%d", n)) ;
  #100000 rst = 0;
end

reg          p0_v = 0; reg [15:0] p0_wr = 0; reg [31:0] p0_a = 0; reg [127:0] p0_d = 0;
wire         p0_acc, p0_ack, p1_acc, p1_ack, p2_acc, p2_ack, init;
wire [127:0] p0_q, rdata;
reg          p1_v = 0; reg [31:0] p1_a = 32'h0F000000;
reg  [31:0]  p2_a = 32'h0E000000;
wire [14:0]  dfi_a; wire [2:0] dfi_ba; wire cas_n, cke, cs_n, odt, ras_n, rst_n, we_n, wd_en, rd_en; wire [31:0] wd; wire [3:0] wm;
reg  [31:0]  rd = 0; reg rd_valid = 0;
ddr3_sched dut (.clk_i(clk), .rst_i(rst), .init_done_o(init),
  .p0_valid_i(p0_v), .p0_wr_i(p0_wr), .p0_addr_i(p0_a), .p0_wdata_i(p0_d), .p0_accept_o(p0_acc), .p0_ack_o(p0_ack), .p0_rdata_o(p0_q), .p0_go_o(go),
  .p1_valid_i(p1_v), .p1_addr_i(p1_a), .p1_accept_o(p1_acc), .p1_ack_o(p1_ack),
  .p2_valid_i(blit && init), .p2_wr_i(blr ? 16'd0 : 16'hFFFF), .p2_addr_i(p2_a), .p2_wdata_i(128'd0), .p2_accept_o(p2_acc), .p2_ack_o(p2_ack), .p2_ack_rd_o(), .rdata_o(rdata),
  .dfi_address_o(dfi_a), .dfi_bank_o(dfi_ba), .dfi_cas_n_o(cas_n), .dfi_cke_o(cke), .dfi_cs_n_o(cs_n), .dfi_odt_o(odt), .dfi_ras_n_o(ras_n), .dfi_reset_n_o(rst_n),
  .dfi_we_n_o(we_n), .dfi_wrdata_o(wd), .dfi_wrdata_en_o(wd_en), .dfi_wrdata_mask_o(wm), .dfi_rddata_en_o(rd_en), .dfi_rddata_i(rd), .dfi_rddata_valid_i(rd_valid), .dfi_rddata_dnv_i(2'b00));

// ---- the memory: a line holds its number, unless written
function [127:0] dflt(input [23:0] l); dflt = {4{8'h5A, l}}; endfunction
reg [127:0] mem [0:(1 << 20) - 1]; reg wrt [0:(1 << 20) - 1];     // the CPU's 16 MB only
integer k;
initial for (k = 0; k < 1 << 20; k = k + 1) wrt[k] = 0;
reg [13:0] mrow [0:7]; reg [23:0] wq [0:63]; reg [127:0] rq [0:63];
integer wq_w = 0, wq_r = 0, rq_w = 0, rq_r = 0, wb = 0, rb = 0;
reg [`DLAT:0] en_d = 0;
wire [3:0]  cmd = {cs_n, ras_n, cas_n, we_n};
wire [23:0] la  = {mrow[dfi_ba], dfi_ba, dfi_a[9:3]};
reg [127:0] v;
always @(posedge clk) if (!rst) begin
  if (cmd == 4'b0011) mrow[dfi_ba] <= dfi_a[13:0];
  if (cmd == 4'b0101) begin rq[rq_w % 64] = la[23:20] == 0 && wrt[la[19:0]] ? mem[la[19:0]] : dflt(la); rq_w = rq_w + 1; end
  if (cmd == 4'b0100) begin wq[wq_w % 64] = la; wq_w = wq_w + 1; end
  if (wd_en) begin
    v[32 * wb +: 32] = wd; wb = (wb + 1) % 4;
    if (wb == 0) begin if (wq[wq_r % 64] < 1 << 20) begin mem[wq[wq_r % 64]] = v; wrt[wq[wq_r % 64]] = 1; end wq_r = wq_r + 1; end
  end
  en_d <= {en_d[`DLAT-1:0], rd_en}; rd_valid <= en_d[`DLAT-1];
  if (en_d[`DLAT-1]) begin rd <= rq[rq_r % 64][32 * rb +: 32]; rb = (rb + 1) % 4; if (rb == 0) rq_r = rq_r + 1; end
end

// ---- the display: 320 blocks in 2560 of 3008 clocks, at most 8 asked for and not here, a FIFO of 128 blocks; and the blitter
integer lvl = 128, fly = 0, hc = 0, under = 0, minl = 128;
always @(posedge clk) if (init) begin
  hc <= hc == 3007 ? 0 : hc + 1;
  if (scan) begin
    if (hc < 2560 && hc % 8 == 7) begin if (lvl == 0) under = under + 1; else lvl = lvl - 1; end
    if (p1_ack) begin lvl = lvl + 1; fly = fly - 1; end
    if (p1_v && p1_acc) begin fly = fly + 1; p1_a <= p1_a + 16; end
    p1_v <= fly < 8 && lvl + fly < 128;
    if (lvl < minl) minl = lvl;
  end
  if (blit && p2_acc) p2_a <= {8'h0E, p2_a[23:0] + 24'd16};
end

always @(posedge clk) if (init) begin
  x1 <= p1_v && !p1_acc ? x1 + 1 : 0; if (x1 > m1) m1 = x1;
  x2 <= blit && !p2_acc ? x2 + 1 : 0; if (x2 > m2) m2 = x2;
end

// ---- the CPU
integer i, b, t0, t, s_w = 0, s_1 = 0, s_4 = 0, m_4 = 0, bad = 0, got, t1, wacks;
reg [19:0] line; reg [23:0] exp [0:3];
integer clkn = 0; always @(posedge clk) clkn = clkn + 1;
// the reads' answers: a write's ack comes first (one a write), so count them
always @(posedge clk) if (init && p0_ack) begin
  #1; if (wacks > 0) wacks = wacks - 1;
  else begin
    if (p0_q !== (wrt[exp[got]] ? mem[exp[got]] : dflt(exp[got]))) bad = bad + 1;
    if (got == 0) t1 = clkn; got = got + 1;
  end
end
task put(input wr, input [19:0] l);
  begin
    p0_v <= 1; p0_wr <= wr ? 16'hFFFF : 0; p0_a <= {8'd0, l, 4'd0}; p0_d <= {4{12'hABC, l}};
    @(posedge clk); while (!p0_acc) @(posedge clk);
    p0_v <= 0;
  end
endtask
initial begin
  got = 0; wacks = 0; t1 = 0;
  @(posedge init); repeat (2000) @(posedge clk);
  for (i = 0; i < n; i = i + 1) begin
    repeat (pause + $random(seed) % 8) @(posedge clk);
    line = $random(seed); line[1:0] = 0; b = $random(seed); t0 = clkn;
    if (w > 0) begin
      wacks = w;
      for (k = 0; k < w; k = k + 1) put(1, {line[19:2] ^ 18'h10000, 2'd0} + k);           // the victim: the same bank, another row, as in a cache whose way is a multiple of 8 KB
      wait (wacks == 0); @(posedge clk);
    end
    s_w = s_w + clkn - t0; got = 0; t0 = clkn;
    for (k = 0; k < 4; k = k + 1) begin
      exp[k] = {4'd0, line[19:2], 2'(b + k)};
    end
    for (k = 0; k < 4; k = k + 1) begin
      if (rule && k > 0) begin            // (the first clock behind the accept is the one in which the front end may look)
        aged = 0; @(posedge clk); while (!(go[0] && (go[1] || aged >= age))) begin aged = aged + 1; @(posedge clk); end
      end
      put(0, exp[k][19:0]);
      if (!burst) begin wait (got == k + 1); if (k < 3) repeat (gap) @(posedge clk); end
    end
    wait (got == 4); t = clkn - t0; s_1 = s_1 + t1 - t0; s_4 = s_4 + t; if (t > m_4) m_4 = t;
  end
  $display("%s w=%0d gap=%0d %s%s: writes taken %0.1f, first 16 bytes %0.1f, the line %0.1f clocks, longest %0d; longest waits display %0d, blitter %0d; display FIFO lowest %0d of 128, empty %0d; errors %0d",
    rule ? "line  " : burst ? "burst " : "single", w, gap, scan ? "scan " : "", blit ? "blit" : "", 1.0 * s_w / n, 1.0 * s_1 / n, 1.0 * s_4 / n, m_4, m1, m2, minl, under, bad);
  $finish;
end
initial begin #40000000000 $display("TIMEOUT %0d", got); $finish; end
endmodule
