`timescale 1ps / 1ps
// An SDRAM that goes on after a command that the datasheet forbids (pins of lib/models/AS4C16M16SA.v): ACTIVE for an open bank takes the new row, READ and
// WRITE for a closed bank do nothing.  `bad` counts every command against the rules: a bank opened twice, a closed one used, tRCD, tRP, tRAS, tRC, tRRD, tRFC
// (-7, the slower chip).  The kindest a chip could do: a real one may also mix the two rows.  CL 3, read bursts of 8, single writes.
module sdr16mx16 (inout [15:0] Dq, input [12:0] Addr, input [1:0] Ba, input Clk, Cke, Cs_n, Ras_n, Cas_n, We_n, LDQM, UDQM);
reg Debug = 0; reg [16:0] m [0:16777215]; reg [3:0] open = 0; reg [12:0] row [0:3]; integer bad = 0, ap [0:3], k; localparam tRCD = 21000, tRP = 21000, tRAS = 42000, tRC = 63000, tRRD = 14000, tRFC = 63000;
reg [63:0] act [0:3], pre [0:3], rfs = 0, last = 0;
event wrote; reg [23:0] w_at; reg [15:0] w_d;                          // every word that changes: {bank, row, column}
function [15:0] get(input [23:0] a); get = m[a][16] === 1'b1 ? m[a][15:0] : a[15:0] ^ {a[23:16], 8'h5a}; endfunction
reg [15:0] q; reg oe = 0; assign Dq = oe ? q : 16'bz;
reg [23:0] r_at, r_to; integer r_n = 0, r_w = 0;
initial for (k = 0; k < 4; k = k + 1) begin ap[k] = 0; act[k] = 0; pre[k] = 0; end
wire [3:0] c = {Cs_n, Ras_n, Cas_n, We_n};
task warn(input [8*40-1:0] s, input integer b); begin bad = bad + 1; if (Debug) $display("  %0t: %0s, bank %0d", $time, s, b); end endtask
task close(input integer b); begin if (open[b] && $time - act[b] < tRAS) warn("tRAS", b); if (open[b]) pre[b] = $time; open[b] = 0; end endtask
always @(posedge Clk) begin
  // a burst under way: word n at the third edge after READ and on, here after the edge before
  if (r_w == 1) begin r_n = 8; r_at = r_to; end if (r_w > 0) r_w = r_w - 1;
  if (r_n > 0) begin q <= #5400 open[r_at[23:22]] ? get({r_at[23:22], row[r_at[23:22]], r_at[8:3], r_at[2:0] + 3'(8 - r_n)}) : 16'hDEAD; oe <= #2500 1; r_n = r_n - 1; end else oe <= #5400 0;
  for (k = 0; k < 4; k = k + 1) if (ap[k] > 0) begin ap[k] = ap[k] - 1; if (ap[k] == 0) close(k); end
  case (c)
  4'b0011: begin if (open[Ba]) warn("ACTIVE for a bank that is open", Ba); else if ($time - pre[Ba] < tRP) warn("tRP", Ba);
      if ($time - act[Ba] < tRC) warn("tRC", Ba); if ($time - last < tRRD) warn("tRRD", Ba); if ($time - rfs < tRFC) warn("tRFC", Ba); act[Ba] = $time; last = $time; open[Ba] = 1; row[Ba] = Addr; ap[Ba] = 0; end
  4'b0101: begin if (!open[Ba]) warn("READ from a closed bank", Ba); else if ($time - act[Ba] < tRCD) warn("tRCD", Ba); r_to = {Ba, 13'd0, Addr[8:0]}; r_w = 2; if (Addr[10]) ap[Ba] = 9; end
  4'b0100: begin r_n = 0; if (!open[Ba]) warn("WRITE to a closed bank", Ba);
      else begin if ($time - act[Ba] < tRCD) warn("tRCD", Ba); w_at = {Ba, row[Ba], Addr[8:0]}; w_d = get(w_at); if (!LDQM) w_d[7:0] = Dq[7:0]; if (!UDQM) w_d[15:8] = Dq[15:8]; m[w_at] = {1'b1, w_d}; if (!LDQM || !UDQM) -> wrote; if (Addr[10]) ap[Ba] = 2; end end
  4'b0010: for (k = 0; k < 4; k = k + 1) if (Addr[10] || k == Ba) close(k);
  4'b0001: begin for (k = 0; k < 4; k = k + 1) begin if (open[k]) warn("REFRESH with an open bank", k); if ($time - pre[k] < tRP) warn("tRP before a refresh", k); end
      if ($time - rfs < tRFC) warn("tRFC", 0); rfs = $time; end
  default: ;
  endcase
end
endmodule
