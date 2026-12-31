// One sound channel: old rtl, new rtl and a model of figure 5-8 of the Hardware Reference Manual (with the silence that is this core's own), behind a small
// Agnus with one slot a line, under a random program: DMA on and off (within a line too), lengths 0 to 6, periods 1 to 400, AUDxDAT by the CPU and by the
// Copper, the interrupt taken early, late or never, pointer and length written while it plays.
// +mode=0 lengths 1 and 2, no write by the Copper, and no word that the Agnus still brings after the DMA went off: old and new alike in every output, every clock      +mode=1 all of it: new against the model
`timescale 1ns/1ps
module aud_ab;
reg clk = 0; always #5 clk = ~clk;
reg cck = 0; always @(posedge clk) cck <= ~cck;
reg reset = 1, dma = 0; reg [7:0] h = 0; wire strhor = h == 13 && cck; always @(posedge clk) if (cck) h <= h == 226 ? 0 : h + 1;
// the bus: one owner a clock; the CPU in cck = 0, Copper and Agnus in cck = 1
reg cw = 0, pw = 0; reg [3:1] cr = 0; reg [15:0] cd = 0; reg clr = 0;
reg gw = 0; reg [15:0] gd = 0;
wire aen = cw | gw; wire [3:1] ra = gw ? 3'd5 : cr; wire [15:0] d = gw ? gd : cd;
wire [6:0] vo, vn; wire [7:0] so, sn; wire io, in, ro, rn, zo, zn; reg po = 0, pn = 0;
paula_audio_channel_old o(.clk(clk), .clk7_en(1'b1), .cck(cck), .reset(reset), .aen(aen), .dmaena(dma), .reg_address_in(ra), .data(d), .volume(vo), .sample(so), .intreq(io), .intpen(po), .dmareq(ro), .dmas(zo), .strhor(strhor));
paula_audio_channel     n(.clk(clk), .clk7_en(1'b1), .cck(cck), .reset(reset), .aen(aen), .dmaena(dma), .reg_address_in(ra), .data(d), .volume(vn), .sample(sn), .intreq(in), .intpen(pn), .dmareq(rn), .dmas(zn), .strhor(strhor));
always @(posedge clk) begin po <= !reset & ((po & ~clr) | io); pn <= !reset & ((pn & ~clr) | in); end
// ---- model, a step each colour clock (at the edge with cck = 1)
localparam I = 0, S1 = 1, S5 = 5, S2 = 2, S3 = 3;
integer st = I; reg [15:0] len = 0, per = 0, dat = 0, buff = 0; integer lc = 0, pc = 0; reg wd = 0, req = 0, spc = 0, i2 = 0, pm = 0, sil = 0, sild = 0, dma1 = 0; reg im, dr, lz, sp0; reg [6:0] vm = 0;
wire [7:0] sm = sil ? 8'd0 : st == S2 ? buff[15:8] : buff[7:0];
always @(posedge clk) if (reset) begin st = I; len <= 0; per <= 0; dat <= 0; buff <= 0; wd <= 0; req <= 0; spc <= 0; pm <= 0; vm <= 0; end else begin
  im = !cck && st == S1 && dma && wd;                // (the rtl asks half a colour clock early here, before and after G07)
  if (cck) begin
    dr = 0; sp0 = 0; lz = lc == 1;
    if (st == S2 || st == S3) begin                 // a word that arrives while one plays: counted; the last one loads the length and asks for the interrupt
      if (dma && wd) begin if (lz) begin lc <= len; i2 <= 1; sil <= len <= 1; end else lc <= (lc - 1) & 16'hffff; end
    end
    case (st)
    I: begin i2 <= 0; pc <= per;
      if (dma) begin st = S1; dr = 1; sp0 = 1; lc <= len; sil <= len <= 1; end
      else if (wd && !pm) begin st = S2; im = 1; buff <= dat; end end
    S1: begin i2 <= 0; if (!dma) st = I; else if (wd) begin st = S5; dr = 1; im = 1; if (!lz) lc <= (lc - 1) & 16'hffff; end end
    S5: begin i2 <= 0; if (!dma) st = I; else if (wd) begin st = S2; dr = 1; pc <= per; buff <= dat; end end
    S2: if (pc == 1) begin st = S3; pc <= per; end else pc <= (pc - 1) & 16'hffff;
    S3: if (pc == 1) begin
          if (dma || !pm) begin st = S2; pc <= per; buff <= dat; dr = dma; im = dma ? i2 : 1; if (!(dma && wd && lz)) i2 <= 0; end
          else begin st = I; end
        end else pc <= (pc - 1) & 16'hffff;
    endcase
    if (dr) begin req <= 1; spc <= sp0 | lz; end else if (strhor) begin req <= 0; spc <= 0; end
  end
  // this core's own: silence when the DMA stops, until the second word by hand; and for lengths of 0 and 1
  if (dma1 && !dma) begin sild <= 1; sil <= 1; end
  if (wd && cck) begin if (sild) sild <= 0; else sil <= 0; end
  dma1 <= dma;
  if (aen && ra == 5) begin dat <= d; wd <= 1; end else if (cck) wd <= 0;
  if (aen && ra == 2) len <= d; if (aen && ra == 3) per <= d; if (aen && ra == 4) vm <= d[6:0];
  pm <= (pm & ~clr) | im;
end
// ---- Agnus: takes the request at the line's start, serves it in the slot
reg l = 0, s = 0; reg [15:0] ptr = 1, lcp = 1; integer mode = 0;
wire rq = mode ? rn : ro, zq = mode ? zn : zo;
always @(posedge clk) begin if (strhor) begin l = rq; s = zq; end end
always @(posedge clk) #1 begin gw = 0; if (h == 20 && cck && l) begin if (!dma) late = late + 1; gw = dma | mode != 0; gd = {ptr[7:0], ~ptr[7:0]}; ptr = s ? lcp : ptr + 1; l = 0; end end
integer seed = 1, ops = 20000, i, x, bad = 0, nw = 0, ni = 0, hand = 0, cop = 0, late = 0, starts = 0; reg skip = 0;
initial begin if ($value$plusargs("seed=%d", seed)); if ($value$plusargs("mode=%d", mode)); if ($value$plusargs("ops=%d", ops)); end
always @(negedge clk) if (!reset) begin nw = nw + (gw && cck); ni = ni + (in && !pn);
  if (mode == 0 && {vo, so, io, ro, zo, po} !== {vn, sn, in, rn, zn, pn}) begin bad = bad + 1; if (bad < 6) $display("DIFF old/new %0t state %0d %0d sample %02x %02x irq %b %b req %b %b special %b %b", $time, o.audio_state, n.audio_state, so, sn, io, in, ro, rn, zo, zn); end
  if (mode == 1 && !skip && {vm, sm, req, spc} !== {vn, sn, rn, zn}) begin bad = bad + 1; if (bad < 6) $display("DIFF new/model %0t state %0d model %0d sample %02x must be %02x req %b %b special %b %b len %0d %0d", $time, n.audio_state, st, sn, sm, rn, req, zn, spc, n.lencnt, lc); end
  if (mode == 1 && cck == 0 && pm !== pn && !skip) begin bad = bad + 1; if (bad < 6) $display("DIFF new/model %0t interrupt pending %b must be %b (state %0d %0d)", $time, pn, pm, n.audio_state, st); end
end
task cyc(input integer c); begin repeat (c) @(posedge clk); #1; end endtask
task w(input [3:1] r, input [15:0] v, input copper); begin @(posedge clk); while (cck == copper || (copper && h == 19)) @(posedge clk); #1 cw = 1; cr = r; cd = v; @(posedge clk); #1 cw = 0; end endtask
real from = 0; initial if ($value$plusargs("from=%f", from)) begin #(from); repeat (60) begin @(negedge clk); $display("%0t cck %b dma %b aen %b ra %0d datwr %b DAT %b irq %b clr %b pending %b/%b state %0d/%0d lencnt %0d/%0d i2 %b/%b", $time, cck, dma, aen, ra, n.datwrite, n.AUDxDAT, in, clr, pn, pm, n.audio_state, st, n.lencnt, lc, n.intreq2, i2); end end
initial begin cyc(4); reset = 0; w(3, 10, 0); w(2, 1, 0);
  for (i = 0; i < ops; i = i + 1) begin
    x = $urandom(seed) % 24;
    case (x)
    0, 1: begin starts = starts + !dma; dma = 1; end
    2: dma = 0;
    3: begin dma = 0; cyc(1 + $urandom(seed) % 8); dma = 1; end
    4, 5: w(2, mode ? $urandom(seed) % 7 : 1 + $urandom(seed) % 2, 0);
    6, 7: w(3, $urandom(seed) % 3 ? 1 + $urandom(seed) % 200 : 100 + $urandom(seed) % 300, $urandom(seed) % 2);
    8: w(4, {$urandom(seed)}, 0);
    9, 10: begin hand = hand + !dma; w(5, {$urandom(seed)}, 0); end
    11: if (mode) begin cop = cop + !dma; w(5, {$urandom(seed)}, 1); end
    12: lcp = {$urandom(seed)};
    13, 14, 15, 16, 17, 18: begin @(posedge clk); while (cck) @(posedge clk); #1 clr = 1; @(posedge clk); #1 clr = 0; end
    19: if ($urandom(seed) % 40 == 0) begin reset = 1; cyc(2); reset = 0; end
    default: cyc($urandom(seed) % 1500);
    endcase
    if ($urandom(seed) % 3) cyc($urandom(seed) % 300);
  end
  $display("mode %0d seed %0d: %0d different clocks; %0d words by DMA, %0d starts, %0d by hand, %0d by the Copper, %0d by DMA that is off, %0d interrupts", mode, seed, bad, nw, starts, hand, cop, late, ni);
  if (bad) $display("TB: FAIL"); else $display("TB: PASS"); $finish;
end
endmodule
