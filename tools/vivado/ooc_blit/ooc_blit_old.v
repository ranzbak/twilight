// ooc_blit_old: rtg_blit + rtg_blit_ddr3 as minimig_virtual_top wires them
// (BLIT2 = 0), with rtg_blit2's ports: the "before" of run.tcl.
module ooc_blit_old (
    input          clk, reset_n, reg_we,
    input  [4:1]   a,
    input  [15:0]  d,
    output         busy,
    output [15:0]  status,
    input          cpu_wr_idle, hold,
    output         req_valid,
    output [15:0]  req_wr,
    output [31:0]  req_addr,
    output [127:0] req_wdata,
    input          req_accept, resp_valid,
    input  [127:0] resp_rdata
);
wire         rd_req, rd_ack, rd_valid, wr_req, wr_ack, fence, fence_ok, wr_idle;
wire [23:4]  rd_adr, wr_adr;
wire [15:0]  rd_dat, wr_be;
wire [127:0] wr_dat;
rtg_blit blt (
  .clk(clk), .reset_n(reset_n), .reg_we(reg_we), .a(a), .d(d), .busy(busy), .status(status),
  .rd_req(rd_req), .rd_adr(rd_adr), .rd_ack(rd_ack), .rd_valid(rd_valid), .rd_dat(rd_dat),
  .wr_req(wr_req), .wr_adr(wr_adr), .wr_dat(wr_dat), .wr_be(wr_be), .wr_ack(wr_ack),
  .fence(fence), .fence_ok(fence_ok), .wr_idle(wr_idle)
);
rtg_blit_ddr3 #(.BASE(4'hF)) bad (
  .clk(clk),
  .rd_req(rd_req), .rd_adr(rd_adr), .rd_ack(rd_ack), .rd_valid(rd_valid), .rd_dat(rd_dat),
  .wr_req(wr_req), .wr_adr(wr_adr), .wr_dat(wr_dat), .wr_be(wr_be), .wr_ack(wr_ack),
  .fence(fence), .fence_ok(fence_ok), .wr_idle(wr_idle), .cpu_wr_idle(cpu_wr_idle), .hold(hold),
  .req_valid(req_valid), .req_wr(req_wr), .req_addr(req_addr), .req_wdata(req_wdata),
  .req_accept(req_accept), .resp_valid(resp_valid), .resp_rdata(resp_rdata)
);
endmodule
