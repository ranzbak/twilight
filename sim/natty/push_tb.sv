// wr_push against the CPU's stores: the real sdram_ctrl and the vendor's SDRAM, or (+define+DDR) the real ddr3_fastram.  The CPU stores and reads bytes, words and pairs of
// words in few lines, often in one of them without a pause; the lines are closed at any time, by natty_mem's question and by random pulses.  Every read of the CPU's must be
// what it stored last; every line that natty_mem reads behind an answer must hold each byte stored before it, and none that was never stored; at the end the memory is the CPU's.
`timescale 1ps/1ps
module push_tb;
  parameter L2 = 0;
  localparam HALF = 4408;
  reg clk = 1; always #HALF clk = !clk;
  int seed = 1, us = 1500, errors = 0, rnd = 1, n_st = 0, n_rd = 0, n_ln = 0, wmax = 0, fr = 0, fmax = 0, n_push = 0; bit rst = 0;
  task bad(input string s); begin errors++; if (errors < 8) $display("FAIL %s at %0t", s, $time); end endtask
  reg [31:0] x = 1;                                                                       // ($random(seed) of two compilers, and one draw a clock: its low bits repeat)
  function int r(input int n); begin x = x ^ (x << 13); x = x ^ (x >> 17); x = x ^ (x << 5); r = x[30:0] % n; end endfunction

  // ---- the CPU's bytes.  Lines 0-5, 6-11, 12-17: SDRAM banks 1, 2, 3; or the card, the board, another part of it
  localparam NL = 18;
  reg [7:0] lo [0:NL*16-1], hi [0:NL*16-1], need [0:NL*16-1];          // stored and answered; also what is on its way
  function [27:0] ad(input int l); begin
`ifdef DDR
    ad = l < 6 ? {4'hF, 24'h001230} + 16 * l : l < 12 ? 28'h0001230 + 16 * (l - 6) : 28'h2345000 + 4096 * (l - 12);
`else
    ad = l < 6 ? 28'h0801230 + 16 * l : l < 12 ? 28'h1001230 + 16 * (l - 6) : 28'h1A01000 + 4096 * (l - 12);
`endif
  end endfunction
  function [27:4] al(input int l); reg [27:0] x; begin x = ad(l); al = x[27:4]; end endfunction
  function [31:4] am(input int l); reg [27:0] x; begin x = ad(l);                         // as Natty's address
