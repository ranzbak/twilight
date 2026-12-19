// br_mon.vh -- chip32_tb.v includes this with -DBR_MON (not in run.sh's legs).
// The clk_114 -> dll_28 budget of the wrapper's chipset-bus registers (TG68K.vhd
// addr, data_write/data_write2, as/uds/lds/rw): for every dll_28 edge, how many
// clk_114 cycles before it each group last changed.
//   any    every dll_28 edge: what a register that loads on every edge has
//   wr7    edges with clk7_en and a bridge write strobe (hwr/lwr/hwr2/lwr2): a CPU write
//          into a chipset register (Agnus' bplpt/bltpt LUTRAMs, Denise, Paula, ...)
//   rd7    edges with clk7_en and the bridge's rd: a register read with a side effect
//   strb   any dll_28 edge with rd/hwr/lwr up (a consumer on clk7n_en or every edge)
// A change in the time step of a clk_114 edge belongs to that edge (its launch); a
// dll_28 edge in the same time step still sees the value before it.
localparam integer BR_T114 = 2*HALF114;
function integer br_eidx(input [63:0] t); br_eidx = t / BR_T114; endfunction
function integer br_d(input integer now, input integer last, input integer prev);
  br_d = (last == now) ? now - prev : now - last;
endfunction
function integer br_cl(input integer d); br_cl = d > 63 ? 63 : (d < 0 ? 0 : d); endfunction

integer br_a = -1000, br_ap = -1000;   // addr
integer br_w = -1000, br_wp = -1000;   // data_write, data_write2
integer br_s = -1000, br_sp = -1000;   // as, uds, lds, uds2, lds2, rw
always @(adr)                                    if (br_eidx($time) != br_a) begin br_ap = br_a; br_a = br_eidx($time); end
always @(dw or dw2)                              if (br_eidx($time) != br_w) begin br_wp = br_w; br_w = br_eidx($time); end
always @(as_n or uds_n or lds_n or uds2_n or lds2_n or rw)
                                                 if (br_eidx($time) != br_s) begin br_sp = br_s; br_s = br_eidx($time); end

// h[kind][group][cycles]; kind 0 any, 1 wr7, 2 rd7, 3 strb; group 0 addr, 1 data, 2 strobes
integer br_h [0:3][0:2][0:63];
integer br_i, br_j, br_k;
initial for (br_i = 0; br_i < 4; br_i = br_i + 1) for (br_j = 0; br_j < 3; br_j = br_j + 1)
  for (br_k = 0; br_k < 64; br_k = br_k + 1) br_h[br_i][br_j][br_k] = 0;

task br_bin(input integer kind, input integer now);
  begin
    br_h[kind][0][br_cl(br_d(now, br_a, br_ap))] = br_h[kind][0][br_cl(br_d(now, br_a, br_ap))] + 1;
    br_h[kind][1][br_cl(br_d(now, br_w, br_wp))] = br_h[kind][1][br_cl(br_d(now, br_w, br_wp))] + 1;
    br_h[kind][2][br_cl(br_d(now, br_s, br_sp))] = br_h[kind][2][br_cl(br_d(now, br_s, br_sp))] + 1;
  end
endtask

integer br_now;
always @(posedge clk28) begin
  // here every register still holds its value from before this edge
  br_now = br_eidx($time);
  br_bin(0, br_now);
  if (clk7_en && (cpu_hwr || cpu_lwr || cpu_hwr2 || cpu_lwr2)) br_bin(1, br_now);
  if (clk7_en && cpu_rd) br_bin(2, br_now);
  if (cpu_rd || cpu_hwr || cpu_lwr || cpu_hwr2 || cpu_lwr2) br_bin(3, br_now);
end

function void br_show(input [8*16-1:0] name, input integer kind, input integer grp);
  integer k, mn;
  begin
    mn = -1;
    $write("BR_MON %0s:", name);
    for (k = 0; k < 64; k = k + 1)
      if (br_h[kind][grp][k]) begin $write(" %0d:%0d", k, br_h[kind][grp][k]); if (mn < 0) mn = k; end
    $display("   (min %0d)", mn);
  end
endfunction

final begin
  $display("BR_MON clk_114 cycles from the last change of a wrapper bus register to the dll_28 edge (63 = 63 or more):");
  br_show("any addr", 0, 0);  br_show("any data", 0, 1);  br_show("any strobes", 0, 2);
  br_show("wr7 addr", 1, 0);  br_show("wr7 data", 1, 1);  br_show("wr7 strobes", 1, 2);
  br_show("rd7 addr", 2, 0);  br_show("rd7 data", 2, 1);  br_show("rd7 strobes", 2, 2);
  br_show("strb addr", 3, 0); br_show("strb data", 3, 1); br_show("strb strobes", 3, 2);
end
