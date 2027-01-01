`timescale 1ps / 1ps
// S08: a picture in chip RAM (eaga_fetch CHIP = 1, natty_mem PIC = 1) takes nothing from anybody (chip_port.sh).  Two sdram_ctrl as on the board with the
// same chipset, CPU, OSD CPU, CD audio and Natty in the same clocks; A has a picture that asks without an end beside them, B has none.  In every clock both must
// do and answer the same for chipset, refresh, CPU and OSD CPU: a slot that A has more is the picture's or a sound's.  Of the picture's lines at most one may
// go before a line of a sound that waits.  The picture's words must be the memory's, in order, over rows, picture starts in the middle of a
// burst and, with +chip8m=1, both banks; A has the vendor's SDRAM, B sees the same data.
module chip_tb;
localparam integer HALF = 4408;
reg clk = 1; always #HALF clk = !clk;
integer seed = 1, us = 800, chipload = 50, cpuload = 3, gap = 600, late = 0; reg rst = 0, hi = 0, any = 0;
integer hph = -1, hb_n = 0, hwa = 0, hwb = 0; always @(posedge clk) begin if (host_b && host[1]) hb_n <= hb_n + 1; if (host[0]) hwa <= hwa + 1; if (host[1]) hwb <= hwb + 1; end
initial begin
  if ($value$plusargs("hostph=%d", hph)); if ($value$plusargs("seed=%d", seed)); if ($value$plusargs("us=%d", us)); if ($value$plusargs("chip=%d", chipload)); if ($value$plusargs("cpu=%d", cpuload));
  if ($value$plusargs("gap=%d", gap)); if ($value$plusargs("chip8m=%d", hi)); any = $test$plusargs("hostany");
end
function integer pc(input integer p); pc = ($unsigned($random(seed)) % 100) < p; endfunction
function integer upto(input integer p); upto = $unsigned($random(seed)) % p; endfunction
integer fails = 0;
`define BAD(x) begin fails = fails + 1; if (fails < 8) begin $write("FAIL at %0t: ", $time); $display x; end end

