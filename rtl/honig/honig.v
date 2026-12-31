// honig: the Honig 3D engine, a span unit compatible with Apollo's Maggie 3D (plan/honig/README.md, doc/honig.md): register writes in, 16-byte lines out.
//
//   honig_regs -> honig_span -> honig_draw (honig_tex, honig_pix) -> honig_mem -> the rtg port of ddr3_top, shared with rtg_blit2
//
// honig_draw's idle says that its writes are accepted; they can still wait in honig_mem, whose clients have no order between them.
// So the status, and a job that may read what the last one drew, wait for honig_mem's queues too.
module honig #(
    parameter BILINEAR  = 1,
    parameter BLEND     = 1,
    parameter MIP       = 1,
    parameter ACC_DSP   = "yes",
    parameter SIZE_LOG2 = 27,       // z3ram3_size_log2
    parameter EXTRA     = 3         // ddr3_extra_boards
) (
    input              clk,         // clk_114
    input              reset_n,
    // CPU (README.md, "Registers")
    input              reg_we,
    input              reg_long,
    input      [5:1]   reg_a,
    input      [31:0]  reg_d,
    output             reg_busy,
    output     [15:0]  reg_q,
    output             busy,
    // Copper (honig_regs.v)
    input              x_tgl,
    input              x_hit,
    input      [5:1]   x_a,
    input      [15:0]  x_d,
    output             x_we,
    // honig_mem's surroundings
    input      [31:0]  z3_base,
    input      [3:0]   z3_ena,
    input              rtg_ena,
    input              hold,
    // rtg_blit2
    input              b_req_valid,
    input      [15:0]  b_req_wr,
    input      [31:0]  b_req_addr,
    input      [127:0] b_req_wdata,
    output             b_req_accept,
    output             b_resp_valid,
    output     [127:0] b_resp_rdata,
    // ddr3_top rtg_*
    output             req_valid,
    output     [15:0]  req_wr,
    output     [31:0]  req_addr,
    output     [127:0] req_wdata,
    input              req_accept,
    input              resp_valid,
    input              resp_rd,
    input      [127:0] resp_rdata,
    input              mem_rst
);
wire         bad_addr, bad_clr;
wire         job, job_tex, job_new, job_cont, job_taken, span_busy;
wire [10:0]  job_len;
wire [3:0]   rd_a;
wire [31:0]  rd_q;

wire         px_valid, px_ready, px_first;
wire [31:0]  px_u, px_v, px_daddr, px_zaddr;
wire [3:0]   px_size;
wire [7:0]   px_light;
wire [15:0]  px_z;
wire [31:0]  b_tex;
wire [3:0]   b_top;
wire [8:0]   b_mode;
wire [23:0]  b_col;
wire         b_new, draw_idle, px_idle, hurry;

wire         t_req_valid, t_req_accept, t_resp_valid, t_idle;
wire         z_req_valid, z_req_accept, z_resp_valid, z_idle;
wire         d_req_valid, d_req_accept, d_resp_valid, d_idle;
wire [15:0]  t_req_wr, z_req_wr, d_req_wr;
wire [31:0]  t_req_addr, z_req_addr, d_req_addr;
wire [127:0] t_req_wdata, z_req_wdata, d_req_wdata, t_resp_rdata, z_resp_rdata, d_resp_rdata;

wire         idle = draw_idle && z_idle && d_idle;

honig_regs u_regs (
    .clk(clk), .reset_n(reset_n), .reg_we(reg_we), .reg_long(reg_long), .reg_a(reg_a), .reg_d(reg_d), .reg_busy(reg_busy), .reg_q(reg_q),
    .x_tgl(x_tgl), .x_hit(x_hit), .x_a(x_a), .x_d(x_d), .x_we(x_we), .busy(busy), .bad_addr(bad_addr), .bad_clr(bad_clr), .job(job), .job_tex(job_tex), .job_new(job_new), .job_cont(job_cont),
    .job_len(job_len), .job_taken(job_taken), .rd_a(rd_a), .rd_q(rd_q), .span_busy(span_busy));

