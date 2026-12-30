// The DDR3 as the scan-out sees it (ddr3_top vid_*), for the benches here:
// requests taken at random moments (rate of 16), answers in order, 12 to 40
// clocks later, never closer than four clocks, the data on the falling edge as
// ddr3_sched gives it.  A line's data is a function of its address (pat), or
// with fill set the same long word everywhere.
`timescale 1ns / 1ps
module vid_mem (
  input  logic         clk,
  input  logic         fill,
  input  logic [31:0]  fillw,
  input  logic [4:0]   rate,         // of 16: accepts; 0 = the controller is busy
  input  logic         vreq,
  input  logic [31:0]  vaddr,
  output logic         vaccept,
  output logic         vvalid = 1'b0,
  output logic [127:0] vdata = '0
);
  function automatic logic [7:0] pat(input logic [27:0] a);      // the byte at DDR3 address a
    logic [31:0] h = {4'd0, a} * 32'h9E3779B1;
    return h[31:24] ^ h[15:8];
  endfunction
  logic [27:4] q [0:63];
  int          due [0:63];
  int          wp = 0, rp = 0, t = 0, last = 0;
  logic        go = 1'b0;
  assign vaccept = vreq && go;
  always @(posedge clk) begin
    t  <= t + 1;
    go <= 5'($urandom % 16) < rate && wp - rp < 11;   // the controller's 12
    if (vreq && vaccept) begin
      if (vaddr[31:28] != 0 || vaddr[3:0] != 0) $display("FAIL address %h", vaddr);
      q[wp % 64] <= vaddr[27:4]; due[wp % 64] <= t + 12 + $urandom % 28; wp <= wp + 1;
    end
    vvalid <= 1'b0;
    if (rp < wp && t >= due[rp % 64] && t >= last + 4) begin
      vvalid <= 1'b1; last <= t; rp <= rp + 1;
    end
  end
  always @(negedge clk) begin
    vdata <= {4{$urandom}};
    if (vvalid) for (int k = 0; k < 16; k++) vdata[16 * (k / 2) + (k % 2 ? 0 : 8) +: 8] <= fill ? fillw[8 * (3 - k % 4) +: 8] : pat({q[(rp - 1) % 64], 4'(k)});
  end
endmodule
