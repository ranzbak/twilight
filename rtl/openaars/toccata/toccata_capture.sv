/********************************************/
/* toccata_capture.sv                       */
/* Toccata DUMMY sound record: silence      */
/*                                          */
/* 2022-2026, ranzbak@gmail.com             */
/********************************************/

// There is no sound input.  A FIFO that exists only as a level fills at the
// sample rate, so a recording program gets its interrupts and reads silence.
module toccata_capture (
    input  wire        clk,
    input  wire        rst,
    input  wire        cen,        // capture enabled
    input  wire        tick,       // one clock per sample period
    input  wire        sm,         // 0 - mono, 1 - stereo
    input  wire        lc,
    input  wire        fmt,        // 0 - 8 bit unsigned, 1 - 16 bit
    input  wire        rd,         // one clock per byte read
    output wire  [7:0] data_out,
    output logic       half_full,  // one clock: the level rose over the half
    output wire        full
);

wire         bit16 = fmt & ~lc;
logic [10:0] level;
logic        over_half;

assign data_out = bit16 ? 8'h00 : 8'h80;
assign full     = level[10];                    // 1024

always_ff @(posedge clk) begin
    if (tick & cen & ~full)
        level <= level + (11'd1 << (2'(sm) + 2'(bit16)));
    else if (rd && level != 0)
        level <= level - 11'd1;

    over_half <= level > 11'd512;
    half_full <= level > 11'd512 && !over_half;

    if (rst) begin
        level     <= '0;
        over_half <= 1'b0;
        half_full <= 1'b0;
    end
end

endmodule
