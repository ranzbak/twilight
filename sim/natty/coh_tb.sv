// NATTY_COH without a core: natty and natty_mem (COH = 1) beside a model of the CPU's cache, its stores on their way and three memories (coh.sh).
// Each 16 bytes hold a number that grows with every store of the "CPU".  The rule, seen from outside: a line read from Fast RAM has every store made before
// Natty asked for the line (rd_req), unless hurry was up meanwhile.  Then it may be old, and is counted.
//   the cache: a store stays in it (dirty) until it is asked for, or leaves by itself now and then; the answer comes after +ans clocks on average, one in 64 after +long,
//   never for a line that nobody named; behind the answer the line is still in one of two stages (wr_took: the first is empty, wr_sent: the second), a new store comes at once
//   +hot: the CPU stores into one line of the SDRAM without a pause, and that line leaves the first stage only for another one or when wr_push asks (nothing in the cache is changed: +stores=0); +all: no line without an answer
//   +chip: clocks for a line of Chip RAM; +nchip: channels that play from there; the others from the DDR3 and the SDRAM's Fast RAM in turn; +per.  No reading takes longer than natty_mem's own limit of 4095 clocks
`timescale 1ns/1ps
module coh_tb;
  int seed = 1, ans = 60, lng_ = 4000, chip = 100, nchip = 0, per = 80, nch = 16, us = 40000, stores = 40, both = 1, hot = 0, all_ = 0;
  bit clk = 0; initial forever #5 clk = !clk;
  bit rst_n = 0; int errors = 0;
  task bad(string s); if (errors++ < 8) $display("FAIL %s at %0t", s, $time); endtask
  bit we = 0, lng = 1; bit [10:1] a; bit [31:0] d; wire busy, rd_req, hurry, f_we, f_last; wire [31:4] rd_addr; wire [2:0] f_idx; wire [15:0] f_d;
  natty dut (.x_tgl(1'b0), .x_hit(2'b00), .x_a(7'd0), .x_d(16'd0), .x_hi(16'd0), .clk, .reset_n(rst_n), .we, .lng, .a, .d, .busy, .q(), .c_set(4'd0), .c_clr(4'd0), .c_new(), .c_req(), .c_end(), .inten(1'b1), .irq(), .rd_req, .rd_addr, .hurry, .f_we, .f_idx, .f_d, .f_last, .left(), .right());
  wire aud_req, sd_req, x_req, snd_req; wire [23:0] aud_addr; wire [25:0] sd_addr; wire [27:4] x_addr; wire [31:6] snd_ln; wire push;
  bit aud_fill = 0, sd_fill = 0, x_accept = 0, x_valid = 0, snd_ok = 0; bit [15:0] aud_d, sd_d; bit [127:0] x_data; wire [1:0] took, sent;
  natty_mem #(.DDR3(1), .SIZE_LOG2(27), .EXTRA(3), .COH(1)) mem (.clk, .reset_n(rst_n), .chip8m(1'b0), .rd_req, .rd_addr, .f_we, .f_idx, .f_d, .f_last, .cd_req(1'b0), .cd_addr(23'd0), .cd_fill(),
    .aud_req, .aud_addr, .aud_fill, .aud_d, .sd_req, .sd_addr, .sd_fill, .sd_d, .sd_base(8'h42), .sd_ena(1'b1), .x_req, .x_addr, .x_accept, .x_valid, .x_data,
    .z3_base(32'h00000010), .z3_ena(4'b0001), .card_ena(1'b1), .hurry, .snd_req, .snd_ln, .snd_ok, .wr_took(took), .wr_sent(sent), .wr_push(push));

  // (the model moves on the falling edge)
  // ---- lines: 16 channels of 256 lines each.  Channel c at c * 4096 in $10000000 (DDR3) or $42000000 (SDRAM), or in Chip RAM
  bit [15:0] cpu [4096], ram [4096], need; bit s1 [2], s2 [2]; bit [11:0] l1 [2], l2 [2]; bit [15:0] v1 [2], v2 [2];     // two stages for each memory
  function bit isdd(bit [11:0] l); isdd = l[11:8] % 2 == 0; endfunction
  assign took = {!s1[1], !s1[0]}, sent = {!s2[1], !s2[0]};
  int wdel [2]; localparam bit [11:0] HOT = {4'd1, 8'd255};                                                        // (channel 1 plays in no leg)
  bit [11:0] q [$];                                                                                              // lines that have left the cache, on their way there
  always @(negedge clk) begin
    if (hot != 0 && !s1[0] && !(q.size() > 0 && !isdd(q[0]))) begin s1[0] = 1; l1[0] = HOT; end
    for (int p = 0; p < 2; p++) begin
      if (s2[p]) begin if (wdel[p] == 0) begin ram[l2[p]] = v2[p]; s2[p] = 0; end else wdel[p]--; end
      else if (s1[p] && !(p == 0 && l1[0] == HOT && !push && !(q.size() > 0 && !isdd(q[0])))) begin s2[p] = 1; l2[p] = l1[p]; v2[p] = v1[p]; s1[p] = 0; wdel[p] = $urandom % 40; end
    end
    if (q.size() > 0 && !s1[isdd(q[0])]) begin bit [11:0] l; l = q.pop_front(); s1[isdd(l)] = 1; l1[isdd(l)] = l; v1[isdd(l)] = cpu[l]; end
  end
  // the CPU stores just ahead of what Natty will read, or anywhere; sometimes a line leaves by itself
  int at_ [16];
  always @(negedge clk) if (rst_n) begin
    if ($urandom % 1000 < stores) begin bit [11:0] l; l = {4'($urandom), 8'd0}; l[7:0] = 8'(at_[l[11:8]] + $urandom % 6); cpu[l] = cpu[l] + 1; if ($urandom % 8 == 0) q.push_back(l); end
  end
  // the answer: 0 idle, 1 thinking, 2 pushed lines on their way out of the cache, 3 ok
  int st = 0, wt = 0; bit [31:6] al; int n_ask = 0;
  always @(negedge clk) case (st)
    0: if (snd_req) begin st = 1; al = snd_ln; n_ask++; wt = $urandom % 64 == 0 ? $urandom % (2 * lng_) : $urandom % (2 * ans); end
    1: begin if (snd_ln != al) bad("snd_ln changes"); if (!snd_req) bad("the question is taken back"); if (wt > 0) wt = wt - 1; else if (q.size() < 2) begin st = 2; if (hot == 0) for (int i = 0; i < 4; i++) q.push_back({al[15:6], 2'(i)}); end end
    2: if (q.size() == 0) begin st = 3; snd_ok = 1; end
    3: if (!snd_req) begin st = 0; snd_ok = 0; end
  endcase

  // ---- the memories
  int ct = 0, dt = 0, xt = 0; bit [2:0] cn = 0, dn = 0; bit cb = 0, db = 0; bit [15:0] dv;
  always @(negedge clk) begin
    aud_fill = 0; if (cb) begin aud_fill = 1; cn = cn + 1; if (cn == 7) cb = 0; end else if (aud_req) begin if (ct >= chip) begin cb = 1; ct = 0; end else ct = ct + 1; end
    sd_fill = 0; sd_d = dv; if (db) begin sd_fill = 1; dn = dn + 1; if (dn == 7) db = 0; end
      else if (sd_req) begin if (dt == 20) begin db = 1; dt = 0; dv = ram[sd_addr[15:4]]; end else dt = dt + 1; end
    x_accept = $urandom % 4 == 0; x_valid = 0;
    if (x_req && x_accept && xt == 0) begin xt = 20; x_data = {8{ram[x_addr[15:4]]}}; end
    if (xt > 0) begin xt = xt - 1; x_valid = xt == 1; end
  end

  // ---- the rule
  bit rq = 0, hur = 0, fast; bit [11:0] ln; int n_line = 0, n_un = 0, n_inn = 0, n_old = 0, n_oldinn = 0, n_late = 0, t_req = 0, w_max = 0; bit own_; bit soon_; int left_;
  // clocks until the channel that asked needs the line: from its state, as the engine leaves it at the request
  always @(posedge clk) if (rst_n) begin
    rq <= rd_req; if (rd_req && !rq) t_req <= 0; else t_req <= t_req + 1;
    if (rd_req && !rq) begin ln = rd_addr[15:4]; need = cpu[ln]; hur = 0; fast = rd_addr[31:24] != 0; at_[ln[11:8]] = ln[7:0]; end
    if (rd_req && (hurry || (rq && t_req >= 4090))) hur = 1;
    if (f_we && fast && f_d < need && !hur) bad($sformatf("line %h: %0d, the CPU had stored %0d before the question", {rd_addr, 4'd0}, f_d, need));
    if (f_last && fast) begin n_line++; if (hur) begin n_un++; if (f_d < need) n_old++; end if (t_req > w_max) w_max = t_req; if (hur && all_ != 0) bad("a line is read without an answer"); if (t_req > 4500) bad($sformatf("a reading of %0d clocks", t_req)); end
    if (dut.late && dut.t == 4 && dut.have) n_late++;
  end
  // whose samples made hurry rise: a channel in Chip RAM?
  int c_chip = 0, c_fast = 0; always @(posedge clk) if (rst_n && dut.t == 3 && dut.close) if (dut.ch < nchip) c_chip++; else c_fast++;

  task w32(bit [11:0] r, bit [31:0] v); while (busy) @(negedge clk); we = 1; a = r[10:1]; d = v; @(negedge clk); we = 0; @(negedge clk); endtask
  initial begin
    if ($value$plusargs("seed=%d", seed)); if ($value$plusargs("ans=%d", ans)); if ($value$plusargs("long=%d", lng_)); if ($value$plusargs("chip=%d", chip)); if ($value$plusargs("nchip=%d", nchip));
    if ($value$plusargs("per=%d", per)); if ($value$plusargs("nch=%d", nch)); if ($value$plusargs("us=%d", us)); if ($value$plusargs("stores=%d", stores)); if ($value$plusargs("hot=%d", hot)); if ($value$plusargs("all=%d", all_)); void'($urandom(seed));
    repeat (20) @(negedge clk); rst_n = 1;
    for (int c = 4; c < nch; c++) begin
      w32(12'h400 + 16 * c, (c < nchip ? 32'h00000000 : c % 2 == 0 ? 32'h10000000 : 32'h42000000) + 4096 * c + 16 * ($urandom % 50)); w32(12'h404 + 16 * c, 200 + 13 * c);
      w32(12'h408 + 16 * c, 32'h80800005); w32(12'h40C + 16 * c, {16'(per), 16'd0}); w32(12'h294, {16'd0, 16'd0});
    end
    lng = 0; a = 12'h296 >> 1; d = 32'h8000 | (32'h0FFF & ((32'd1 << (nch - 4)) - 1)); we = 1; @(negedge clk); we = 0;
    #(us * 1000);
    $display("%0d lines of Fast RAM, %0d questions; longest reading %0d clocks; %0d lines with hurry up, %0d of them old; hurry because of a channel in Chip RAM %0d, in Fast RAM %0d; %0d samples late", n_line, n_ask, w_max, n_un, n_old, c_chip, c_fast, n_late);
    if (n_line < 100) bad("nothing done"); if (n_late > 50) bad("the sound waits for the cache"); $display("TB: %s (%0d errors)", errors == 0 ? "PASS" : "FAIL", errors); $finish;
  end
endmodule
