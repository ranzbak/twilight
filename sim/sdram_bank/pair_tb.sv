`timescale 1ps / 1ps
// C02: sdram_ctrl beside an earlier version of itself (sdram_ctrl_old, run.sh pair).  Each has its own SDRAM and its own masters, which start at the same clock and hold
// a request until it is served; the chipset's pins are common.  In each trial the CPU writes, and long after that a second time with everything else under way,
// first seen in any phase; then a third access.  The two must be equal at every clock up to a first difference, and that one must be a write's slot judged by the bank
// of the write before.  The chipset's slots must be equal always, and the new one keep the rules, its data and its time.
//   +n=<trials> +seed=<n> +grid (the CPU's requests only in the phases of TG68K's unit_gate) +v
module side #(parameter OLD = 0) (input clk, clk7_en, rst, chip_dma, chip_rw, input [23:1] chipAddr, input [15:0] chipWR, input go, input [31:0] t,
  input [1:0] bA, bB, bC, bR, input [31:0] tB, gC, tR, nR, tH, tS, input weC, weH, bS, gU, input [12:0] row, input v, output rdy, output idle);
wire [12:0] sa; wire [3:0] scs; wire [1:0] sba, sdqm; wire swe, sras, scas; wire [15:0] sdq;
reg pin_clk = 0; always @(clk) pin_clk <= #6999 clk;                                 // the board's delays, as in bank_tb.sv
wire [12:0] pa; wire [1:0] pba, pdqm; wire pcs, pras, pcas, pwe;
assign #200 pa = sa; assign #200 pba = sba; assign #200 pdqm = sdqm; assign #200 {pcs, pras, pcas, pwe} = {scs[0], sras, scas, swe};
wire oe; reg oe_d = 0; always @(oe) oe_d <= #200 oe;
wire [15:0] out; reg [15:0] out_d; always @(out) out_d <= #200 out;
wire [15:0] dq = oe_d ? out_d : 16'bz; reg [15:0] in_d = 16'bz; always @(dq) in_d <= #493 dq;
assign sdq = oe ? 16'bz : in_d;
sdr16mx16 chip (.Dq(dq), .Addr(pa), .Ba(pba), .Clk(pin_clk), .Cke(1'b1), .Cs_n(pcs), .Ras_n(pras), .Cas_n(pcas), .We_n(pwe), .LDQM(pdqm[0]), .UDQM(pdqm[1]));

reg cpu_req = 0, cpu_we = 0, rtgce = 0, hostce = 0, audce = 0; reg [25:1] cpu_adr = 0; reg [31:0] cpu_d = 0; wire cpu_ack, rtgfill, hostena, audfill;
wire [31:0] cpu_q; wire [15:0] rtgQ, chipRD, audQ; wire [47:0] c48; wire took_o, sent_o; reg [25:0] rtgA = 0;
`define PORTS .sysclk(clk), .clk7_en(clk7_en), .reset_in(rst), .cache_rst(rst), .cache_inhibit(1'b0), .cacheline_clr(1'b0), .cpu_cache_ctrl(4'b0001), .reset_out(rdy), \
  .sdaddr(sa), .sd_cs(scs), .ba(sba), .sd_we(swe), .sd_ras(sras), .sd_cas(scas), .dqm(sdqm), .sdata(sdq), \
  .hostWR({16'hE000 | row, 16'hF000 | row}), .hostAddr({1'b0, row ^ 13'h1A00, 8'h28}), .hostce(hostce), .hostwe(weH), .hostbytesel(4'b1111), .hostena(hostena), \
  .chipAddr(chipAddr), .chipL(1'b0), .chipU(1'b0), .chipL2(1'b1), .chipU2(1'b1), .chipRW(chip_rw || chip_dma), .chip_dma(chip_dma), .chipWR(chipWR), .chipWR2(16'd0), .chipRD(chipRD), .chip48(c48), \
  .rtgAddr(rtgA), .rtgce(rtgce), .rtgfill(rtgfill), .rtgRd(rtgQ), .audAddr({bS, row, 10'h0C0}), .audce(audce), .audfill(audfill), .audRd(audQ), \
  .cpu_req(cpu_req), .cpu_we(cpu_we), .cpu_ir(1'b0), .cpu_wadr(cpu_adr), .cpu_bs(4'b1111), .cpu_wdat(cpu_d), .cpu_rdat(cpu_q), .cpu_ack(cpu_ack), \
  .bl_rd_req(1'b0), .bl_wr_req(1'b0), .bl_fence(1'b0), .bl_rd_adr(22'd0), .bl_wr_adr(22'd0), .bl_wr_dat(128'd0), .bl_wr_dqm(16'd0), .wr_push(1'b1), .wr_took(took_o), .wr_sent(sent_o)
generate if (OLD) begin : g
  sdram_ctrl_old #(.WCOMB(`WC), .BLIT(0), .WAYS(0)) a (`PORTS);
end else begin : g
  sdram_ctrl #(.WCOMB(`WC), .BLIT(0), .WAYS(0)) a (`PORTS);
end endgenerate
initial g.a.writebuffer_hold = 0;
assign oe = !g.a.sdata_oe_n[0], out = g.a.sdata_out;

// what the two are compared by: the commands, and what each master sees
wire [2:0] s1 = g.a.slot1_type, s2 = g.a.slot2_type; wire [1:0] b1 = g.a.slot1_bank, b2 = g.a.slot2_bank; wire [3:0] ph = g.a.sdram_state;
wire [70:0] see = {scs[0], swe, sras, scas, swe ? 16'd0 : out, sa, sba, sdqm, s1, s2, cpu_ack, hostena, audfill, rtgfill, ph == 14 && s1 == 1 ? chipRD : 16'd0, g.a.refresh_pending, g.a.writebuffer_hold, g.a.writebuffer_req};
function [23:0] at(input [25:1] x); at = {x[24:23], x[22:10], x[9:1]}; endfunction
function [15:0] old(input [23:0] p); old = p[15:0] ^ {p[23:16], 8'h5a}; endfunction
function [25:1] adr(input [1:0] b, input [8:0] c); adr = {1'b0, b, row, c}; endfunction      // everything of a trial in its own row, each access in its own columns
wire [31:0] dA = {16'hA000 | row, 16'hA800 ^ row}, dB = {16'hB000 | row, 16'hB800 ^ row}, dC = {16'hC000 | row, 16'hC800 ^ row};

// the CPU: A, long after it B in clock tB, gC clocks after its acknowledge C.  done: when all three are done
integer st = 0, w = 0, done = 0, bad_r = 0, rn = 0, rl = 0, hn = 0, sn = 0, first = -1, reads = 0; reg [31:0] q = 0; reg rq = 0, rq2 = 0; reg gone = 0, hs = 0, ss = 0, hr = 0, hw = 0;
assign idle = st == 7 && !rtgce && !hostce && !audce && !g.a.writebuffer_req && !g.a.writebuffer_hold && g.a.refresh_pending === 0 && s1 == 7 && s2 == 7 && g.a.at_ph1 === 0 && (!`WC || (took_o && sent_o));
always @(posedge clk) begin
  w <= w + 1; rq <= g.a.writebuffer_req; rq2 <= rq;
  if (g.a.writebuffer_req && !rq && st == 4) first <= ph;
  case (st)
  0: if (go) begin cpu_we <= #1000 1; cpu_adr <= #1000 adr(bA, 9'h010); cpu_d <= #1000 dA; st <= 1; done <= 0; bad_r <= 0; rn <= 0; rl <= 0; hn <= 0; sn <= 0; hs <= 0; ss <= 0; gone <= 0; first <= -1; end
  1: begin cpu_req <= #1000 1; st <= 2; end
  2: if (cpu_ack) begin cpu_req <= #1000 0; st <= 3; end
  3: if (t == tB - 1) begin cpu_adr <= #1000 adr(bB, 9'h020); cpu_d <= #1000 dB; st <= 30; end
  30: begin cpu_req <= #1000 1; st <= 4; end
  4: if (cpu_ack) begin cpu_req <= #1000 0; w <= 0; st <= 5; end
  5: if (w >= gC) begin cpu_we <= #1000 weC; cpu_adr <= #1000 adr(bC, 9'h030); cpu_d <= #1000 dC; st <= 50; end
  50: begin cpu_req <= #1000 1; st <= 6; end
  6: if (cpu_ack) begin cpu_req <= #1000 0; done <= t; st <= 7; if (!weC && cpu_q !== {old(at(adr(bC, 9'h030))), old(at(adr(bC, 9'h031)))}) begin bad_r <= bad_r + 1; if (v) $display("CPU read %h", cpu_q); end end
  7: if (!go) st <= 0;
  endcase
  // slot 2's reader: nR lines one behind the other; the OSD's CPU and the sound: one access each
  if (go && t == tR && nR != 0) begin rtgce <= #1000 1; rtgA <= #1000 {1'b0, bR, row, 10'h180}; end
  if (gU && rtgce && s2 == 5 && ph == 12) begin rtgce <= #1000 0; gone <= 1; end                    // it stops in the middle of a line: the bank is open all the same
  if (rtgfill) begin if (!gone && rtgQ !== old({bR, row, rtgA[9:4], 3'(rn)})) begin bad_r <= bad_r + 1; if (v) $display("reader %h %0d: %h", rtgA, rn, rtgQ); end rn <= (rn + 1) % 8; if (rn == 0 && rl == nR - 1) rtgce <= #1000 0; if (rn == 7) begin rl <= rl + 1; rtgA <= #1000 rtgA + 16; end end
  if (go && t == tH) hostce <= #1000 1; if (hostce && hostena) hostce <= #1000 0;
  if (go && t == tS) audce <= #1000 1; if (audce && audfill) audce <= #1000 0;
  if (audfill && !ss) begin if (audQ !== old({1'b0, bS, row, 9'h060 + 9'(sn)})) begin bad_r <= bad_r + 1; if (v) $display("sound %0d: %h", sn, audQ); end sn <= sn + 1; if (sn == 7) ss <= 1; end
end
// the chipset's read words, when they are there
reg [23:1] cq = 0; integer bad_c = 0;
always @(posedge clk) begin
  if (ph == 1) cq <= chipAddr;
  if (ph == 14 && s1 == 1 && !g.a.slot1_write && (chipRD !== old({1'b0, cq}) || c48[47:32] !== old({1'b0, cq} + 1))) bad_c <= bad_c + 1;
end
// every word that changes must be one that was asked for
integer stray = 0;
always @(chip.wrote) if (!(chip.w_at[21:9] == row && (chip.w_at[23:22] == bA && chip.w_at[8:1] == 8'h08 || chip.w_at[23:22] == bB && chip.w_at[8:1] == 8'h10
  || weC && chip.w_at[23:22] == bC && chip.w_at[8:1] == 8'h18 || weH && chip.w_at[23:22] == 0 && chip.w_at[8:1] == 8'h28)
  || chip.w_at[23] == 0 && chip.w_at[8:0] == 9'h0E0 && chip.w_d == chipWR)) stray = stray + 1;
function integer wrong(input integer x); begin
  wrong = (chip.get(at(adr(bA, 9'h010))) !== dA[31:16]) + (chip.get(at(adr(bA, 9'h011))) !== dA[15:0]) + (chip.get(at(adr(bB, 9'h020))) !== dB[31:16]) + (chip.get(at(adr(bB, 9'h021))) !== dB[15:0]);
  if (weC) wrong = wrong + (chip.get(at(adr(bC, 9'h030))) !== dC[31:16]) + (chip.get(at(adr(bC, 9'h031))) !== dC[15:0]);
  if (weH && tH < 9999) wrong = wrong + (chip.get({2'b00, row, 9'h050}) !== (16'hE000 | row)) + (chip.get({2'b00, row, 9'h051}) !== (16'hF000 | row)); end endfunction
// rules of the controller itself: a write takes no bank that is open or kept for another
integer broke = 0; reg [1:0] rb = 0, rb2 = 0; reg rw = 0, rw2 = 0;
always @(posedge clk) begin rw <= rtgce; rb <= rtgA[24:23]; rw2 <= rw; rb2 <= rb;      // (rw2: in ph0, when the checks look)
  if (ph == 10 && s2 == 3 && b2 == 0 || ph == 10 && s2 != 7 && s1 != 7 && s1 != 0 && b1 == b2 || ph == 2 && s1 != 7 && s1 != 0 && s2 != 7 && b1 == b2
    || ph == 2 && s1 == 0 && s2 != 7 || ph == 2 && (s1 == 2 || s1 == 3) && rw && rw2 && rb2 == b1 || ph == 10 && s2 != 7 && g.a.refresh_pending) broke <= broke + 1; end
endmodule

module pair_tb;
localparam integer HALF = 4408; reg clk = 1; always #HALF clk = !clk;
reg rst = 0; reg [4:0] c16 = 0; always @(posedge clk) c16 <= #1000 c16 + 1; wire clk7_en = c16[3:0] < 4;
integer n = 2000, seed = 1, t = 0, i, tB, gC, tR, nR, tH, tS, load, k; reg go = 0, grid, v, weC, weH, bS, gU, chip_dma = 1, chip_rw = 1, hi; reg [1:0] bA, bB, bC, bR, pat; reg [12:0] row = 0; reg [23:1] chipAddr = 0;
function integer rnd(input integer m); rnd = $unsigned($random(seed)) % m; endfunction
wire [1:0] rdy, idle;
`define COMMON clk, clk7_en, rst, chip_dma, chip_rw, chipAddr, 16'hC0C0, go, t, bA, bB, bC, bR, tB, gC, tR, nR, tH, tS, weC, weH, bS, gU, row, v
side #(0) x (`COMMON, rdy[0], idle[0]);
side #(1) y (`COMMON, rdy[1], idle[1]);

// the chipset: every second round at most (pat 0 none, 1 and 2 the one or the other, 3 at random)
always @(posedge clk) begin
  if (c16[3:0] == 12) begin chip_dma <= #1000 !(go && (pat == 3 ? c16[4] && rnd(2) : pat != 0 && c16[4] == pat[0])); chipAddr <= #1000 {hi, chipAddr[22:10] + 13'd1, chip_rw ? 9'h0F0 : 9'h0E0}; end
  t <= go ? t + 1 : 0;
end
// the comparison
integer errors = 0, d_open1 = 0, d_open2 = 0, d_zero = 0, d_kept = 0, d_free = 0, same = 0, faster = 0, later = 0, late_max = 0, slow_ok = 0, e; reg differs = 0, excused = 0, free = 0; integer phs [0:15], hist [0:63];
integer p0 [0:7], p1 [0:7]; reg oldbad; integer oldhurt = 0, chips = 0, n1 [0:7], n2 [0:7];
always @(posedge clk) if (rdy == 3 && t > 0) begin
  if (x.ph !== y.ph || (x.s1 == 1) !== (y.s1 == 1) || (x.s1 == 1 && (x.ph == 2 || x.ph == 5 || x.ph == 9 || x.ph == 11) && {x.scs[0], x.sras, x.scas, x.swe, x.sa, x.sba, x.sdqm, x.swe ? 16'd0 : x.out} !== {y.scs[0], y.sras, y.scas, y.swe, y.sa, y.sba, y.sdqm, y.swe ? 16'd0 : y.out})) begin
    errors = errors + 1; $display("trial %0d clock %0d ph%0d: THE CHIPSET'S SLOT differs", i, t, x.ph); end
  if (x.ph == 2) begin n1[x.s1] = n1[x.s1] + 1; end if (x.ph == 10) n2[x.s2] = n2[x.s2] + 1;
  if (!differs && x.see !== y.see) begin differs = 1;
    if (x.ph == 10 && y.s2 == 3 && x.s2 != 3) begin excused = 1;
      if (y.s1 != 7 && y.s1 != 0 && y.b1 == y.b2) d_open2 = d_open2 + 1; else if (y.b2 == 0) d_zero = d_zero + 1; else excused = 0; end
    if (x.ph == 2 && y.s1 == 3 && x.s1 != 3) begin excused = 1;
      if (y.s2 != 7 && y.b1 == y.b2) d_open1 = d_open1 + 1; else if (y.rw && y.rb == y.b1) d_kept = d_kept + 1; else excused = 0; end
    if (x.ph == 2 && x.s1 == 3 && y.s1 != 3 || x.ph == 10 && x.s2 == 3 && y.s2 != 3) begin d_free = d_free + 1; excused = 1; free = 1; end
    if (!(x.rq && !x.rq2 && y.rq && !y.rq2)) excused = 0;                // the request was there first in this very ph1 or ph9
    if (!excused) begin errors = errors + 1; $display("trial %0d clock %0d ph%0d: a difference with no cause: slot 1 %0d/%0d slot 2 %0d/%0d (new/old)", i, t, x.ph, x.s1, y.s1, x.s2, y.s2); end
    else if (v) $display("trial %0d clock %0d ph%0d: slot 1 %0d/%0d bank %0d/%0d, slot 2 %0d/%0d bank %0d/%0d (new/old); A %0d B %0d C %0d, reader %0d", i, t, x.ph, x.s1, y.s1, x.b1, y.b1, x.s2, y.s2, x.b2, y.b2, bA, bB, bC, bR);
  end
end
initial begin
  if ($value$plusargs("n=%d", n)); if ($value$plusargs("seed=%d", seed)); grid = $test$plusargs("grid"); v = $test$plusargs("v");
  for (k = 0; k < 64; k = k + 1) hist[k] = 0; for (k = 0; k < 16; k = k + 1) phs[k] = 0; for (k = 0; k < 8; k = k + 1) begin n1[k] = 0; n2[k] = 0; end
  #(HALF * 80) rst = 1; wait (rdy == 3); repeat (64) @(posedge clk);
  for (i = 1; i <= n && errors < 5; i = i + 1) begin
    // with 8 MB of chip RAM (hi) bank 1 belongs to the chipset and the sound
    hi = rnd(2); bS = rnd(2); gU = rnd(4) == 0; bA = rnd(4); bB = rnd(4); bC = rnd(4); bR = 1 + rnd(3); if (hi) begin if (bA == 1) bA = 2; if (bB == 1) bB = 3; if (bC == 1) bC = 0; if (bR == 1) bR = 2; end
    pat = rnd(4); chip_rw = rnd(4) != 0; weC = rnd(2); weH = rnd(2); row = i; gC = rnd(12); nR = rnd(4); tB = 100 + rnd(32); if (grid) tB = {tB[31:2], 2'd3}; else if (rnd(2)) tB = {tB[31:3], 3'd2};      // half of them first seen in ph1 or ph9
    tR = rnd(2) ? 60 + rnd(60) : tB - rnd(24); tH = rnd(3) ? 90 + rnd(50) : 9999; tS = rnd(3) ? 90 + rnd(50) : 9999;
    while (c16 != 0) @(posedge clk); differs = 0; excused = 0; free = 0;
    e = x.chip.bad + x.stray + x.bad_c + x.broke; k = y.chip.bad + y.stray + y.bad_c;
    #2000 go = 1; fork : f begin while (!(t > 180 && idle == 3)) @(posedge clk); disable f; end begin repeat (3000) @(posedge clk); errors = errors + 1; $display("trial %0d: STUCK, new %0d old %0d", i, x.st, y.st); disable f; end join
    oldbad = y.chip.bad + y.stray + y.bad_c != k || y.wrong(0) != 0 || y.bad_r != 0;
    if (x.chip.bad + x.stray + x.bad_c + x.broke != e || x.wrong(0) != 0 || x.bad_r != 0) begin errors = errors + 1;
      $display("trial %0d: THE NEW ONE IS WRONG: forbidden commands %0d, stray words %0d, chipset reads %0d, slots %0d; words lost %0d, wrong reads %0d; A %0d B %0d C %0d reader %0d, first in ph%0d", i, x.chip.bad, x.stray, x.bad_c, x.broke, x.wrong(0), x.bad_r, bA, bB, bC, bR, x.first); end
    if (oldbad) begin oldhurt = oldhurt + 1; if (!differs) begin errors = errors + 1; $display("trial %0d: the old one is wrong and the new one does the same", i); end end
    if (x.first >= 0) phs[x.first] = phs[x.first] + 1;
    if (!differs) same = same + 1; else if (free) begin if (x.done < y.done) faster = faster + 1; if (x.done > y.done) slow_ok = slow_ok + 1; end
    else begin k = x.done - y.done; if (k > 0) begin later = later + 1; hist[k / 8] = hist[k / 8] + 1; if (k > late_max) late_max = k; end end
    #2000 go = 0; repeat (20) @(posedge clk);
    y.g.a.slot1_bank = x.g.a.slot1_bank; y.g.a.slot2_bank = x.g.a.slot2_bank;          // (they keep the last access, which a refresh in the next trial still looks at)
  end
  $write("writes first seen in phase:"); for (k = 0; k < 16; k = k + 1) $write(" %0d:%0d", k, phs[k]); $display("");
  $display("slot 1 of the new one: refresh %0d chipset %0d CPU read %0d CPU write %0d OSD CPU %0d sound %0d; slot 2: read %0d write %0d reader %0d", n1[0], n1[1], n1[2], n1[3], n1[4], n1[6], n2[2], n2[3], n2[5]);
  $display("%0d trials, %0d equal at every clock.  First difference: the old one opened in slot 2 the bank slot 1 had %0d, in slot 2 the bank 0 that is kept for slot 1 %0d, in slot 1 the bank slot 2 had %0d, in slot 1 the bank slot 2's reader waited for %0d; the old one refused a free bank %0d",
    i - 1, same, d_open2, d_zero, d_open1, d_kept, d_free);
  $write("trials in which the old one did harm %0d.  The CPU's three accesses are done later where the old one was wrong: %0d, at most %0d clocks (", oldhurt, later, late_max); for (k = 0; k < 64; k = k + 1) if (hist[k]) $write(" %0d-%0d: %0d", k * 8, k * 8 + 7, hist[k]);
  $display(" ); where it refused a free bank: earlier %0d, later %0d", faster, slow_ok);
  if (errors) $display("PAIR: FAIL"); else if (!grid && !`WC && (d_open2 * d_zero * d_open1 * d_kept * d_free * oldhurt == 0 || n1[0] * n1[1] * n1[2] * n1[3] * n1[4] * n1[6] * n2[2] * n2[3] * n2[5] == 0)) $display("PAIR: NOT COVERED"); else $display("PAIR: PASS");
  $finish;
end
endmodule
