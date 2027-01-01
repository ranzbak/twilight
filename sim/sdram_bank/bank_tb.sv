`timescale 1ps / 1ps
// C02: a write of the CPU to another SDRAM bank than its write before, with every phase of the controller for its arrival (run.sh).  WCOMB = 0 as on the board.
module bank_tb;
localparam integer HALF = 4408;
reg clk = 1; always #HALF clk = !clk;
reg rst = 0;
wire [12:0] sa; wire [3:0] scs; wire [1:0] sba, sdqm; wire swe, sras, scas, rdy; wire [15:0] sdq;
// the board's delays, as in sim/natty/port_tb.sv
reg pin_clk = 0; always @(clk) pin_clk <= #6999 clk;
wire [12:0] pa; wire [1:0] pba, pdqm; wire pcs, pras, pcas, pwe;
assign #200 pa = sa; assign #200 pba = sba; assign #200 pdqm = sdqm; assign #200 {pcs, pras, pcas, pwe} = {scs[0], sras, scas, swe};
wire oe = !a.sdata_oe_n[0]; reg oe_d = 0; always @(oe) oe_d <= #200 oe;
reg [15:0] out_d; always @(a.sdata_out) out_d <= #200 a.sdata_out;
wire [15:0] dq = oe_d ? out_d : 16'bz; reg [15:0] in_d = 16'bz; always @(dq) in_d <= #493 dq;
assign sdq = oe ? 16'bz : in_d;
sdr16mx16 chip (.Dq(dq), .Addr(pa), .Ba(pba), .Clk(pin_clk), .Cke(1'b1), .Cs_n(pcs), .Ras_n(pras), .Cas_n(pcas), .We_n(pwe), .LDQM(pdqm[0]), .UDQM(pdqm[1]));

reg [4:0] c16 = 0; wire clk7_en = c16[3:0] < 4;
reg chip_on = 0, chip_rw = 1, chip_dma = 1; reg [23:1] chipAddr = 0; reg [15:0] chipWR = 0;
reg cpu_req = 0, cpu_we = 0; reg [25:1] cpu_adr = 0; reg [31:0] cpu_d = 0; wire cpu_ack; wire [31:0] cpu_q; wire [15:0] chipRD; wire [47:0] c48;
reg clr = 0; reg rtg = 0, rtg_on = 0; reg [25:0] rtgA = 0; wire rtgfill; wire [15:0] rtgQ;
always @(posedge clk) c16 <= #1000 c16 + 1;
sdram_ctrl #(.WCOMB(0), .BLIT(0), .WAYS(0)) a (.sysclk(clk), .clk7_en(clk7_en), .reset_in(rst), .cache_rst(rst), .cache_inhibit(1'b0), .cacheline_clr(1'b0), .cpu_cache_ctrl({clr, 3'b001}), .reset_out(rdy),
  .sdaddr(sa), .sd_cs(scs), .ba(sba), .sd_we(swe), .sd_ras(sras), .sd_cas(scas), .dqm(sdqm), .sdata(sdq), .hostWR(32'd0), .hostAddr(22'd0), .hostce(1'b0), .hostwe(1'b0), .hostbytesel(4'd0), .hostena(),
  .chipAddr(chipAddr), .chipL(1'b0), .chipU(1'b0), .chipL2(1'b1), .chipU2(1'b1), .chipRW(chip_rw || chip_dma), .chip_dma(chip_dma), .chipWR(chipWR), .chipWR2(16'd0), .chipRD(chipRD), .chip48(c48),
  .rtgAddr(rtgA), .rtgce(rtg), .rtgfill(rtgfill), .rtgRd(rtgQ), .audAddr(24'd0), .audce(1'b0), .audfill(), .audRd(),
  .cpu_req(cpu_req), .cpu_we(cpu_we), .cpu_ir(1'b0), .cpu_wadr(cpu_adr), .cpu_bs(4'b1111), .cpu_wdat(cpu_d), .cpu_rdat(cpu_q), .cpu_ack(cpu_ack),
  .bl_rd_req(1'b0), .bl_wr_req(1'b0), .bl_fence(1'b0), .bl_rd_adr(22'd0), .bl_wr_adr(22'd0), .bl_wr_dat(128'd0), .bl_wr_dqm(16'd0), .wr_push(1'b0));
initial a.writebuffer_hold = 0;

function [23:0] at(input [25:1] x); at = {x[24:23], x[22:10], x[9:1]}; endfunction     // {bank, row, column}
`ifdef VENDOR
function [15:0] old(input [23:0] p); old = p[15:0] ^ {p[23:16], 8'h5a}; endfunction
function [15:0] get(input [23:0] p); get = p[23:22] == 0 ? chip.Bank0[p[21:0]] : p[23:22] == 1 ? chip.Bank1[p[21:0]] : p[23:22] == 2 ? chip.Bank2[p[21:0]] : chip.Bank3[p[21:0]]; endfunction
integer i; initial begin #2; for (i = 0; i < 4194304; i = i + 1) begin chip.Bank0[i] = old(i); chip.Bank1[i] = old({2'd1, i[21:0]}); chip.Bank2[i] = old({2'd2, i[21:0]}); chip.Bank3[i] = old({2'd3, i[21:0]}); end end
`else
function [15:0] old(input [23:0] p); old = p[15:0] ^ {p[23:16], 8'h5a}; endfunction
function [15:0] get(input [23:0] p); get = chip.get(p); endfunction
integer stray = 0;             // words that changed and nobody had asked for
always @(chip.wrote) if (!(chip.w_at == at(A) || chip.w_at == at(A) + 1 || chip.w_at == at(B) || chip.w_at == at(B) + 1 || (!chip_rw && chip.w_at[23:22] == 0 && chip.w_at[8:1] == 8'h18 && chip.w_d == chipWR))) begin
  stray = stray + 1; if (verbose) $display("    stray: %h at bank %0d row %h column %h", chip.w_d, chip.w_at[23:22], chip.w_at[21:9], chip.w_at[8:0]); end
`endif
// the chipset: with chip_on every second round, as Agnus at most, each another row of its bank; what it reads is compared
reg [25:1] A, B; integer chipbad = 0, rtgbad = 0, rn = 0, lost = 0, verbose = 0; reg [23:1] cq = 0;
always @(posedge clk) begin
  if (c16[3:0] == 12) begin chip_dma <= #1000 !(chip_on && c16[4]); if (chip_on) chipAddr <= #1000 {chipAddr[23:10] + 14'd1, chipAddr[9:1]}; end
  if (a.sdram_state == a.ph1) cq <= chipAddr;
  if (a.sdram_state == a.ph14 && a.slot1_type == a.CHIP && !a.slot1_write) begin
    if (chipRD !== old(at({2'b00, cq})) || c48[47:32] !== old(at({2'b00, cq}) + 1)) chipbad = chipbad + 1; end
  if (rtg_on && a.sdram_state == a.ph5 && c16[4]) rtg <= #1000 1; if (rtgfill) rtg <= #1000 0;      // a line every second round
  if (rtgfill) begin if (rtgQ !== old({rtgA[24:10], rtgA[9:4], 3'(rn)})) rtgbad = rtgbad + 1; rn = rn + 1; if (rn == 8) begin rn = 0; rtgA <= #1000 rtgA + 16; end end
end
task acc(input we, input [25:1] x, input [31:0] d); begin cpu_we <= #1000 we; cpu_adr <= #1000 x; cpu_d <= #1000 d; @(posedge clk); cpu_req <= #1000 1; @(posedge clk); t0 = 0; while (!cpu_ack) begin @(posedge clk); t0 = t0 + 1; if (t0 > 3000) begin
  $display("STUCK n %0d: write request %b, hold %b, slot 1 %0d, slot 2 %0d, refresh waits %b, chipset %b", n, a.writebuffer_req, a.writebuffer_hold, a.slot1_type, a.slot2_type, a.refresh_pending, chip_on); $finish; end end cpu_req <= #1000 0; @(posedge clk); end endtask
reg [3:0] hits; integer p, bb, tot; reg [8*60-1:0] name; integer cases = 0, hurt = 0, b0, g0, r0, s0, n = 0, t0 = 0;
task one(input [1:0] ba, input [1:0] bbk, input integer ph, input par); begin     // write A, long after it write B, whose request rises so that it is there in phase ph
  n = n + 1; A = {1'b0, ba, 13'(n * 3), 9'h010}; B = {1'b0, bbk, 13'(4096 + n * 5), 9'h020};
  b0 = chipbad; g0 = rtgbad;
`ifndef VENDOR
  r0 = chip.bad; s0 = stray;
`endif
  acc(1, A, {16'hA000 + 16'(n), 16'hA100 + 16'(n)}); repeat (90) @(posedge clk);
  while (a.sdram_state != 4'(ph - 3) || c16[4] != par) @(posedge clk);
  acc(1, B, {16'hB000 + 16'(n), 16'hB100 + 16'(n)}); repeat (90) @(posedge clk);
  $write("%s%s  request in ph%0d%s: B %s %s", chip_on ? chip_rw ? "chipset reads" : "chipset writes" : "no chipset", rtg_on ? ", slot 2 reads" : "", ph, chip_on || rtg_on ? par ? "b" : "a" : "",
    get(at(B)) === 16'hB000 + 16'(n) ? "right" : get(at(B)) === old(at(B)) ? "LOST " : "WRONG", get(at(B) + 1) === 16'hB100 + 16'(n) ? "right" : get(at(B) + 1) === old(at(B) + 1) ? "LOST " : "WRONG");
  $write("; A %s; chipset reads wrong %0d; slot 2 reads wrong %0d", get(at(A)) === 16'hA000 + 16'(n) && get(at(A) + 1) === 16'hA100 + 16'(n) ? "right" : "WRONG", chipbad - b0, rtgbad - g0);
`ifndef VENDOR
  $write("; words elsewhere changed %0d; commands against the datasheet %0d", stray - s0, chip.bad - r0);
`endif
  $display("");
  cases = cases + 1; if (get(at(B)) !== 16'hB000 + 16'(n) || get(at(B) + 1) !== 16'hB100 + 16'(n) || get(at(A)) !== 16'hA000 + 16'(n) || get(at(A) + 1) !== 16'hA100 + 16'(n) || chipbad != b0 || rtgbad != g0
`ifndef VENDOR
    || stray != s0 || chip.bad != r0
`endif
    ) hurt = hurt + 1;
end endtask
// the two ways in which a request does not keep the sequencer's grid (TG68K.vhd unit_gate: a write is there first in phase 0, 4, 8 or 12): it waits in
// cpu_cache_new for the end of a clear of the tables (CINV, CPUSH: cpu_cache_ctrl[3]), or for the end of the line that a read fetches
integer ph1st [0:15], phx; reg wq = 0; reg tap = 0; always @(posedge clk) begin wq <= a.writebuffer_req; if (tap && a.writebuffer_req && !wq) ph1st[a.sdram_state] = ph1st[a.sdram_state] + 1; end
task route(input way, input integer off, input integer dly); begin        // write A, then the clear in phase off or a read in A's bank, and dly clocks later (on the grid) write B
  n = n + 1; A = {1'b0, 2'd2, 13'(n * 3), 9'h010}; B = {1'b0, 2'd0, 13'(4096 + n * 5), 9'h020}; b0 = chipbad;
  acc(1, A, {16'hA000 + 16'(n), 16'hA100 + 16'(n)}); repeat (90) @(posedge clk);
  while (a.sdram_state != 4'(off)) @(posedge clk);
  if (way) begin clr <= #1000 1; @(posedge clk); @(posedge clk); clr <= #1000 0; end
  else begin while (a.sdram_state[1:0] != 1) @(posedge clk); acc(0, A + 64, 0); end
  repeat (dly) @(posedge clk); while (a.sdram_state[1:0] != 1) @(posedge clk);
  tap = 1; acc(1, B, {16'hB000 + 16'(n), 16'hB100 + 16'(n)}); repeat (90) @(posedge clk); tap = 0;
  if (get(at(B)) !== 16'hB000 + 16'(n) || get(at(B) + 1) !== 16'hB100 + 16'(n) || chipbad != b0) bad = bad + 1;
end endtask
task routes(input way); begin for (p = 0; p < 16; p = p + 1) ph1st[p] = 0; bad = 0; tot = 0;
  for (p = 0; p < 16; p = p + 1) for (phx = 0; phx < 48; phx = phx + 3) begin route(way, p, phx); tot = tot + 1; end
  $write("%0d writes, %0d wrong; first in phase", tot, bad); cases = cases + tot; hurt = hurt + bad; for (p = 0; p < 16; p = p + 1) $write(" %0d:%0d", p, ph1st[p]); $display(""); end endtask
integer bad;
initial begin
  verbose = $test$plusargs("v");
`ifdef VENDOR
  force chip.Debug = 1'b0;      // (its list of commands; what is against the datasheet it says all the same)
`endif
  A = 0; B = 0; #(HALF * 80) rst = 1; wait (rdy); repeat (64) @(posedge clk);
  $display("== A in bank 2, B in bank 0 (slow RAM), the chipset silent");            for (p = 0; p < 32; p = p + 1) if (p < 16 || chip_on || rtg_on) one(2, 0, p % 16, p >= 16);
  chipAddr = {1'b0, 13'd100, 9'h30}; chip_on = 1;
  $display("== the same, the chipset reads chip RAM in every second round");                  for (p = 0; p < 32; p = p + 1) if (p < 16 || chip_on || rtg_on) one(2, 0, p % 16, p >= 16);
  chip_rw = 0; chipWR = 16'hC0C0;
  $display("== the same, the chipset writes chip RAM in every second round");                 for (p = 0; p < 32; p = p + 1) if (p < 16 || chip_on || rtg_on) one(2, 0, p % 16, p >= 16);
  chip_on = 0; chip_rw = 1; rtgA = {1'b0, 2'd3, 13'd50, 10'd0}; rtg_on = 1;
  $display("== A in bank 2, B in bank 3, slot 2 reads bank 3 (Natty's samples)");      for (p = 0; p < 32; p = p + 1) if (p < 16 || chip_on || rtg_on) one(2, 3, p % 16, p >= 16);
  rtg_on = 0;
  $display("== A in bank 2, B in bank 3, nobody else");                                for (p = 0; p < 32; p = p + 1) if (p < 16 || chip_on || rtg_on) one(2, 3, p % 16, p >= 16);
  chipAddr = {1'b0, 13'd600, 9'h50}; chip_on = 1;
  $display("== on the sequencer's grid: A in bank 2, a read, B in bank 0, the chipset reads");    routes(0);
  $display("== on the sequencer's grid: A in bank 2, CINV, B in bank 0, the chipset reads");     routes(1);
  $display("BANK: %s, %0d cases, %0d wrong", hurt ? "FAIL" : "PASS", cases, hurt); $finish;
end
endmodule
