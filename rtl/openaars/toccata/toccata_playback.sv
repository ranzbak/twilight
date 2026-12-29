/********************************************/
/* toccata_playback.sv                      */
/* Toccata sample clock and playback        */
/*                                          */
/* 2022-2026, ranzbak@gmail.com             */
/********************************************/

module toccata_playback #(
    parameter int CLK_FREQUENCY = 28_359_380
) (
    input  wire         clk,
    input  wire         rst,

    // AD1848 registers 8 and 9
    input  wire         pen,        // playback enabled
    input  wire         cen,        // capture enabled
    input  wire  [2:0]  freq_sel,
    input  wire         sm,         // 0 - mono, 1 - stereo
    input  wire         lc,         // 1 - companded, not supported: played as 8 bit
    input  wire         fmt,        // 0 - 8 bit unsigned, 1 - 16 bit two's complement, low byte first
    input  wire         css,        // crystal: 0 - 24.576 MHz, 1 - 16.9344 MHz

    output logic        tick,       // one clock per sample period, while pen or cen

    // FIFO
    output wire         rd_en,
    input  wire  [7:0]  data_in,
    input  wire  [10:0] level,

    output logic [15:0] ldata,
    output logic [15:0] rdata,
    output logic        busy,       // a sample is being read: ldata and rdata are changing
    output logic        underrun
);

// Clocks per sample, less one: the crystal's divider at our own clock
function automatic logic [12:0] period(input int div, input int crystal);
    return 13'((longint'(CLK_FREQUENCY) * div + longint'(crystal) / 2) / longint'(crystal) - 1);
endfunction

localparam int X0 = 24_576_000, X1 = 16_934_400;
localparam logic [15:0][12:0] PERIOD = {
    period(2560, X1),   // f   6.615 kHz
    period( 512, X1),   // e  33.075
    period( 384, X1),   // d  44.1
    period( 448, X1),   // c  37.8
    period( 768, X1),   // b  22.05
    period( 896, X1),   // a  18.9
    period(1536, X1),   // 9  11.025
    period(3072, X1),   // 8   5.5125
    period(2560, X0),   // 7   9.6
    period( 512, X0),   // 6  48
    period( 384, X0),   // 5  64, not supported by the AD1848
    period( 448, X0),   // 4  54.857, not supported by the AD1848
    period( 768, X0),   // 3  32
    period( 896, X0),   // 2  27.429
    period(1536, X0),   // 1  16
    period(3072, X0)    // 0   8
};

logic [12:0] count;
wire         run = pen | cen;

always_ff @(posedge clk) begin
    tick <= run && count == 0;
    if (!run || count == 0) count <= PERIOD[{css, freq_sel}];
    else                    count <= count - 13'd1;
`ifdef DEBUG
    if (!run || count == 0) count <= 13'd20;    // toccata_top_tb: samples in quick succession
`endif
end

// Every byte goes straight to its place in the sample:
//  8 bit mono L=R    8 bit stereo L, R
// 16 bit mono lo, hi  16 bit stereo L lo, L hi, R lo, R hi
logic       phase;                  // 0 - read the FIFO, 1 - store the byte
logic [1:0] index;                  // byte of the sample

wire       bit16 = fmt & ~lc;
wire [1:0] last  = {sm & bit16, sm | bit16};
wire       high  = ~bit16 | index[0];
wire       low   = ~bit16 | ~index[0];
wire       side  = bit16 ? index[1] : index[0];
wire       left  = ~sm | ~side;
wire       right = ~sm |  side;

assign rd_en = busy & ~phase;

always_ff @(posedge clk) begin
    if (busy) begin
        phase <= ~phase;
        if (phase) begin
            index <= index + 2'd1;
            if (index == last) busy <= 1'b0;
            if (left  & high) ldata[15:8] <= {data_in[7] ^ ~bit16, data_in[6:0]};
            if (right & high) rdata[15:8] <= {data_in[7] ^ ~bit16, data_in[6:0]};
            if (left  & low)  ldata[7:0]  <= bit16 ? data_in : 8'h00;
            if (right & low)  rdata[7:0]  <= bit16 ? data_in : 8'h00;
        end
    end else begin
        phase <= 1'b0;
        index <= 2'd0;
        if (tick) begin
            // Only whole samples; without one the AD1848 plays silence
            if (level > {9'd0, last}) begin
                busy     <= 1'b1;
                underrun <= 1'b0;
            end else begin
                ldata    <= '0;
                rdata    <= '0;
                underrun <= 1'b1;
            end
        end
    end
    if (rst | ~pen) begin
        busy     <= 1'b0;
        underrun <= 1'b0;
        ldata    <= '0;
        rdata    <= '0;
    end
end

endmodule
