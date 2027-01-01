`timescale 1ps / 1ps
// C02: a write of the CPU to another SDRAM bank than its write before, with every phase of the controller for its arrival (run.sh).  WCOMB = 0 as on the board.
`ifndef WC
`define WC 0
`define WY 0
`endif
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
reg cpu_req = 0, cpu_we = 0, cpu_ir = 0; reg [25:1] cpu_adr = 0; reg [31:0] cpu_d = 0; wire cpu_ack; wire [31:0] cpu_q; wire [15:0] chipRD; wire [47:0] c48;
reg cpu_n = 1; reg [3:0] cpu_bs = 15;      // cpu_n: the CPU's reset
reg clr = 0; reg rtg = 0, rtg_on = 0; reg [25:0] rtgA = 0; wire rtgfill; wire [15:0] rtgQ;
always @(posedge clk) c16 <= #1000 c16 + 1;
sdram_ctrl #(.WCOMB(`WC), .BLIT(0), .WAYS(`WY)) a (.sysclk(clk), .clk7_en(clk7_en), .reset_in(rst), .cache_rst(rst && cpu_n), .cache_inhibit(1'b0), .cacheline_clr(1'b0), .cpu_cache_ctrl({clr, 3'b001}), .reset_out(rdy),
  .sdaddr(sa), .sd_cs(scs), .ba(sba), .sd_we(swe), .sd_ras(sras), .sd_cas(scas), .dqm(sdqm), .sdata(sdq), .hostWR(32'd0), .hostAddr(22'd0), .hostce(1'b0), .hostwe(1'b0), .hostbytesel(4'd0), .hostena(),
  .chipAddr(chipAddr), .chipL(1'b0), .chipU(1'b0), .chipL2(1'b1), .chipU2(1'b1), .chipRW(chip_rw || chip_dma), .chip_dma(chip_dma), .chipWR(chipWR), .chipWR2(16'd0), .chipRD(chipRD), .chip48(c48),
  .rtgAddr(rtgA), .rtgce(rtg), .rtgfill(rtgfill), .rtgRd(rtgQ), .audAddr(24'd0), .audce(1'b0), .audfill(), .audRd(),
  .cpu_req(cpu_req), .cpu_we(cpu_we), .cpu_ir(cpu_ir), .cpu_wadr(cpu_adr), .cpu_bs(cpu_bs), .cpu_wdat(cpu_d), .cpu_rdat(cpu_q), .cpu_ack(cpu_ack),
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
reg many = 0; function [15:0] now(input [23:0] p); now = many ? get(p) : old(p); endfunction      // many: so many cases that a reader comes to words that an earlier one wrote
// the chipset: with chip_on every second round, as Agnus at most, each another row of its bank; what it reads is compared
reg [25:1] A, B; integer chipbad = 0, rtgbad = 0, rn = 0, lost = 0, verbose = 0; reg [23:1] cq = 0;
always @(posedge clk) begin
  if (c16[3:0] == 12) begin chip_dma <= #1000 !(chip_on && c16[4]); if (chip_on) chipAddr <= #1000 {chipAddr[23:10] + 14'd1, chipAddr[9:1]}; end
  if (a.sdram_state == a.ph1) cq <= chipAddr;
  if (a.sdram_state == a.ph14 && a.slot1_type == a.CHIP && !a.slot1_write) begin
    if (chipRD !== now(at({2'b00, cq})) || c48[47:32] !== now(at({2'b00, cq}) + 1)) chipbad = chipbad + 1; end
  if (rtg_on && a.sdram_state == a.ph5 && c16[4]) rtg <= #1000 1; if (rtgfill) rtg <= #1000 0;      // a line every second round
  if (rtgfill) begin if (rtgQ !== now({rtgA[24:10], rtgA[9:4], 3'(rn)})) rtgbad = rtgbad + 1; rn = rn + 1; if (rn == 8) begin rn = 0; rtgA <= #1000 rtgA + 16; end end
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
`ifndef VENDOR
//------------------------------------------------------------------ C03: the CPU's reset behind a write that it has been told is done (./run.sh reset)
integer longest = 0, w = 0, nb = 0, late = 0, waited = 0, acks = 0, rd = 0; reg [31:0] got, want; reg [3:0] bs; reg quiet = 0, aq = 0;
always @(chip.wrote) begin if (chip.w_at == at(B)) nb = nb + 1; if (quiet) late = late + 1; end
always @(posedge clk) begin w = !cpu_n && a.writebuffer_req ? w + 1 : w > 0 && a.writebuffer_req && a.writebufferAddr == B ? w + 1 : 0; if (w > longest) longest = w; aq <= cpu_ack; if (cpu_ack && !aq) acks = acks + 1; end
function [31:0] mix(input [31:0] o, input [31:0] n, input [3:0] s); mix = {s[3] ? n[31:24] : o[31:24], s[2] ? n[23:16] : o[23:16], s[1] ? n[15:8] : o[15:8], s[0] ? n[7:0] : o[7:0]}; endfunction
// A write in bank b whose request is there in phase ph, d clocks behind its answer the reset, len clocks long, in which everything at the CPU's port changes in every
// clock, the request too; then at once nothing (0), a read (1) or a write (2) of the same words, or a write elsewhere (3).  quick: cpu_cache_new does not clear its
// tables first (256 clocks), so that the access meets the write while it waits.  tobank1: the reset that switches to 8 MB of chip RAM.  chip8m changes only in the
// chipset's own reset (minimig.v), whose DMA is off for 1,000 clocks at the least; then it is in bank 1, where the Zorro II board was, and the CPU's port no longer
task creset(input [1:0] b, input integer ph, input integer d, input integer len, input integer next, input quick, input tobank1); begin
  n = n + 1; A = {1'b0, b, 13'(n * 3), 9'h040}; B = {1'b0, b, 13'(4096 + n * 5), 9'h020}; A = next != 3 ? B : tobank1 ? {3'd2, B[22:1]} : B + 64;
  bs = n % 5 == 0 ? 4'b1100 : n % 5 == 1 ? 4'b0100 : n % 5 == 2 ? 4'b0110 : 4'b1111; want = mix({old(at(B)), old(at(B) + 1)}, {16'hB000 ^ 16'(n * 7), 16'h4B00 ^ 16'(n * 11)}, bs);
  if (quick) force a.cpu_cache.cache_init_done = 1'b1;
  while (a.sdram_state != 4'(ph - 3) || c16[4]) @(posedge clk);
  nb = 0; s0 = stray; r0 = chip.bad; b0 = chipbad; g0 = rtgbad; cpu_bs <= #1000 bs;
  acc(1, B, {16'hB000 ^ 16'(n * 7), 16'h4B00 ^ 16'(n * 11)}); repeat (d) @(posedge clk);
  cpu_n <= #1000 0; if (a.writebuffer_req && !a.writebuffer_hold) waited = waited + 1;
  if (tobank1) chip_on <= #1000 0;
  for (p = 0; p < len; p = p + 1) begin cpu_req <= #1000 $random; cpu_we <= #1000 $random; cpu_adr <= #1000 $random; cpu_d <= #1000 $random; cpu_bs <= #1000 $random; @(posedge clk);
    if (p > 1 && cpu_ack) begin $display("WRONG n %0d: an answer in the reset", n); hurt = hurt + 1; end end
  cpu_n <= #1000 1; cpu_req <= #1000 0; cpu_bs <= #1000 15; if (next == 0) @(posedge clk); acks = 0;
  if (tobank1) begin repeat (1000) @(posedge clk); chipAddr[23] <= #1000 1; chip_on <= #1000 1; end
  case (next) 1: acc(0, B, $random); 2: acc(1, B, {16'hE000 ^ 16'(n), 16'h0E00 ^ 16'(n)}); 3: acc(1, A, {16'hE000 ^ 16'(n), 16'h0E00 ^ 16'(n)}); default: ; endcase
  got = cpu_q; repeat (100) @(posedge clk); if (quick) release a.cpu_cache.cache_init_done; else repeat (300) @(posedge clk);
  cases = cases + 1;
  if (next == 1 && got !== want) begin $display("WRONG n %0d: read %h, not %h (bank %0d ph %0d d %0d len %0d)", n, got, want, b, ph, d, len); hurt = hurt + 1; end
  if (next == 2) want = {16'hE000 ^ 16'(n), 16'h0E00 ^ 16'(n)};
  if ({get(at(B)), get(at(B) + 1)} !== want || (next == 3 && {get(at(A)), get(at(A) + 1)} !== {16'hE000 ^ 16'(n), 16'h0E00 ^ 16'(n)}) || (bs[3:2] != 0 && nb != (next == 2 ? 2 : 1)) || stray != s0 || chip.bad != r0 || chipbad != b0 || rtgbad != g0 || acks != (next != 0)) begin
    hurt = hurt + 1; if (hurt < 40) $display("WRONG n %0d: %h in memory, not %h; %0d times written, %0d answers, %0d words elsewhere, %0d commands against the datasheet, %0d + %0d wrong reads of others (bank %0d ph %0d d %0d len %0d next %0d quick %b)",
      n, {get(at(B)), get(at(B) + 1)}, want, nb, acks, stray - s0, chip.bad - r0, chipbad - b0, rtgbad - g0, b, ph, d, len, next, quick); end
  chipAddr[23] <= #1000 0; repeat (40) @(posedge clk);
end endtask
// the hard reset d clocks behind the answer, cd clocks behind the CPU's: the SDRAM is initialised again, and nothing is written from then on
task hreset(input integer ph, input integer d, input integer cd); begin
  n = n + 1; B = {3'd2, 13'(4096 + n * 5), 9'h020}; A = B; cpu_bs <= #1000 15; while (a.sdram_state != 4'(ph - 3)) @(posedge clk);
  acc(1, B, $random); repeat (d) @(posedge clk); cpu_n <= #1000 0; repeat (cd) @(posedge clk); if (a.writebuffer_req && !a.writebuffer_hold) waited = waited + 1;
  rst <= #1000 0; repeat (20) @(posedge clk); quiet = 1; late = 0; repeat (20) @(posedge clk); rst <= #1000 1; @(posedge clk); r0 = chip.bad; wait (rdy); cpu_n <= #1000 1; repeat (400) @(posedge clk);
  quiet = 0; cases = cases + 1; if (late != 0 || a.writebuffer_req !== 0 || chip.bad != r0) begin hurt = hurt + 1; $display("WRONG n %0d: %0d words written after a hard reset, %0d commands against the datasheet (ph %0d d %0d cd %0d)", n, late, chip.bad - r0, ph, d, cd); end
  want = $random; acc(1, B, want); acc(0, B, 0); if (cpu_q !== want) begin hurt = hurt + 1; $display("WRONG n %0d: after a hard reset %h is read, not %h", n, cpu_q, want); end repeat (60) @(posedge clk);
end endtask
integer i1, i2, i3, i4;
//------------------------------------------------------------------ C05: a clear of the cache's tables (CINV, CPUSH) beside accesses, WAYS = 1 (./run.sh clear)
// The line A is in the ways and no longer in the line buffer.  The clear; its read r clocks later (-2: its request comes with the clear), from row r + k of the tables, so that
// the clear goes past it during the read, and with pre behind a read whose line still comes in; g clocks behind that a write elsewhere.  The read must be right, the write in memory, and the next read of A has to come from memory
integer fetched = 0; always @(posedge clk) if (a.cpu_cache.sdr_read_ack && a.cpu_cache.sdr_read_req) fetched = fetched + 1;
function [31:0] both(input [25:1] x); both = {get(at(x)), get(at(x) + 1)}; endfunction
task prime(input [7:0] row); begin n = n + 1; A = {1'b0, 2'd0, 13'(n), row, 3'(2 * (n / 7))}; if (n[0]) A[24:23] = 2; B = {1'b0, 2'd3, 13'(n), row + 8'd99, 3'd0};
  acc(0, A, 0); repeat (30) @(posedge clk); acc(0, A ^ 512, 0); repeat (30) @(posedge clk); end endtask
task rdA(input [8*16-1:0] s, input [31:0] v); begin acc(0, A, 0); if (cpu_q !== v) begin hurt = hurt + 1; if (hurt - i3 < 20) $display("WRONG n %0d: %0s, %h is read, not %h", n, s, cpu_q, v); end end endtask
task cinv(input integer r, input integer k, input pre, input ii, input [3:0] s, input integer g); reg [31:0] v; begin
  cpu_ir <= #1000 ii; cpu_bs <= #1000 15; prime(r + k < 0 ? 8'd0 : 8'(r + k)); v = both(A); if (pre) begin acc(0, B + 64, 0); repeat (n[4:3]) @(posedge clk); end
  fork begin clr <= #1000 1; @(posedge clk); @(posedge clk); clr <= #1000 0; end begin repeat (r + 2) @(posedge clk); cpu_bs <= #1000 s; acc(0, A, 0); end join
  if (cpu_q[31:16] !== v[31:16] || (s[0] && cpu_q !== v)) begin hurt = hurt + 1; if (hurt - i3 < 20) $display("WRONG n %0d: %h is read, not %h (r %0d k %0d ir %b)", n, cpu_q, v, r, k, ii); end
  cpu_bs <= #1000 15; repeat (g) @(posedge clk); want = {16'hE000 ^ 16'(n), 16'h0E00 ^ 16'(n)}; acc(1, B, want); repeat (330) @(posedge clk); cases = cases + 1;
  if (both(B) !== want) begin hurt = hurt + 1; if (hurt - i3 < 20) $display("WRONG n %0d: the write behind the read is lost: %h in memory, not %h (r %0d k %0d ir %b bs %b g %0d)", n, both(B), want, r, k, ii, s, g); end
end endtask
// the chipset writes A's word, before the clear (d) or up to 160 clocks behind its start (later); rd: the CPU reads A right behind the clear, so that it is in the ways again if it can
task snoop(input integer d, input integer later, input [7:0] row, input rd); begin
  cpu_ir <= #1000 n[2]; cpu_bs <= #1000 15; prime(row); A[24:23] = 0; if (n[0]) begin acc(0, A, 0); repeat (30) @(posedge clk); acc(0, A ^ 512, 0); repeat (30) @(posedge clk); end
  while (c16 != 13) @(posedge clk); chip_rw <= #1000 0; chipWR <= #1000 16'h5A00 ^ 16'(n);
  fork begin repeat (32 * later) @(posedge clk); chipAddr <= #1000 {A[23:10] - 14'd1, A[9:1]}; chip_on <= #1000 1; while (c16 != 29) @(posedge clk); chip_on <= #1000 0; end
    begin repeat (d) @(posedge clk); clr <= #1000 1; @(posedge clk); @(posedge clk); clr <= #1000 0; if (rd) begin @(posedge clk); acc(0, A, 0); repeat (30) @(posedge clk); acc(0, A ^ 512, 0); end end join
  repeat (400) @(posedge clk); cases = cases + 1; fetched = 0; rdA("the chipset's", both(A)); if (both(A) >> 16 !== (16'h5A00 ^ 16'(n))) begin hurt = hurt + 1; $display("WRONG n %0d: the chipset's write is not in memory", n); end
  if (!rd && fetched == 0) begin hurt = hurt + 1; if (hurt - i3 < 20) $display("WRONG n %0d: the clear is lost, d %0d", n, d); end repeat (60) @(posedge clk);
end endtask
task clears; begin i3 = 0;
  for (i1 = -2; i1 < 20; i1 = i1 + 1) for (i2 = -12; i2 < 5; i2 = i2 + 1) for (rd = 0; rd < 4; rd = rd + 1) begin i4 = i1 * 17 + i2 + 99;
    if (i1 < 8 || !rd[1]) cinv(i1 < 8 ? i1 : i1 < 14 ? i1 + 92 : i1 + 236, i2, rd[1], rd[0] ^ i4[0], (i4 + rd) % 3 == 0 ? 4'b1111 : 4'b1100, (i4 + rd) % 7); end
  $display("  %0d reads beside a clear, %0d wrong", cases, hurt); i3 = hurt;
  for (i1 = 0; i1 < 40; i1 = i1 + 1) for (i2 = 0; i2 < 10; i2 = i2 + 1) snoop(i1, i2 / 2, i1[0] ? 2 : 250, i2[0]);
  $display("  %0d writes of the chipset beside a clear, %0d wrong", i1 * i2, hurt - i3); end endtask
task resets; begin for (i1 = 1; i1 < 4; i1 = i1 + 1) for (i2 = 0; i2 < 16; i2 = i2 + 1) for (i3 = 0; i3 < 24; i3 = i3 + 1) begin i4 = i1 + i2 + i3;
    creset(i4 % 7 == 0 ? 0 : i1, i2, i3, i4 % 3 == 0 ? 1 : i4 % 3 == 1 ? 5 : 40, chip_on && i2[0] && i1 == 1 ? (i3 % 2) * 3 : i3 % 4, i4 % 5 != 0, chip_on && i2[0] && i1 == 1);
    if (hurt > 20) begin $display("BANK: FAIL, %0d of %0d cases wrong, no more", hurt, cases); $finish; end end
  $display("  %0d cases so far, %0d writes waited at the reset, %0d clocks at the most, %0d wrong", cases, waited, longest, hurt); end endtask
`endif
initial begin
  verbose = $test$plusargs("v");
`ifdef VENDOR
  force chip.Debug = 1'b0;      // (its list of commands; what is against the datasheet it says all the same)
`endif
  A = 0; B = 0; #(HALF * 80) rst = 1; wait (rdy); repeat (64) @(posedge clk);
`ifndef VENDOR
  if ($test$plusargs("clear")) begin clears; $display("BANK: %s, %0d cases, %0d wrong", hurt ? "FAIL" : "PASS", cases, hurt); $finish; end
  if ($test$plusargs("reset")) begin many = 1;
    if (!$test$plusargs("hard")) begin
    $display("== the chipset silent"); resets; chipAddr = {1'b0, 13'd100, 9'h30}; chip_on = 1;
    $display("== the chipset reads, half of bank 1's cases switch to 8 MB of chip RAM"); resets; rtgA = {1'b0, 2'd3, 13'd50, 10'd0}; rtg_on = 1;
    $display("== and slot 2 reads bank 3"); resets; rtg_on = 0; repeat (100) @(posedge clk);
    $display("== ... bank 2"); rtgA = {1'b0, 2'd2, 13'd50, 10'd0}; rtg_on = 1; resets; rtg_on = 0; repeat (100) @(posedge clk); chip_on = 0; repeat (100) @(posedge clk); waited = 0;
    end
    $display("== hard resets"); for (i1 = 0; i1 < 16; i1 = i1 + 1) for (i2 = 0; i2 < 12; i2 = i2 + 1) hreset(i1, i2 % 6, i2 > 5 ? 2 : 0); $display("  %0d writes waited", waited);
    $display("BANK: %s, %0d cases, %0d wrong", hurt ? "FAIL" : "PASS", cases, hurt); $finish;
  end
`endif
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
