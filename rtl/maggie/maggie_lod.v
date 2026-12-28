// maggie_lod: the mip level of a job (doc/maggie.md): 24 - floor(log2(max(|dU|, |dV|))), limited to 5 .. size, in 2 clocks.
module maggie_lod #(
    parameter MIP = 1
) (
    input             clk,
    input      [31:0] du,
    input      [31:0] dv,
    input      [3:0]  size,      // TEXMIP bits 3-0
    input             mip,       // TEXMIP bit 4
    output reg [3:0]  level
);
// {|d| >= 2^19, 2^18, 2^17, 2^16, 2^15}: for d < 0, |d| = ~d + 1 reaches 2^k from ~d = 2^k - 1 on
reg [5:0] ru, rv;                // {any bit from 19 up, bits 18-15} of d or ~d; bit 0: d < 0 and all lower bits of ~d are 1
reg [3:0] s;
reg       m;
wire [31:0] xu = du ^ {32{du[31]}};
wire [31:0] xv = dv ^ {32{dv[31]}};
function [4:0] reach(input [5:0] r);
    reach = {r[5] || (&r[4:0]), r[5] || r[4] || (&r[3:0]), r[5] || (|r[4:3]) || (&r[2:0]),
             r[5] || (|r[4:2]) || (&r[1:0]), |r};
endfunction
wire [4:0] g = reach(ru) | reach(rv);
wire [3:0] l = g[4] ? 4'd5 : g[3] ? 4'd6 : g[2] ? 4'd7 : g[1] ? 4'd8 : g[0] ? 4'd9 : 4'd10;
always @(posedge clk) begin
    ru <= {|xu[31:19], xu[18:15], du[31] && (&xu[14:0])};
    rv <= {|xv[31:19], xv[18:15], dv[31] && (&xv[14:0])};
    s  <= size;
    m  <= mip;
    level <= (MIP != 0 && m && l < s) ? l : s;
end
endmodule
