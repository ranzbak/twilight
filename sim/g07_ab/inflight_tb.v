// The sound DMA is switched on and off again while its first word is still on its way (P2): old and new channel, the interrupt taken each time.
// Then, 40 lines later, the program starts another sample.  Prints what each does.
`timescale 1ns/1ps
module inflight_tb;
reg clk = 0; always #5 clk = ~clk; reg cck = 0; always @(posedge clk) cck <= ~cck;
reg reset = 1, dma = 0; reg [7:0] h = 0; wire strhor = h == 13 && cck; always @(posedge clk) if (cck) h <= h == 226 ? 0 : h + 1;
reg cw = 0; reg [3:1] cr = 0; reg [15:0] cd = 0; integer t = 0; always @(posedge clk) t = t + 1;
wire [6:0] v[0:1]; wire [7:0] s[0:1]; wire i[0:1], r[0:1], z[0:1]; reg [1:0] p = 0; reg [1:0] l = 0, zz = 0, gw = 0; reg [15:0] gd[0:1]; integer ptr[0:1], ni[0:1], nw[0:1], first[0:1], age[0:1]; reg [1:0] ack = 0;
genvar g; generate for (g = 0; g < 2; g = g + 1) begin : c
  if (g == 0) begin : u paula_audio_channel_old o(.clk(clk), .clk7_en(1'b1), .cck(cck), .reset(reset), .aen(cw | gw[g]), .dmaena(dma), .reg_address_in(gw[g] ? 3'd5 : cr), .data(gw[g] ? gd[g] : cd), .volume(v[g]), .sample(s[g]), .intreq(i[g]), .intpen(p[g]), .dmareq(r[g]), .dmas(z[g]), .strhor(strhor)); end
  else begin : u paula_audio_channel o(.clk(clk), .clk7_en(1'b1), .cck(cck), .reset(reset), .aen(cw | gw[g]), .dmaena(dma), .reg_address_in(gw[g] ? 3'd5 : cr), .data(gw[g] ? gd[g] : cd), .volume(v[g]), .sample(s[g]), .intreq(i[g]), .intpen(p[g]), .dmareq(r[g]), .dmas(z[g]), .strhor(strhor)); end
  always @(posedge clk) begin if (strhor) begin l[g] = r[g]; zz[g] = z[g]; end p[g] <= (p[g] & ~ack[g]) | i[g]; age[g] = p[g] ? age[g] + 1 : 0; ack[g] <= age[g] == 100; if (i[g] && !p[g]) ni[g] = ni[g] + 1; end
  always @(posedge clk) #1 begin gw[g] = 0; if (h == 20 && cck && l[g]) begin gw[g] = 1; if (first[g] < 0) first[g] = ptr[g]; gd[g] = {ptr[g][7:0], 8'h11}; ptr[g] = zz[g] ? 100 : ptr[g] + 1; l[g] = 0; nw[g] = nw[g] + 1; end end
  initial begin ptr[g] = 50; ni[g] = 0; nw[g] = 0; first[g] = 0; age[g] = 0; end
end endgenerate
task w(input [3:1] a, input [15:0] d); begin @(posedge clk); while (!cck) @(posedge clk); #1 cw = 1; cr = a; cd = d; @(posedge clk); #1 cw = 0; end endtask
initial if ($test$plusargs("show")) $monitor("%0d h %0d dma %b old: state %0d dat %b irq %b p %b   new: state %0d dat %b irq %b p %b req %b", t, h, dma, c[0].u.o.audio_state, gw[0], i[0], p[0], c[1].u.o.audio_state, gw[1], i[1], p[1], r[1]);
integer k, on; initial begin
  if (!$value$plusargs("on=%d", on)) on = 200;
  repeat (4) @(posedge clk); reset = 0; w(2, 8); w(3, 300); w(4, 64);
  while (!(h == 30 && cck)) @(posedge clk); #1 dma = 1; repeat (2 * on) @(posedge clk); #1 dma = 0;
  repeat (2 * 227 * 40) @(posedge clk); $display("DMA on for %0d colour clocks, 40 lines later: old state %0d, %0d interrupts; new state %0d, %0d interrupts", on, c[0].u.o.audio_state, ni[0], c[1].u.o.audio_state, ni[1]);
  first[0] = -1; first[1] = -1; ni[0] = 0; ni[1] = 0; #1 dma = 1; repeat (2 * 227 * 60) @(posedge clk);
  $display("  the next sample (words 100 to 107): 60 lines later old plays word %0d, new %0d", c[0].u.o.datbuf[15:8], c[1].u.o.datbuf[15:8]);
  $finish; end
endmodule
