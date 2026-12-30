// EAGA: YUV to RGB, BT.601 with Y 16..235 (plan/complete/eaga.md, section 1).
//
//   R = 1.164 (Y - 16) + 1.596 (V - 128)
//   G = 1.164 (Y - 16) - 0.813 (V - 128) - 0.391 (U - 128)
//   B = 1.164 (Y - 16)                   + 2.018 (U - 128)
//
// Another matrix (BT.709) is another set of these five numbers, in 1/256.
// Y, U and V come with their registers outside (eaga_unpack); three steps of en
// later r, g and b, unclamped, in 1/256.
`default_nettype none
module eaga_yuv #(
  parameter signed [10:0] CY = 11'sd298, CRV = 11'sd409, CGU = -11'sd100, CGV = -11'sd208, CBU = 11'sd517
) (
  input  wire       clk,
  input  wire       en,
  input  wire [7:0] y, u, v,
  output wire [7:0] r, g, b
);
  reg signed [7:0]  u1, v1, u2;
  reg signed [18:0] py, r2, b2, g2, r3, b3, g3;
  (* use_dsp = "yes" *) wire signed [18:0] m_y  = CY  * $signed({1'b0, y});
  (* use_dsp = "yes" *) wire signed [18:0] m_rv = CRV * v1;
  (* use_dsp = "yes" *) wire signed [18:0] m_bu = CBU * u1;
  (* use_dsp = "yes" *) wire signed [18:0] m_gv = CGV * v1;
  (* use_dsp = "yes" *) wire signed [18:0] m_gu = CGU * u2;
  always @(posedge clk) if (en) begin
    u1 <= {!u[7], u[6:0]};
    v1 <= {!v[7], v[6:0]};
    py <= m_y + 19'sd128 - 16 * CY;
    r2 <= py + m_rv;
    b2 <= py + m_bu;
    g2 <= py + m_gv;
    u2 <= u1;
    r3 <= r2;
    b3 <= b2;
    g3 <= g2 + m_gu;
  end
  function [7:0] clamp(input signed [18:0] x);
    clamp = x[18] ? 8'h00 : x[17:16] != 2'b00 ? 8'hFF : x[15:8];
  endfunction
  assign r = clamp(r3);
  assign g = clamp(g3);
  assign b = clamp(b3);
endmodule
`default_nettype wire
