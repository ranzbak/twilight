// The ADV7511/MAX9850 start-up table on the I2C bus (run.sh).  Prints every START, byte and STOP a device sees.
//   +stretch  the device holds SCL low for a random time after some falling edges
//   +cut      a reset in the middle of entry 20, another long after the table: what goes out again
//   +busy     another master takes the bus just before the sender's first START and lets go later
//   +late     another master's START 110 to 790 clocks after a STOP of the sender, whose next START is due after 800
// Checks the bus timing in clocks: SCL high and low, SDA set-up, START hold, STOP set-up, free time before START.
`timescale 1ns/1ps
module i2c_sender_tb;
  parameter QMIN = 195;   // a quarter of a bit is 200 clocks
  reg clk = 0, rst = 1;
  always #17.6 clk = ~clk;
  reg dev_scl = 1, dev_sda = 1, oth_sda = 1;
  wire sclt, sdat;
  wire scl = sclt & dev_scl, sda = sdat & dev_sda & oth_sda;
  i2c_sender dut (.clk(clk), .rst(rst), .scl_i(scl), .scl_t(sclt), .sda_i(sda), .sda_t(sdat));

  integer n = 0, entries = 0, starts = 0, bad = 0, left = 0, seed = 5;
  integer t = 0, t_scl = 0, t_sda = 0, t_start = 0, t_stop = -100000, t_oth = -100000, hold = 0;
  reg [7:0] sh;
  reg p_scl = 1, p_sda = 1, p_sdat = 1, in = 0, cutting = 0;
  task chk(input ok, input [20*8:1] what);
    if (!ok && !cutting) begin bad = bad + 1; $display("BAD %0s at %0d", what, t); end
  endtask
  always @(negedge clk) begin
    t = t + 1;
    if (left != 0) begin left = left - 1; if (left == 0) dev_scl = 1; end
    if (p_scl && scl && !sdat && p_sdat) begin
      $display("START"); in = 1; n = 0; starts = starts + 1; t_start = t;
      chk(t - t_stop >= QMIN && t - t_oth >= QMIN, "free time"); chk(oth_sda, "START on a busy bus");
    end else if (p_scl && scl && !p_sda && sda && in) begin
      $display("STOP"); in = 0; entries = entries + 1; t_stop = t;
      chk(t - t_scl >= QMIN, "STOP set-up"); chk(n == 28, "length");
    end
    if (in && !p_scl && scl) begin
      if (n % 9 < 8) sh = {sh[6:0], sda};
      n = n + 1;
      if (n % 9 == 0) $display("%h", sh);
      chk(t - t_sda >= QMIN, "SDA set-up"); chk(t - t_scl >= 2 * QMIN, "SCL low"); t_scl = t;
    end
    if (in && p_scl && !scl) begin
      chk(n == 0 || t - t_scl >= 2 * QMIN, "SCL high"); chk(n != 0 || t - t_start >= QMIN, "START hold"); t_scl = t;
      dev_sda = n % 9 != 8;      // acknowledge
      if ($test$plusargs("stretch") && $random(seed) % 4 == 0) begin dev_scl = 0; left = 1 + ($random(seed) & 2047); end
    end
    if (p_sdat != sdat) t_sda = t;
    if ($test$plusargs("late")) begin
      if (hold != 0) begin hold = hold - 1; if (hold == 0) begin oth_sda = 1; t_oth = t; end end
      else if (!in && entries != 0 && t == t_stop + 110 + entries * 97 % 681) begin oth_sda = 0; hold = 1500; end
    end
    p_scl = scl; p_sda = sda; p_sdat = sdat;
  end
  initial begin #200000000 $display("BAD: still running"); $finish; end
  initial begin
    repeat (100) @(posedge clk);
    if ($test$plusargs("busy")) begin       // START seen as the sender leaves reset
      oth_sda <= 1; @(posedge clk); rst <= 0; @(posedge clk); oth_sda <= 0;
      repeat (50000) @(posedge clk);
      if (starts != 0) begin bad = bad + 1; $display("BAD START on a busy bus"); end
      oth_sda <= 1;
    end
    rst <= 0;
    if ($test$plusargs("cut")) begin
      wait (entries == 20 && n == 13); cutting = 1; in = 0; dev_sda = 1; rst <= 1; $display("RESET");
      repeat (5000) @(posedge clk); cutting = 0; rst <= 0;
    end
    wait (entries >= 60); repeat (400000) @(posedge clk);
    if ($test$plusargs("cut")) begin
      $display("RESET"); rst <= 1; repeat (100) @(posedge clk); rst <= 0; repeat (2500000) @(posedge clk);
    end
    $display("end %0d entries", entries);
    $fdisplay(32'h80000002, "%0d entries, last STOP at clock %0d, %0d faults", entries, t_stop, bad);
    $finish;
  end
endmodule
