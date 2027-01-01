// rtg_blit_ddr3: rtg_blit's line port onto the DDR3 island's rtg_* port
// (ddr3_sched p2; findings/rtg-review/rtg-ddr3.md).  The DDR3 counterpart of
// rtg_blit_sdram + sdram_ctrl's bl_* side.
//
// The video memory is the 16 MB window at DDR3 {BASE, 24'h0}.
//   writes  posted: wr_ack on accept.  The controller orders every later read
//           of the line (any port) after it, so done (wr_idle) needs no more.
//   reads   up to four in flight; the 128-bit lines go to a 4-line FIFO and
//           out as 8 beats, word 0 first, as rtg_blit wants.
//   p2's acknowledge means a read's data or a posted write's ack, which can
//           come in either order when both are pending, so they never are:
//           no read while a write ack is pending, no write while a read is out.
//           rtg_blit never mixes them anyway (reads in S_RD, writes in S_WR).
//   fence   CPU writes made before the blit are in the controller: the CPU's
//           DDR3 path (ddr3_fastram) has no write pending.
// The 68040's cache and ddr3_fastram's second-level cache are not this
// module's business: the window is cache-inhibited in ddr3_fastram, the
// driver pushes the 68040's data cache before a blit.
module rtg_blit_ddr3 #(
    parameter [3:0] BASE = 4'hF
) (
    input              clk,   // no CPU reset: the counters must follow what is in flight
    // rtg_blit's line port
    input              rd_req,
    input      [23:4]  rd_adr,
    output             rd_ack,
    output             rd_valid,
    output     [15:0]  rd_dat,
    input              wr_req,
    input      [23:4]  wr_adr,
    input      [127:0] wr_dat,
    input      [15:0]  wr_be,
    output             wr_ack,
    input              fence,
    output             fence_ok,
    output             wr_idle,
    input              cpu_wr_idle,  // ddr3_fastram: no CPU write pending
    input              hold,         // rtg_fetch_ddr3: the scan-out FIFO is low, no new request
    // ddr3_top rtg_*
    output             req_valid,
    output     [15:0]  req_wr,
    output     [31:0]  req_addr,
    output     [127:0] req_wdata,
    input              req_accept,
    input              resp_valid,
    input      [127:0] resp_rdata,
    input              mem_rst       // 1: the DDR3 controller is in reset and answers nothing it was asked before
);
reg        wpend = 1'b0;   // a write's ack still to come
reg  [2:0] rout  = 3'd0;   // reads taken, data not back yet
reg  [2:0] rcnt  = 3'd0;   // reads taken, not yet delivered
wire       rd_go = rd_req && !wpend && !rcnt[2] && !hold;
wire       wr_go = wr_req && rout == 3'd0 && !rd_req && !hold;
wire       take  = req_valid && req_accept;
wire       rret  = resp_valid && !wpend;

assign req_valid = rd_go || wr_go;
assign req_wr    = rd_go ? 16'h0000 : wr_be;
assign req_addr  = {4'd0, BASE, rd_go ? rd_adr : wr_adr, 4'b0000};
assign req_wdata = wr_dat;
assign rd_ack    = take && rd_go;
assign wr_ack    = take && !rd_go;
assign wr_idle   = !wpend;
assign fence_ok  = cpu_wr_idle;

// the read FIFO and the beats
reg [127:0] rmem [0:3];
reg [1:0]   wp = 2'd0, rp = 2'd0;
reg [2:0]   beat = 3'd0;
wire        have = wp != rp;
wire        pop  = have && beat == 3'd7;
always @(posedge clk) begin
    if (rret) begin
        rmem[wp] <= resp_rdata;
        wp       <= wp + 2'd1;
    end
    if (have) beat <= beat + 3'd1;
    if (pop)  rp   <= rp + 2'd1;
    // as a case, so an unknown resp_valid before the island's reset (sim) leaves it alone
    case ({rd_ack, rret})
        2'b10: rout <= rout + 3'd1;
        2'b01: rout <= rout - 3'd1;
        default: ;
    endcase
    rcnt <= rcnt + {2'd0, rd_ack} - {2'd0, pop};
    if (wr_ack)               wpend <= 1'b1;
    else if (resp_valid)      wpend <= 1'b0;
    if (mem_rst) begin
        wp    <= 2'd0;
        rp    <= 2'd0;
        beat  <= 3'd0;
        rout  <= 3'd0;
        rcnt  <= 3'd0;
        wpend <= 1'b0;
    end
end
wire [127:0] line = rmem[rp];
assign rd_valid = have;
assign rd_dat   = line[{beat, 4'b0000} +: 16];

endmodule
