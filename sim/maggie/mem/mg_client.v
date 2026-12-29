// One random client of maggie_mem (M04) with its own copy of what memory must
// hold.  Reads are checked as they come back; mg_mem.vh compares the copy with
// the memory at the end.
//
// Every client has lines of its own (there is no order between clients): in
// each 16 MB block of the DDR3 three windows of 1024 lines at the start and
// three at the end, handed round with the block and the seed, so every board's
// first and last line is hit by every client over the seeds.  In the RTG block
// the writers' start windows are at +600000 (the display and the blitter's
// tests are below).  One request in 16 or so goes where there is no DDR3.
`timescale 1ps / 1ps
module mg_client #(parameter ID = 0) (
  input              clk, rst_n, run,
  input      [31:0]  base,
  input      [3:0]   ena,
  input              rtg,
  output reg         req_valid,
  output reg [15:0]  req_wr,
  output reg [31:0]  req_addr,
  output reg [127:0] req_wdata,
  input              req_accept, resp_valid,
  input      [127:0] resp_rdata,
  input              idle
);
integer dens = 1, n_acc = 0, n_good_wr = 0, n_rd = 0, n_bad = 0, n_err = 0, n_hit = 0;
integer wait_n = 0;

function [15:0] pat(input [23:0] o);   // rtg_ddr3_tb.v's, for block F
  pat = (o[16:1] * 16'h9E37) ^ {o[23:17], o[23:17], 2'b01};
endfunction
function [127:0] dflt(input [23:0] l);
  integer k;
  for (k = 0; k < 8; k = k + 1) dflt[16 * k +: 16] = pat({l[19:0], 4'b0} + 2 * k) ^ {4{~l[23:20]}};
endfunction

// the copy: 13 bits of line in each of 16 blocks (as the model's fold)
reg [127:0] ref_d [0:131071];
reg         ref_w [0:131071];
reg [23:0]  ref_l [0:131071];
integer     i;
initial for (i = 0; i < 131072; i = i + 1) ref_w[i] = 1'b0;
function [16:0] ix(input [23:0] l); ix = {l[23:19], l[11:0]}; endfunction

// where an Amiga address is, by arithmetic (the module compares bits)
function [28:0] where(input [31:0] a);  // {there is DDR3, its address}
  integer r;
  reg [32:0] lo, sz, off;
  begin
    where = 29'd0;
    if (rtg && (a[31:24] & 8'hC7) == 8'h40) where = {1'b1, 4'hF, a[23:0]};
    off = 0; sz = 33'h8000000;
    for (r = 0; r < 4; r = r + 1) begin
      lo = {1'b0, base[8 * r +: 8], 24'd0};
      if (ena[r] && a >= lo && a < lo + sz) begin
        lo = a - lo + off;
        where = {1'b1, lo[27:0]};
      end
      off = off + sz; sz = sz / 2;
    end
  end
endfunction
function [31:0] amiga(input [27:0] d);  // the way back
  if (d < 28'h8000000)      amiga = {base[7:0], 24'd0} + d;
  else if (d < 28'hC000000) amiga = {base[15:8], 24'd0} + (d - 28'h8000000);
  else if (d < 28'hE000000) amiga = {base[23:16], 24'd0} + (d - 28'hC000000);
  else if (d < 28'hF000000) amiga = {base[31:24], 24'd0} + (d - 28'hE000000);
  else                      amiga = 32'h40000000 + (d - 28'hF000000);
endfunction

// xorshift32: $random(seed)'s low bits are poor, and differ between the simulators
reg [31:0] sd = 32'd1;
integer    q;
function [31:0] r32(input integer dummy);
  begin sd = sd ^ (sd << 13); sd = sd ^ (sd >> 17); sd = sd ^ (sd << 5); r32 = sd; end
endfunction
function integer rnd(input integer n);
  begin q = r32(0) >> 1; rnd = q % n; end
endfunction

// ---- the next request
reg [31:0] cur, old [0:3];
integer    left = 0, w, o;
reg [3:0]  blk;
reg [23:0] l;
reg [28:0] wh;
reg [31:0]  p_adr;
reg [15:0]  p_wr;
reg [127:0] p_dat;
task pick;
  begin
    if (left > 0 && rnd(4) != 0) begin
      p_adr = cur + 16; left = left - 1; cur = p_adr;
    end else if (rnd(3) == 0) p_adr = old[rnd(4)];
    else if (rnd(12) == 0) begin             // nothing there, or just beside a board
      case (rnd(3))
        0: p_adr = {base[8 * rnd(4) +: 8], 24'd0} - 16 * (1 + rnd(4));
        1: p_adr = {base[31:24], 24'd0} + (32'h1000000 << rnd(4)) + 16 * rnd(4);
        default: p_adr = r32(0) & 32'hFFFFFFF0;
      endcase
      wh = where(p_adr);
      if (wh[28]) p_adr = 32'h00200000;   // somebody's memory after all: chip RAM then
    end else begin
      blk = rnd(16);
      w = (ID + blk + dens) % 3;             // dens: a run's own hand-round
      o = rnd(4) == 0 ? (rnd(2) ? 0 : 1023) : rnd(1024);
      l = rnd(2) ? 24'd0 + w * 1024 + o : 24'h0FFFFF - w * 1024 - o;
      if (blk == 4'hF && ID != 0 && !l[19]) l = l + 24'h060000;
      p_adr = amiga({blk, l[19:0], 4'd0});
      cur = p_adr; left = l[9:0] < 1000 ? rnd(24) : 0;
      if (((l + left) ^ l) >> 10 != 0) left = 0;
    end
    old[rnd(4)] = p_adr;
    p_wr = 16'd0;
    if (ID != 0 && rnd(2)) begin
      p_wr = rnd(2) ? 16'hFFFF : r32(0);
      if (p_wr == 16'd0) p_wr = 16'h0001;
    end
    p_dat = {r32(0), r32(0), r32(0), r32(0)};
  end
endtask

// ---- the answers expected
reg [127:0] exp [0:63];
integer     ew = 0, er = 0, b;
reg [127:0] m;
// ---- the last writes, for a reset (mg_mem.vh)
reg [23:0]  log [0:4095];
integer     nlog = 0;
integer     gap = 0, burst = 0, pace = 0;
initial begin req_valid = 1'b0; req_wr = 0; req_addr = 0; req_wdata = 0; for (b = 0; b < 4; b = b + 1) old[b] = 32'h00200000; end
always @(posedge clk)
  if (!rst_n) begin
    req_valid <= 1'b0; ew = 0; er = 0; gap = 0; wait_n = 0;
  end else begin
    if (resp_valid) begin
      if (er == ew) begin n_err = n_err + 1; $display("FAIL client %0d: an answer nobody asked for at %0t", ID, $time); end
      else begin
        if (resp_rdata !== exp[er % 64]) begin
          n_err = n_err + 1;
          if (n_err <= 5) $display("FAIL client %0d: read %h, expect %h at %0t", ID, resp_rdata, exp[er % 64], $time);
        end
        er = er + 1;
      end
    end
    if (idle && !req_valid && er != ew) begin
      n_err = n_err + 1; $display("FAIL client %0d: idle with %0d answers to come", ID, ew - er); er = ew;
    end
    if (req_valid && req_accept) begin
      n_acc = n_acc + 1; wait_n = 0;
      wh = where(req_addr);
      if (!wh[28]) n_bad = n_bad + 1;
      m = ref_w[ix(wh[27:4])] ? ref_d[ix(wh[27:4])] : dflt(wh[27:4]);
      if (req_wr != 16'd0) begin
        if (wh[28]) begin
          for (b = 0; b < 16; b = b + 1) if (req_wr[b]) m[8 * b +: 8] = req_wdata[8 * b +: 8];
          ref_d[ix(wh[27:4])] = m; ref_w[ix(wh[27:4])] = 1'b1; ref_l[ix(wh[27:4])] = wh[27:4];
          n_good_wr = n_good_wr + 1;
          log[nlog % 4096] = wh[27:4]; nlog = nlog + 1;
        end
      end else begin
        if (wh[28] && ref_w[ix(wh[27:4])]) n_hit = n_hit + 1;
        exp[ew % 64] = wh[28] ? m : 128'd0; ew = ew + 1; n_rd = n_rd + 1;
      end
      req_valid <= 1'b0;
    end else if (req_valid) begin
      wait_n = wait_n + 1;
      if (wait_n == 20000) begin n_err = n_err + 1; $display("FAIL client %0d: not accepted for 20000 clocks", ID); end
    end
    // new request: bursts without a gap, slow stretches, pauses
    if (burst == 0) begin burst = 1 + rnd(300); pace = rnd(4); gap = pace == 3 ? rnd(400) : 0; end
    if (gap > 0) gap = gap - 1;
    else if (run && (!req_valid || req_accept)) begin
      pick;
      req_valid <= 1'b1; req_addr <= p_adr; req_wr <= p_wr; req_wdata <= p_dat;
      burst = burst - 1;
      gap = pace == 0 ? 0 : pace == 1 ? rnd(4) : rnd(40);
    end
  end
endmodule
