/********************************************/
/* toccata_fifo.sv                          */
/* Toccata playback FIFO, 1024 bytes        */
/*                                          */
/* 2022-2026, ranzbak@gmail.com             */
/********************************************/

module toccata_fifo (
    input  wire         clk,
    input  wire         rst,
    input  wire         wr_en,      // ignored when full
    input  wire         rd_en,      // ignored when empty; data_out is valid the clock after
    input  wire  [7:0]  data_in,
    output logic [7:0]  data_out,
    output logic [10:0] level,      // bytes in the FIFO, 0 to 1023
    output logic        half_empty  // one clock: the level fell through the half
);

(* ram_style = "block" *)
logic [7:0] mem [1024];
logic [9:0] write_ptr, read_ptr;
logic [7:0] mem_q;
logic       armed;

wire push = wr_en && level != 11'd1023;
wire pop  = rd_en && level != 11'd0;

always_ff @(posedge clk) begin
    mem_q <= mem[read_ptr];
    if (push) mem[write_ptr] <= data_in;

    // Reads and writes close together at the half must not give a row of
    // interrupts: the flag is armed at 512 and given at 504.
    half_empty <= 1'b0;
    if (level == 11'd512)          armed <= 1'b1;
    else if (level[3:0] == 4'h7)   armed <= 1'b0;
    else if (level[3:0] == 4'h8) begin
        half_empty <= armed;
        armed      <= 1'b0;
    end

    if (push) write_ptr <= write_ptr + 10'd1;
    if (pop) begin
        read_ptr <= read_ptr + 10'd1;
        data_out <= mem_q;
    end
    if (push != pop) level <= level + {{10{pop}}, 1'b1};    // +1 or -1

    if (rst) begin
        write_ptr  <= '0;
        read_ptr   <= '0;
        level      <= '0;
        armed      <= 1'b0;
        half_empty <= 1'b0;
        data_out   <= '0;
    end
end

endmodule
