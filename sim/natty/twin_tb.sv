// The chipset's bus with Natty on channels 0-3 beside the same chipset without her, clock for clock (twin.sh).  Two copies of Agnus, Paula, Denise, Gary and
// what minimig.v has between them (cut out by twin.sh), each with its own Chip RAM, get the same CPU: random reads and writes of the registers and of Chip RAM,
// a Copper list of random MOVEs, blits, bit planes, sprites, disk DMA, Paula's own voices.  What may differ, by doc/natty.md: INTREQ bits 7-10 of her voices
// (a ledger here says what they must be), DMACONR's bits of a voice that has played once, POTGOR bit 1.  Everything else must be equal: register address,
// data bus both ways, what the CPU reads, what goes into the memory, the picture.
`timescale 1ns/1ps
module audiofilter (input clk, filter_ena, input [15:0] audio_in_left, audio_in_right, output [15:0] audio_out_left, audio_out_right);
  assign audio_out_left = audio_in_left, audio_out_right = audio_in_right;
endmodule
module machine #(parameter NATTY = 0) (input clk_114, clk, clk7_en, clk7n_en, c1, c3, cck, reset, input [3:0] mine,
  input [23:1] cpu_a, input [15:0] cpu_d, input cpu_rd, cpu_wr, output [15:0] cpu_q, output taken,
  input [3:0] natty_new, natty_req, natty_end, output [3:0] natty_set, natty_clr, output natty_inten);
  logic [15:0] ram [1 << 20];
  wire [23:1] ram_a; wire [22:1] dma_address; wire [8:1] reg_address; wire cpu_custom, dbr, dbwe, sel_reg; wire [15:0] ram_d; wire ram_hwr, ram_lwr;
  wire [15:0] agnus_data_out, paula_data_out, custom_data_out, denise_data_out, custom_data_in, ram_q; wire [23:0] rgb;
  wire [15:0] user_data_out = reg_address == 8'h0B ? 16'h5500 : reg_address == 8'h05 || reg_address == 8'h06 ? 16'h0302 : 16'd0;
  wire sof, vbl_int, strhor, strhor_d, int3, disk_dmal, disk_dmas, blank; wire [3:0] audio_dmal, audio_dmas; wire [2:0] ipl; wire signed [15:0] pl, pr;
  assign taken = cpu_custom, ram_q = ram[ram_a[20:1]];
  // (the lists of the Copper lie below $40000: nothing is written there)
  always @(posedge clk) if (clk7_en && ram_a[23:21] == 0 && ram_a[20:18] != 0) begin
    if (ram_hwr) ram[ram_a[20:1]][15:8] <= ram_d[15:8];
    if (ram_lwr) ram[ram_a[20:1]][7:0] <= ram_d[7:0]; end
  agnus AGNUS1 (.clk, .clk7_en, .cck, .reset, .aen(sel_reg), .rd(cpu_rd), .hwr(cpu_wr), .lwr(cpu_wr), .data_in(custom_data_in), .data_out(agnus_data_out), .address_in(cpu_a[8:1]),
    .chip8m(1'b0), .address_out(dma_address), .reg_address_out(reg_address), .cpu_custom, .dbr, .dbwe, .sof, .vbl_int, .strhor_paula(strhor), .strhor_denise(strhor_d), .int3,
    .audio_dmal, .audio_dmas, .disk_dmal, .disk_dmas, .blank, .bls(1'b0), .ntsc(1'b0), .a1k(1'b0), .ecs(1'b1), .aga(1'b1), .floppy_speed(1'b0), .turbo(1'b0));
`include "build/cut.vh"
  // without Natty: Paula does not get the start of a voice that Natty would play
  wire [15:0] pd = NATTY == 0 && reg_address == 8'h4B && custom_data_in[15] ? custom_data_in & ~{12'd0, mine} : paula_data_in;
  paula PAULA1 (.clk, .clk7_en, .clk7n_en, .cck, .reset, .reg_address_in(paula_reg_address), .data_in(pd), .data_out(paula_q), .rxd(1'b1),
    .ntsc(1'b0), .sof, .strhor, .vblint(vbl_int), .int2(1'b0), .int3, .int6(1'b0), ._ipl(ipl), .audio_dmal, .audio_dmas, .disk_dmal, .disk_dmas,
    ._step(1'b1), .direc(1'b1), ._sel(4'hF), .side(1'b1), ._motor(1'b1), ._scs(1'b1), .sdi(1'b0), .sck(1'b0), .ldata(pl), .rdata(pr), .floppy_drives(2'd0),
    .direct_scs(1'b1), .direct_sdi(1'b0), .hdd_cmd_req(1'b0), .hdd_dat_req(1'b0), .hdd_data_in(16'd0), .filter(1'b0));
  denise DENISE1 (.clk, .clk7_en, .c1, .c3, .cck, .reset, .strhor(strhor_d), .reg_address_in(reg_address), .data_in(custom_data_in),
    .chip48({ram[ram_a[20:1] ^ 1], ram[ram_a[20:1] ^ 2], ram[ram_a[20:1] ^ 3]}), .data_out(denise_data_out), .blank, .red(rgb[23:16]), .green(rgb[15:8]), .blue(rgb[7:0]),
    .a1k(1'b0), .ecs(1'b1), .aga(1'b1), .hires(), .shres_out());
  gary GARY1 (.clk, .cpu_address_in(cpu_a), .dma_address_in(dma_address), .ram_address_out(ram_a), .cpu_data_out(cpu_d), .cpu_data_in(cpu_q), .custom_data_out, .custom_data_in,
    .ram_data_out(ram_q), .ram_data_in(ram_d), .a1k(1'b0), .cpu_rd, .cpu_hwr(cpu_wr), .cpu_lwr(cpu_wr), .cpu_hwr2(1'b0), .cpu_lwr2(1'b0), .cpu_hlt(1'b0), .ovl(1'b0), .dbr, .dbwe, .chip8m(1'b0),
    .memory_config(4'b0011), .ecs(1'b1), .hdc_ena(2'd0), .ram_hwr, .ram_lwr, .sel_reg, .autoconfig_done(1'b0), .autoconfig_shutup(6'd0), .autoconfig_configured(6'd0),
    .toccata_base_addr(8'd0), .net_base_addr(8'd0));
endmodule

module twin_tb;
  logic clk_114 = 0, clk = 0, clk7_en = 0, clk7n_en = 0, c1 = 0, c3 = 0, reset = 1; logic [1:0] c7 = 0; logic e0 = 0; wire cck = ~e0;
  initial forever begin #1 clk_114 = 1; clk = 1; #1 clk_114 = 0; #1 clk_114 = 1; #1 clk_114 = 0; #1 clk_114 = 1; clk = 0; #1 clk_114 = 0; #1 clk_114 = 1; #1 clk_114 = 0; end
  always @(posedge clk) begin c7 <= c7 + 1; clk7_en <= c7 == 0; clk7n_en <= c7 == 2; c1 <= c7 == 0 || c7 == 1; c3 <= c7 == 1 || c7 == 2; if (c7 == 1) e0 <= !e0; end
  int errors = 0, seed = 1, frames = 3, idle = 30;
  task bad(string s); if (errors++ < 12) $display("FAIL %s at %0t", s, $time); endtask

  logic [23:1] cpu_a = 0; logic [15:0] cpu_d = 0; logic cpu_rd = 0, cpu_wr = 0; logic [3:0] mine = 4'b0111;      // voice 3 stays Paula's
  wire [15:0] q0, q1; wire tk0, tk1; wire [3:0] n_new, n_req, n_end, n_set, n_clr; wire n_inten;
  machine #(0) a (.*, .cpu_q(q0), .taken(tk0), .natty_new(4'd0), .natty_req(4'd0), .natty_end(4'd0), .natty_set(), .natty_clr(), .natty_inten());
  machine #(1) b (.*, .cpu_q(q1), .taken(tk1), .natty_new(n_new), .natty_req(n_req), .natty_end(n_end), .natty_set(n_set), .natty_clr(n_clr), .natty_inten(n_inten));
  logic n_we = 0; logic [10:1] n_a = 0; logic [31:0] n_d = 0; wire n_busy, rd_req; logic f_we = 0; logic [2:0] f_idx = 0;
  natty dut (.x_tgl(1'b0), .x_hit(2'b00), .x_a(7'd0), .x_d(16'd0), .x_hi(16'd0), .clk(clk_114), .reset_n(!reset), .we(n_we), .lng(1'b1), .a(n_a), .d(n_d), .busy(n_busy), .q(), .c_set(n_set), .c_clr(n_clr), .c_new(n_new), .c_req(n_req), .c_end(n_end),
    .inten(n_inten), .irq(), .rd_req, .rd_addr(), .hurry(), .f_we, .f_idx, .f_d(16'h1234), .f_last(f_we && f_idx == 7), .left(), .right());
  always @(posedge clk_114) begin f_we <= rd_req && !(f_we && f_idx == 7); if (f_we) f_idx <= f_idx + 1; end

  // ---- the ledger of Natty's part
  logic [3:0] ir = 0, gone = 0, owed = 0; int age[4], puts = 0, reqs = 0, ends = 0, on_blit = 0, on_cop = 0, on_read = 0, on_col = 0, on_dma = 0, on_reg = 0, max_age = 0, words = 0;
  wire put = b.paula_reg_address == 8'h4E && b.reg_address != 8'h4E; wire [15:0] bd = b.custom_data_in;
  always @(posedge clk_114) begin for (int i = 0; i < 4; i++) begin if (n_req[i]) begin reqs++; owed[i] = 1; end if (n_end[i]) begin ends++; gone[i] = 1; end end end
  always @(negedge clk) if (!reset) begin
    logic [15:0] m; m = 0;
    if (b.reg_address == 8'h0F) m = {5'd0, mine, 7'd0};
    if (b.reg_address == 8'h01) m = {12'd0, mine};
    if (b.reg_address == 8'h0B) m = 16'h0002;
    if (tk0 != tk1 || a.reg_address != b.reg_address || a.dbr != b.dbr || a.dbwe != b.dbwe || (a.dbr && a.dma_address != b.dma_address)) bad("the slots of the bus");
    if ((a.custom_data_out ^ b.custom_data_out) & ~m) bad($sformatf("custom_data_out %h, must be %h, register %h, dbr %0d dbwe %0d", b.custom_data_out, a.custom_data_out, {b.reg_address, 1'b0}, b.dbr, b.dbwe));
    if (a.custom_data_in != b.custom_data_in) bad($sformatf("custom_data_in %h, must be %h, register %h", b.custom_data_in, a.custom_data_in, {b.reg_address, 1'b0}));
    if (a.ram_d != b.ram_d && a.dbwe) bad("a word into the memory");
    if ((q0 ^ q1) & ~m) bad($sformatf("the CPU reads %h, must be %h", q1, q0));
    if (a.rgb != b.rgb) bad("the picture");
    if (a.pl != b.pl || a.pr != b.pr) bad("Paula's own sound");
    if (a.PAULA1.pi1.intena != b.PAULA1.pi1.intena || ((a.PAULA1.pi1.intreq ^ b.PAULA1.pi1.intreq) & ~{4'd0, mine, 7'd0}) != 0 || a.PAULA1.adkcon != b.PAULA1.adkcon || a.PAULA1.dmacon != b.PAULA1.dmacon) bad($sformatf("Paula's registers: INTENA %h %h INTREQ %h %h ADKCON %h %h DMACON %h %h", b.PAULA1.pi1.intena, a.PAULA1.pi1.intena, b.PAULA1.pi1.intreq, a.PAULA1.pi1.intreq, b.PAULA1.adkcon, a.PAULA1.adkcon, b.PAULA1.dmacon, a.PAULA1.dmacon));
    if (b.reg_address == 8'h0F && b.custom_data_out[10:7] != ((ir & mine) | (a.custom_data_out[10:7] & ~mine))) bad($sformatf("INTREQR %h, ledger %b", b.custom_data_out, ir));
    if (b.reg_address == 8'h01 && ((b.custom_data_out[3:0] ^ a.custom_data_out[3:0]) & ~gone) != 0) bad("DMACONR");
    if (b.reg_address == 8'h0B && b.custom_data_out != (a.custom_data_out | 16'h2)) bad("POTGOR");
    if (clk7_en && b.dbwe) words++;
    if (put) begin
      if (b.reg_address[8:1] < 8'h70) bad("a write to INTREQ where Paula has registers");
      if (clk7_en) begin
        puts++; if (b.dbwe) on_blit++; else if (b.dbr && b.reg_address != 8'hFF) begin if (b.dma_address[20:18] == 0) on_cop++; else on_dma++; end
        else if (!b.dbr && cpu_rd && b.sel_reg) on_reg++; else if (!b.dbr && cpu_rd) on_read++;
        if (b.reg_address >= 8'hC0 && b.reg_address < 8'hE0) on_col++;
      end
    end
    for (int i = 0; i < 4; i++) begin age[i] = owed[i] ? age[i] + 1 : 0; if (age[i] > max_age) max_age = age[i]; end
    if (clk7_en) begin                               // the edge that comes takes it
      if (put) begin ir = ir | b.paula_data_in[10:7]; if (!b.paula_data_in[15] || (b.paula_data_in[14:0] & ~15'h0780) != 0 || (b.paula_data_in[10:7] & ~owed) != 0) bad("a wrong request"); owed = owed & ~b.paula_data_in[10:7]; end
      else if (b.reg_address == 8'h4E) ir = bd[15] ? ir | bd[10:7] : ir & ~bd[10:7];
      if (b.reg_address == 8'h4B) gone = gone & ~bd[3:0];
    end
  end else begin ir = 0; owed = 0; gone = 0; end
  always @(negedge clk) if (!reset && c7 == 2 && ((b.PAULA1.pi1.intreq[10:7] ^ ir) & mine) != 0) bad("INTREQ is not what the ledger says");

  // ---- stimulus
  function automatic logic [15:0] rnd(); rnd = 16'($urandom); endfunction
  // a register and a value that keep the lists and the blits where they belong
  function automatic logic [31:0] move(bit cop); logic [8:0] r; logic [15:0] d; d = rnd();
    case ($urandom % 16)
      0: begin r = 9'h096; d = $urandom % 3 != 0 ? 16'h83EF & (d | 16'h8380) : d & 16'h040F; end
      1: begin r = 9'h09C; end   2: begin r = 9'h09A; end   3: r = 9'h09E;
      4, 5: r = 9'h180 + 9'(2 * ($urandom % 32));
      6: begin r = 9'h0E0 + 9'(2 * ($urandom % 16)); if (!r[1]) d = d & 16'h000F | 16'h0004; end
      7: begin r = 9'h120 + 9'(2 * ($urandom % 16)); if (!r[1]) d = d & 16'h000F | 16'h0004; end
      8, 9: begin r = 9'h058; d = {4'd0, d[5:0], 2'd0, d[3:0]}; end
      10: begin r = 9'h040 + 9'(2 * ($urandom % 12)); if (r[3:0] >= 8 && r[4]) r = 9'h074; if (r == 9'h058) r = 9'h070; if (!r[1] && r[7:4] >= 4 && r > 9'h046 && r < 9'h058) d = d & 16'h000F | 16'h0008; end
      11: r = 9'h100 + 9'(2 * ($urandom % 6));
      12: begin r = 9'h140 + 9'(2 * ($urandom % 32)); end
      13: begin case ($urandom % 6) 0: begin r = 9'h0D0; d = d & 7 | 8; end 1: r = 9'h0D2; 2: begin r = 9'h0D4; d = d & 7; end 3: begin r = 9'h0D6; d = 124 + (d & 255); end 4: r = 9'h0D8; default: r = 9'h0DA; endcase end
      14: begin case ($urandom % 8) 0: r = 9'h030; 1: r = 9'h032; 2: r = 9'h034; 3: r = 9'h07E; 4: r = 9'h098; 5: r = 9'h104; 6: begin r = 9'h024; end default: r = 9'h1FE; endcase end
      default: begin r = 9'h0A8 + 9'(16 * ($urandom % 3)); r = 9'h1FE; end
    endcase
    move = {7'd0, r, d}; endfunction
  task cyc(logic [23:0] ad, logic [15:0] d, bit w); int k; k = 0;
    @(negedge clk); cpu_a = ad[23:1]; cpu_d = d; cpu_rd = !w; cpu_wr = w; #0.5;
    while (!(clk7_en && tk1) && k < 4000) begin @(negedge clk); #0.5; k++; end if (k == 4000) bad("the bus hangs");
    @(negedge clk); cpu_rd = 0; cpu_wr = 0;
  endtask
  task N(logic [11:0] r, logic [31:0] d); int k; k = 0; @(negedge clk_114); while (n_busy && k < 9000) begin @(negedge clk_114); k++; end if (k == 9000) bad("Natty hangs"); n_a = r[10:1]; n_d = d; n_we = 1; @(negedge clk_114); n_we = 0; endtask
  logic [31:0] mv; int n = 0;
  initial begin
    if ($value$plusargs("seed=%d", seed)); if ($value$plusargs("n=%d", frames)); if ($value$plusargs("idle=%d", idle)); void'($urandom(seed));
    for (int i = 0; i < 1 << 20; i++) begin a.ram[i] = rnd(); b.ram[i] = a.ram[i]; end
    for (int l = 0; l < 64; l++) begin                                // 64 lists of 1 KB from $10000
      for (int i = 0; i < 250; i++) begin mv = move(1); if ($urandom % 12 == 0) mv = {1'b0, 7'($urandom), 8'h01 | 8'($urandom), 16'hFFFE & {8'h80 | 8'($urandom % 8), 8'hFE}}; {a.ram[32768 + 512 * l + 2 * i], a.ram[32768 + 512 * l + 2 * i + 1]} = mv; end
      {a.ram[32768 + 512 * l + 500], a.ram[32768 + 512 * l + 501]} = 32'hFFFFFFFE;
      for (int i = 0; i < 512; i++) b.ram[32768 + 512 * l + i] = a.ram[32768 + 512 * l + i];
    end
    repeat (40) @(negedge clk); reset = 0; repeat (40) @(negedge clk);
    cyc(24'hDFF080, 1, 1); cyc(24'hDFF082, 0, 1); cyc(24'hDFF088, 0, 1); cyc(24'hDFF044, 16'hFFFF, 1); cyc(24'hDFF046, 16'hFFFF, 1);
    for (int i = 0; i < 3; i++) begin N(12'h400 + 16 * i, 32'h1000 * i); N(12'h404 + 16 * i, 1 + i / 2); N(12'h408 + 16 * i, 32'h40400001); N(12'h40C + 16 * i, 32'h00410000); end
    cyc(24'hDFF096, 16'h83EF, 1); cyc(24'hDFF09A, 16'hC780, 1);
    for (n = 0; n < frames; n++) begin
      case ($urandom % 12)
        0, 1, 2: begin logic [7:0] r; r = 8'($urandom); if ((r >= 8'h40 && r < 8'h68) || r == 8'hEE) r = 8'h01 + 8'(r[3:0]); cyc({15'h6FF8, r, 1'b0}, 0, 0); end               // a register read; to read one that can only be written is a write of FFFF: so none of a voice of Natty's, or of the Copper's
        3, 4, 5: begin mv = move(0); cyc({15'h6FF8, mv[24:16]}, mv[15:0], 1); end
        6, 7, 8: cyc({3'd0, 20'($urandom), 1'b0}, 0, 0);
        9: cyc({3'd0, 20'($urandom), 1'b0}, rnd(), 1);
        10: begin int i; i = $urandom % 3; case ($urandom % 4) 0: N(12'h400 + 16 * i, $urandom & 32'hFFFC); 1: N(12'h404 + 16 * i, 1 + $urandom % 3); 2: N(12'h408 + 16 * i, {16'h4040, 13'd0, 3'($urandom % 8 & ($urandom % 4 == 0 ? 7 : 5))}); default: N(12'h40C + 16 * i, {16'(32 + $urandom % 60), 16'd0}); endcase end
        11: begin int l; l = $urandom % 64; cyc(24'hDFF082, 16'(1024 * l), 1); cyc(24'hDFF088, 0, 1); if ($urandom % 3 == 0) cyc(24'hDFF096, 16'h83EF, 1); end
      endcase
      if ($urandom % 100 < idle) repeat ($urandom % 60) @(negedge clk);
    end
    for (int i = 0; i < 1 << 20; i++) if (a.ram[i] !== b.ram[i]) begin bad($sformatf("Chip RAM at %h: %h, must be %h", 2 * i, b.ram[i], a.ram[i])); break; end
    $display("%0d requests, %0d ends, %0d writes to Paula: %0d in a cycle of the CPU that reads Chip RAM, %0d with a word of the blitter's (or the disk's; %0d such cycles), %0d of the Copper, %0d other DMA, %0d reads of a register, %0d colours; longest wait %0d clk_28",
      reqs, ends, puts, on_read, on_blit, words, on_cop, on_dma, on_reg, on_col, max_age);
    if (max_age > 500) bad("a request is lost");
    if (puts < 100 || words < 1000 || on_read == 0 || on_cop == 0 || on_reg == 0) bad("too little met");
    $display("TB: %s (%0d errors)", errors == 0 ? "PASS" : "FAIL", errors); $finish;
  end
endmodule