honig_span #(.MIP(MIP), .ACC_DSP(ACC_DSP)) u_span (
    .clk(clk), .reset_n(reset_n), .job(job), .job_tex(job_tex), .job_new(job_new), .job_cont(job_cont), .job_len(job_len), .job_taken(job_taken),
    .rd_a(rd_a), .rd_q(rd_q), .span_busy(span_busy), .px_valid(px_valid), .px_ready(px_ready), .px_first(px_first), .px_u(px_u), .px_v(px_v),
    .px_size(px_size), .px_light(px_light), .px_z(px_z), .px_daddr(px_daddr), .px_zaddr(px_zaddr),
    .b_tex(b_tex), .b_top(b_top), .b_mode(b_mode), .b_col(b_col), .b_new(b_new),
    .px_idle(px_idle), .idle(idle), .hurry(hurry));

honig_draw #(.BILINEAR(BILINEAR), .BLEND(BLEND), .MIP(MIP)) u_draw (
    .clk(clk), .reset_n(reset_n), .b_tex(b_tex), .b_top(b_top), .b_mode(b_mode), .b_col(b_col), .b_new(b_new), .idle(draw_idle), .px_idle(px_idle), .hurry(hurry),
    .px_valid(px_valid), .px_ready(px_ready), .px_first(px_first), .px_u(px_u), .px_v(px_v), .px_size(px_size), .px_light(px_light),
    .px_z(px_z), .px_daddr(px_daddr), .px_zaddr(px_zaddr),
    .t_req_valid(t_req_valid), .t_req_wr(t_req_wr), .t_req_addr(t_req_addr), .t_req_wdata(t_req_wdata), .t_req_accept(t_req_accept),
    .t_resp_valid(t_resp_valid), .t_resp_rdata(t_resp_rdata),
    .z_req_valid(z_req_valid), .z_req_wr(z_req_wr), .z_req_addr(z_req_addr), .z_req_wdata(z_req_wdata), .z_req_accept(z_req_accept),
    .z_resp_valid(z_resp_valid), .z_resp_rdata(z_resp_rdata),
    .d_req_valid(d_req_valid), .d_req_wr(d_req_wr), .d_req_addr(d_req_addr), .d_req_wdata(d_req_wdata), .d_req_accept(d_req_accept),
    .d_resp_valid(d_resp_valid), .d_resp_rdata(d_resp_rdata));

honig_mem #(.SIZE_LOG2(SIZE_LOG2), .EXTRA(EXTRA)) u_mem (
    .clk(clk), .reset_n(reset_n), .z3_base(z3_base), .z3_ena(z3_ena), .rtg_ena(rtg_ena), .hold(hold), .hurry(hurry), .bad_addr(bad_addr), .bad_clr(bad_clr),
    .t_req_valid(t_req_valid), .t_req_wr(t_req_wr), .t_req_addr(t_req_addr), .t_req_wdata(t_req_wdata), .t_req_accept(t_req_accept),
    .t_resp_valid(t_resp_valid), .t_resp_rdata(t_resp_rdata), .t_idle(t_idle),
    .z_req_valid(z_req_valid), .z_req_wr(z_req_wr), .z_req_addr(z_req_addr), .z_req_wdata(z_req_wdata), .z_req_accept(z_req_accept),
    .z_resp_valid(z_resp_valid), .z_resp_rdata(z_resp_rdata), .z_idle(z_idle),
    .d_req_valid(d_req_valid), .d_req_wr(d_req_wr), .d_req_addr(d_req_addr), .d_req_wdata(d_req_wdata), .d_req_accept(d_req_accept),
    .d_resp_valid(d_resp_valid), .d_resp_rdata(d_resp_rdata), .d_idle(d_idle),
    .b_req_valid(b_req_valid), .b_req_wr(b_req_wr), .b_req_addr(b_req_addr), .b_req_wdata(b_req_wdata), .b_req_accept(b_req_accept),
    .b_resp_valid(b_resp_valid), .b_resp_rdata(b_resp_rdata),
    .req_valid(req_valid), .req_wr(req_wr), .req_addr(req_addr), .req_wdata(req_wdata), .req_accept(req_accept),
    .resp_valid(resp_valid), .resp_rd(resp_rd), .resp_rdata(resp_rdata), .mem_rst(mem_rst));
endmodule
