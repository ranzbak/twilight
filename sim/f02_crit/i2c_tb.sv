// Critic's bench of 80296510: the I2C sender before (OLD=1) and after on the same bus with the same events.  Prints what a device sees.
//  +cut=<clocks> reset for 200 clocks that long after the first START      +noack never acknowledge      +stretch=<seed>
//  +other=<clocks>  another master's START that long after the sender's 5th STOP, if the bus is free then; it writes one byte and stops,
//                   and reports whether SDA or SCL was not what it drove
//  +edges  every edge with its time
`timescale 1ns/1ps
module i2c_tb;
  parameter OLD = 0;
  reg clk = 0, rst = 1; always #17.6 clk = !clk;
  reg dscl = 1, dsda = 1, oscl = 1, osda = 1; wire st, dt;
  wire scl = st & dscl & oscl, sda = dt & dsda & osda;
  generate if (OLD) snd_old u (.clk(clk), .rst(rst), .resend(1'b0), .read_regs(1'b0), .dv_int(1'b0), .scl_i(scl), .scl_t(st), .sda_i(sda), .sda_t(dt));
  else i2c_sender u (.clk(clk), .rst(rst), .scl_i(scl), .scl_t(st), .sda_i(sda), .sda_t(dt)); endgenerate
  integer t = 0, n = 0, stops = 0, t0 = -1, cut = -1, other = -1, tstop = 0, left = 0, seed = 0, k, clash = 0, owin = 0, first = 1;
  reg ps = 1, pd = 1, in = 0; reg [7:0] sh; reg [35:0] line = 0; integer nb = 0;
  wire edges = $test$plusargs("edges"), noack = $test$plusargs("noack");
  initial begin k = $value$plusargs("cut=%d", cut); k = $value$plusargs("other=%d", other); k = $value$plusargs("stretch=%d", seed); end
  task say; input [8*6:1] s; if (!owin) $display("%0s", s); endtask
  always @(negedge clk) begin
    t = t + 1;
    if (left != 0) begin left = left - 1; if (left == 0) dscl = 1; end
    if (edges && (ps != scl || pd != sda)) $display("%0d %b%b", t - t0, scl, sda);
    if (ps && scl && pd && !sda) begin if (t0 < 0) t0 = t; if (!edges) $display("START"); in = 1; n = 0; end
    else if (ps && scl && !pd && sda) begin if (!edges) $display("STOP"); in = 0; stops = stops + 1; tstop = t; end
    if (in && !ps && scl) begin if (n % 9 < 8) sh = {sh[6:0], sda}; n = n + 1; if (n % 9 == 0 && !edges) $display("%h", sh); end
    if (in && ps && !scl) begin
      if (!owin) dsda = noack || n % 9 != 8;
      if (seed != 0 && $random(seed) % 4 == 0) begin dscl = 0; left = 1 + ($random(seed) & 1023); end
    end
    if (!in) dsda = 1;
    ps = scl; pd = sda;
  end
  // the other master: looks at the bus like i2c_master_mmio does (free since a STOP), then START, one byte 5A, STOP; a quarter is 200 clocks
  task drv(input c, input d); begin oscl = c; osda = d; repeat (200) begin @(posedge clk); #1 if (sda != d && !(n % 9 == 0 && c)) clash = clash + 1; if (c && !scl) clash = clash + 1; end end endtask
  integer b; reg [8:0] w = {8'h5A, 1'b1};
  initial if ($test$plusargs("other")) begin
    wait (stops == 5); while (t < tstop + other) @(posedge clk);
    if (in) $display("OTHER: bus busy, waits");
    else begin
      $display("OTHER starts"); owin = 1; drv(1, 0); drv(0, 0);
      for (b = 8; b >= 0; b = b - 1) begin drv(0, w[b]); drv(1, w[b]); drv(1, w[b]); drv(0, w[b]); end
      drv(0, 0); drv(1, 0); oscl = 1; osda = 1; owin = 0; $display("OTHER done, clocks with another level than its own: %0d", clash);
    end
  end
  initial begin
    repeat (20) @(posedge clk); rst <= 0;
    if ($test$plusargs("cut")) begin
      wait (t0 >= 0); while (t < t0 + cut) @(posedge clk);
      $display("RESET"); rst <= 1; repeat (200) @(posedge clk); rst <= 0;
    end
    if ($test$plusargs("short")) begin wait (stops >= 12); end
    else begin wait (stops > 30); while (t < tstop + 30000) @(posedge clk); end
    $finish;
  end
endmodule
