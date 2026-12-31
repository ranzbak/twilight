// H02: clocks of a line of 64 bytes at sdram_ctrl's CPU port, as the core asks for it today: 16 long words, each asked for GAP clocks after the one before was there.
// Times only: there is no SDRAM behind the controller.  +chip: the chipset takes its slot in three rounds of four.  +wr: 16 long words written, not read.  +bank=<0-3>
`timescale 1ps / 1ps
module sdram_line_tb;
reg clk = 0; always #4408 clk = !clk;
reg [5:0] c16 = 0; always @(posedge clk) c16 <= c16 + 1;       // 4 rounds of 16 clocks
reg rst = 0, req = 0; reg [25:1] a = 0; wire ack, rdy; wire [15:0] dq; reg chip, wr; reg [1:0] bank = 1; integer gap = 4, seed = 1;
sdram_ctrl #(.WCOMB(0), .BLIT(0), .WAYS(0)) dut (
  .sysclk(clk), .clk7_en(c16[3:0] < 4), .reset_in(rst), .cache_rst(rst), .cache_inhibit(1'b0), .cacheline_clr(1'b0), .cpu_cache_ctrl(4'b0011), .reset_out(rdy), .sdata(dq),
  .hostWR(32'd0), .hostAddr(22'd0), .hostce(1'b0), .hostwe(1'b0), .hostbytesel(4'd0),
  .chipAddr(23'd0), .chipL(1'b0), .chipU(1'b0), .chipL2(1'b0), .chipU2(1'b0), .chipRW(1'b1), .chip_dma(!(chip && c16[5:4] != 0)), .chipWR(16'd0), .chipWR2(16'd0),
  .rtgAddr(26'd0), .rtgce(1'b0), .audAddr(23'd0), .audce(1'b0),
  .cpu_req(req), .cpu_we(wr), .cpu_ir(1'b0), .cpu_wadr(a), .cpu_bs(4'b1111), .cpu_wdat(32'd0), .cpu_ack(ack),
  .bl_rd_req(1'b0), .bl_rd_adr(22'd0), .bl_wr_req(1'b0), .bl_wr_adr(22'd0), .bl_wr_dat(128'd0), .bl_wr_dqm(16'hFFFF), .bl_fence(1'b0));
initial begin dut.writebuffer_hold = 0; dut.slot2_bank = 0; dut.slot1_bank = 0; end      // (as an FPGA starts)
integer n, i, t = 0, t0, s = 0, f = 0; always @(posedge clk) t = t + 1;
initial begin
  chip = $test$plusargs("chip"); wr = $test$plusargs("wr"); if ($value$plusargs("gap=%d", gap)) ; if ($value$plusargs("bank=%d", bank)) ;
  repeat (20) @(posedge clk); rst = 1; @(posedge rdy); repeat (64) @(posedge clk);
  for (n = 0; n < 80; n = n + 1) begin
    repeat (40 + ($random(seed) & 15)) @(posedge clk); a = {bank, 23'($random(seed)) & 23'h7FFFE0}; t0 = t;
    for (i = 0; i < 16; i = i + 1) begin
      a[5:1] = 2 * i; @(posedge clk); req <= 1; @(posedge clk); while (!ack) @(posedge clk); req <= 0;
      if (i == 0) f = f + t - t0;
      repeat (gap - 1) @(posedge clk);
    end
    s = s + t - t0;
  end
  $display("sdram %s bank %0d gap=%0d %s: first long word %0.1f, the line %0.1f clocks", wr ? "write" : "read ", bank, gap, chip ? "chip busy" : "chip idle", 1.0 * f / n, 1.0 * s / n - gap); $finish;
end
initial begin #4000000000 $display("TIMEOUT"); $finish; end
endmodule
