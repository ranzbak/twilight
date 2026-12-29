/********************************************/
/* toccata.sv                               */
/* Toccata sound card                       */
/*                                          */
/* 2022-2026, ranzbak@gmail.com             */
/********************************************/

/*
 * The Toccata board consists of: GALs for ZBus AutoConfig(tm) glue, GALs
 * that interface the FIFO chips and the audio codec chip to the ZBus,
 * an AD1848 (or AD1845), and 2 Integrated Device Technology 7202LA
 * (1024x9bit FIFO) chips.
 *
 * The registers behave as in UAE's emulation (sndboard.cpp), which is what the
 * Amiga drivers are tested with, and as in the AD1848 data sheet where UAE
 * simplifies: the volume steps of 1.5 dB, unsigned 8-bit samples, silence and
 * the PUR bit on an underrun.  sim/toccata/run.sh checks them.
 */

module toccata #(
    parameter int CLK_FREQUENCY = 28_359_380
) (
    input  wire         clk,
    input  wire         rst,
    input  wire         hsync,
    // Zorro II interface
    input  wire  [15:0] data_in,
    output logic [15:0] data_out,
    input  wire  [15:1] addr,
    input  wire         rd,
    input  wire         hwr,
    input  wire         lwr,
    input  wire         sel,
    output logic        toc_int,    // Toccata interrupt active high
    // Audio output
    output wire  [15:0] out_left,
    output wire  [15:0] out_right
);

// Address decoder, addr[14], addr[13], addr[11]
localparam logic [2:0] CODEC_STATUS = 3'b000;   // $0000      board status
localparam logic [2:0] CODEC_FIFO   = 3'b010;   // $2000      FIFO, any byte
localparam logic [2:0] CODEC_REG_1  = 3'b110;   // $6001 odd  AD1848 index
localparam logic [2:0] CODEC_REG_2  = 3'b111;   // $6801 odd  AD1848 data

// Board status, written.  A driver plays with: 2 (reset), 1 (active, empties
// the FIFO), $11, first samples in the FIFO, $95, and PEN in AD1848 register 9.
localparam int STATUS_RESET         = 1;
localparam int STATUS_FIFO_CODEC    = 2;        // In NetBSD driver TOC_MAGIC
localparam int STATUS_FIFO_RECORD   = 3;
localparam int STATUS_FIFO_PLAY     = 4;
localparam int STATUS_RECORD_INTENA = 6;
localparam int STATUS_PLAY_INTENA   = 7;

// ---------------------------------------------------------------------------
// Bus.  An access lasts several clocks; it counts once, at its start.
// ---------------------------------------------------------------------------
wire [2:0] region = {addr[14], addr[13], addr[11]};
wire       rd_act = sel & rd;
wire       hw_act = sel & hwr;
wire       lw_act = sel & lwr;
logic      rd_last, hw_last, lw_last;
always_ff @(posedge clk) {rd_last, hw_last, lw_last} <= {rd_act, hw_act, lw_act};
wire       rd_start = rd_act & ~rd_last;
wire       hw_start = hw_act & ~hw_last;
wire       lw_start = lw_act & ~lw_last;

