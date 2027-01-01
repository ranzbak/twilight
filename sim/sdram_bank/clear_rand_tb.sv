`timescale 1ps / 1ps
// C05 (critic): clears of the cache's tables (CINV, CPUSH) at any clock beside the blitter's line writes, the chipset's writes, the CPU's accesses and its resets.
// When all is quiet the CPU must read on both sides what is in the SDRAM.  clear_rand.sh
module clear_rand_tb;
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
integer seed = 1, N = 200; function integer rnd(input integer m); rnd = $unsigned($random(seed)) % m; endfunction
reg req = 0, we = 0, ir = 0; reg [1:0] size = 2; reg [25:0] addr = 0; reg [31:0] wd = 0; wire ack, hit; wire [31:0] rd;
wire u_req, u_we, u_ir, u_ack; wire [25:1] u_wadr; wire [3:0] u_bs; wire [31:0] u_wdat, u_rdat;
ap040_ram_seq q (.clk(clk), .reset(cpu_n), .req(req), .we(we), .ir(ir), .size(size), .addr(addr), .wdata(wd), .gate(1'b1), .hit(hit), .u_req(u_req), .u_we(u_we), .u_ir(u_ir), .u_wadr(u_wadr), .u_bs(u_bs), .u_wdat(u_wdat), .u_rdat(u_rdat), .u_ack(u_ack),
  .line(1'b0), .blk(4'd0), .take(1'b0), .l_ack(1'b0), .l_rdat(128'd0), .lw(1'b0), .ack(ack), .rdata(rd));
reg chip_dma = 1, chip_rw = 1; reg [23:1] chipAddr = 23'h1000; reg [31:0] chipD = 0; reg rtgce = 0; reg [25:0] rtgA = 26'h1F00000; wire rtgfill; integer fn = 0; reg rtg_on = 0;
reg clr = 0, bl_req = 0, fence = 0; reg [25:4] bl_adr = 0; reg [127:0] bl_d = 0; reg [15:0] bl_m = 0; wire bl_ack, bl_idle;
sdram_ctrl #(.WCOMB(`WC), .BLIT(`WC), .WAYS(1)) a (.sysclk(clk), .clk7_en(clk7_en), .reset_in(rst), .cache_rst(cpu_n), .cache_inhibit(1'b0), .cacheline_clr(1'b0), .cpu_cache_ctrl({clr, 3'b001}), .reset_out(rdy),
  .sdaddr(sa), .sd_cs(scs), .ba(sba), .sd_we(swe), .sd_ras(sras), .sd_cas(scas), .dqm(sdqm), .sdata(sdq), .hostWR(32'd0), .hostAddr(22'd0), .hostce(1'b0), .hostwe(1'b0), .hostbytesel(4'hF), .hostena(),
  .chipAddr(chipAddr), .chipL(1'b0), .chipU(1'b0), .chipL2(1'b0), .chipU2(1'b0), .chipRW(chip_rw || chip_dma), .chip_dma(chip_dma), .chipWR(chipD[31:16]), .chipWR2(chipD[15:0]),
  .rtgAddr(rtgA), .rtgce(rtgce), .rtgfill(rtgfill), .audAddr(24'd0), .audce(1'b0), .audfill(),
  .cpu_req(u_req), .cpu_we(u_we), .cpu_ir(u_ir), .cpu_wadr(u_wadr), .cpu_bs(u_bs), .cpu_wdat(u_wdat), .cpu_rdat(u_rdat), .cpu_ack(u_ack), .cpu_hit(hit),
  .bl_rd_req(1'b0), .bl_wr_req(bl_req), .bl_fence(fence), .bl_rd_adr(22'd0), .bl_wr_adr(bl_adr), .bl_wr_dat(bl_d), .bl_wr_dqm(bl_m), .bl_wr_ack(bl_ack), .bl_wr_idle(bl_idle), .wr_push(1'b0));
// the trial: row r of the tables; C = the chipset's line (bank 0), L = the blitter's two lines, W = the CPU's own, X = elsewhere
reg [7:0] r; reg [11:0] tg; wire [25:4] C = {3'd0, tg[10:0], r}, L = {1'b0, 2'(1 + tg[1:0] % 3), tg[10:0], r}, W = {1'b0, tg[3:2], !tg[10], tg[9:0], r}, X = {3'd1, 3'd5, 8'd7, ~r};
function [31:0] mem(input [25:0] x); reg [23:0] w; begin w = {x[24:23], x[22:10], x[9:1]}; mem = {chip.get(w), chip.get(w + 1)}; end endfunction
integer n, i, j, errs = 0, stuck = 0, orphan = 0, late = 0, tcl = 0, tbl = 0, tch = 0, tcpu = 0, tr = 0, in_cl = 0, sn_cl = 0, chleft = 0; reg busy = 0;
reg [31:0] ref_ [0:3]; reg known [0:3];
// what must never be: a read of the SDRAM that nobody asked for, an entry of the tables written while they are cleared
always @(posedge clk) if (cpu_n && rst) begin
  if (a.cpu_cache.cpu_sm_state == 9 && !u_req) begin orphan = orphan + 1; if (orphan < 4) $display("ORPHAN n %0d t %0t", n, $time); end
  if ((a.cpu_cache.cpu_sm_itag_we || a.cpu_cache.cpu_sm_dtag_we) && a.cpu_cache.sdr_sm_state < 2) begin late = late + 1; if (late < 4) $display("TAG n %0d t %0t: an entry is written during the clear", n, $time); end
  if (a.snp_act && !a.cpu_cache.cache_init_done) in_cl = in_cl + 1; if (a.snoop_act && !a.cpu_cache.cache_init_done) sn_cl = sn_cl + 1; end
// a CPU read whose line comes in from the SDRAM between the blitter's write of that line and the end of its snoop: stays old in the ways with or without a clear, older than C05; counted apart
reg race = 0; integer old = 0; wire fl = a.cpu_cache.cpu_sm_state == 6 || a.cpu_cache.cpu_sm_state > 7; reg [25:4] fa = 0;
always @(posedge clk) begin if (fl && u_req) fa <= u_wadr[25:4]; if (fl && !bl_idle && (u_req ? u_wadr[25:4] : fa) == a.dr_adr) race <= 1; end
always @(posedge clk) begin
  if (a.sdram_state == 12) begin if (chleft > 0 && rnd(3) != 0) begin chip_dma <= #1000 0; chip_rw <= #1000 rnd(6) == 0; chipAddr <= #1000 {C[22:4], 3'(rnd(4) * 2)} - 23'h0; chipD <= #1000 $random; chleft = chleft - 1; tch = tch + 1; end else chip_dma <= #1000 1; end
  if (rtg_on && !rtgce && rnd(20) == 0) begin rtgce <= #1000 1; rtgA <= #1000 {1'b0, 2'(1 + rnd(3)), 13'(rnd(64)), 10'h300}; end if (rtgfill) begin fn <= fn + 1; if (fn % 8 == 0) rtgce <= #1000 0; end
end
task acc(input w, input ii, input [25:0] x, input [31:0] d, output reg [31:0] v, output reg ok); integer t; begin
  while (!cpu_n) @(posedge clk); we <= #1000 w; ir <= #1000 ii; addr <= #1000 x; wd <= #1000 d; req <= #1000 1; t = 0; ok = 1; #2000;
  @(posedge clk); while (!ack && cpu_n && t < 4000) begin @(posedge clk); t = t + 1; end
  if (t >= 4000) begin stuck = stuck + 1; $display("STUCK n %0d: %s %h, state %0d, sdr %0d, init %b, clr %b", n, w ? "write" : "read", x, a.cpu_cache.cpu_sm_state, a.cpu_cache.sdr_sm_state, a.cpu_cache.cache_init_done, a.cpu_cache.cc_clr); $finish; end
  if (!ack) ok = 0; v = rd; req <= #1000 0; tcpu = tcpu + 1; @(posedge clk); while (ack) @(posedge clk); end endtask
task look(input [25:4] line, input integer who); reg [31:0] v; reg ok; integer k, s; begin s = rnd(2);
  for (k = 0; k < 8; k = k + 1) begin acc(0, s ^ k[2], {line, 2'(k), 2'd0}, 0, v, ok); if (ok && v !== mem({line, 2'(k), 2'd0})) begin if (who && race) old = old + 1; else errs = errs + 1;
    if (errs < 12 && !(who && race)) $display("OLD n %0d t %0t: %s line %h+%0d, side %s reads %h, in memory %h", n, $time, who ? "blitter's" : "chipset's", line, k[1:0] * 4, s ^ k[2] ? "I" : "D", v, mem({line, 2'(k), 2'd0})); end
    if (k == 3) acc(0, 0, {X, 4'd0}, 0, v, ok); end end endtask
integer ncl, nbl, nrs, k, x; reg [31:0] v, d; reg ok; reg cold;
initial begin if ($value$plusargs("n=%d", N)); if ($value$plusargs("seed=%d", seed));
  #(HALF * 80) rst = 1; wait (rdy); repeat (64) @(posedge clk); cpu_n = 1; repeat (300) @(posedge clk);
  for (n = 0; n < N && errs < 40; n = n + 1) begin
    race = 0; r = rnd(3) == 0 ? rnd(256) : rnd(2) ? rnd(6) : 250 + rnd(6); tg = rnd(4096); #1; rtg_on = rnd(4) == 0; for (i = 0; i < 4; i = i + 1) known[i] = 0;
    // both lines in the ways, on one side or both
    for (i = 0; i < 2; i = i + 1) begin x = 1 + rnd(3); for (j = 0; j < 2; j = j + 1) if (x[j]) begin acc(0, j, {i ? L : C, 4'd4}, 0, v, ok); repeat (30) @(posedge clk); end end
    acc(0, 0, {X, 4'd0}, 0, v, ok); repeat (rnd(40)) @(posedge clk);
    ncl = $test$plusargs("noclr") ? 0 : 1 + rnd(3); nbl = `WC ? rnd(5) : 0; nrs = $test$plusargs("reset") && rnd(4) == 0; busy = 1;
    fork
      for (i = 0; i < ncl; i = i + 1) begin repeat (rnd(4) ? rnd(60) : 200 + rnd(120)) @(posedge clk); clr <= #1000 1; repeat (1 + rnd(4)) @(posedge clk); clr <= #1000 0; tcl = tcl + 1; end
      begin repeat (rnd(330)) @(posedge clk); chleft = rnd(4); end
      begin repeat (rnd(330)) @(posedge clk); for (j = 0; j < nbl; j = j + 1) begin repeat (rnd(2) ? 0 : rnd(90)) @(posedge clk);
          bl_adr <= #1000 rnd(4) ? L : L ^ 22'h100; bl_d <= #1000 {$random, $random, $random, $random}; bl_m <= #1000 rnd(2) ? 0 : $random; fence <= #1000 j == 0; bl_req <= #1000 1; @(posedge clk); while (!bl_ack) @(posedge clk); bl_req <= #1000 0; fence <= #1000 0; tbl = tbl + 1; @(posedge clk); end end
      if (nrs) begin repeat (rnd(330)) @(posedge clk); #1000 cpu_n = 0; repeat (rnd(2) ? 1 + rnd(3) : 1 + rnd(299)) @(posedge clk); #1000 cpu_n = 1; tr = tr + 1; end
      begin k = rnd(6); while (k > 0) begin k = k - 1; repeat (rnd(2) ? 0 : rnd(50)) @(posedge clk); x = rnd(8); ok = 1; d = $random;
          if (x < 2) begin acc(1, 0, {W, 2'(x), 2'd0}, d, v, ok); ref_[x] = d; known[x] = ok; end
          else if (x == 2) begin acc(0, rnd(2), {W, 2'd1, 2'd0}, 0, v, ok); if (ok && known[1] && v !== ref_[1]) begin errs = errs + 1; $display("LOST n %0d t %0t: a write of the CPU, %h is read, not %h", n, $time, v, ref_[1]); end end
          else if (!$test$plusargs("nofill")) acc(0, rnd(2), {x < 5 ? L : x < 7 ? C : X, 2'(rnd(4)), 2'd0}, 0, v, ok); end end
    join
    cold = rnd(2); // (the blitter's line at once when it is idle, in the clear perhaps; the chipset's after another line: the line buffer does not follow the chipset)
    while (chleft > 0 || !chip_dma || !bl_idle) @(posedge clk); repeat (cold ? 400 : 34) @(posedge clk);
    while (!bl_idle) @(posedge clk);
    if (rnd(2)) look(L, 1); acc(0, 0, {X, 4'd0}, 0, v, ok); look(C, 0); look(L, 1);
    repeat (80) @(posedge clk); for (i = 0; i < 2; i = i + 1) if (known[i] && mem({W, 2'(i), 2'd0}) !== ref_[i]) begin errs = errs + 1; if (errs < 20) $display("LOST n %0d: a write of the CPU is not in memory, %h not %h", n, mem({W, 2'(i), 2'd0}), ref_[i]); end
  end
  $display("CLEAR %s WC %0d %0d trials, %0d wrong (and %0d of the older race), %0d orphans, %0d late entries; %0d clears, %0d blitter lines, %0d chipset, %0d CPU accesses, %0d resets; during a clear %0d beats of the blitter, %0d of the chipset; %0d forbidden commands",
    errs || orphan || late || chip.bad ? "FAIL" : "PASS", `WC, n, errs, old, orphan, late, tcl, tbl, tch, tcpu, tr, in_cl, sn_cl, chip.bad); $finish;
end
endmodule
