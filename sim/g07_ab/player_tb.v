// A music player on the alarm of CIA B's clock, as two games have it (Core Design's, Teque's): the alarm and the clock are set to 0, the alarm is let through;
// the interrupt sets the clock to 0 and the alarm to 16, 16 and 281 lines in turn: 3 interrupts a frame of 313 lines.  +tod0=<n>: what the clock holds before.
// +os=1: timer.device's system time (3.1, 3.1.4 and 3.2 alike): the alarm at $001000, the interrupt adds the clock to the time and sets it to 0, now and then late.
// Also the vertical blank server of Kickstart (CRB, HI, MID = 0, LO = the beam's line): +ks=1, with the alarm that a reset and Kickstart's one write to ALARMHI leave.
`timescale 1ns/1ps
module player_tb;
reg clk = 0; always #5 clk = ~clk; reg reset = 1, aen = 0, rd = 0, wr = 0; reg [3:0] rs = 0; reg [7:0] d = 0; wire [7:0] q; wire irq;
integer t = 0, line = 0; reg tick = 0; always @(posedge clk) begin t = t + 1; tick <= t % 128 < 100; if (t % 128 == 0) line = line + 1; end
ciab c(.clk(clk), .clk7_en(1'b1), .aen(aen), .rd(rd), .wr(wr), .reset(reset), .rs(rs), .data_in(d), .data_out(q), .tick(tick), .eclk(1'b0), .cnt_in(1'b1), .flag(1'b0), .irq(irq), .porta_in(6'h3f), .porta_out(), .portb_out());
task w(input [3:0] r, input [7:0] v); begin @(posedge clk); #1 aen = 1; wr = 1; rs = r; d = v; @(posedge clk); #1 aen = 0; wr = 0; repeat (3) @(posedge clk); end endtask
reg [7:0] v; task r(input [3:0] a); begin @(posedge clk); #1 aen = 1; rd = 1; rs = a; #1 v = q; @(posedge clk); #1 aen = 0; rd = 0; repeat (3) @(posedge clk); end endtask
integer n = 0, ph = 0, l0, lf = -1, tod0 = 200, ks = 0, k, f; 
initial begin if ($value$plusargs("tod0=%d", tod0)); if ($value$plusargs("ks=%d", ks)); repeat (4) @(posedge clk); reset = 0;
  w(15, 8'h80); w(10, 0);                                  // Kickstart: the alarm's high byte only
  w(15, 0); w(10, 0); w(9, 0); w(8, tod0); r(13);
  if (ks) begin w(13, 8'h84); f = 0;
    for (k = 0; k < 40; k = k + 1) begin while (line % 313 != (ks - 1)) @(posedge clk); w(15, 0); w(10, 0); w(9, 0); w(8, line % 313); w(15, 8'h80); repeat (200) @(posedge clk); if (irq) begin n = n + 1; r(13); end while (line % 313 == (ks - 1)) @(posedge clk); end
    l0 = line; while (line < l0 + 70000) begin @(posedge clk); if (irq) begin n = n + 1; $display("  Kickstart gone, the clock runs on: an alarm %0d lines later, alarm=%06x", line - l0, c.tmrd.alarm); r(13); end end
    $display("ks: %0d alarms", n); $finish; end
  if ($test$plusargs("os")) begin w(15, 8'h80); w(10, 0); w(9, 8'h10); w(8, 0); w(15, 0); w(10, 0); w(9, 0); w(8, 0); w(13, 8'h84); l0 = line; k = 0;
    while (line < l0 + 4096 * 12) begin @(posedge clk); if (irq) begin n = n + 1; repeat (n % 4 * 170) @(posedge clk); r(13);      // (up to 4 ticks late)
      r(10); k = k + (v << 16); r(9); k = k + (v << 8); r(8); k = k + v; w(10, 0); w(9, 0); w(8, 0); end end
    r(10); k = k + (v << 16); r(9); k = k + (v << 8); r(8); k = k + v;
    $display("system time after %0d ticks: %0d, %0d interrupts", line - l0, k, n); $finish; end
  w(13, 8'h7f); r(13); w(15, 8'h80); w(10, 0); w(9, 0); w(8, 0); w(15, 0); w(10, 0); w(9, 0); w(8, 0); w(13, 8'h84); l0 = line;
  while (line < l0 + 313 * 50) begin @(posedge clk); if (irq) begin
    if (lf < 0) lf = line - l0; n = n + 1; r(13); w(15, 0); w(10, 0); w(9, 0); w(8, 0); w(15, 8'h80); w(10, 0); w(9, ph == 2); w(8, ph == 2 ? 8'h19 : 8'h10); ph = (ph + 1) % 3; end end
  $display("clock before %0d: first interrupt after %0d lines, %0d interrupts in 50 frames (150 wanted)", tod0, lf, n); $finish; end
endmodule
