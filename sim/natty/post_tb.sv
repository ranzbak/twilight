// post_tb.sv (post.sh): DDR3_POST and Natty's fence, from the critic of A03: ap040_ram_seq (post = 1) in front of ddr3_fastram (POST = 1), natty_mem with wr_took made as minimig_virtual_top.v does, and in two wrong ways
`timescale 1ns/1ps
module post_tb;
  parameter ACC = 5; parameter LMAX = 4;
  bit clk = 0; initial forever #5 clk = !clk;
  bit rst_n = 0; int pat = 0, gap = 0, n, errors = 0, lim = 0, wmax = 0; longint wsum = 0, t0 = 0; int unsigned st = 0;
  bit req = 0; bit [27:0] addr = 0; bit [31:0] wdat = 0; wire ack, wpend, uq, uw, ui, ua, ready, took, sent, push; wire [27:1] uwa; wire [3:0] ubs; wire [31:0] uwd, urd;
  ap040_ram_seq seq (.clk, .reset(rst_n), .req, .we(1'b1), .ir(1'b0), .size(2'd2), .addr, .wdata(wdat), .ack, .wpend, .rdata(), .gate(1'b1), .hit(1'b0), .u_req(uq), .u_we(uw), .u_ir(ui), .u_wadr(uwa), .u_bs(ubs), .u_wdat(uwd),
    .u_rdat(urd), .u_ack(ua), .line(1'b0), .take(1'b0), .burst(), .l_req(), .l_ack(1'b0), .l_rdat(128'd0));
  wire rv, ra, rsv, init; wire [15:0] rw; wire [31:0] rad; wire [127:0] rwd, rrd;
  ddr3_fastram #(.SYNC(1), .L2(0), .POST(1), .RTG_WIN(4'hF)) dut (.sysclk(clk), .reset_in(rst_n), .cache_rst(rst_n), .cacheline_clr(1'b0), .cpu_cache_ctrl(4'b0011), .ddr_ready(ready),
    .wr_took(took), .wr_sent(sent), .wr_push(push), .rtg_wr(1'b0), .cpu_req(uq), .cpu_we(uw), .cpu_ir(1'b0), .cpu_wadr(uwa), .cpu_bs(ubs), .cpu_wdat(uwd), .cpu_ack(ua), .cpu_rdat(urd),
    .line_req(1'b0), .clk_mem(clk), .init_done(init), .req_valid(rv), .req_wr(rw), .req_addr(rad), .req_wdata(rwd), .req_accept(ra), .resp_valid(rsv), .resp_rdata(rrd));
  mem_stub #(.ACCEPT_MAX(ACC), .LAT_MIN(1), .LAT_MAX(LMAX)) stub (.clk, .rst(1'b0), .req_valid(rv), .req_wr(rw), .req_addr(rad), .req_wdata(rwd), .req_accept(ra), .resp_valid(rsv), .resp_rdata(rrd), .init_done(init));
  bit rd = 0, ok = 0; bit [31:4] ad = 28'h1000000; wire x_req, snd_req, f_last; bit x_acc = 0, x_val = 0;
  // 1: minimig_virtual_top.v's nt_gone: the store that waits in front has gone once since the answer, then wr_took; 0: both in one clock; 2: without that store
  int fence = 1; bit gone = 0; always @(posedge clk) gone <= !snd_req && !ok && (gone || !wpend);
  wire t1 = fence == 0 ? took && !wpend : fence == 1 ? took && gone : took;
  natty_mem #(.DDR3(1), .SIZE_LOG2(27), .EXTRA(3), .COH(1)) mem (.clk, .reset_n(rst_n), .chip8m(1'b0), .rd_req(rd), .rd_addr(ad), .f_we(), .f_idx(), .f_d(), .f_last, .cd_req(1'b0), .cd_addr(23'd0), .cd_fill(),
    .aud_req(), .aud_addr(), .aud_fill(1'b0), .aud_d(16'd0), .sd_req(), .sd_addr(), .sd_fill(1'b0), .sd_d(16'd0), .sd_base(8'h42), .sd_ena(1'b1), .x_req, .x_addr(), .x_accept(x_acc), .x_valid(x_val), .x_data(128'd0),
    .z3_base(32'h00000010), .z3_ena(4'b0001), .card_ena(1'b1), .hurry(1'b0), .snd_req, .snd_ln(), .snd_ok(ok), .wr_took({t1, 1'b1}), .wr_sent({sent, 1'b1}), .wr_push(push));
  bit [31:0] cpu [64], there [64], need [64]; int n_st = 0;
  always @(posedge clk) if (rv && ra && rw != 0) for (int j = 0; j < 4; j++) if (rw[4 * j]) there[int'(rad[7:4]) * 4 + j] = {rwd[32 * j +: 16], rwd[32 * j + 16 +: 16]};
  initial begin
    wait (ready); repeat (4) @(negedge clk);
    forever begin
      int i; st++; i = pat == 0 ? st % 4 : pat == 1 ? st % 64 : pat == 2 ? (st * 4) % 64 : $urandom % 64;
      addr = {20'd0, 6'(i), 2'd0}; wdat = cpu[i] + 1; req = 1; do @(negedge clk); while (!ack); cpu[i] = wdat; n_st++; req = 0; @(negedge clk); repeat (gap) @(negedge clk);
    end
  end
  initial begin
    if ($value$plusargs("pat=%d", pat)); if ($value$plusargs("gap=%d", gap)); if ($value$plusargs("fence=%d", fence));
    repeat (10) @(negedge clk); rst_n = 1; wait (ready); repeat (100) @(negedge clk);
    t0 = $time; n_st = 0;
    for (n = 0; n < 1000; n++) begin
      int w; w = 0; rd = 1; while (!snd_req) @(negedge clk); repeat ($urandom % 20) @(negedge clk); need = cpu; ok = 1; while (snd_req) @(negedge clk); ok = 0;
      while (!x_req) begin @(negedge clk); w++; end
      if (w > wmax) wmax = w; wsum += w;
      if (w > 4000) lim++; else for (int i = 0; i < 64; i++) if (there[i] < need[i]) begin errors++; break; end
      x_acc = 1; @(negedge clk); x_acc = 0; repeat (5) @(negedge clk); x_val = 1; @(negedge clk); x_val = 0; while (!f_last) @(negedge clk); @(negedge clk); rd = 0; repeat (3 + $urandom % 60) @(negedge clk);
    end
    $display("fence %0d, stores %s, %0d clocks between: wait %0d on average, %0d at most; %0d.%0d clocks a store; %0d of 1000 only by the limit of 4095; %0d read too early", fence, pat == 0 ? "in one line" : pat == 1 ? "in order" : pat == 2 ? "each in another line" : "anywhere", gap, wsum / 1000, wmax, ($time - t0) / 10 / n_st, ($time - t0) / n_st % 10, lim, errors); $finish;
  end
endmodule
