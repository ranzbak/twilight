`timescale 1ps / 1ps
// C03 (critic): random accesses of the CPU through the real ap040_ram_seq, its resets and hard resets at any clock, the other masters beside it; every byte that was answered must be there.  reset_rand.sh
module reset_rand_tb;
localparam integer HALF = 4408;
reg clk = 1; always #HALF clk = !clk;
reg rst = 0, cpu_n = 0;
wire [12:0] sa; wire [3:0] scs; wire [1:0] sba, sdqm; wire swe, sras, scas, rdy; wire [15:0] sdq;
reg pin_clk = 0; always @(clk) pin_clk <= #6999 clk;
wire [12:0] pa; wire [1:0] pba, pdqm; wire pcs, pras, pcas, pwe;
assign #200 pa = sa; assign #200 pba = sba; assign #200 pdqm = sdqm; assign #200 {pcs, pras, pcas, pwe} = {scs[0], sras, scas, swe};
wire oe = !a.sdata_oe_n[0]; reg oe_d = 0; always @(oe) oe_d <= #200 oe;
reg [15:0] out_d; always @(a.sdata_out) out_d <= #200 a.sdata_out;
wire [15:0] dq = oe_d ? out_d : 16'bz; reg [15:0] in_d = 16'bz; always @(dq) in_d <= #493 dq;
assign sdq = oe ? 16'bz : in_d;
sdr16mx16 chip (.Dq(dq), .Addr(pa), .Ba(pba), .Clk(pin_clk), .Cke(1'b1), .Cs_n(pcs), .Ras_n(pras), .Cas_n(pcas), .We_n(pwe), .LDQM(pdqm[0]), .UDQM(pdqm[1]));
reg [4:0] c16 = 0; wire clk7_en = c16[3:0] < 4; always @(posedge clk) c16 <= #1000 c16 + 1;
integer seed = 1, N = 2000; function integer rnd(input integer m); rnd = $unsigned($random(seed)) % m; endfunction
// CPU side
reg req = 0, we = 0, ir = 0, gall = 1; reg [1:0] size = 0; reg [25:0] addr = 0; reg [31:0] wd = 0; wire ack, hit; wire [31:0] rd;
wire u_req, u_we, u_ir, u_ack; wire [25:1] u_wadr; wire [3:0] u_bs; wire [31:0] u_wdat, u_rdat;
wire gate = gall || a.sdram_state[1:0] == 2;
ap040_ram_seq q (.clk(clk), .reset(cpu_n), .req(req), .we(we), .ir(ir), .size(size), .addr(addr), .wdata(wd), .gate(gate), .hit(hit), .u_req(u_req), .u_we(u_we), .u_ir(u_ir), .u_wadr(u_wadr), .u_bs(u_bs), .u_wdat(u_wdat), .u_rdat(u_rdat), .u_ack(u_ack),
  .line(1'b0), .blk(4'd0), .take(1'b0), .l_ack(1'b0), .l_rdat(128'd0), .lw(1'b0), .ack(ack), .rdata(rd));
// others
reg chip_on = 0, chip_dma = 1, chip_rw = 1; reg [23:1] chipAddr = 23'h1000; reg rtgce = 0; reg [25:0] rtgA = 26'h1F00000; wire rtgfill; reg rtg_on = 0; reg hostce = 0, hostwe = 0, host_on = 0; wire hostena; reg [23:2] hostA = 0; reg [31:0] hostD = 0; reg audce = 0, aud_on = 0; wire audfill; integer fn = 0;
reg clr = 0, ci = 0, cen = 1, push = 0; 
sdram_ctrl #(.WCOMB(`WC), .BLIT(0), .WAYS(`WY)) a (.sysclk(clk), .clk7_en(clk7_en), .reset_in(rst), .cache_rst(cpu_n), .cache_inhibit(ci), .cacheline_clr(1'b0), .cpu_cache_ctrl({clr, 2'b00, cen}), .reset_out(rdy),
  .sdaddr(sa), .sd_cs(scs), .ba(sba), .sd_we(swe), .sd_ras(sras), .sd_cas(scas), .dqm(sdqm), .sdata(sdq), .hostWR(hostD), .hostAddr(hostA), .hostce(hostce), .hostwe(hostwe), .hostbytesel(4'hF), .hostena(hostena),
  .chipAddr(chipAddr), .chipL(1'b0), .chipU(1'b0), .chipL2(1'b0), .chipU2(1'b0), .chipRW(chip_rw || chip_dma), .chip_dma(chip_dma), .chipWR(16'hC0C0), .chipWR2(16'hC1C1),
  .rtgAddr(rtgA), .rtgce(rtgce), .rtgfill(rtgfill), .audAddr(24'h012340), .audce(audce), .audfill(audfill),
  .cpu_req(u_req), .cpu_we(u_we), .cpu_ir(u_ir), .cpu_wadr(u_wadr), .cpu_bs(u_bs), .cpu_wdat(u_wdat), .cpu_rdat(u_rdat), .cpu_ack(u_ack), .cpu_hit(hit),
  .bl_rd_req(1'b0), .bl_wr_req(1'b0), .bl_fence(1'b0), .bl_rd_adr(22'd0), .bl_wr_adr(22'd0), .bl_wr_dat(128'd0), .bl_wr_dqm(16'd0), .wr_push(push));
integer hwr = 0;
always @(posedge clk) begin
  if (c16[3:0] == 12) begin chip_dma <= #1000 !(chip_on && c16[4] && rnd(4) != 0); chip_rw <= #1000 rnd(2); chipAddr <= #1000 {5'd0, 9'(rnd(512)), 9'h1E0}; end
  if (rtg_on && !rtgce && rnd(20) == 0) begin rtgce <= #1000 1; rtgA <= #1000 {1'b0, 2'(1 + rnd(3)), 13'(rnd(64)), 10'h300}; end if (rtgfill) begin fn <= fn + 1; if (fn % 8 == 0) rtgce <= #1000 0; end
  if (host_on && !hostce && !hostena && rnd(30) == 0) begin hostce <= #1000 1; hostwe <= #1000 rnd(2); hostA <= #1000 22'h0FF00 + rnd(64); hostD <= #1000 $random; end if (hostena) hostce <= #1000 0;
  if (aud_on && !audce && !audfill && rnd(50) == 0) audce <= #1000 1; if (audfill) audce <= #1000 0;
  push <= #1000 rnd(40) == 0;
end
// reference: for every byte of the pool the values it may have
localparam P = 64; // lines
reg [7:0] v0 [0:P*16-1], v1 [0:P*16-1]; reg two [0:P*16-1];
function [25:0] la(input integer l); la = {1'b0, 2'(l % 4), 9'(l / 16), 4'd5, 2'd0, 2'(l / 4), 2'd0, 4'd0}; endfunction    // bank; four indices, and rows that differ: tag conflicts
function [7:0] mem(input [25:0] x); reg [15:0] w; begin w = chip.get({x[24:23], x[22:10], x[9:1]}); mem = x[0] ? w[7:0] : w[15:8]; end endfunction
integer i, j, l, o, n, sz, k, errs = 0, nrst = 0, nhard = 0, winfl = 0, waited = 0, rds = 0, wrs = 0, first = 0, t, hot; reg [7:0] b; reg killed = 0;
integer rstmode = 0, rt = 0; event kill;
// the reset process: at a random clock
integer due = 400, len; reg hardnow;
initial begin wait (rdy); if ($test$plusargs("noreset")) wait (0); forever begin repeat (due) @(posedge clk); #1000;
    hardnow = rnd(6) == 0; nrst = nrst + 1; if (a.writebuffer_req && !a.writebuffer_hold) waited = waited + 1; cpu_n = 0; killed = 1; clr = 0;
    if (hardnow) begin nhard = nhard + 1; repeat (rnd(8)) @(posedge clk); #1000 rst = 0; hotall; repeat (1 + rnd(30)) @(posedge clk); #1000 rst = 1; @(posedge clk); @(posedge clk); wait (rdy); repeat (4) @(posedge clk); end
    else begin len = rnd(3) == 0 ? 1 + rnd(3) : rnd(2) ? 1 + rnd(40) : 200 + rnd(400); repeat (len) @(posedge clk);
      if (rnd(4) == 0) begin #1000 cpu_n = 1; repeat (1 + rnd(4)) @(posedge clk); #1000 cpu_n = 0; repeat (1 + rnd(4)) @(posedge clk); end end
    #1000 cpu_n = 1; killed = 0; due = rnd(3) == 0 ? 260 + rnd(60) : 260 + rnd(3000); -> kill; end end
// a hard reset: the last writes may be there or not (two units of the sequencer, a line with write combining): all written since the last time the controller was empty
reg [9:0] rec [0:63]; integer rn = 0; reg [7:0] old [0:63];
task hotall; integer z; begin for (z = 0; z < rn; z = z + 1) if (old[z] === 8'hxx) v0[rec[z]] = 8'hxx; else if (!two[rec[z]]) begin two[rec[z]] = 1; v1[rec[z]] = old[z]; end else if (v1[rec[z]] !== old[z]) begin v0[rec[z]] = 8'hxx; end rn = 0; end endtask
wire quiet = !a.writebuffer_req && !a.writebuffer_hold && !a.wc_open && !a.dr_pend && !a.dr_issue; integer qn = 0; always @(posedge clk) begin qn <= quiet ? qn + 1 : 0; if (qn > 16) rn = 0; end
integer hard0;
initial begin
  if ($value$plusargs("n=%d", N)); if ($value$plusargs("seed=%d", seed)); $display("WC %0d WAYS %0d seed %0d", `WC, `WY, seed);
  #(HALF * 80) rst = 1; wait (rdy); cpu_n = 1; for (i = 0; i < P * 16; i = i + 1) begin v0[i] = mem(la(i / 16) | i % 16); two[i] = 0; end
  hot = 0;
  for (n = 0; n < N && errs < 10; n = n + 1) begin
    if (n % 64 == 0) begin chip_on = rnd(2); rtg_on = rnd(2); host_on = rnd(2); aud_on = rnd(2); gall = rnd(2); cen = $test$plusargs("nocen") || rnd(4) != 0; end
    while (!cpu_n) @(posedge clk);
    l = rnd(3) ? hot : rnd(P); if (rnd(8) == 0) hot = rnd(P); o = rnd(16); sz = rnd(3); k = 1 << sz; if (sz == 2 && o > 12 || sz == 1 && o > 14) o = 0;
    @(posedge clk); if (!$test$plusargs("noclr") && rnd(50) == 0 && !req) begin if (`WY) repeat (rnd(16)) @(posedge clk); clr <= #1000 1; repeat (3) @(posedge clk); clr <= #1000 0; end
    if (cpu_n) begin
      ci <= #1000 $test$plusargs("noci") ? 0 : rnd(4) == 0; we <= #1000 rnd(2); ir <= #1000 rnd(4) == 0; size <= #1000 sz; addr <= #1000 la(l) | o; wd <= #1000 $random; req <= #1000 1; hard0 = nrst; t = 0; #2000;
      @(posedge clk); while (!ack && nrst == hard0 && t < 4000) begin @(posedge clk); t = t + 1; end
      if (t >= 4000) begin errs = errs + 100; $display("STUCK n %0d: %s %h, state %0d, req %b hold %b s1 %0d s2 %0d", n, we ? "write" : "read", addr, a.cpu_cache.cpu_sm_state, a.writebuffer_req, a.writebuffer_hold, a.slot1_type, a.slot2_type); end
      if (nrst != hard0) begin  // the reset came first: nobody was told; a write is there, or part of it, or not
        req <= #1000 0; if (we) begin winfl = winfl + 1; for (j = 0; j < k; j = j + 1) begin i = l * 16 + o + j; b = wd >> (8 * (k - 1 - j)); if (two[i]) v0[i] = 8'hxx; else if (v0[i] !== b) begin two[i] = 1; v1[i] = b; end end end
      end else if (we) begin wrs = wrs + 1; for (j = 0; j < k; j = j + 1) begin i = l * 16 + o + j; rec[rn % 64] = i; old[rn % 64] = two[i] ? 8'hxx : v0[i]; if (rn < 63) rn = rn + 1; v0[i] = wd >> (8 * (k - 1 - j)); two[i] = 0; end req <= #1000 0; end
      else begin rds = rds + 1; for (j = 0; j < k; j = j + 1) begin i = l * 16 + o + j; b = rd >> (8 * (k - 1 - j)); if (v0[i] === 8'hxx) begin v0[i] = b; two[i] = 0; end
          else if (b !== v0[i] && !(two[i] && b === v1[i])) begin errs = errs + 1; $display("WRONG n %0d t %0t: read %h at line %0d+%0d, not %h%s (%0d resets)", n, $time, b, l, o + j, v0[i], two[i] ? " or another" : "", nrst); end
          else if (two[i]) begin v0[i] = b; two[i] = 0; end end
        req <= #1000 0; end
      @(posedge clk); while (ack) @(posedge clk); repeat (rnd(4) ? rnd(3) : rnd(40)) @(posedge clk);
    end
  end
  while (!cpu_n) @(posedge clk); repeat (200) @(posedge clk); if (cpu_n) for (i = 0; i < P * 16; i = i + 1) begin b = mem(la(i / 16) | i % 16); if (v0[i] !== 8'hxx && b !== v0[i] && !(two[i] && b === v1[i])) begin errs = errs + 1; if (errs < 20) $display("WRONG in memory: %h at line %0d+%0d, not %h", b, i / 16, i % 16, v0[i]); end end
  $display("CRIT %s WC %0d WAYS %0d seed %0d: %0d reads %0d writes, %0d resets (%0d hard), %0d with a write waiting, %0d writes cut off, %0d forbidden commands", errs || chip.bad ? "FAIL" : "PASS", `WC, `WY, seed, rds, wrs, nrst, nhard, waited, winfl, chip.bad); $finish;
end
endmodule