wire       status_wr    = (hw_start | lw_start) && region == CODEC_STATUS;
wire       status_rd    = rd_start && region == CODEC_STATUS;
wire       fifo_wr      = (hw_start | lw_start) && region == CODEC_FIFO;
wire       fifo_rd      = rd_start && region == CODEC_FIFO;
wire       index_wr     = lw_start && region == CODEC_REG_1;
wire       reg_wr       = lw_start && region == CODEC_REG_2;
wire [7:0] status_in    = lwr ? data_in[7:0] : data_in[15:8];
wire       status_reset = status_wr && status_in[STATUS_RESET];
wire       card_clear   = status_reset || (status_wr && status_in == 8'h01);

// ---------------------------------------------------------------------------
// AD1848 registers: all 16 in LUT RAM, and the ones the hardware needs copied
// into flip-flops
// ---------------------------------------------------------------------------
function automatic logic [7:0] reset_value(input logic [3:0] i);
    case (i)
        4'd2, 4'd3, 4'd4, 4'd5: return 8'h80;   // aux inputs, muted
        4'd6, 4'd7:             return 8'h80;   // DAC volume, muted
        4'd9:                   return 8'h10;   // interface configuration
        4'd12:                  return 8'h0a;   // revision, read only
        default:                return 8'h00;
    endcase
endfunction

(* ram_style = "distributed" *)
logic [7:0] codec_ram [16];
logic [7:0] codec_index;
logic [4:0] fill = 5'd0;                        // after a reset the RAM takes 16 clocks
wire        filling = ~fill[4];

always_ff @(posedge clk) begin
    if (rst)          fill <= 5'd0;
    else if (filling) fill <= fill + 5'd1;
    if (filling | (reg_wr && codec_index[3:0] != 4'd12))
        codec_ram[filling ? fill[3:0] : codec_index[3:0]] <= filling ? reset_value(fill[3:0]) : data_in[7:0];
end

logic [6:0] volume_left, volume_right;          // 6, 7: mute, attenuation
logic [6:0] format;                             // 8
logic       pen, cen;                           // 9: playback, capture enabled
wire        css = format[0], sm = format[4], lc = format[5], fmt = format[6];

always_ff @(posedge clk) begin
    if (index_wr) codec_index <= data_in[7:0];
    if (reg_wr) case (codec_index[3:0])
        4'd6: volume_left  <= {data_in[7], data_in[5:0]};
        4'd7: volume_right <= {data_in[7], data_in[5:0]};
        4'd8: format       <= data_in[6:0];
        4'd9: {cen, pen}   <= data_in[1:0];
        default: ;
    endcase
    if (status_reset) {cen, pen} <= 2'b00;
    if (rst) begin
        codec_index  <= 8'h40;
        volume_left  <= 7'h40;
        volume_right <= 7'h40;
        format       <= '0;
        {cen, pen}   <= 2'b00;
    end
end

// Autocalibration: 50 lines from every write of register 9 with ACAL set, with
// the in-progress bit (ACI) on for part of them.  Drivers wait for it to go on
// and off again, also when ACAL was set before.
logic [5:0] calibration;
logic       hsync_last;
wire        aci = calibration > 6'd10 && calibration < 6'd30;
always_ff @(posedge clk) begin
    hsync_last <= hsync;
    if (hsync && !hsync_last && calibration != 0) calibration <= calibration - 6'd1;
    if (reg_wr && codec_index[3:0] == 4'd9 && data_in[3]) calibration <= 6'd50;
    if (rst) calibration <= '0;
end

logic       underrun;
wire        overrun;
logic [7:0] codec_reg;
always_comb begin
    codec_reg = codec_ram[codec_index[3:0]];
    case (codec_index[3:0])
        4'd9:  codec_reg[1:0] = {cen, pen};
        4'd11: codec_reg[7:5] = {overrun, underrun, aci};
        default: ;
    endcase
end

// ---------------------------------------------------------------------------
// Playback: FIFO, sample clock, volume
// ---------------------------------------------------------------------------
logic [7:0]  status;
logic        second;                            // the low byte of a word write
logic [7:0]  second_byte, fifo_in, fifo_out;
logic        fifo_push, fifo_pop, half_empty, fifo_rst;
logic [10:0] fifo_level;
logic        tick, sample_busy;
logic [15:0] sample_left, sample_right;

always_ff @(posedge clk) begin
    fifo_rst    <= rst | card_clear;
    second      <= fifo_wr & hw_start & lw_start;
    second_byte <= data_in[7:0];
    fifo_push   <= (fifo_wr | second) & status[STATUS_FIFO_PLAY];
    fifo_in     <= second ? second_byte : hw_start ? data_in[15:8] : data_in[7:0];
end

toccata_fifo my_fifo (
    .clk(clk),
    .rst(fifo_rst),
    .wr_en(fifo_push),
    .rd_en(fifo_pop),
    .data_in(fifo_in),
    .data_out(fifo_out),
    .level(fifo_level),
    .half_empty(half_empty)
);

toccata_playback #(
    .CLK_FREQUENCY(CLK_FREQUENCY)
) my_playback (
    .clk(clk),
    .rst(rst),
    .pen(pen),
    .cen(cen),
    .freq_sel(format[3:1]),
    .sm(sm),
    .lc(lc),
    .fmt(fmt),
    .css(css),
    .tick(tick),
    .rd_en(fifo_pop),
    .data_in(fifo_out),
    .level(fifo_level),
    .ldata(sample_left),
    .rdata(sample_right),
    .busy(sample_busy),
    .underrun(underrun)
);

toccata_volume my_volume (
    .clk(clk),
    .rst(rst),
    .hold(sample_busy),
    .audio_in_left(sample_left),
    .audio_in_right(sample_right),
    .attenuation_left(volume_left[5:0]),
    .mute_left(volume_left[6]),
    .attenuation_right(volume_right[5:0]),
    .mute_right(volume_right[6]),
    .audio_out_left(out_left),
    .audio_out_right(out_right)
);

// ---------------------------------------------------------------------------
// Recording, a dummy
// ---------------------------------------------------------------------------
logic [7:0] capture_data;
logic       capture_half;
toccata_capture my_capture (
    .clk(clk),
    .rst(fifo_rst),
    .cen(cen),
    .tick(tick),
    .sm(sm),
    .lc(lc),
    .fmt(fmt),
    .rd(fifo_rd & status[STATUS_FIFO_RECORD]),
    .data_out(capture_data),
    .half_full(capture_half),
    .full(overrun)
);

// ---------------------------------------------------------------------------
// Board status and interrupts.  A half flag stays until the FIFO is written
// (playback) or read (recording).  Reading the status takes the interrupt
// away, and the next sample gives it again if the flag is still there.
// ---------------------------------------------------------------------------
logic play_half, record_half;                   // the flags
logic play_irq, record_irq;                     // the interrupts
wire  running = (pen | cen) & status[STATUS_FIFO_CODEC];

always_ff @(posedge clk) begin
    if (fifo_wr) {play_half, play_irq}     <= 2'b00;
    if (fifo_rd) {record_half, record_irq} <= 2'b00;
    if (status_rd) {play_irq, record_irq}  <= 2'b00;

    if (half_empty)   play_half   <= 1'b1;
    if (capture_half) record_half <= 1'b1;
    if (running & (half_empty | (tick & play_half & ~fifo_wr))
        & status[STATUS_FIFO_PLAY] & status[STATUS_PLAY_INTENA])     play_irq   <= 1'b1;
    if (running & (capture_half | (tick & record_half & ~fifo_rd))
        & status[STATUS_FIFO_RECORD] & status[STATUS_RECORD_INTENA]) record_irq <= 1'b1;

    if (status_wr) status <= status_reset ? 8'h00 : status_in;
    if (rst) status <= '0;
    if (rst | card_clear) {play_half, record_half, play_irq, record_irq} <= 4'b0000;

    toc_int <= play_irq | record_irq;
end

// ---------------------------------------------------------------------------
// Read data, 0 when not selected: it is ORed onto the bus
// ---------------------------------------------------------------------------
wire [7:0] irq_status = {~(play_irq | record_irq), 3'b000, play_irq, record_irq, 2'b00};
always_ff @(posedge clk) begin
    if (rst | ~sel) data_out <= '0;
    else if (status_rd) data_out <= {2{irq_status}};    // held: the read clears it
    else if (fifo_rd)   data_out <= {2{capture_data}};
    else if (rd_act && region == CODEC_REG_1) data_out <= {8'h00, codec_index};
    else if (rd_act && region == CODEC_REG_2) data_out <= {8'h00, codec_reg};
end

endmodule
