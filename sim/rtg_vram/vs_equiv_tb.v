// VideoStream_sim.v against the ghdl --synth netlist of VideoStream.vhd:
// random reset, fill, data, read requests and base addresses; a, req and q
// must agree on every clock after the first reset.
`timescale 1ns / 1ps
module vs_equiv_tb;
  reg clk = 0;
  always #5 clk = !clk;
  reg        reset_n = 0, enable = 1, fill = 0, rdreq = 0;
  reg [25:0] baseaddr = 26'h1000000;
  reg [15:0] d = 0;
  wire [25:0] a0, a1;
  wire        r0, r1;
  wire [15:0] q0, q1;
  VideoStream     gold (.clk(clk), .reset_n(reset_n), .enable(enable), .baseaddr(baseaddr),
                       .a(a0), .req(r0), .d(d), .fill(fill), .rdreq(rdreq), .q(q0));
  VideoStream_sim dut (.clk(clk), .reset_n(reset_n), .enable(enable), .baseaddr(baseaddr),
                       .a(a1), .req(r1), .d(d), .fill(fill), .rdreq(rdreq), .q(q1));
  integer i, bad = 0, checked = 0, seed = 1;
  reg armed = 0;
  initial begin
    for (i = 0; i < 6000; i = i + 1) begin
      @(negedge clk);
      if (armed) begin
        checked = checked + 1;
        if (a0 !== a1 || r0 !== r1 || q0 !== q1) begin
          bad = bad + 1;
          if (bad <= 10) $display("MISMATCH cycle %0d: a %h/%h req %b/%b q %h/%h", i, a0, a1, r0, r1, q0, q1);
        end
      end
      // the next clock's inputs
      if (($random(seed) & 1023) < 3) begin
        reset_n = 0; baseaddr = {2'b01, $random(seed)} & 26'h3fffff0;
      end else reset_n = (i > 2) ? 1 : 0;
      enable = ($random(seed) & 63) != 0;
      fill   = r1 && ($random(seed) & 3) != 0;
      d      = $random(seed);
      rdreq  = ($random(seed) & 3) == 0;
      if (!reset_n) armed = 1;   // (unwritten words are X in both: === matches them)
    end
    $display("VS_EQUIV %0d cycles compared, %0d mismatches: %0s", checked, bad, bad ? "FAIL" : "PASS");
    $finish;
  end
endmodule
