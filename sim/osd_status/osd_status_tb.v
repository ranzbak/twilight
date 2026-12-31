// The OSD text layer's status (findings/osd-redesign Phase 4): VERSION
// (0x88) reply bytes 10..14 of userio_osd.v: B5, the layer version 2, 64,
// 32, then byte 14 = {6'd0, CHIP8M, rtg_ena}, following rtg_ena both ways; byte 3
// MINION_VER, bytes 15-17 the DDR3's calibration, and MINION_VER behind them.  dut8 is a core with CHIP8M = 1: its status bit 1, and
// the memory command's second byte bit 1 (off with a one-byte command and with
// CHIP8M = 0, applied under reset only).  The firmware (fw/ctrl/osd2.c osd2_status)
// reads byte 14 only from layer version 2 on.  The RTG screen's Video Pos
// register is cfide's (VHDL): cfide_tb.vhd, run by run.sh under GHDL.
//
//   bash sim/osd_status/run.sh          both benches: "=== PASS" each
//   bash sim/osd_status/run.sh mutants  each mutant must FAIL where meant
`timescale 1ns/1ps

module osd_status_tb;

`include "minimig_version.vh"

  reg clk = 0;
  always #17.8 clk = ~clk;         // 28.375 MHz
  reg [1:0] ph = 0;
  always @(posedge clk) ph <= ph + 2'd1;
  wire clk7_en  = (ph == 2'd0);
  wire clk7n_en = (ph == 2'd2);

  reg  rtg_ena = 1'b0;
  reg  scs_txt = 1'b1, scs_old = 1'b1, sdi = 1'b0, sck = 1'b1;
  wire sdo_txt, sdo_old;
  integer errors = 0;

  reg  [17:0] cal = {1'b1, 3'd2, 2'b10, 6'd51, 6'd54};
  reg  reset = 1'b0;
  wire c8_dut, c8, z3_8;
  wire [7:0] mem8;
  userio_osd #(.CORE_CAPS(8'h0d)) dut (
    .clk(clk), .clk7_en(clk7_en), .clk7n_en(clk7n_en), .reset(reset),
    .rtg_ena(rtg_ena), .osd_ctrl(8'h00), .ddr3_cal(cal),
    .in_diag(32'h0), .in_diag_clr(),
    ._scs(scs_txt), .sdi(sdi), .sdo(sdo_txt), .sck(sck),
    .osd_rx_seq(), .osd_txt(), .key_disable(),
    .memory_config(), .chip8m(c8_dut), .chipset_config(), .floppy_config(), .scanline(), .dither(),
    .ide_config0(), .ide_config1(), .cpu_config(), .autofire_config(), .cd32pad(),
    .usrrst(), .cpurst(), .cpuhlt(), .fifo_full(),
    .host_cs(), .host_adr(), .host_we(), .host_bs(), .host_wdat(),
    .host_rdat(16'h0000), .host_ack(1'b0)
  );
  userio_osd #(.CORE_CAPS(8'h0d), .CHIP8M(1'b1)) dut8 (
    .clk(clk), .clk7_en(clk7_en), .clk7n_en(clk7n_en), .reset(reset),
    .rtg_ena(rtg_ena), .osd_ctrl(8'h00), .in_diag(32'h0),
    ._scs(scs_old), .sdi(sdi), .sdo(sdo_old), .sck(sck),
    .memory_config(mem8), .z3ram_rtg(z3_8), .chip8m(c8),
    .host_rdat(16'h0000), .host_ack(1'b0)
  );

  // an SPI byte as cfide clocks it (sck idles high, out on the falling edge,
  // in on the rising one), slow: this bench is about the bytes, not the link
  task spi_byte(input which, input [7:0] tx, output [7:0] rx_b);
    integer i;
    begin
      for (i = 7; i >= 0; i = i - 1) begin
        sck = 1'b0;  sdi = tx[i];  #500;
        rx_b[i] = which ? sdo_txt : sdo_old;
        sck = 1'b1;  #500;
      end
    end
  endtask

  reg [7:0] ver [0:18];
  task read_version(input which);
    integer k;
    reg [7:0] b;
    begin
      if (which) scs_txt = 1'b0; else scs_old = 1'b0;
      #200;
      spi_byte(which, 8'h88, b);
      for (k = 0; k < 19; k = k + 1) begin
        spi_byte(which, 8'h00, b);
        ver[k] = b;
      end
      #200;
      scs_txt = 1'b1;  scs_old = 1'b1;
      #2000;
    end
  endtask

  // the memory command to both cores: n = 1 or 2 data bytes, then a reset if rst
  task mem_cmd(input integer n, input [7:0] b0, input [7:0] b1, input rst);
    reg [7:0] b;
    begin
      scs_txt = 1'b0;  scs_old = 1'b0;
      #200;
      spi_byte(1, 8'h24, b);
      spi_byte(1, b0, b);
      if (n > 1) spi_byte(1, b1, b);
      #200;
      scs_txt = 1'b1;  scs_old = 1'b1;
      #2000;
      if (rst) begin reset = 1'b1; #1000; reset = 1'b0; #1000; end
    end
  endtask

  task check(input [8*40:1] what, input [39:0] got, input [39:0] want);
    begin
      if (got !== want) begin
        $display("FAIL: %0s = %010h, expected %010h", what, got, want);
        errors = errors + 1;
      end else
        $display("  ok: %0s = %010h", what, got);
    end
  endtask

  initial begin
    #3000;
    $display("--- the text layer, RTG off");
    read_version(1);
    check("(a) bytes 10..14, RTG off", {ver[10], ver[11], ver[12], ver[13], ver[14]}, 40'hB5_02_40_20_00);
    check("(a) byte 4 the magic", {32'd0, ver[4]}, {32'd0, 8'hA4});
    $display("--- the text layer, RTG on");
    rtg_ena = 1'b1;
    #2000;
    read_version(1);
    check("(b) bytes 10..14, RTG on", {ver[10], ver[11], ver[12], ver[13], ver[14]}, 40'hB5_02_40_20_01);
    $display("--- RTG off again");
    rtg_ena = 1'b0;
    #2000;
    read_version(1);
    check("(c) byte 14 follows rtg_ena back", {32'd0, ver[14]}, 40'd0);
    check("(d) bytes 3 and 18 MINION_VER", {24'd0, ver[3], ver[18]}, {24'd0, MINION_VER, MINION_VER});
    check("(h) bytes 15..17: again 2, done, 51..54", {16'd0, ver[15], ver[16], ver[17]}, 40'hC2_33_36);
    cal = {1'b1, 3'd3, 2'b11, 6'd0, 6'd63};
    read_version(1);
    check("(h) bytes 15..17: again 3, failed", {16'd0, ver[15], ver[16], ver[17]}, 40'hE3_00_3F);
    $display("--- a core with CHIP8M");
    read_version(0);
    check("(e) byte 14 bit 1: it can have 8 MB", {32'd0, ver[14]}, 40'h2);
    mem_cmd(2, 8'h37, 8'h02, 1'b0);
    check("(e) chip8m not before the reset", {39'd0, c8}, 40'd0);
    mem_cmd(2, 8'h37, 8'h02, 1'b1);
    check("(e) byte 2 = 02: 8 MB, RTG bit clear", {24'd0, mem8, 6'd0, z3_8, c8}, 40'h37_01);
    check("(e) CHIP8M = 0: never", {39'd0, c8_dut}, 40'd0);
    mem_cmd(1, 8'h37, 8'h00, 1'b1);
    check("(f) an older firmware's one byte: off", {39'd0, c8}, 40'd0);
    mem_cmd(2, 8'h37, 8'h03, 1'b1);
    mem_cmd(2, 8'h37, 8'h01, 1'b1);
    check("(f) byte 2 = 01: off, RTG bit set", {38'd0, z3_8, c8}, 40'h2);
    if (errors == 0) $display("=== PASS");
    else $display("=== FAIL (%0d)", errors);
    $finish;
  end
endmodule
