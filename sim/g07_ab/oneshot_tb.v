// A sample of 6 words played once, as a ProTracker player does it: DMA on, and some lines later the pointer and length of the repeat: one word of silence (length 1,
// word 200) or a loop (+rep=n).  Prints the words that are heard, their first and second byte, with the old and the new channel.
`timescale 1ns/1ps
module oneshot_tb;
reg clk = 0; always #5 clk = ~clk; reg cck = 0; always @(posedge clk) cck <= ~cck; reg reset = 1, dma = 0; reg [7:0] h = 0; wire strhor = h == 13 && cck; always @(posedge clk) if (cck) h <= h == 226 ? 0 : h + 1;
reg cw = 0; reg [3:1] cr = 0; reg [15:0] cd = 0; integer lcp = 1, rep = 1, per = 428, len = 6;
genvar g; generate for (g = 0; g < 2; g = g + 1) begin : c
  reg gw = 0, l = 0, z = 0; reg [15:0] gd = 0; integer ptr = 50; wire r, zz; wire [7:0] s; reg [7:0] s1 = 0; reg [8*400-1:0] out; 
  if (g == 0) begin : u paula_audio_channel_old o(.clk(clk), .clk7_en(1'b1), .cck(cck), .reset(reset), .aen(cw | gw), .dmaena(dma), .reg_address_in(gw ? 3'd5 : cr), .data(gw ? gd : cd), .volume(), .sample(s), .intreq(), .intpen(1'b0), .dmareq(r), .dmas(zz), .strhor(strhor)); end
  else begin : u paula_audio_channel o(.clk(clk), .clk7_en(1'b1), .cck(cck), .reset(reset), .aen(cw | gw), .dmaena(dma), .reg_address_in(gw ? 3'd5 : cr), .data(gw ? gd : cd), .volume(), .sample(s), .intreq(), .intpen(1'b0), .dmareq(r), .dmas(zz), .strhor(strhor)); end
  always @(posedge clk) begin if (strhor) begin l = r; z = zz; end end
  always @(posedge clk) #1 begin gw = 0; if (h == 20 && cck && l) begin gw = 1; gd = {ptr[7:0], ptr[7:0] | 8'h80}; ptr = z ? lcp : ptr + 1; l = 0; end end
  initial out = ""; always @(negedge clk) if (!reset) begin s1 <= s; if (s != s1) out = {out[8*380-1:0], " ", 8'd48 + s[6:0] / 8'd10, 8'd48 + s[6:0] % 8'd10, s[7] ? "b" : "a"}; end
end endgenerate
task w(input [3:1] a, input [15:0] d); begin @(posedge clk); while (!cck) @(posedge clk); #1 cw = 1; cr = a; cd = d; @(posedge clk); #1 cw = 0; end endtask
initial begin if ($value$plusargs("rep=%d", rep)); if ($value$plusargs("len=%d", len)); if ($value$plusargs("per=%d", per)); repeat (4) @(posedge clk); reset = 0; w(2, len); w(3, per); w(4, 64); dma = 1;
  repeat (2 * 227 * 4) @(posedge clk); lcp = 40; w(2, rep); repeat (2 * 2 * per * (len + 2 * rep + 1)) @(posedge clk);
  $display("sample of %0d words, then a repeat of %0d (words 40..), period %0d:\n  old:%0s\n  new:%0s", len, rep, per, c[0].out, c[1].out); $finish; end
endmodule
