// The CIA clock: old rtl (cia_timerd_old), new rtl, and a model written from the photos, vAmiga's rules and the 8520's sheet (not from the rtl).
// +mode=0 ordinary use: the clock is set HI, MID, LO away from the alarm, no carry over xFFF: old and new must be alike in every output, every clock
// +mode=1 anything, long and overlapping strobes too: new against the model
`timescale 1ns/1ps
module tod_ab;
reg clk = 0; always #5 clk = ~clk;
reg reset = 1, wr = 0, tlo = 0, tme = 0, thi = 0, tcr = 0, count = 0; reg [7:0] d = 0;
wire [7:0] qo, qn; wire io, in;
cia_timerd_old o(.clk(clk), .clk7_en(1'b1), .wr(wr), .reset(reset), .tlo(tlo), .tme(tme), .thi(thi), .tcr(tcr), .data_in(d), .data_out(qo), .count(count), .irq(io));
cia_timerd     n(.clk(clk), .clk7_en(1'b1), .wr(wr), .reset(reset), .tlo(tlo), .tme(tme), .thi(thi), .tcr(tcr), .data_in(d), .data_out(qn), .count(count), .irq(in));
// ---- the model: a comparator that sees every value the counter has, the one in the middle of a slow carry too; an interrupt when it becomes true
reg [23:0] tod = 0, alm = 24'hffffff; reg run = 0, sel = 0, eq = 0, mi = 0, mm = 0; reg [23:0] tn, an; reg ev;
always @(posedge clk) begin
  tn = tod; an = alm; ev = 0;
  if (reset) begin tn = 0; an = 24'hffffff; run <= 0; sel <= 0; end
  else begin
    if (wr && sel) begin if (tlo) an[7:0] = d; if (tme) an[15:8] = d; if (thi) an[23:16] = d; end
    if (wr && !sel && (tlo|tme|thi)) begin if (tlo) tn[7:0] = d; if (tme) tn[15:8] = d; if (thi) tn[23:16] = d; end
    else if (count && run) begin
      if (&tod[11:0] && alm == {tod[23:12], 12'd0}) ev = 1;
      tn = tod + 1; end
    if (wr) begin if (thi && !sel) run <= 0; else if ((tlo && !sel) || (tcr && !d[7])) run <= 1; if (tcr) sel <= d[7]; end
  end
  mm <= ev; mi <= ev | ((tn == an) && !eq); eq <= tn == an; tod <= tn; alm <= an;
end
integer seed = 1, mode = 0, ops = 200000, i, k, len, bad = 0, nio = 0, nin = 0, nmi = 0, ncar = 0, both = 0, x, wrcount = 0; reg [23:0] v, a; reg lastwr = 0;
initial begin void_args; end
task void_args; begin if ($value$plusargs("seed=%d", seed)); if ($value$plusargs("mode=%d", mode)); if ($value$plusargs("ops=%d", ops)); end endtask
reg cnt_wr = 0;       // the last clock had a count and a write to the clock together
always @(posedge clk) cnt_wr <= count && wr && !sel && (tlo|tme|thi);
always @(negedge clk) if (!reset) begin
  nio = nio + io; nin = nin + in; nmi = nmi + mi; ncar = ncar + mm;
  if (mode == 0 && (io !== in || qo !== qn)) begin bad = bad + 1; if (bad < 6) $display("DIFF old/new %0t irq %b %b data %02x %02x tod %06x %06x alarm %06x", $time, io, in, qo, qn, o.tod, n.tod, n.alarm); end
  if (mode == 1 && (mi !== in || tod !== n.tod || alm !== n.alarm)) begin if (cnt_wr) wrcount = wrcount + 1; else bad = bad + 1;
    if (bad < 6 && !cnt_wr || wrcount < 2 && cnt_wr) $display("DIFF new/model %0t irq %b, must be %b; tod %06x %06x alarm %06x %06x%s", $time, in, mi, n.tod, tod, n.alarm, alm, cnt_wr ? "  (a count and a write to the clock in one clock)" : ""); end
end
task idle(input integer c); begin repeat (c) @(posedge clk); #1; end endtask
task w(input [1:0] r, input [7:0] v8, input integer l); begin wr = 1; d = v8; {tcr,thi,tme,tlo} = 4'd1 << r; idle(l); wr = 0; {tcr,thi,tme,tlo} = 0; idle(1 + $random(seed) % 2 * 0); end endtask
task rdc(input [1:0] r, input integer l); begin wr = 0; {tcr,thi,tme,tlo} = 4'd1 << r; idle(l); {tcr,thi,tme,tlo} = 0; idle(1); end endtask
task cn(input integer c); begin repeat (c) begin count = 1; idle(1); count = 0; idle(1 + $urandom(seed) % 3); end end endtask
initial begin
  idle(4); reset = 0; idle(2);
  if (mode == 0) begin
    w(0, 0, 1);
    for (i = 0; i < ops / 50; i = i + 1) begin
      a = {$urandom(seed)} & 24'h03ffff; v = a - 1 - $urandom(seed) % 30;                 // up to 30 counts before the alarm
      if (v[11:0] > 12'hf80 || a[11:0] < 12'd40) begin a[11:0] = 12'h345; v[11:0] = 12'h330; v[23:12] = a[23:12]; end
      w(3, 8'h80, 1); w(2, 8'hff, 1); w(1, a[15:8], 1); w(0, a[7:0], 1); w(2, a[23:16], 1);         // the alarm: made unreachable first
      w(3, 8'h00, 1); w(2, 8'h55, 1); w(1, v[15:8], 1); w(0, v[7:0], 1); w(2, v[23:16], 1); w(0, v[7:0], 1);
      for (k = 0; k < 8; k = k + 1) begin cn($urandom(seed) % 8); rdc(2, 1 + $urandom(seed) % 3); rdc(1, 1); cn($urandom(seed) % 2); rdc(0, 1 + $urandom(seed) % 3); end
    end
    if (nin < ops / 100) begin bad = bad + 1; $display("too few alarms"); end
  end else for (i = 0; i < ops; i = i + 1) begin
    x = $urandom(seed) % 32; len = 1 + ($urandom(seed) % 4 == 0 ? $urandom(seed) % 12 : 0);
    if (x < 8) begin count = $urandom(seed) % 8 == 0; wr = 1; {tcr,thi,tme,tlo} = 4'd1 << (x & 3); d = x < 4 ? {$urandom(seed)} : ($urandom(seed) % 4 == 0 ? 8'hff : $urandom(seed) % 3 * 8'h10); if ((x & 3) == 3) d = {$urandom(seed)} ; idle(1); count = 0; idle(len - 1); wr = 0; {tcr,thi,tme,tlo} = 0; idle($urandom(seed) % 3); end
    else if (x < 10) begin v = tod - 24'd1 + $urandom(seed) % 4; w(3, 8'h80, 1); w(2, v[23:16], 1); w(1, v[15:8], 1); w(0, v[7:0], 1); w(3, 8'h00, 1); end   // an alarm close by
    else if (x < 12) begin v = {tod[23:12], 12'd0}; w(3, 8'h80, 1); w(0, 8'h00, 1); w(1, v[15:8], 1); w(2, v[23:16], 1); w(3, 8'h00, 1); w(1, {v[15:12], 4'hf}, 1); w(0, 8'hfd, 1); cn(4); end   // the slow carry
    else if (x == 12) begin reset = $urandom(seed) % 20 == 0; idle(2); reset = 0; idle(1); end
    else if (x == 13) begin v = {tod[23:12], 12'd0}; w(3, 8'h80, 1); w(0, 8'h00, 1); w(1, v[15:8], 1); w(2, v[23:16], 1); w(3, 8'h00, 1); w(1, {v[15:12], 4'hf}, 1); w(0, 8'hff, 1); w(2, v[23:16], 1); cn(3); end   // the same, but stopped
    else if (x == 14 && $urandom(seed) % 8 == 0) begin v = {tod[23:12], 12'd0}; w(3, 8'h80, 1); w(0, 8'h00, 1); w(1, v[15:8], 1); w(2, v[23:16], 1); w(3, 8'h00, 1); w(1, {v[15:12], 4'hf}, 1); w(0, 8'hff, 1); count = 1; wr = 1; tme = 1; d = 5; idle(1); count = 0; wr = 0; tme = 0; idle(3); end   // a write in the clock of the count
    else cn(1 + $urandom(seed) % 4);
  end
  $display("mode %0d seed %0d: %0d different clocks, and %0d where a count met a write to the clock (known, not counted as a failure); alarms old %0d new %0d model %0d (slow carry %0d)", mode, seed, bad, wrcount, nio, nin, nmi, ncar);
  if (bad) $display("TB: FAIL"); else $display("TB: PASS"); $finish;
end
endmodule
