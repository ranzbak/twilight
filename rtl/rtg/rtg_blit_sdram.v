// rtg_blit_sdram: rtg_blit's line port onto sdram_ctrl's bl_* port
// (findings/rtg-review/r8-blitter.md).  The only SDRAM-specific part of R8
// outside sdram_ctrl: the video memory is the first Zorro III board, SDRAM
// $1000000 (TG68K.vhd ramaddr, sel_z3ram), with its bank bit
// A23 ^ (A22 | A21) and, with STRIPE (minimig_virtual_top.v RTG_STRIPE, at
// least 4), that bank bit and bit STRIPE swapped -- the CPU's mapping and
// rtg_addr_mangled's.  A DDR3 frame buffer swaps this file, not rtg_blit.v.
// Requests, acknowledges, data and the ordering signals pass straight through.
module rtg_blit_sdram #(
    parameter STRIPE = 8
) (
    input  [23:4] rd_ofs,
    input  [23:4] wr_ofs,
    input  [15:0] wr_be,
    output [25:4] rd_adr,
    output [25:4] wr_adr,
    output [15:0] wr_dqm
);

function [25:4] map(input [23:4] o);
    reg       b;
    reg [25:4] m;
    begin
        b = o[23] ^ (o[22] | o[21]);
        m = {2'b01, b, o[22:4]};
        if (STRIPE != 0) begin
            m[23]     = o[STRIPE];
            m[STRIPE] = b;
        end
        map = m;
    end
endfunction

assign rd_adr = map(rd_ofs);
assign wr_adr = map(wr_ofs);
assign wr_dqm = ~wr_be;

endmodule
