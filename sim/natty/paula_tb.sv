// Channels 0-3 of Natty beside the real Paula and Agnus.  Between them stands what minimig.v has there (paula.sh cuts it out), so the
// wiring is tested too.  The CPU's writes go over the chip bus and wait for a free slot; Natty's own registers come straight from here
// (their decoder is honig_port's, sim/honig/port).  A sample's value is its number, so that a hole or a repeat shows.
`timescale 1ns/1ps
// (rtl/audio/audiofilter.vhd, off)
module audiofilter (input clk, filter_ena, input [15:0] audio_in_left, audio_in_right, output [15:0] audio_out_left, audio_out_right);
  assign audio_out_left = audio_in_left, audio_out_right = audio_in_right;
endmodule
module paula_tb;
  localparam NATTY = 1;
  // ---- clocks as amiga_clk makes them
  logic clk_114 = 0, clk = 0, clk7_en = 0, clk7n_en = 0, reset = 1;
  logic [1:0] c7 = 0; logic e0 = 0; wire cck = ~e0;
  initial forever begin #1 clk_114 = 1; clk = 1; #1 clk_114 = 0; #1 clk_114 = 1; #1 clk_114 = 0;
                        #1 clk_114 = 1; clk = 0; #1 clk_114 = 0; #1 clk_114 = 1; #1 clk_114 = 0; end
  always @(posedge clk) begin c7 <= c7 + 1; clk7_en <= c7 == 0; clk7n_en <= c7 == 2; if (c7 == 1) e0 <= !e0; end

  // ---- the chip bus: memory answers in the slot itself
  logic [15:0] ram[1 << 20];
  logic aen = 0, rd = 0, wr = 0; logic [8:1] ca = 0; logic [15:0] cd = 0;
  wire [20:1] dma_address; wire [8:1] reg_address; wire cpu_custom, dbr;
  wire [15:0] agnus_data_out, paula_data_out, custom_data_out, denise_data_out = 0, user_data_out = 0;
  wire [15:0] custom_data_in = dbr ? ram[dma_address] : cd;
  wire sof, vbl_int, strhor, int3, disk_dmal, disk_dmas; wire [3:0] audio_dmal, audio_dmas; wire [2:0] ipl;
  wire signed [15:0] pl, pr;
  agnus AGNUS1 (.clk, .clk7_en, .cck, .reset, .aen, .rd, .hwr(wr), .lwr(wr), .data_in(custom_data_in), .data_out(agnus_data_out), .address_in(ca),
    .address_out(dma_address), .reg_address_out(reg_address), .cpu_custom, .dbr, .dbwe(), .sof, .vbl_int, .strhor_paula(strhor), .int3,
    .audio_dmal, .audio_dmas, .disk_dmal, .disk_dmas, .bls(1'b0), .ntsc(1'b0), .a1k(1'b0), .ecs(1'b1), .aga(1'b1), .floppy_speed(1'b0), .turbo(1'b0));
  wire [3:0] natty_new, natty_set, natty_clr, natty_req, natty_end; wire natty_inten;
`include "build/cut.vh"
  paula PAULA1 (.clk, .clk7_en, .clk7n_en, .cck, .reset, .reg_address_in(paula_reg_address), .data_in(paula_data_in), .data_out(paula_q), .rxd(1'b1),
    .ntsc(1'b0), .sof, .strhor, .vblint(vbl_int), .int2(1'b0), .int3, .int6(1'b0), ._ipl(ipl), .audio_dmal, .audio_dmas, .disk_dmal, .disk_dmas,
    ._step(1'b1), .direc(1'b1), ._sel(4'hF), .side(1'b1), ._motor(1'b1), ._scs(1'b1), .sdi(1'b0), .sck(1'b0), .ldata(pl), .rdata(pr), .floppy_drives(2'd0),
    .direct_scs(1'b1), .direct_sdi(1'b0), .hdd_cmd_req(1'b0), .hdd_dat_req(1'b0), .hdd_data_in(16'd0), .filter(1'b0));

  // ---- Natty, its memory 40 clocks away
  logic n_we = 0, n_lng = 0; logic [10:1] n_a = 0; logic [31:0] n_d = 0; wire n_busy, irq, rd_req, blk_valid; wire [15:0] n_q; wire [31:4] rd_addr;
  logic f_we = 0; logic [2:0] f_idx = 0; logic [15:0] f_d = 0; wire signed [19:0] nl, nr;
  natty dut (.x_tgl(1'b0), .x_hit(2'b00), .x_a(7'd0), .x_d(16'd0), .x_hi(16'd0), .clk(clk_114), .reset_n(!reset), .we(n_we), .lng(n_lng), .a(n_a), .d(n_d), .busy(n_busy), .q(n_q), .c_set(natty_set), .c_clr(natty_clr),
    .c_new(natty_new), .c_req(natty_req), .c_end(natty_end), .inten(natty_inten), .irq, .rd_req, .rd_addr, .f_we, .f_idx, .f_d, .f_last(f_we && f_idx == 7),
    .left(nl), .right(nr));
  int mt = 0;
  always @(posedge clk_114) begin
    if (f_we && f_idx == 7) begin f_we <= 0; mt <= 0; end
    else if (f_we) begin f_idx <= f_idx + 1; f_d <= ram[{rd_addr[20:4], f_idx + 3'd1}]; end
    else if (rd_req) begin mt <= mt + 1; if (mt == 40) begin f_we <= 1; f_idx <= 0; f_d <= ram[{rd_addr[20:4], 3'd0}]; end end
  end

  // ---- the CPU
  int errors = 0, checks = 0;
  task bad(string s); if (errors++ < 10) $display("FAIL %s at %0t", s, $time); endtask
  task check(bit ok, string s); checks++; if (!ok) bad(s); endtask
  task access(logic [8:0] a, logic [15:0] d, bit w); int k; k = 0;
    @(negedge clk); ca = a[8:1]; cd = d; aen = 1; rd = !w; wr = w;
    #0.5; while (!(clk7_en && cpu_custom) && k < 2000) begin @(negedge clk); #0.5; k++; end      // taken at the next edge
    if (k == 2000) bad("the chip bus hangs");
    got = custom_data_out;
    @(negedge clk); aen = 0; rd = 0; wr = 0;
  endtask
  logic [15:0] got;
  task W(logic [8:0] a, logic [15:0] d); access(a, d, 1); endtask
  task R(logic [8:0] a); access(a, 0, 0); endtask
  task N(logic [11:0] a, logic [31:0] d, bit l); int k; k = 0;   // as honig_port: the address stands until the unit is free, then one strobe
    @(negedge clk_114); while (n_busy && k < 5000) begin @(negedge clk_114); k++; end if (k == 5000) bad("Natty hangs");
    n_a = a[10:1]; n_d = d; n_lng = l; n_we = 1; @(negedge clk_114); n_we = 0;
  endtask
  task pass(int n); repeat (256 * n) @(negedge clk_114); endtask
  task voice(int c, int ptr, int len, logic [15:0] ctrl, int per);
    N(12'h400 + 16 * c, ptr, 1); N(12'h404 + 16 * c, len, 1); N(12'h408 + 16 * c, {16'h8080, ctrl}, 1); N(12'h40C + 16 * c, {per[15:0], 16'd0}, 1);
  endtask
  // n stereo samples of 16 bits, numbered on from no
  task fill(int adr, int n, int no); for (int i = 0; i < n; i++) begin ram[adr / 2 + 2 * i] = 16'(2 * (no + i)); ram[adr / 2 + 2 * i + 1] = 16'(-2 * (no + i)); end endtask

  // ---- watched all the time
  bit counting = 0, paula_quiet = 0, natty_quiet = 0; int no = 0, nset[4], nput[4], pmoves = 0;
  logic signed [15:0] pl_q = 0, pr_q = 0;
  wire [15:0] intreq = PAULA1.pi1.intreq;
  logic [3:0] ir_q = 0;
  always @(posedge clk_114) begin
    if (counting && nl != no) begin
      if (nl != no + 1) bad($sformatf("sample %0d after %0d", nl, no));
      no = nl;
    end
    if (counting && nr != -nl) bad($sformatf("right %0d, left %0d", nr, nl));
    if (natty_quiet && (nl != 0 || nr != 0)) bad("Natty sounds");
    if (paula_quiet && (pl != 0 || pr != 0 || audio_dmal != 0)) bad("Paula sounds, or asks Agnus");
    for (int i = 0; i < 4; i++) if (natty_req[i]) nset[i]++;
    pl_q <= pl; pr_q <= pr; if (pl != pl_q || pr != pr_q) pmoves++;
  end
  // a cycle that is not Paula's holds a CPU read of the memory (ORed with this) or a word of the blitter's on its way there
  always @(posedge clk) if (!reset && reg_address >= 8'h70 && custom_data_out != agnus_data_out) bad($sformatf("%h on the data bus in a cycle of register %h", custom_data_out, {reg_address, 1'b0}));
  always @(posedge clk) begin ir_q <= intreq[10:7]; for (int i = 0; i < 4; i++) if (intreq[7 + i] && !ir_q[i]) nput[i]++; end

  int A = 'h10000, B = 'h20000, k, t0;
  initial begin
    for (int i = 0; i < 1 << 20; i++) ram[i] = 0;
    repeat (20) @(negedge clk); reset = 0; repeat (20) @(negedge clk);

    // 1  arne.audio on channel 0: 16 bit stereo, 40 samples (20 pairs) a buffer.  In the interrupt the next buffer is filled and written,
    //    then DMACON is set once more.  Nothing lost, one interrupt a buffer, Paula silent
    paula_quiet = 1; counting = 1;
    fill(A, 40, 1); voice(0, A, 20, 5, 80); W(9'h09A, 16'hC080); W(9'h096, 16'h8201);
    for (k = 1; k <= 12; k++) begin
      t0 = 0; while (ipl != 3'b011 && t0 < 600) begin pass(1); t0++; end
      check(ipl == 3'b011, "no level 4 interrupt");
      R(9'h01E); check(got[10:7] == 4'b0001, $sformatf("INTREQR %h", got));
      W(9'h09C, 16'h0080);
      fill(k[0] ? B : A, 40, 40 * k + 1); N(12'h400, k[0] ? B : A, 1); N(12'h404, 20, 1); W(9'h096, 16'h8001);
      R(9'h01E); check(got[10:7] == 4'b0000, "the request stays");
      R(9'h002); check(got[9] && got[0], "DMACONR while it plays");
    end
    pass(350); counting = 0;
    check(no > 430, $sformatf("only %0d samples", no)); check(nput[0] == 13 || nput[0] == 12, $sformatf("%0d interrupts", nput[0]));
    W(9'h096, 16'h0001); pass(3); natty_quiet = 1; pass(50); natty_quiet = 0; W(9'h09C, 16'h0080);

    // 2  once: the bit goes off by itself, one more request; and again
    for (k = 0; k < 2; k++) begin
      nput[0] = 0; voice(0, A, 4, 7, 80); W(9'h096, 16'h8001);
      R(9'h002); check(got[0], "DMACONR after the start");
      pass(20); W(9'h09C, 16'h0080); pass(80);
      R(9'h002); check(!got[0] && got[9], $sformatf("DMACONR %h after once", got));
      check(nput[0] == 2, $sformatf("once: %0d requests", nput[0])); natty_quiet = 1; pass(5); natty_quiet = 0; W(9'h09C, 16'h0080);
    end

    // 3  the four of them, short loops, while the CPU uses the bus as much as it can: every request arrives once, no register is disturbed
    for (k = 0; k < 4; k++) voice(k, A + 64 * k, 3 + k, 1, 65 + k);
    pass(3); for (k = 0; k < 4; k++) begin nput[k] = 0; nset[k] = 0; end
    W(9'h09A, 16'h0080); W(9'h096, 16'h800F);
    for (k = 0; k < 3000; k++) begin
      logic [14:0] v; v = 15'($urandom) & 15'h7300;
      W(9'h09E, 16'h7FFF); W(9'h09E, {1'b1, v}); R(9'h010); check(got == {1'b0, v}, $sformatf("ADKCONR %h, must be %h", got, v));
      R(9'h01E); if (got[10:7] != 0) W(9'h09C, {5'd0, got[10:7], 7'd0});
      R(9'h01C); check(got == 16'h4000, $sformatf("INTENAR %h", got));
    end
    W(9'h096, 16'h000F); pass(4); R(9'h01E); W(9'h09C, 16'h0780); pass(1);
    for (k = 0; k < 4; k++) check(nset[k] > 7 && nput[k] >= nset[k] - 1 && nput[k] <= nset[k], $sformatf("channel %0d: %0d blocks, %0d requests", k, nset[k], nput[k]));

    // 4  back to a classic player: Paula plays, asks for herself, Natty is silent; DMAEN off and on
    natty_quiet = 1; paula_quiet = 0; pmoves = 0; nput[0] = 0; fill(A, 200, 1000);
    W(9'h0A0, A >> 16); W(9'h0A2, A); W(9'h0A4, 100); W(9'h0A6, 124); W(9'h0A8, 64); W(9'h096, 16'h8001); pass(1000);
    check(pmoves > 30 && nput[0] == 1, $sformatf("Paula: %0d steps, %0d requests", pmoves, nput[0]));
    W(9'h096, 16'h0001); pass(100); W(9'h09C, 16'h0780);

    // 5  Natty plays voice 1, and an old player comes.  VOL alone does nothing; DMACON off stops it; on starts Paula
    natty_quiet = 0; paula_quiet = 1; fill(B, 200, 1); voice(1, B, 100, 5, 65); W(9'h096, 16'h8002); pass(20);
    check(nl != 0, "voice 1 does not play"); W(9'h0B8, 0); k = int'(nl); pass(20); check(nl != 0 && nl != 20'(k), "VOL of Paula stops Natty");
    W(9'h096, 16'h0002); pass(1); pass(1); natty_quiet = 1; pass(20); paula_quiet = 0; pmoves = 0;
    W(9'h0B0, B >> 16); W(9'h0B2, B); W(9'h0B4, 100); W(9'h0B6, 124); W(9'h0B8, 64); W(9'h096, 16'h8002); pass(300);
    R(9'h002); check(got[1] && !got[0], "DMACONR of Paula's voice 1");
    W(9'h096, 16'h0002); pass(100); natty_quiet = 0;
    // the same without "off" between: Natty lets go in the moment Paula is started
    voice(1, B, 100, 5, 65); W(9'h096, 16'h8002); pass(20); check(nl != 0, "voice 1 does not play again");
    W(9'h0B8, 64); W(9'h096, 16'h8002); pass(2); natty_quiet = 1; pmoves = 0; pass(300); check(pmoves > 5, "Paula was not started");
    W(9'h096, 16'h000F); pass(100); paula_quiet = 1; pass(50); natty_quiet = 0;
    // a write to $DFF4nx close behind one of Paula's
    voice(2, B, 100, 5, 65); W(9'h0C8, 0); N(12'h428, 32'h80800005, 1);
    pass(2); W(9'h096, 16'h8004); pass(20); check(nl != 0, "voice 2 does not play"); W(9'h096, 16'h0004); pass(80);

    // 5b Paula plays voice 0 and a program changes over: $DFF40x before DMACON off, after it, or stopped only for a moment.  The Agnus
    //    goes on writing AUD0DAT until the voice is off; that is no write of a program, and Natty must get the start
    paula_quiet = 0; fill(A, 200, 1000); fill(B, 200, 1);
    for (k = 0; k < 24; k++) begin
      W(9'h0A0, A >> 16); W(9'h0A2, A); W(9'h0A4, 100); W(9'h0A6, 124); W(9'h0A8, 64); W(9'h096, 16'h8001); pass(30 + $urandom % 40);
      if (k % 3 == 0) voice(0, B, 100, 5, 65);
      if (k % 3 == 0) pass(150);
      W(9'h096, 16'h0001);
      if (k % 3 != 0) voice(0, B, 100, 5, 65);
      if (k % 3 != 2) pass(150);
      W(9'h096, 16'h8001); pass(20); check(nl != 0, $sformatf("Natty does not get the start from Paula, order %0d", k % 3));
      W(9'h096, 16'h0001); pass(150); W(9'h09C, 16'h0780);
    end
    //    ... and by hand after that, AUD0DAT without DMA: heard from Paula
    natty_quiet = 1; pmoves = 0; W(9'h0AA, 16'h5A3C); pass(100); check(pmoves > 0, "Paula does not play by hand"); pass(100); W(9'h09C, 16'h0780); natty_quiet = 0;
    W(9'h0A8, 0); pass(1); paula_quiet = 1;

    // 6  DMAEN stops and starts channels 0-3, not 4-15; Paula's master enable holds the line of 4-15; the chip ID
    voice(3, B, 100, 5, 65); W(9'h096, 16'h8008); pass(20); check(nl != 0, "voice 3 does not play");
    W(9'h096, 16'h0200); pass(2); natty_quiet = 1; pass(20); natty_quiet = 0; W(9'h096, 16'h8200); pass(20); check(nl != 0, "DMAEN on again"); W(9'h096, 16'h0008);
    W(9'h096, 16'h0200); W(9'h09C, 16'h0780); voice(4, B, 100, 5, 65); N(12'h29A, 16'h8001, 0); N(12'h296, 16'h8001, 0); pass(20);
    check(nl != 0, "channel 4 needs DMAEN"); check(irq, "no interrupt from channel 4");
    W(9'h09A, 16'h4000); pass(1); check(!irq, "the master enable does not count"); W(9'h09A, 16'hC000); pass(1); check(irq, "nor again");
    R(9'h016); check(got[7:1] == 1, "POTGOR"); R(9'h01E); check(got[10:7] == 0, "channel 4 in INTREQ");
    voice(0, B, 100, 5, 65); W(9'h096, 16'h8201); pass(5); paula_quiet = 0;
    reset = 1; repeat (40) @(negedge clk); reset = 0; pass(2); natty_quiet = 1; W(9'h096, 16'h8200); pass(20); W(9'h096, 16'h8201); pass(5);
    check(!irq, "the reset");
    $display("%0d checks, %0d errors", checks, errors);
    $display("TB: %s", errors == 0 ? "PASS" : "FAIL"); $finish;
  end
endmodule
