`timescale 1ps / 1ps
// Natty's memory.  Natty and CD audio on the SDRAM's sound port, Natty's fast RAM on its rtg port and, by the real eaga_fetch beside a picture,
// in the DDR3 (a model): natty, natty_mem, CD audio's VideoStream, the real sdram_ctrl and the vendor's SDRAM.  Beside them the chipset in three slots of
// four (all of its own and half of the CPU's), the CPU asking all the time and the OSD CPU now and then.  The words that reach each of the two must be its
// own, in order, and none may come late.  +chip8m=1: 8 MB of Chip RAM, so the chipset is in bank 1 too, the CPU in bank 2 in its place, and Natty has
// channels over $400000 and $800000.  +cpu1 (with +chip=0): the CPU stays in bank 1, so that slot 2 has the bank that the sound port wants.  CD audio is switched off and on; +cdrate: clocks a word (a real CD: 1286).
// rtl/rtg/VideoStream.vhd, line by line (ghdl --synth makes 500 KB of it, too slow here)
module VideoStream (input clk, reset_n, enable, input [25:0] baseaddr, output [25:0] a, output req, input [15:0] d, input fill, rdreq, output reg [15:0] q);
  reg [15:0] samplebuf [0:511]; reg [8:0] outptr = 0; reg [25:4] address_high = 0; reg [2:0] address_low = 0; reg first_fill = 0;
  wire [8:0] inptr = {address_high[9:4], address_low};
  assign a = {address_high, address_low, 1'b0}, req = reset_n && enable && (first_fill || inptr[8:4] != outptr[8:4]);
  always @(posedge clk) begin
    if (!reset_n) begin address_high <= baseaddr[25:4]; address_low <= 0; first_fill <= 1; samplebuf[inptr] <= 0; end
    else if (fill) begin
      samplebuf[inptr] <= d; address_low <= address_low + 1; if (&address_low) address_high <= address_high + 1;
      if (inptr[8] != baseaddr[9]) first_fill <= 0;
    end
    if (rdreq) outptr <= outptr + 1;
    if (!reset_n) outptr <= baseaddr[9:1];
    q <= samplebuf[outptr];
  end
endmodule
module port_tb;
localparam integer HALF = 4408;
reg clk = 1; always #HALF clk = !clk;
integer seed = 1, cdrate = 100, us = 350, chipload = 75, cpuload = 100, per = 59; reg rst = 0, hi = 0, cpu1 = 0;
initial begin
  if ($value$plusargs("seed=%d", seed)); if ($value$plusargs("cdrate=%d", cdrate)); if ($value$plusargs("us=%d", us));
  if ($value$plusargs("chip=%d", chipload)); if ($value$plusargs("cpu=%d", cpuload)); if ($value$plusargs("per=%d", per)); if ($value$plusargs("chip8m=%d", hi)); cpu1 = $test$plusargs("cpu1");
end
function integer pc(input integer p); pc = ($unsigned($random(seed)) % 100) < p; endfunction

// ---- the SDRAM and its board delays (sim/ddr3_cpu/real_sdram.vh)
wire [12:0] sa; wire [3:0] scs; wire [1:0] sba, sdqm; wire swe, sras, scas, sd_ready; wire [15:0] sdq;
reg pin_clk = 0; always @(clk) pin_clk <= #6999 clk;
wire [12:0] pa; wire [1:0] pba, pdqm; wire pcs, pras, pcas, pwe;
assign #200 pa = sa; assign #200 pba = sba; assign #200 pdqm = sdqm; assign #200 {pcs, pras, pcas, pwe} = {scs[0], sras, scas, swe};
wire oe = !u_sdram.sdata_oe_n[0]; reg oe_d = 0; always @(oe) oe_d <= #200 oe;
reg [15:0] out_d; always @(u_sdram.sdata_out) out_d <= #200 u_sdram.sdata_out;
wire [15:0] dq = oe_d ? out_d : 16'bz; reg [15:0] in_d = 16'bz; always @(dq) in_d <= #493 dq;
assign sdq = oe ? 16'bz : in_d;
sdr16mx16 chip (.Dq(dq), .Addr(pa), .Ba(pba), .Clk(pin_clk), .Cke(1'b1), .Cs_n(pcs), .Ras_n(pras), .Cas_n(pcas), .We_n(pwe), .LDQM(pdqm[0]), .UDQM(pdqm[1]));

initial begin force chip.Debug = 1'b0; u_sdram.writebuffer_hold = 0; #1 mem.n = 3'd5; end       // (registers without a reset; n must come right by itself)

// ---- the other users: chipset (reads only), CPU (reads and writes at $100000 and in Zorro II RAM), OSD CPU
reg [4:0] c16 = 0; wire clk7_en = c16[3:0] < 4; reg chip_dma = 1; reg [23:1] chipAddr = 0;
reg cpu_req = 0, cpu_we = 0; reg [25:1] cpu_adr = 0; wire cpu_ack; reg host = 0; reg [21:0] hostAddr = 0; wire hostena;
integer cpu_n = 0, host_n = 0, chip_n = 0;
always @(posedge clk) begin
  c16 <= #1000 c16 + 1;
  if (c16[3:0] == 12) begin chip_dma <= #1000 !(rst && pc(chipload)); chipAddr <= #1000 $random(seed) & (hi ? 'h7FFFFF : 'hFFFFF); chip_n <= chip_n + !chip_dma; end
  if (cpu_req) begin if (cpu_ack) begin cpu_req <= #1000 0; cpu_n <= cpu_n + 1; cpu_we <= #1000 pc(30);
      cpu_adr <= #1000 pc(60) ? 25'h80000 | ($random(seed) & 'h7FFFF) : (hi && !cpu1 ? 25'hA00000 : 25'h600000) | ($random(seed) & 'hFFFFF); end end
  else if (rst && pc(cpuload)) cpu_req <= #1000 1;
  if (host) begin if (hostena) begin host <= #1000 0; host_n <= host_n + 1; end end else if (rst && pc(1)) begin host <= #1000 1; hostAddr <= #1000 $random(seed); end
end

// ---- the port
wire aud_req, aud_fill, cd_req, cd_fill, rd_req, f_we, f_last; wire [23:0] aud_addr; wire [15:0] aud_d, f_d, cd_q; wire [2:0] f_idx; wire [31:4] rd_addr;
wire [25:0] cd_a; reg cd_on = 0, cd_rd = 0;
wire sd_req, sd_fill, x_req, x_accept, x_valid; wire [25:0] sd_addr; wire [15:0] sd_d; wire [27:4] x_addr;

// ---- the DDR3 behind EAGA's port: 1 to 12 reads under way, 20 to 80 clocks, its data change on the falling edge.  A picture without an end
// reads there too, a line every 20 clocks or so
function [15:0] ddr(input [27:1] w); ddr = w * 27'h2F0D + (w >> 11); endfunction
wire vreq; wire [31:0] vaddr; reg vaccept = 0, vvalid = 0; reg [127:0] vdata = 0; reg [27:4] dq_a [0:15]; reg [3:0] dw = 0, dr = 0; integer dt = 40, dk, pics = 0;
wire [3:0] under = dw - dr; wire [6:0] wline; reg [6:0] seen = 0; reg pic_free = 0;
always @(posedge clk) begin
  vaccept <= #1000 under < 11 && pc(50); vvalid <= #1000 0; pic_free <= #1000 0;
  if (vreq && vaccept) begin dq_a[dw] <= vaddr[27:4]; dw <= #1000 dw + 1; if (under == 0) dt <= 20 + $unsigned($random(seed)) % 60; end
  if (under != 0 && dt > 0) dt <= dt - 1;
  if (under != 0 && dt == 0) begin vvalid <= #1000 1; dr <= #1000 dr + 1; dt <= 4 + $unsigned($random(seed)) % 20; end
  if (wline != seen && pc(10)) begin seen <= #1000 seen + 1; pic_free <= #1000 1; pics <= pics + 1; end
end
always @(negedge clk) if (vvalid) for (dk = 0; dk < 8; dk = dk + 1) vdata[16 * dk +: 16] <= ddr({dq_a[4'(dr - 1)], dk[2:0]}); else vdata <= {4{$random(seed)}};
eaga_fetch pic (.clk(clk), .reset_n(rst), .stream(1'b1), .fmt32(1'b0), .show(1'b1), .card(1'b1), .ln_addr(28'h0800000), .ln_bytes(13'd640), .ln_valid(1'b1), .ln_next(),
  .vreq(vreq), .vaddr(vaddr), .vaccept(vaccept), .vvalid(vvalid), .vdata(vdata), .aux_req(x_req), .aux_addr(x_addr), .aux_accept(x_accept), .aux_valid(x_valid),
  .we(), .waddr(), .wd(), .wline(wline), .line_free(pic_free), .low());
sdram_ctrl #(.WCOMB(1), .BLIT(0), .WAYS(0)) u_sdram (
  .sysclk(clk), .clk7_en(clk7_en), .reset_in(rst), .cache_rst(rst), .cache_inhibit(1'b0), .cacheline_clr(1'b0), .cpu_cache_ctrl(4'b0011), .reset_out(sd_ready),
  .sdaddr(sa), .sd_cs(scs), .ba(sba), .sd_we(swe), .sd_ras(sras), .sd_cas(scas), .dqm(sdqm), .sdata(sdq),
  .hostWR(32'd0), .hostAddr(hostAddr), .hostce(host), .hostwe(1'b0), .hostbytesel(4'd0), .hostena(hostena),
  .chipAddr(chipAddr), .chipL(1'b0), .chipU(1'b0), .chipL2(1'b1), .chipU2(1'b1), .chipRW(1'b1), .chip_dma(chip_dma), .chipWR(16'd0), .chipWR2(16'd0),
  .rtgAddr(sd_addr), .rtgce(sd_req), .rtgfill(sd_fill), .rtgRd(sd_d), .audAddr(aud_addr), .audce(aud_req), .audfill(aud_fill), .audRd(aud_d),
  .cpu_req(cpu_req), .cpu_we(cpu_we), .cpu_ir(1'b0), .cpu_wadr(cpu_adr), .cpu_bs(4'b1100), .cpu_wdat(32'd0), .cpu_ack(cpu_ack),
  .bl_rd_req(1'b0), .bl_wr_req(1'b0), .bl_fence(1'b0), .bl_rd_adr(22'd0), .bl_wr_adr(22'd0), .bl_wr_dat(128'd0), .bl_wr_dqm(16'd0));
natty_mem #(.DDR3(1), .SIZE_LOG2(25), .EXTRA(1)) mem (.clk(clk), .reset_n(rst), .chip8m(hi), .rd_req(rd_req), .rd_addr(rd_addr), .f_we(f_we), .f_idx(f_idx), .f_d(f_d), .f_last(f_last),
  .cd_req(cd_req), .cd_addr({7'b1101111, cd_a[15:0]}), .cd_fill(cd_fill), .aud_req(aud_req), .aud_addr(aud_addr), .aud_fill(aud_fill), .aud_d(aud_d),
  .sd_req(sd_req), .sd_addr(sd_addr), .sd_fill(sd_fill), .sd_d(sd_d), .sd_base(8'h42), .sd_ena(1'b1), .x_req(x_req), .x_addr(x_addr), .x_accept(x_accept), .x_valid(x_valid),
  .x_data(vdata), .z3_base(32'h00000810), .z3_ena(4'b1111), .card_ena(1'b1));
VideoStream cd (.clk(clk), .reset_n(cd_on), .enable(cd_on), .baseaddr(26'd0), .a(cd_a), .req(cd_req), .d(aud_d), .fill(cd_fill), .rdreq(cd_rd), .q(cd_q));
reg we = 0, lng = 0; reg [10:1] a = 0; reg [31:0] d = 0; wire busy;
natty dut (.x_tgl(1'b0), .x_hit(2'b00), .x_a(7'd0), .x_d(16'd0), .x_hi(16'd0), .clk(clk), .reset_n(rst), .we(we), .lng(lng), .a(a), .d(d), .busy(busy), .q(), .c_set(4'd0), .c_clr(4'd0), .c_req(), .c_end(), .inten(1'b1), .irq(),
  .rd_req(rd_req), .rd_addr(rd_addr), .f_we(f_we), .f_idx(f_idx), .f_d(f_d), .f_last(f_last), .left(), .right());

// ---- checks
integer both = 0, fails = 0, lines = 0, wait_n = 0, wait_max = 0, wait_chip = 0, n_chip = 0, cd_wait = 0, cd_max = 0, cd_words = 0, k; reg [31:0] fa; reg [15:0] want; reg bk; reg [15:0] kinds = 0;
always @(posedge clk) if (rst) begin
  wait_n <= rd_req && !f_we ? wait_n + 1 : 0; if (wait_n > wait_max) wait_max = wait_n;
  if (aud_req && mem.mine) wait_chip = wait_chip + 1; if (f_last && mem.at == 1) n_chip = n_chip + 1;
  cd_wait <= cd_req && !cd_fill ? cd_wait + 1 : 0; if (cd_wait > cd_max) cd_max = cd_wait;
  if (sd_req && (sd_addr[24:23] == 0 || (hi && sd_addr[24:23] == 1))) begin fails = fails + 1; if (fails < 6) $display("FAIL %h on the rtg port: that bank is the chipset's", sd_addr); end
  // slot 1 opens a bank (ph1) while slot 2 still has it
  if (u_sdram.sdram_state == u_sdram.ph2 && u_sdram.slot1_type != u_sdram.IDLE && u_sdram.slot2_type != u_sdram.IDLE) begin both = both + 1;
    if (u_sdram.slot1_type != u_sdram.REFRESH && u_sdram.slot1_bank == u_sdram.slot2_bank) begin fails = fails + 1; if (fails < 6) $display("FAIL slot 1 (type %0d) opens bank %0d, which slot 2 has", u_sdram.slot1_type, u_sdram.slot1_bank); end end
  if (f_we) begin
    fa = {rd_addr, f_idx, 1'b0};
    bk = fa[23] ^ (|fa[22:21]);                                 // the SDRAM's address bit 23
    case (fa[31:24])
      8'h00: want = bk ? chip.Bank1[fa[22:1]] : chip.Bank0[fa[22:1]];
      8'h42: want = bk ? chip.Bank3[fa[22:1]] : chip.Bank2[fa[22:1]];
      8'h10, 8'h11: want = ddr({3'd0, fa[24:1]});               // the DDR3's first board, 32 MB
      8'h08: want = ddr({4'd2, fa[23:1]});                      // its second, 16 MB
      8'h40: want = ddr({4'hF, fa[23:1]});                      // the card
      default: want = 0;
    endcase
    kinds[dut.r_ch] = 1;
    if (f_d !== want) begin fails = fails + 1; if (fails < 6) $display("FAIL Natty at %h: %h, expected %h", fa, f_d, want); end
    if (f_last) lines = lines + 1;
  end
  if (dut.late && dut.t == 4 && dut.have) begin fails = fails + 1; if (fails < 6) $display("FAIL channel %0d: a sample is late", dut.ch); end
end
task w32(input [11:0] r, input [31:0] v); begin while (busy) @(posedge clk); #1000 we = 1; lng = 1; a = r[10:1]; d = v; @(posedge clk); #1000 we = 0; @(posedge clk); end endtask
task w16(input [11:0] r, input [15:0] v); begin while (busy) @(posedge clk); #1000 we = 1; lng = 0; a = r[10:1]; d = v; @(posedge clk); #1000 we = 0; @(posedge clk); end endtask
initial begin
  for (k = 0; k < 4194304; k = k + 1) chip.Bank0[k] = $random(seed);
  for (k = 0; k < 65536; k = k + 1) begin
    if (k < 4096) chip.Bank1[22'h100000 + k] = $random(seed);
    if (k < 4096 && hi) begin chip.Bank1[22'h1FFFF0 + k] = $random(seed); chip.Bank1[22'h3FFFF0 + k] = $random(seed); chip.Bank1[k] = $random(seed); end
    chip.Bank1[22'h11A2B0 + k] = $random(seed); chip.Bank1[22'h0091A0 + k] = $random(seed);
    chip.Bank2[22'h200918 + k] = $random(seed); chip.Bank2[22'h0091A0 + k] = $random(seed); chip.Bank3[22'h0091A0 + k] = $random(seed);
  end
  #(HALF * 80) rst = 1; wait (sd_ready); #(HALF * 2000);
  for (k = 4; k < 16; k = k + 1) begin
    case (k)
      4: v = 32'h001FFFE0;                                                                        // from Chip RAM into Zorro II RAM
      5: v = 32'h00C12340;   6: v = 32'hFFFFFFE0;   7: v = 32'h00F10000;                          // slow RAM, nothing there and on to 0, Kickstart
      8: v = 32'h00234560;   9: v = 32'h00812340;   10: v = 32'h42C01230;  11: v = 32'h42012340;  15: v = 32'h42812340;     // SDRAM: Zorro II, Zorro III
      12: v = 32'h11012340;  13: v = 32'h08001000;  14: v = 32'h40001000;                         // DDR3
      default: v = k * 'h12344;                                                                   // Chip RAM
    endcase
    if (hi && k == 5) v = 32'h003FFFE0; if (hi && k == 9) v = 32'h007FFFE0;                       // over $400000, and the end of Chip RAM
    w32('h400 + 16 * k, v);
    w32('h404 + 16 * k, 200 + k); w16('h408 + 16 * k, 16'h8080); w16('h40A + 16 * k, 5); w16('h40C + 16 * k, per);
  end
  w16('h296, 16'h8FFF);
end
reg [31:0] v;
// CD audio: every word in its order; off and on again
integer j, on_n;
initial begin
  #(HALF * 6000);
  while (1) begin
    @(posedge clk) #1000 cd_on = 1; repeat (6000) @(posedge clk);            // its buffer fills
    on_n = pc(30) ? 300 : 3000;
    for (j = 0; j < on_n; j = j + 1) begin
      if (cd_q !== chip.Bank0[{7'b1101111, 15'd0} + (j & 'h7FFF)]) begin fails = fails + 1; if (fails < 6) $display("FAIL CD word %0d: %h, expected %h", j, cd_q, chip.Bank0[{7'b1101111, 15'd0} + j]); end
      cd_words = cd_words + 1;
      #1000 cd_rd = 1; @(posedge clk) #1000 cd_rd = 0; repeat (cdrate) @(posedge clk);
    end
    #1000 cd_on = 0; repeat ($unsigned($random(seed)) % 400) @(posedge clk);
  end
end
initial begin
  #1; #(64'd1000000 * us);
  $display("%0d lines for Natty, longest wait %0d clocks, one from the sound port %0d on average; %0d words for the CD, longest wait %0d; chipset %0d, CPU %0d, OSD CPU %0d accesses; both slots busy %0d times", lines, wait_max, wait_chip / (n_chip + (n_chip == 0)), cd_words, cd_max, chip_n, cpu_n, host_n, both);
  if (kinds[15:4] != 12'hFFF || pics < 200) begin fails = fails + 1; $display("FAIL channels %b read, %0d lines of the picture", kinds, pics); end
  if (cpu_n < 300) begin fails = fails + 1; $display("FAIL the CPU stands still"); end
  if (both < 100) begin fails = fails + 1; $display("FAIL the two slots were not busy together"); end
  if (lines < 30 || cd_words < 20) begin fails = fails + 1; $display("FAIL too little done"); end
  $display("TB: %s", fails == 0 ? "PASS" : "FAIL"); $finish;
end
endmodule
