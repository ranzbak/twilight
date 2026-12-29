/********************************************/
/* toccata_volume.sv                        */
/* Toccata sound volume attenuation         */
/*                                          */
/* 2022-2026, ranzbak@gmail.com             */
/********************************************/

module toccata_volume (
    input  wire                clk,
    input  wire                rst,
    input  wire                hold,                // the inputs are changing
    input  wire signed  [15:0] audio_in_left,
    input  wire signed  [15:0] audio_in_right,
    input  wire         [5:0]  attenuation_left,    // steps of 1.5 dB
    input  wire                mute_left,
    input  wire         [5:0]  attenuation_right,
    input  wire                mute_right,
    output logic signed [15:0] audio_out_left,
    output logic signed [15:0] audio_out_right
);

// 32768 * 10^(-1.5 n / 20).  A constant function, not an initial block: Vivado
// drops an initial block whose values depend on each other (Synth 8-311), and
// the card then played everything at full volume.
typedef logic [63:0][16:0] factors_t;
function automatic factors_t make_factors();
    longint v = 64'd32768 << 16;                    // 16 more bits against rounding
    for (int i = 0; i < 64; i++) begin
        make_factors[i] = 17'((v + 32768) >>> 16);
        v = (v * 27571) >>> 15;                     // 0.8414 = -1.5 dB
    end
endfunction
localparam factors_t FACTORS = make_factors();

// One multiplier for both sides in turn
logic               side, side_a, side_p;
logic signed [15:0] a;
logic signed [17:0] b;
(* use_dsp = "yes" *)
logic signed [33:0] p;

wire [5:0] attenuation = side ? attenuation_right : attenuation_left;
wire       mute        = side ? mute_right        : mute_left;

always_ff @(posedge clk) begin
    if (!hold) begin
        side   <= ~side;
        side_a <= side;
        a      <= side ? audio_in_right : audio_in_left;
        b      <= mute ? 18'sd0 : {1'b0, FACTORS[attenuation]};
    end
    p      <= a * b;
    side_p <= side_a;
    if (side_p) audio_out_right <= p[30:15];
    else        audio_out_left  <= p[30:15];

    if (rst) begin
        side            <= 1'b0;
        audio_out_left  <= '0;
        audio_out_right <= '0;
    end
end

endmodule
