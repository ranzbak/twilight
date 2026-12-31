// natty_mix: rtl/audio/AudioMix.vhd with Natty's sums added behind it, in the
// same clock.  With Natty silent it gives what AudioMix gives, clock for clock
// (sim/natty/same.sh proves it).  So the first sum overflows as it does there,
// to 0 or -1 and not to the largest value; Natty's own addition does clip.
`default_nettype none
module natty_mix (
  input  wire               clk,
  input  wire signed [15:0] l1, l2, r1, r2,
  input  wire signed [19:0] l3, r3,
  output reg  signed [15:0] audio_l,
  output reg  signed [15:0] audio_r
);
  reg                toggle = 1'b0;
  wire signed [15:0] in1  = toggle ? r1 : l1;
  wire signed [15:0] in2  = toggle ? r2 : l2;
  wire signed [19:0] in3  = toggle ? r3 : l3;
  wire signed [16:0] old  = {in1[15], in1} + {in2[15], in2};
  wire signed [15:0] mix  = old[16] == old[15] ? old[15:0] : {16{old[16]}};
  wire signed [20:0] sum  = {{5{mix[15]}}, mix} + {in3[19], in3};
  wire signed [15:0] clip = sum[20:15] == {6{sum[20]}} ? sum[15:0] : {sum[20], {15{!sum[20]}}};
  always @(posedge clk) begin
    if (!toggle) audio_l <= clip; else audio_r <= clip;
    toggle <= !toggle;
  end
endmodule
`default_nettype wire
