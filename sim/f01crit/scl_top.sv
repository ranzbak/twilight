// F01 critic: the scaler of commit REF and of this tree, each with its own HD raster, on the same input (scl.cpp).
`define INST(N, MOD) \
  logic N``_fe, N``_hs, N``_vs, N``_adv, N``_de, N``_ov, N``_ls, N``_st; logic [71:0] N``_c, N``_n; logic [15:0] N``_w0, N``_w2, N``_l0, N``_l1; logic [7:0] N``_vp; \
  MOD #(.XP50(198), .XP60(196)) N (.clk_in, .clk_out, .i_pal_hsync(hs), .i_pal_vsync(vs), .i_pal_r(rgb[23:16]), .i_pal_g(rgb[15:8]), .i_pal_b(rgb[7:0]), \
    .i_hd_voffset(voff), .i_hd_voffset_rtg(voffr), .i_pix_stb(stb), .i_rtg(rtg), .i_hz60(hz60), .i_area(area), .i_fill(1'b0), .i_edge_full(1'b1), \
    .i_hd_hsync(N``_hs), .i_hd_vsync(N``_vs), .i_hd_clk(N``_adv), .i_hd_hoffset(8'd0), .i_hd_hoffset_rtg(8'd0), .o_cur(N``_c), .o_nxt(N``_n), .o_w0(N``_w0), .o_w2(N``_w2), \
    .o_hd_vsync(N``_ov), .o_frame_end(N``_fe), .o_pix_stb(N``_st), .o_line_start(N``_ls), .o_vphase(N``_vp), .o_lw0(N``_l0), .o_lw1(N``_l1)); \
  signal_generator #(.PAL_HZ_ACT_PIX(1280), .PAL_HZ_FRONT_PORCH(440), .PAL_HZ_FRONT_PORCH60(110), .PAL_HZ_SYNC_WIDTH(40), .PAL_HZ_BACK_PORCH(220), \
    .PAL_VT_TOP(15), .PAL_VT_ACT_LN(720), .PAL_VT_FRONT_PORCH(5), .PAL_VT_SYNC_WIDTH(5), .PAL_VT_BACK_PORCH(20)) N``_g (.clk(clk_out), .reset(1'b0), .i_hz60(hz60), .i_frame_end(N``_fe), \
    .i_r(8'd0), .i_g(8'd0), .i_b(8'd0), .o_x(), .o_y(), .o_r(), .o_g(), .o_b(), .o_adv_clk(N``_adv), .o_hsync(N``_hs), .o_vsync(N``_vs), .o_adv_de(N``_de), .o_frame());

module scl_top (input logic clk_in, clk_out, hs, vs, stb, rtg, hz60, area, input logic [23:0] rgb, input logic [7:0] voff, voffr,
  output logic d_raster,        // the two rasters differ
  output logic d_pix,           // what the upsampler gives differs on a line that DE shows (its first 200 clk_out after a restart left out)
  output logic d_geo,           // the nine results differ (they do while a sequence runs)
  output logic d_move,          // the restart move or the flag differ
  output logic restart, val,
  output logic [10:0] o_l,      // old: the move
  output logic [25:0] o_d, n_d,
  output logic [35:0] o_y, n_y,
  output logic [37:0] o_v, n_v,
  output logic [12:0] o_t, n_t,
  output logic [9:0] line, output logic vis);
`INST(a, scl_old)
`INST(b, pal_to_hd_upsample)
logic [7:0] since = 0;
always_ff @(posedge clk_out) since <= a_fe ? 8'd0 : since + 8'(~&since);
assign d_raster = {a_fe, a_hs, a_vs, a_de, a_ov, a_ls, a_st} != {b_fe, b_hs, b_vs, b_de, b_ov, b_ls, b_st};
assign line = 10'(a_g.vt_count);
assign vis = a_g.w_vt_act && !a_g.r_frame_end && since > 8'd4;
// (the weights of black do not matter)
wire lit = {a_c, a_n, b_c, b_n} != 0;
assign d_pix = vis && ({a_c, a_n} != {b_c, b_n} || (lit && {a_w0, a_w2, a_vp, a_l0, a_l1} != {b_w0, b_w2, b_vp, b_l0, b_l1}));
assign d_geo = {a.r_sd, a.r_svs, a.r_sva, a.r_sgs, a.r_sga, a.r_sy, a.r_stop} != {b.r_sd, b.r_svs, b.r_sva, b.r_sgs, b.r_sga, b.r_sy, b.r_stop};
assign d_move = {a.r_sl, a.r_sval} != {b.r_sl, b.r_sval};
assign restart = a.w_vp_wr_reset;
assign {o_l, val, o_d, n_d, o_y, n_y, o_v, n_v, o_t, n_t} = {a.r_sl, a.r_sval, a.r_sd, b.r_sd, a.r_sy, b.r_sy, a.r_svs, b.r_svs, a.r_stop, b.r_stop};
endmodule
