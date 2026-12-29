// maggie_draw: pixels in, memory out: maggie_tex and maggie_pix behind one interface (plan/maggie/README.md, "Pixels").
module maggie_draw #(
    parameter BILINEAR = 1,
    parameter BLEND = 1,
    parameter MIP = 1
) (
    input              clk,
    input              reset_n,
    // the batch: b_tex, b_top and mode bit 1 (depth test) on change only while idle, the rest while px_idle
    input      [31:0]  b_tex,
    input      [3:0]   b_top,
    input      [8:0]   b_mode,
    input      [23:0]  b_col,
    input              b_new,
    output             idle,
    output             px_idle,       // no pixel in the pipeline; its writes may still wait
    input              hurry,         // write what waits at once
    input              px_valid,
    output             px_ready,
    input              px_first,
    input      [31:0]  px_u,
    input      [31:0]  px_v,
    input      [3:0]   px_size,
    input      [7:0]   px_light,
    input      [15:0]  px_z,
    input      [31:0]  px_daddr,
    input      [31:0]  px_zaddr,
    // maggie_mem
    output             t_req_valid,
    output     [15:0]  t_req_wr,
    output     [31:0]  t_req_addr,
    output     [127:0] t_req_wdata,
    input              t_req_accept,
    input              t_resp_valid,
    input      [127:0] t_resp_rdata,
    output             z_req_valid,
    output     [15:0]  z_req_wr,
    output     [31:0]  z_req_addr,
    output     [127:0] z_req_wdata,
    input              z_req_accept,
    input              z_resp_valid,
    input      [127:0] z_resp_rdata,
    output             d_req_valid,
    output     [15:0]  d_req_wr,
    output     [31:0]  d_req_addr,
    output     [127:0] d_req_wdata,
    input              d_req_accept,
    input              d_resp_valid,
    input      [127:0] d_resp_rdata
);
reg rst = 1'b1;
always @(posedge clk) rst <= !reset_n;

wire         tex_room, pix_ready, flushing, empty, none;
wire         q_room, q_issue, q_valid, q_opaque;
wire [131:0] q_t8;
wire [8:0]   q_fx, q_fy;
wire [7:0]   q_light;
assign px_ready = tex_room && pix_ready;
wire         px_take = px_valid && px_ready;
assign idle = empty && !flushing;
assign px_idle = none && !flushing;

assign t_req_wr = 16'd0;
assign t_req_wdata = 128'd0;
assign t_req_addr[3:0] = 4'd0;
assign z_req_addr[3:0] = 4'd0;
assign d_req_addr[3:0] = 4'd0;

maggie_tex #(.BILINEAR(BILINEAR), .MIP(MIP)) u_tex (
    .clk(clk), .rst(rst), .b_new(b_new), .b_tex(b_tex[31:4]), .b_top(b_top), .b_bil(b_mode[0]), .b_clamp(b_mode[8]), .flushing(flushing),
    .px_take(px_take), .px_room(tex_room), .px_u(px_u), .px_v(px_v), .px_size(px_size), .px_light(px_light),
    .t_req_valid(t_req_valid), .t_req_line(t_req_addr[31:4]), .t_req_accept(t_req_accept),
    .t_resp_valid(t_resp_valid), .t_resp_rdata(t_resp_rdata),
    .q_room(q_room), .q_issue(q_issue), .q_valid(q_valid), .q_t8(q_t8), .q_fx(q_fx), .q_fy(q_fy), .q_opaque(q_opaque), .q_light(q_light));

maggie_pix #(.BILINEAR(BILINEAR), .BLEND(BLEND)) u_pix (
    .clk(clk), .rst(rst), .b_z(b_mode[1]), .b_nozw(b_mode[3]), .b_16(b_mode[2]), .b_add(b_mode[6]), .b_mul(b_mode[7]), .b_col(b_col),
    .px_take(px_take), .px_ready(pix_ready), .px_first(px_first), .px_z(px_z), .px_zaddr(px_zaddr), .px_daddr(px_daddr), .empty(empty), .no_pixel(none), .hurry(hurry),
    .q_room(q_room), .q_issue(q_issue), .q_valid(q_valid), .q_t8(q_t8), .q_fx(q_fx), .q_fy(q_fy), .q_opaque(q_opaque), .q_light(q_light),
    .z_req_valid(z_req_valid), .z_req_wr(z_req_wr), .z_req_line(z_req_addr[31:4]), .z_req_wdata(z_req_wdata), .z_req_accept(z_req_accept),
    .z_resp_valid(z_resp_valid), .z_resp_rdata(z_resp_rdata),
    .d_req_valid(d_req_valid), .d_req_wr(d_req_wr), .d_req_line(d_req_addr[31:4]), .d_req_wdata(d_req_wdata), .d_req_accept(d_req_accept),
    .d_resp_valid(d_resp_valid), .d_resp_rdata(d_resp_rdata));
endmodule
