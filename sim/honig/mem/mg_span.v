// The Honig unit's memory traffic for spans, for the speed legs of M04: not
// the pixel pipeline (M02), only what it asks for and when.  A group is 8
// pixels: tl texture lines, one depth line read and written, dl target lines
// written (1: 16 bit, 2: 32 bit).  8 clocks a group once its texture and depth
// are there; the reads run up to `ahead` groups in front, the finished lines of
// one more group may wait at the ports (a line buffer).  Plusargs:
//   +tl= +dl= +zoff=0 (no depth) +blend (the target is read too)
//   +far (depth and target from 5 MB on)   +ahead=   +same (texture, depth, target: other rows of the same bank)
`timescale 1ps / 1ps
module mg_span (
  input             clk, run,
  output     [2:0]  v,          // {d, z, t}
  output     [15:0] wr0, wr1, wr2,
  output     [31:0] a0, a1, a2,
  input      [2:0]  acc, resp
);
integer tl = 1, dl = 1, zl = 1, bl = 0, ahead = 8, pix = 8, done = 0, lines = 0;
integer t_ask = 0, t_got = 0, z_ask = 0, z_got = 0, d_ask = 0, d_got = 0, zw = 0, dw = 0, pt = 0;
// depth and target in the card's memory between the display's picture and the blitter's tests
reg [31:0] tb = 32'h48000000, zb = 32'h40401000, db = 32'h40602000;
task setup;
  begin
    if (!$value$plusargs("tl=%d", tl)) tl = 1;
    if (!$value$plusargs("dl=%d", dl)) dl = 1;
    if (!$value$plusargs("zl=%d", zl)) zl = 1;
    if (!$value$plusargs("ahead=%d", ahead)) ahead = 8;
    if (!$value$plusargs("pix=%d", pix)) pix = 8;    // clocks a group
    bl = $test$plusargs("blend") ? dl : 0;
    if ($test$plusargs("far")) begin zb = 32'h40501000; db = 32'h40602000; end   // a picture of over 4 MB lies before them
    if ($test$plusargs("same")) begin zb = 32'h40400000; db = 32'h40600000; end
  end
endtask
// the texture: 256 lines (a 64 x 128 DXT1 texture's rows) in an order that jumps
function [31:0] ta(input integer n); ta = tb + 16 * ((n * 37) % 4096); endfunction
wire zwr = zw < done * zl, dwr = dw < done * dl;
assign v = {run && (dwr || (bl != 0 && d_ask < (done + ahead) * bl)),
            run && (zwr || (z_ask < (done + ahead) * zl)),
            run && t_ask < (done + ahead) * tl};
assign wr0 = 16'd0, wr1 = zwr ? 16'hFFFF : 16'd0, wr2 = dwr ? 16'hFFFF : 16'd0;
assign a0 = ta(t_ask);
assign a1 = zb + 16 * ((zwr ? zw : z_ask) % 65536);
assign a2 = db + 16 * ((dwr ? dw : d_ask) % 65536);
always @(posedge clk) if (run) begin
  if (acc[0]) t_ask <= t_ask + 1;
  if (acc[1]) if (zwr) zw <= zw + 1; else z_ask <= z_ask + 1;
  if (acc[2]) if (dwr) dw <= dw + 1; else d_ask <= d_ask + 1;
  if (resp[0]) t_got <= t_got + 1;
  if (resp[1]) z_got <= z_got + 1;
  if (resp[2]) d_got <= d_got + 1;
  lines <= lines + acc[0] + acc[1] + acc[2];
  if (t_got >= (done + 1) * tl && z_got >= (done + 1) * zl && (bl == 0 || d_got >= (done + 1) * bl) &&
      done * zl - zw <= zl && done * dl - dw <= dl) begin
    if (pt >= pix - 1) begin pt <= 0; done <= done + 1; end
    else pt <= pt + 1;
  end
end
endmodule
