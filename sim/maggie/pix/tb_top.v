// maggie_draw and maggie_lod side by side for tb.cpp
module tb_top #(parameter BILINEAR = 1, parameter BLEND = 1, parameter MIP = 1) (
    input clk, input reset_n,
    input [31:0] b_tex, input [3:0] b_top, input [8:0] b_mode, input [23:0] b_col, input b_new, output idle,
    input px_valid, output px_ready, input px_first, input [31:0] px_u, input [31:0] px_v, input [3:0] px_size, input [7:0] px_light,
    input [15:0] px_z, input [31:0] px_daddr, input [31:0] px_zaddr,
    output [2:0] req_valid, output [15:0] wr0, output [15:0] wr1, output [15:0] wr2,
    output [31:0] addr0, output [31:0] addr1, output [31:0] addr2,
    output [127:0] wd0, output [127:0] wd1, output [127:0] wd2,
    input [2:0] req_accept, input [2:0] resp_valid, input [127:0] rd0, input [127:0] rd1, input [127:0] rd2,
    input [31:0] lod_du, input [31:0] lod_dv, input [3:0] lod_size, input lod_mip, output [3:0] lod_level
);
wire px_idle;                  // not looked at here: ../unit
maggie_draw #(.BILINEAR(BILINEAR), .BLEND(BLEND), .MIP(MIP)) dut (
    .clk(clk), .reset_n(reset_n), .b_tex(b_tex), .b_top(b_top), .b_mode(b_mode), .b_col(b_col), .b_new(b_new), .idle(idle), .px_idle(px_idle), .hurry(1'b0),
    .px_valid(px_valid), .px_ready(px_ready), .px_first(px_first), .px_u(px_u), .px_v(px_v), .px_size(px_size), .px_light(px_light),
    .px_z(px_z), .px_daddr(px_daddr), .px_zaddr(px_zaddr),
    .t_req_valid(req_valid[0]), .t_req_wr(wr0), .t_req_addr(addr0), .t_req_wdata(wd0), .t_req_accept(req_accept[0]),
    .t_resp_valid(resp_valid[0]), .t_resp_rdata(rd0),
    .z_req_valid(req_valid[1]), .z_req_wr(wr1), .z_req_addr(addr1), .z_req_wdata(wd1), .z_req_accept(req_accept[1]),
    .z_resp_valid(resp_valid[1]), .z_resp_rdata(rd1),
    .d_req_valid(req_valid[2]), .d_req_wr(wr2), .d_req_addr(addr2), .d_req_wdata(wd2), .d_req_accept(req_accept[2]),
    .d_resp_valid(resp_valid[2]), .d_resp_rdata(rd2));
maggie_lod #(.MIP(MIP)) lod (.clk(clk), .du(lod_du), .dv(lod_dv), .size(lod_size), .mip(lod_mip), .level(lod_level));
endmodule
