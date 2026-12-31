// NATTY_COH's wait for the stores on their way to the DDR3: natty_mem beside the real ddr3_fastram and its write buffers (fence.sh).  The CPU stores numbers that
// grow, into three lines of the graphics card's memory and three of a fast RAM board, often into one line only and without a pause.  When Natty asks for her line,
// every store acknowledged before the cache's answer has to be with the memory controller, and she may not wait long for that.
`timescale 1ns/1ps
module fence_tb;
  parameter L2 = 0;
  bit clk = 0; initial forever #5 clk = !clk;
  bit rst_n = 0; int errors = 0, n = 0, wmax = 0, n_st = 0;
  task bad(string s); if (errors++ < 8) $display("FAIL %s at %0t", s, $time); endtask
  bit cpu_req = 0; bit [27:1] wadr = 0; bit [31:0] wdat = 0; wire ack, ready; wire [1:0] took, sent; wire push;
  wire rv, ra, rsv, init; wire [15:0] rw; wire [31:0] rad; wire [127:0] rwd, rrd;
  assign took[0] = 1, sent[0] = 1;
  ddr3_fastram #(.SYNC(1), .L2(L2), .RTG_WIN(4'hF)) dut (.sysclk(clk), .reset_in(rst_n), .cache_rst(rst_n), .cacheline_clr(1'b0), .cpu_cache_ctrl(4'b0011), .ddr_ready(ready),
    .wr_took(took[1]), .wr_sent(sent[1]), .wr_push(push), .rtg_wr(1'b0), .cpu_req, .cpu_we(cpu_req), .cpu_ir(1'b0), .cpu_wadr(wadr), .cpu_bs(4'hF), .cpu_wdat(wdat), .cpu_ack(ack),
    .line_req(1'b0), .clk_mem(clk), .init_done(init), .req_valid(rv), .req_wr(rw), .req_addr(rad), .req_wdata(rwd), .req_accept(ra), .resp_valid(rsv), .resp_rdata(rrd));
  mem_stub stub (.clk, .rst(1'b0), .req_valid(rv), .req_wr(rw), .req_addr(rad), .req_wdata(rwd), .req_accept(ra), .resp_valid(rsv), .resp_rdata(rrd), .init_done(init));
  bit rd = 0, ok = 0; bit [31:4] ad = 0; wire x_req, snd_req, f_last; bit x_acc = 0, x_val = 0;
  natty_mem #(.DDR3(1), .SIZE_LOG2(27), .EXTRA(3), .COH(1)) mem (.clk, .reset_n(rst_n), .chip8m(1'b0), .rd_req(rd), .rd_addr(ad), .f_we(), .f_idx(), .f_d(), .f_last, .cd_req(1'b0), .cd_addr(23'd0), .cd_fill(),
    .aud_req(), .aud_addr(), .aud_fill(1'b0), .aud_d(16'd0), .sd_req(), .sd_addr(), .sd_fill(1'b0), .sd_d(16'd0), .sd_base(8'h42), .sd_ena(1'b1), .x_req, .x_addr(), .x_accept(x_acc), .x_valid(x_val), .x_data(128'd0),
    .z3_base(32'h00000010), .z3_ena(4'b0001), .card_ena(1'b1), .hurry(1'b0), .snd_req, .snd_ln(), .snd_ok(ok), .wr_took(took), .wr_sent(sent), .wr_push(push));

  // ---- 24 longs: 3 lines of the card, 3 of the board
  bit [31:0] cpu [24], there [24], need [24];
  always @(posedge clk) if (rv && ra && rw != 0) for (int j = 0; j < 4; j++) if (rw[4 * j]) there[{rad[27:24] == 4'hF ? 0 : 3} * 4 + int'(rad[5:4]) * 4 + j] = {rwd[32 * j +: 16], rwd[32 * j + 16 +: 16]};
  int only = -1, gap;
  initial begin
    wait (ready); repeat (4) @(negedge clk);
    forever begin
      int i; i = only >= 0 ? only * 4 + $urandom % 4 : $urandom % 24;
      wadr = {i < 12 ? 4'hF : 4'h0, 18'd0, 2'((i / 4) % 3), 2'(i % 4), 1'b0}; wdat = cpu[i] + 1; @(negedge clk); cpu_req = 1;
      do @(negedge clk); while (!ack);
      cpu[i] = wdat; n_st++; cpu_req = 0; gap = $urandom % 4; repeat (gap) @(negedge clk);
      if ($urandom % 200 == 0) only = $urandom % 3 == 0 ? -1 : $urandom % 6;
      if ($urandom % 100 == 0) repeat ($urandom % 60) @(negedge clk);
    end
  end
  initial begin
    repeat (10) @(negedge clk); rst_n = 1; wait (ready); repeat (100) @(negedge clk);
    for (n = 0; n < 4000; n++) begin
      int w; w = 0; ad = {$urandom % 2 == 0 ? 8'h40 : 8'h10, 18'd0, 2'($urandom % 3)}; rd = 1;
      while (!snd_req) @(negedge clk); repeat ($urandom % 20) @(negedge clk); need = cpu; ok = 1;
      while (snd_req) @(negedge clk); ok = 0;
      while (!x_req && w < 1000) begin @(negedge clk); w++; end
      if (w > 200) bad($sformatf("%0d clocks behind the answer", w)); if (w > wmax) wmax = w;
      for (int i = 0; i < 24; i++) if (there[i] < need[i]) begin bad($sformatf("long %0d (%s) is %0d, the CPU had stored %0d before the answer", i, i < 12 ? "card" : "board", there[i], need[i])); break; end
      x_acc = 1; @(negedge clk); x_acc = 0; repeat (5) @(negedge clk); x_val = 1; @(negedge clk); x_val = 0; while (!f_last) @(negedge clk); @(negedge clk); rd = 0; repeat (3 + $urandom % 60) @(negedge clk);
      if (errors > 20) break;
    end
    $display("%0d readings, %0d stores; at most %0d clocks behind the answer", n, n_st, wmax);
    $display("TB: %s (%0d errors)", errors == 0 ? "PASS" : "FAIL", errors); $finish;
  end
  initial begin #50ms; $display("TB: FAIL (hangs)"); $finish; end
endmodule
