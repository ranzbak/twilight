// maggie_regs and maggie_span as the unit joins them; also the top of tools/vivado/ooc_maggie/run_span.tcl.
module tb_top #(parameter ACC_DSP = "yes") (
    input         clk, reset_n, reg_we, reg_long,
    input  [5:1]  reg_a,
    input  [31:0] reg_d,
    output        reg_busy, busy, bad_clr,
    output [15:0] reg_q,
    input         bad_addr,
    output        px_valid, px_first, b_new,
    input         px_ready, px_idle, idle,
    output        hurry,
    output [31:0] px_u, px_v, px_daddr, px_zaddr, b_tex,
    output [3:0]  px_size, b_top,
    output [7:0]  px_light,
    output [15:0] px_z,
    output [8:0]  b_mode,
    output [23:0] b_col
);
wire job, job_tex, job_new, job_cont, job_taken, span_busy;
wire [10:0] job_len;
wire [3:0]  rd_a;
wire [31:0] rd_q;
maggie_regs u_regs (.clk(clk), .reset_n(reset_n), .reg_we(reg_we), .reg_long(reg_long), .reg_a(reg_a), .reg_d(reg_d), .reg_busy(reg_busy),
    .reg_q(reg_q), .busy(busy), .bad_addr(bad_addr), .bad_clr(bad_clr), .job(job), .job_tex(job_tex), .job_new(job_new), .job_cont(job_cont), .job_len(job_len),
    .job_taken(job_taken), .rd_a(rd_a), .rd_q(rd_q), .span_busy(span_busy));
maggie_span #(.ACC_DSP(ACC_DSP)) u_span (.clk(clk), .reset_n(reset_n), .job(job), .job_tex(job_tex), .job_new(job_new), .job_cont(job_cont), .job_len(job_len), .job_taken(job_taken),
    .rd_a(rd_a), .rd_q(rd_q), .span_busy(span_busy), .px_valid(px_valid), .px_ready(px_ready), .px_first(px_first), .px_u(px_u), .px_v(px_v),
    .px_size(px_size), .px_light(px_light), .px_z(px_z), .px_daddr(px_daddr), .px_zaddr(px_zaddr), .b_tex(b_tex), .b_top(b_top),
    .b_mode(b_mode), .b_col(b_col), .b_new(b_new), .px_idle(px_idle), .idle(idle), .hurry(hurry));
endmodule
