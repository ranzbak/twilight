# scroll_sketch.py <copy of denise_bitplanes.v> 0: proves a cause, not a finished repair.  As on the real chip a word waits until the counter meets BPLCON1 (ours works out a delay)
import sys,re
f,C=sys.argv[1:3]; s=open(f).read()
i=s.index('// pixels the planes'); 
s=s[:i]+'''
wire [7:0] s1 = {bplcon1[11:10],bplcon1[3:0],bplcon1[9:8]}, s2 = {bplcon1[15:14],bplcon1[7:4],bplcon1[13:12]};
wire [5:0] m0 = fmode[1:0]==2'b00 ? 6'd15 : fmode[1:0]==2'b11 ? 6'd63 : 6'd31;
wire [5:0] m = shres ? m0 >> 2 : hires ? m0 >> 1 : m0;
wire [5:0] t = hpos[5:0] - 6'd%s;
reg p1, p2; reg [1:0] u1, u2;
wire h1 = (load | p1) && ((t ^ s1[7:2]) & m) == 0, h2 = (load | p2) && ((t ^ s2[7:2]) & m) == 0;
reg [63:0] w[8:1];
wire [63:0] d[8:1];
assign d[1] = load ? bpl1dat : w[1]; assign d[2] = load ? bpl2dat : w[2]; assign d[3] = load ? bpl3dat : w[3]; assign d[4] = load ? bpl4dat : w[4];
assign d[5] = load ? bpl5dat : w[5]; assign d[6] = load ? bpl6dat : w[6]; assign d[7] = load ? bpl7dat : w[7]; assign d[8] = load ? bpl8dat : w[8];
integer k;
always @(posedge clk) if (clk7_en) begin
  p1 <= (load | p1) & ~h1; p2 <= (load | p2) & ~h2;
  if (h1) u1 <= s1[1:0];
  if (h2) u2 <= s2[1:0];
  if (load) for (k = 1; k < 9; k = k + 1) w[k] <= d[k];
end
wire       bpl_shift = shres ? 1'b1 : hires ? (~c1 ^ c3) : (~c1 & ~c3);
reg  [6:0] cnt1 = 7'd64, cnt2 = 7'd64;
always @(posedge clk) begin
  if (h1 && !c1 && !c3) cnt1 <= 7'd0; else if (bpl_shift && !cnt1[6]) cnt1 <= cnt1 + 7'd1;
  if (h2 && !c1 && !c3) cnt2 <= 7'd0; else if (bpl_shift && !cnt2[6]) cnt2 <= cnt2 + 7'd1;
end
genvar g;
generate for (g = 1; g < 9; g = g + 1) begin : pl
denise_bitplane_shifter sh (.clk(clk), .clk7_en(clk7_en), .c1(c1), .c3(c3), .load(g[0] ? h1 : h2), .hires(hires), .shres(shres), .fmode(fmode[1:0]), .aga(aga),
  .cnt(g[0] ? cnt1 : cnt2), .data_in(d[g]), .scroll({6'd0, g[0] ? u1 : u2}), .out(bpldata[g]));
end endgenerate
endmodule
''' % C
open(f,'w').write(s)