`ifdef DDR
    am = l < 6 ? {8'h40, x[23:4]} : {8'h10 | 8'(x[27:24]), x[23:4]};
`else
    am = l < 6 ? {8'h00, 4'h2, x[19:4]} : {8'h42, x[23:4]};
`endif
  end endfunction
  reg req = 0, we = 0, lreq = 0; reg [27:1] wadr = 0; reg [3:0] bs = 0; reg [31:0] wdat = 0; wire [31:0] rdat; wire ack, lack; wire [127:0] ldat;
  int l, w, one = -1, busy = 1, cload = 0, stop = 0, done = 0; reg [7:0] v;
  function int bi(input int l, input int w, input int k); bi = l * 16 + ((w * 2 + k) % 16); endfunction
  initial begin
    for (int i = 0; i < NL * 16; i++) begin lo[i] = 0; hi[i] = 0; end
    wait (rst && ready); repeat (3000) @(posedge clk);
    for (int i = 0; i < NL; i++) for (int k = 0; k < 8; k += 2) begin                    // all known first
      @(posedge clk) #1000; we = 1; wadr = {al(i), 3'(k)}; bs = 15; wdat = 0; @(posedge clk) #1000 req = 1; @(posedge clk); while (!ack) @(posedge clk); #1000 req = 0; end
    repeat (300) @(posedge clk); done = 1;
    while (!stop) begin
      if (r(150) == 0) one = r(3) == 0 ? -1 : r(NL); if (r(100) == 0) busy = r(4); if (r(60) == 0) cload = 40 * r(3);
      l = one >= 0 && r(20) != 0 ? one : r(NL); w = r(8); we = one >= 0 ? r(30) != 0 : r(3) != 0; bs = 1 + r(15); if (w == 7) bs = bs & 12; if (bs == 0) bs = 12;
`ifdef DDR
      if (!we && r(3) == 0) begin                                                          // the line port
        wadr = {al(l), 3'd0}; @(posedge clk) #1000 lreq = 1; @(posedge clk); while (!lack) @(posedge clk);
        for (int k = 0; k < 16; k++) if (ldat[8 * (k ^ 1) +: 8] !== lo[l * 16 + k]) bad($sformatf("the CPU reads line %0d, byte %0d: %h, stored was %h", l, k, ldat[8 * (k ^ 1) +: 8], lo[l * 16 + k]));
        #1000 lreq = 0; n_rd++; @(posedge clk);
      end else
`endif
      begin
      wadr = {al(l), 3'(w)};
      for (int k = 0; k < 4; k++) begin v = hi[bi(l, w, k)] + 1; wdat[31 - 8 * k -: 8] = bs[3 - k] ? v : 8'(r(256)); if (we && bs[3 - k]) hi[bi(l, w, k)] = v; end
      @(posedge clk) #1000 req = 1; @(posedge clk); while (!ack) @(posedge clk);
      if (we) begin for (int k = 0; k < 4; k++) if (bs[3 - k]) lo[bi(l, w, k)] = hi[bi(l, w, k)]; n_st++; end
      else begin for (int k = 0; k < 4; k++) if (bs[3 - k] && rdat[31 - 8 * k -: 8] !== lo[bi(l, w, k)]) bad($sformatf("the CPU reads line %0d, byte %0d: %h, stored was %h", l, (w * 2 + k) % 16, rdat[31 - 8 * k -: 8], lo[bi(l, w, k)])); n_rd++; end
      #1000 req = 0; @(posedge clk); if (busy == 0) repeat (r(50)) @(posedge clk); else if (busy == 1) repeat (r(4)) @(posedge clk);
      end
    end
    done = 2;
  end

  // ---- Natty's memory
  reg rd = 0, ok = 0; reg [31:4] rad = 0; wire f_we, f_last, sreq, nt_push, x_req, sd_req, sd_fill; wire [2:0] f_idx; wire [15:0] f_d, sd_d; wire [25:0] sd_addr; wire [27:4] x_addr; reg x_acc = 0, x_val = 0; reg [127:0] x_data = 0;
  wire [1:0] took, sent; wire taken; wire ready; reg pulse = 0; always @(posedge clk) begin pulse <= #1000 rnd != 0 && r(rnd == 2 ? 2 : 12) == 0; n_push <= n_push + pulse; end
  wire push = nt_push || pulse;
  natty_mem #(.DDR3(1), .SIZE_LOG2(27), .EXTRA(3), .COH(1)) mem (.clk(clk), .reset_n(rst), .chip8m(1'b0), .rd_req(rd), .rd_addr(rad), .f_we(f_we), .f_idx(f_idx), .f_d(f_d), .f_last(f_last), .cd_req(1'b0), .cd_addr(23'd0), .cd_fill(),
    .aud_req(), .aud_addr(), .aud_fill(1'b0), .aud_d(16'd0), .sd_req(sd_req), .sd_addr(sd_addr), .sd_fill(sd_fill), .sd_d(sd_d), .sd_base(8'h42), .sd_ena(1'b1), .x_req(x_req), .x_addr(x_addr), .x_accept(x_acc), .x_valid(x_val), .x_data(x_data),
    .z3_base(32'h00000010), .z3_ena(4'b0001), .card_ena(1'b1), .hurry(1'b0), .snd_req(sreq), .snd_ln(), .snd_ok(ok), .wr_took(took), .wr_sent(sent), .wr_push(nt_push));
  int ln, t, bt; reg fin; reg [7:0] b;
  initial begin
    wait (done == 1);
    while (!stop) begin
      ln = one >= 0 && r(2) == 0 ? one : r(NL); rad = am(ln); @(posedge clk) #1000 rd = 1; while (!sreq) @(posedge clk); repeat (r(20)) @(posedge clk);
      for (int i = 0; i < NL * 16; i++) need[i] = lo[i]; #1000 ok = 1; t = 0; fr = 0; while (sreq) @(posedge clk); #1000 ok = 0;
      while (!f_we) begin @(posedge clk); t++; fr += !taken;   // fr: without the slots that the chipset has
        if (x_req && !x_acc) begin #1000 x_acc = 1; for (int k = 0; k < 16; k++) x_data[8 * (k ^ 1) +: 8] = ddr(ln, k); @(posedge clk) #1000 x_acc = 0; repeat (r(20)) @(posedge clk); #1000 x_val = 1; @(posedge clk) #1000 x_val = 0; end end
      if (t > wmax) wmax = t; if (fr > fmax) fmax = fr; if (fr > 300) bad($sformatf("%0d clocks behind the answer, %0d of them free of the chipset (out %b took %b sent %b push %b rad %h at %0d)", t, fr, mem.out, took, sent, push, rad, mem.at));
      fin = 0;
      while (!fin) begin
        if (f_we) for (int k = 0; k < 2; k++) begin b = f_d[15 - 8 * k -: 8]; t = ln * 16 + 2 * f_idx + k;
          if (8'(b - need[t]) > 8'(hi[t] - need[t])) bad($sformatf("Natty reads line %0d, byte %0d: %h; stored was %h before the answer, %h now", ln, 2 * f_idx + k, b, need[t], hi[t])); end
        fin = f_last; if (!fin) @(posedge clk);
      end
      n_ln++; #1000 rd = 0; repeat (3 + r(100)) @(posedge clk);
    end
  end
  function [7:0] ddr(input int l, input int k); ddr = memb(l, k); endfunction
`ifdef DDR
  // ---- the DDR3: takes a request after some clocks, answers after some more.  A write is there when it is taken
  reg [7:0] m [0:NL*16-1]; function [7:0] memb(input int l, input int k); memb = m[l * 16 + k]; endfunction
  wire rv; wire [15:0] rw; wire [31:0] ra; wire [127:0] rwd; reg racc = 0, rsv = 0, init = 0; reg [127:0] rrd = 0; int ll;
  initial begin for (int i = 0; i < NL * 16; i++) m[i] = 8'hEE; repeat (100) @(posedge clk); init = 1;
    forever begin @(posedge clk); if (rv) begin
      repeat (r(4) == 0 ? r(40) : r(4)) @(posedge clk); #1000 racc = 1; ll = -1; for (int i = 0; i < NL; i++) if (ad(i) == ra[27:0]) ll = i; if (ll < 0) begin bad("an address that nobody asked for"); ll = 0; end
      @(posedge clk); if (rw != 0) begin for (int k = 0; k < 16; k++) if (rw[k ^ 1]) m[ll * 16 + k] = rwd[8 * (k ^ 1) +: 8]; end else begin #500 for (int k = 0; k < 16; k++) rrd[8 * (k ^ 1) +: 8] = m[ll * 16 + k]; end
      #400 racc = 0; if (rw == 0) repeat (10 + r(20)) @(posedge clk); #1000 rsv = 1; @(posedge clk) #1000 rsv = 0; end end end
  assign taken = 1'b0, took[0] = 1'b1, sent[0] = 1'b1, sd_fill = 1'b0, sd_d = 16'd0;
  ddr3_fastram #(.SYNC(1), .L2(L2), .RTG_WIN(4'hF)) dut (.sysclk(clk), .reset_in(rst), .cache_rst(rst), .cacheline_clr(1'b0), .cpu_cache_ctrl(4'b0011), .ddr_ready(ready), .wr_idle(),
    .wr_took(took[1]), .wr_sent(sent[1]), .wr_push(push), .rtg_wr(1'b0), .cpu_req(req), .cpu_we(we), .cpu_ir(1'b0), .cpu_wadr(wadr), .cpu_bs(bs), .cpu_wdat(wdat), .cpu_rdat(rdat), .cpu_ack(ack), .cpu_hit(),
    .line_req(lreq), .line_ack(lack), .line_rdat(ldat), .clk_mem(clk), .init_done(init), .req_valid(rv), .req_wr(rw), .req_addr(ra), .req_wdata(rwd), .req_accept(racc), .resp_valid(rsv), .resp_rdata(rrd));
`else
  // ---- the SDRAM and its board delays (sim/ddr3_cpu/real_sdram.vh); the chipset has up to three slots of four, or none, the OSD CPU one
  wire [12:0] sa; wire [3:0] scs; wire [1:0] sba, sdqm; wire swe, sras, scas; wire [15:0] sdq; reg pin_clk = 0; always @(clk) pin_clk <= #6999 clk;
  wire [12:0] pa; wire [1:0] pba, pdqm; wire pcs, pras, pcas, pwe; assign #200 pa = sa; assign #200 pba = sba; assign #200 pdqm = sdqm; assign #200 {pcs, pras, pcas, pwe} = {scs[0], sras, scas, swe};
  wire oe = !u_sdram.sdata_oe_n[0]; reg oe_d = 0; always @(oe) oe_d <= #200 oe; reg [15:0] out_d; always @(u_sdram.sdata_out) out_d <= #200 u_sdram.sdata_out;
  wire [15:0] dq = oe_d ? out_d : 16'bz; reg [15:0] in_d = 16'bz; always @(dq) in_d <= #493 dq; assign sdq = oe ? 16'bz : in_d;
  sdr16mx16 chip (.Dq(dq), .Addr(pa), .Ba(pba), .Clk(pin_clk), .Cke(1'b1), .Cs_n(pcs), .Ras_n(pras), .Cas_n(pcas), .We_n(pwe), .LDQM(pdqm[0]), .UDQM(pdqm[1]));
  initial begin force chip.Debug = 1'b0; u_sdram.writebuffer_hold = 0; end
  reg [4:0] c16 = 0; wire clk7_en = c16[3:0] < 4; reg chip_dma = 1; reg [23:1] ca = 0; reg host = 0; reg [21:0] ha = 0; wire hena; int cn = 0;
  always @(posedge clk) begin c16 <= #1000 c16 + 1; if (c16[3:0] == 12) begin chip_dma <= #1000 !(done && r(100) < cload); ca <= #1000 r(1 << 20); end
    if (host) begin if (hena) host <= #1000 0; end else if (done && r(100) == 0) begin host <= #1000 1; ha <= #1000 r(1 << 22); end end
  assign taken = !chip_dma; assign took[1] = 1'b1, sent[1] = 1'b1, lack = 1'b0, ldat = 0;
  function [7:0] memb(input int l, input int k); reg [27:0] x; reg [15:0] q; begin x = ad(l) + k; case (x[24:23]) 1: q = chip.Bank1[x[22:1]]; 2: q = chip.Bank2[x[22:1]]; 3: q = chip.Bank3[x[22:1]]; default: q = 0; endcase memb = k % 2 == 0 ? q[15:8] : q[7:0]; end endfunction
  sdram_ctrl #(.WCOMB(1), .BLIT(0), .WAYS(L2)) u_sdram (.sysclk(clk), .clk7_en(clk7_en), .reset_in(rst), .cache_rst(rst), .cache_inhibit(1'b0), .cacheline_clr(1'b0), .cpu_cache_ctrl(4'b0011), .reset_out(ready),
    .sdaddr(sa), .sd_cs(scs), .ba(sba), .sd_we(swe), .sd_ras(sras), .sd_cas(scas), .dqm(sdqm), .sdata(sdq), .hostWR(32'd0), .hostAddr(ha), .hostce(host), .hostwe(1'b0), .hostbytesel(4'd0), .hostena(hena),
    .chipAddr(ca), .chipL(1'b0), .chipU(1'b0), .chipL2(1'b1), .chipU2(1'b1), .chipRW(1'b1), .chip_dma(chip_dma), .chipWR(16'd0), .chipWR2(16'd0), .rtgAddr(sd_addr), .rtgce(sd_req), .rtgfill(sd_fill), .rtgRd(sd_d),
    .audAddr(24'd0), .audce(1'b0), .audfill(), .audRd(), .cpu_req(req), .cpu_we(we), .cpu_ir(1'b0), .cpu_wadr(wadr[25:1]), .cpu_bs(bs), .cpu_wdat(wdat), .cpu_rdat(rdat), .cpu_ack(ack),
    .bl_rd_req(1'b0), .bl_wr_req(1'b0), .bl_fence(1'b0), .bl_rd_adr(22'd0), .bl_wr_adr(22'd0), .bl_wr_dat(128'd0), .bl_wr_dqm(16'd0), .wr_took(took[0]), .wr_sent(sent[0]), .wr_push(push));
`endif
  initial begin
    if ($value$plusargs("seed=%d", seed)); x = 32'h9E3779B9 * seed; if ($value$plusargs("us=%d", us)); if ($value$plusargs("push=%d", rnd));       // push=0: natty_mem's only, 1: now and then too, 2: every other clock
    #(HALF * 80) rst = 1; wait (done == 1); #(64'd1000000 * us) stop = 1; wait (done == 2); repeat (400) @(posedge clk);
    for (int i = 0; i < NL * 16; i++) if (memb(i / 16, i % 16) !== lo[i]) bad($sformatf("at the end line %0d, byte %0d is %h, stored was %h", i / 16, i % 16, memb(i / 16, i % 16), lo[i]));
    if (n_st < us / 2 || n_rd < us / 10 || n_ln < us / 10) begin errors++; $display("too little done"); end
    $display("%0d stores, %0d reads, %0d lines for Natty, at most %0d clocks behind the answer (%0d free of the chipset); %0d random pushes", n_st, n_rd, n_ln, wmax, fmax, n_push); $display("TB: %s (%0d errors)", errors == 0 ? "PASS" : "FAIL", errors); $finish;
  end
  initial begin #50ms; bad("hangs"); $display("TB: FAIL"); $finish; end
endmodule