// ---- the SDRAM and its board delays, for A (sim/natty/port_tb.sv)
wire [12:0] sa; wire [3:0] scs; wire [1:0] sba, sdqm; wire swe, sras, scas, sd_ready; wire [15:0] sdq;
reg pin_clk = 0; always @(clk) pin_clk <= #6999 clk;
wire [12:0] pa; wire [1:0] pba, pdqm; wire pcs, pras, pcas, pwe;
assign #200 pa = sa; assign #200 pba = sba; assign #200 pdqm = sdqm; assign #200 {pcs, pras, pcas, pwe} = {scs[0], sras, scas, swe};
wire oe = !a.sdata_oe_n[0]; reg oe_d = 0; always @(oe) oe_d <= #200 oe;
reg [15:0] out_d; always @(a.sdata_out) out_d <= #200 a.sdata_out;
wire [15:0] dq = oe_d ? out_d : 16'bz; reg [15:0] in_d = 16'bz; always @(dq) in_d <= #493 dq;
assign sdq = oe ? 16'bz : in_d;
wire [15:0] sdq_b; assign sdq_b = b.sdata_oe_n[0] ? in_d : 16'bz;
sdr16mx16 chip (.Dq(dq), .Addr(pa), .Ba(pba), .Clk(pin_clk), .Cke(1'b1), .Cs_n(pcs), .Ras_n(pras), .Cas_n(pcas), .We_n(pwe), .LDQM(pdqm[0]), .UDQM(pdqm[1]));
initial begin force chip.Debug = 1'b0; a.writebuffer_hold = 0; b.writebuffer_hold = 0; end

// ---- chipset (also writes), CPU (reads Kickstart and Zorro II RAM, or with 8 MB the SDRAM's Zorro III board, and writes the latter), OSD CPU
// (No writes of the CPU to bank 0 after some to another one: with WCOMB = 0 the controller's wb_slot2ok is about the write before for one clock, and slot 2 then
// opens the bank that slot 1 has.  Found here on 2027-01-01, without a picture too; not S08's, and sdram_ctrl.v is left as it is.)
reg [4:0] c16 = 0; wire clk7_en = c16[3:0] < 4; reg chip_dma = 1, chip_rw = 1; reg [23:1] chipAddr = 0; reg [15:0] chipWR = 0;
reg cpu_req = 0, cpu_wb = 0; wire cpu_we = cpu_wb && |cpu_adr[24:23]; reg [25:1] cpu_adr = 0; wire cpu_ack; reg [1:0] host = 0; reg [21:0] hostAddr = 0; wire hostena, host_b;
integer cpu_n = 0, host_n = 0, chip_n = 0, pic_n = 0, snd_n = 0;
always @(posedge clk) begin
  c16 <= #1000 c16 + 1;
  if (c16[3:0] == 12) begin chip_dma <= #1000 !(rst && pc(chipload)); chip_rw <= #1000 pc(70); chipWR <= #1000 $random(seed);
    chipAddr <= #1000 'h60000 | ($random(seed) & (hi ? 'h79FFFF : 'h9FFFF)); end
  if (cpu_req) begin if (cpu_ack) begin cpu_req <= #1000 0; cpu_n <= cpu_n + 1; cpu_wb <= #1000 pc(30);
      cpu_adr <= #1000 !cpu_wb && pc(70) ? 25'h3C0000 | ($random(seed) & 'h3FFFF) : (hi ? 25'hA00000 : 25'h600000) | ($random(seed) & 'hFFFFF); end end
  else if (rst && pc(cpuload)) cpu_req <= #1000 1;
  // the OSD CPU asks at any time (+hostany, without the CPU), or not in the clock before slot 1 is given away: what asks just then finds it taken
  if (hostena) begin host[0] <= #1000 0; if (host[0]) host_n <= host_n + 1; end if (host_b) host[1] <= #1000 0;
  if (host == 0 && rst && (hph >= 0 ? a.sdram_state == hph : any ? pc(2) : a.sdram_state == a.ph5 && pc(2))) begin host <= #1000 2'b11; hostAddr <= #1000 $random(seed); late = 0; end
end

// ---- the two sounds: the same requests for A and B in the same clock, the next when both are answered
reg [1:0] cdr = 0, ntr = 0; reg [22:4] cda = 0; reg [31:4] nta = 0; integer cdg = 50, ntg = 90;
wire [1:0] cdf, nte, ntw; wire [15:0] a_d, b_d, a_fd, b_fd; reg [2:0] cdk [0:1]; integer w, t = 0, ct = 0, nt = 0, lag = 0, before_c = 0, before_n = 0, most = 0; reg [1:0] c_first, n_first;
integer cl [0:1], nl [0:1];
initial begin cdk[0] = 0; cdk[1] = 0; end

// ---- the picture: rows one after the other, a start of a new one now and then, a reader that is always ready
reg pic_n_rst = 0, pic_show = 0; reg [27:0] ra = 0; reg [12:0] rb = 64; reg rv = 0; wire rn; reg [6:0] seen = 0; reg freed = 0; wire [6:0] wline; wire f_we; wire [8:0] f_wa; wire [35:0] f_wd;
wire c_req, c_fill; wire [23:4] c_addr; reg [23:4] exp [0:255]; reg [1:0] exq [0:255]; reg [7:0] ew = 0, er = 0; integer starts = 0, rows = 0, k, n16; reg [15:0] w0, w1; reg [24:1] ea;
integer stop = 0; reg [3:0] efirst [0:255];
function [24:1] place(input [23:4] l); place = {1'b0, (l[23] ^ (l[22] | l[21])) && hi, l[22:4], 3'd0}; endfunction
function [15:0] mem(input [24:1] x); mem = x[23] ? chip.Bank1[x[22:1]] : chip.Bank0[x[22:1]]; endfunction
always @(posedge clk) begin
  freed <= #1000 0; if (wline != seen && pic_n_rst) begin seen <= #1000 seen + 1; freed <= #1000 1; end
  if (rn && rv) begin       // taken in this clock: its lines
    n16 = (ra[3:0] + rb + 15) / 16; for (k = 0; k < n16; k = k + 1) begin exp[ew] = ra[23:4] + k; exq[ew] = {k == n16 - 1, k == 0}; efirst[ew] = ra[3:0]; ew = ew + 1; end
    rows = rows + 1; rv <= #1000 0;
  end else if (!rv && pic_n_rst && 8'(ew - er) < 120) begin rv <= #1000 1; rb <= #1000 1 + upto(pc(50) ? 1400 : 40);
    ra <= #1000 pc(30) ? 28'h1FFF00 + upto(512) : pc(50) ? upto(28'h200000) : hi ? upto(28'h7FF000) : upto(28'h1FF000); end      // (over the end of 2 MB too)
  if (stop > 0) begin stop = stop - 1; if (stop == 0) pic_n_rst <= #1000 1; end
  else if (!rst) stop = 40;
  else if (pc(1) && upto(15) == 0) begin pic_n_rst <= #1000 0; rv <= #1000 0; seen <= #1000 0; stop = 20 + upto(3); ew = 0; er = 0; starts = starts + 1; end
  if (f_we && pic_n_rst && stop == 0) begin
    ea = place(exp[er]) + {f_wa[1:0], 1'b0}; w0 = mem(ea); w1 = mem(ea + 1);
    if (er == ew) `BAD(("a word that nobody asked for"))
    else if (f_wd[31:0] !== {w0, w1}) `BAD(("the picture at %h: %h, expected %h %h", {exp[er], f_wa[1:0], 2'd0}, f_wd[31:0], w0, w1))
    if (f_wa[1:0] == 0 && exq[er][0] && {f_wd[35:32]} !== {efirst[er]}) `BAD(("the row's first byte: %h, expected %h", f_wd[35:32], efirst[er]))
    if (f_wa[1:0] == 3 && f_wd[32] !== exq[er][1]) `BAD(("the mark of a row's end is %b", f_wd[32]))
    if (f_wa[1:0] == 3) er = er + 1;
  end
end
eaga_fetch #(.CHIP(1)) pic (.clk(clk), .reset_n(pic_n_rst), .stream(1'b0), .fmt32(1'b0), .show(1'b1), .card(1'b1), .ln_addr(ra), .ln_bytes(rb), .ln_valid(rv), .ln_next(rn),
  .vreq(), .vaddr(), .vaccept(1'b0), .vvalid(1'b0), .vdata(128'd0), .mem_rst(1'b0), .aux_req(1'b0), .aux_addr(24'd0), .aux_accept(), .aux_valid(),
  .chip(1'b1), .c_req(c_req), .c_addr(c_addr), .c_fill(c_fill), .c_d(a_d),
  .we(f_we), .waddr(f_wa), .wd(f_wd), .wline(wline), .line_free(freed), .low());

// ---- A and B
wire [1:0] au_req, au_fill; wire [23:0] au_addr [0:1]; wire [15:0] chipRD_a, chipRD_b; wire [47:0] c48_a, c48_b; wire ack_b;
`define CTRL(n, i, sd, SA, SCS, SBA, SWE, SRAS, SCAS, SDQM, RDY, ACK, HE, CRD, C48, AD) \
sdram_ctrl #(.WCOMB(0), .BLIT(0), .WAYS(0)) n (.sysclk(clk), .clk7_en(clk7_en), .reset_in(rst), .cache_rst(rst), .cache_inhibit(1'b0), .cacheline_clr(1'b0), .cpu_cache_ctrl(4'b0011), .reset_out(RDY), \
  .sdaddr(SA), .sd_cs(SCS), .ba(SBA), .sd_we(SWE), .sd_ras(SRAS), .sd_cas(SCAS), .dqm(SDQM), .sdata(sd), .hostWR(32'd0), .hostAddr(hostAddr), .hostce(host[i]), .hostwe(1'b0), .hostbytesel(4'd0), .hostena(HE), \
  .chipAddr(chipAddr), .chipL(1'b0), .chipU(1'b0), .chipL2(1'b1), .chipU2(1'b1), .chipRW(chip_rw), .chip_dma(chip_dma), .chipWR(chipWR), .chipWR2(16'd0), .chipRD(CRD), .chip48(C48), \
  .rtgAddr(26'd0), .rtgce(1'b0), .rtgfill(), .rtgRd(), .audAddr(au_addr[i]), .audce(au_req[i]), .audfill(au_fill[i]), .audRd(AD), \
  .cpu_req(cpu_req), .cpu_we(cpu_we), .cpu_ir(1'b0), .cpu_wadr(cpu_adr), .cpu_bs(4'b1100), .cpu_wdat({2{cpu_adr[16:1]}}), .cpu_ack(ACK), \
  .bl_rd_req(1'b0), .bl_wr_req(1'b0), .bl_fence(1'b0), .bl_rd_adr(22'd0), .bl_wr_adr(22'd0), .bl_wr_dat(128'd0), .bl_wr_dqm(16'd0));
wire [12:0] sa_b; wire [3:0] scs_b; wire [1:0] sba_b, sdqm_b; wire swe_b, sras_b, scas_b;
`CTRL(a, 0, sdq,   sa,   scs,   sba,   swe,   sras,   scas,   sdqm,   sd_ready, cpu_ack, hostena, chipRD_a, c48_a, a_d)
`CTRL(b, 1, sdq_b, sa_b, scs_b, sba_b, swe_b, sras_b, scas_b, sdqm_b, ,         ack_b,   host_b,  chipRD_b, c48_b, b_d)
`define MEM(n, i, PR, PF, AD) \
natty_mem #(.DDR3(1), .SIZE_LOG2(27), .EXTRA(3), .PIC(1)) n (.clk(clk), .reset_n(rst), .chip8m(hi), .rd_req(ntr[i]), .rd_addr(nta), .f_we(ntw[i]), .f_idx(), .f_d(), .f_last(nte[i]), \
  .cd_req(cdr[i]), .cd_addr({cda, 4'd0}), .cd_fill(cdf[i]), .pic_req(PR), .pic_addr(c_addr), .pic_fill(PF), .aud_req(au_req[i]), .aud_addr(au_addr[i]), .aud_fill(au_fill[i]), .aud_d(AD), \
  .sd_req(), .sd_addr(), .sd_fill(1'b0), .sd_d(16'd0), .sd_base(8'h42), .sd_ena(1'b1), .x_req(), .x_addr(), .x_accept(1'b0), .x_valid(1'b0), .x_data(128'd0), .z3_base(32'd0), .z3_ena(4'd0), .card_ena(1'b1), \
  .hurry(1'b0), .snd_req(), .snd_ln(), .snd_ok(1'b0), .wr_took(2'd0), .wr_sent(2'd0), .wr_push());
`MEM(ma, 0, c_req, c_fill, a_d)
`MEM(mb, 1, 1'b0, , b_d)
initial begin #1 ma.n = 3'd0; mb.n = 3'd0; end

// ---- the comparison
function mine(input [3:0] ty); mine = ty == a.AUDIO || ty == a.IDLE || (any && ty == a.HOST); endfunction
reg [2:0] pn = 0; integer olate = 0;
always @(posedge clk) if (rst && sd_ready) begin
  t <= t + 1;
  if ((!mine(a.slot1_type) || !mine(b.slot1_type)) && (a.slot1_type !== b.slot1_type || (a.slot1_type != a.REFRESH && a.sdram_state > 2 && a.slot1_addr !== b.slot1_addr)))
    `BAD(("slot 1 is %0d with the picture, %0d without", a.slot1_type, b.slot1_type))
  if (a.slot2_type !== b.slot2_type) `BAD(("slot 2 is %0d with the picture, %0d without", a.slot2_type, b.slot2_type))
  if (cpu_ack !== ack_b || (hostena !== host_b && !any)) `BAD(("the CPU's answer %b with the picture, %b without; OSD CPU %b, %b", cpu_ack, ack_b, hostena, host_b))
  if (chipRD_a !== chipRD_b || c48_a !== c48_b) `BAD(("the chipset reads %h %h with the picture, %h %h without", chipRD_a, c48_a, chipRD_b, c48_b))
  if (a.sdram_state == a.ph2 && a.slot1_type == a.AUDIO && host[0]) begin late = late + 1; if (late > olate) olate = late; if (late > any) `BAD(("the OSD CPU waits for %0d rounds of the sound port", late)) end
  if (a.sdram_state == a.ph2) begin chip_n <= chip_n + (a.slot1_type == a.CHIP);
    if (!mine(a.slot1_type) || a.slot1_type == a.IDLE) ; else if (a.slot2_type != a.IDLE && a.slot2_bank == a.slot1_bank) `BAD(("a bank opened that slot 2 has")) end
  // the sounds
  if (c_fill) pn <= pn + 1;
  if (c_fill && pn == 7) begin pic_n <= pic_n + 1; before_c = before_c + cdr[0]; before_n = before_n + ma.chip; end        // (Natty's address goes through two registers first)
  if (before_c > most) most = before_c; if (before_n > most) most = before_n;
  if (before_c > 1 && cdr[0]) begin `BAD(("CD audio waits for a second line of the picture")) before_c = 0; end
  if (before_n > 1 && ntr[0]) begin `BAD(("Natty waits for a second line of the picture")) before_n = 0; end
  for (w = 0; w < 2; w = w + 1) begin
    if (cdf[w]) begin cdk[w] = cdk[w] + 1; if (cdk[w] == 0) begin cdr[w] <= #1000 0; cl[w] = t - ct; if (w == 0) snd_n = snd_n + 1; end end
    if (nte[w]) begin ntr[w] <= #1000 0; nl[w] = t - nt; if (w == 0) snd_n = snd_n + 1; end
  end
  if (cdf[0] && !(cdr[0])) `BAD(("a word for CD audio that it did not ask for"))
  if (cdf[0] && a_d !== mem({2'b00, cda, cdk[0] - 3'd1})) `BAD(("CD audio: %h", a_d))
  if (ntw[0] && a_d !== mem(place(nta[23:4]) + ma.f_idx)) `BAD(("Natty: %h", a_d))
  if (cdr == 0) begin if (cdg == 0) begin cdr <= #1000 2'b11; cda <= #1000 $random(seed); ct = t; before_c = 0; cdg = upto(gap); if (cl[0] - cl[1] > lag) lag = cl[0] - cl[1]; end else cdg = cdg - 1; end
  if (ntr == 0) begin if (ntg == 0) begin ntr <= #1000 2'b11; nta <= #1000 upto(hi ? 'h7FFFF : 'h1FFFF); nt = t; before_n = 0; ntg = upto(gap); if (nl[0] - nl[1] > lag) lag = nl[0] - nl[1]; end else ntg = ntg - 1; end
end
initial begin
  cl[0] = 0; cl[1] = 0; nl[0] = 0; nl[1] = 0;
  for (k = 0; k < 4194304; k = k + 1) begin chip.Bank0[k] = $random(seed); if (hi) chip.Bank1[k] = $random(seed); end
  #(HALF * 80) rst = 1; #(64'd1000000 * us);
  $display("picture: %0d lines, %0d rows, %0d starts; chipset %0d, CPU %0d, OSD CPU %0d accesses; %0d lines of sound, at most %0d of the picture before one, longest delay by it %0d clocks; OSD CPU: %0d",
    pic_n, rows, starts, chip_n, cpu_n, host_n, snd_n, most, lag, olate);
  if (pic_n < (chipload > 70 ? 40 : 200) || rows < 20 || starts < 20 || chip_n < (chipload ? 100 : 0) || cpu_n < (any ? 0 : 100) || olate != any || host_n < 5 || snd_n < 50 || most != 1) `BAD(("too little done"))
  $display("CRIT hostph %0d: %0d answers; clocks waited with the picture %0d, without %0d", hph, host_n, hwa, hwb);
  $display("TB: %s", fails == 0 ? "PASS" : "FAIL"); $finish;
end
endmodule
