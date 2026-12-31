// eaga_pixel's address translation against the CPU's own, z3_ddr3_decode out of
// TG68K.vhd (run.sh cuts it out, ghdl --synth makes Verilog of it): every
// upper address byte, 3000 sets of board addresses, boards missing at random.
`timescale 1ns / 1ps
module decode_tb;
  logic        clk = 0;
  always #4.4 clk = ~clk;
  logic [31:0] a = 0, zb = 0;
  logic [3:0]  ena = 0;
  logic        card = 1;
  wire         sel;
  wire [27:0]  ddr;
  wire         s32 = a[31:24] != 8'h00 && a[31:24] != 8'hFF;
  // TG68K.vhd's select of the card: below the boards
  wire         rtg = card && a[31:30] == 2'b01 && a[26:24] == 3'b000 && !sel;
  z3_ddr3_decode ref_ (.addr(a), .sel_32(s32), .base(zb), .ena(ena), .rtg(rtg), .sel(sel), .ddraddr(ddr));
  eaga_pixel dut (.clk(clk), .reset_n(1'b0), .z3_base(zb), .z3_ena(ena), .card_ena(card), .base(a), .in_drv(1'b0), .in_board(), .in_card(), .fmt(3'd1), .dense(1'b0), .width(12'd64), .unit(2'd0),
    .step_own(1'b0), .step(16'd0), .split(12'hFFF), .sbase(24'd0), .twice(1'b0), .vreq(), .vaddr(), .vaccept(1'b0), .vvalid(1'b0), .vdata(128'd0), .low(),
    .aux_req(1'b0), .aux_addr(24'd0), .aux_accept(), .aux_valid(), .adv(1'b0), .line_end(1'b0), .rgb(), .black());
  logic [255:0] used;
  logic clash;
  int errs = 0, shown = 0;
  initial begin
    for (int s = 0; s < 3000; s++) begin
      do begin                       // each on a multiple of its size (128 MB, 64, 32, 16), none over another
        used = '0; clash = 0;
        for (int k = 0; k < 4; k++) begin
          zb[8 * k +: 8] = 8'(16 + $urandom % (s % 2 ? 232 : 112)) & ~8'((8 >> k) - 1);
          for (int j = 0; j < (8 >> k); j++) begin clash |= used[int'(zb[8 * k +: 8]) + j]; used[int'(zb[8 * k +: 8]) + j] = 1; end
        end
      end while (clash);
      ena = s % 3 ? 4'hF : 4'($urandom); card = s % 5 != 0;
      for (int t = 0; t < 256; t++) begin
        a = {8'(t), 24'($urandom)};
        repeat (3) @(posedge clk);
        #1;
        if (dut.show !== (sel || rtg) || (dut.show && (dut.top | {4{dut.card}}) !== ddr[27:24])) begin
          errs++;
          if (errs < 10) $display("FAIL %h, boards %h %b, card %b: show %b DDR3 %h, the CPU's %b %b %h", a, zb, ena, card, dut.show, (dut.top | {4{dut.card}}), sel, rtg, ddr);
        end
        shown += 32'(dut.show);
      end
    end
    $display("DECODE: %0d addresses, %0d of them in the DDR3, %0d errors", 3000 * 256, shown, errs);
    $display("DECODE TB: %s", errs == 0 && shown > 10000 ? "PASS" : "FAIL");
    $finish;
  end
endmodule
