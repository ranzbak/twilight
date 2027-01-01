// the old sequencer's surroundings; run.sh adds its text from the commit
module seq_old (
  input logic clk_in, start, w_hz60_in, r_qm31, r_qmrtg,
  input logic [13:0] r_tlen, r_vp_p0, input logic [11:0] r_wm, r_hm, input logic [10:0] hh, input logic signed [7:0] voff,
  input logic signed [11:0] r_topm, input logic signed [10:0] r_qlc, input logic [2:0] r_ws,
  output logic [245:0] o, output logic idle);
localparam int XP50 = 198, XP60 = 196;
logic [10:0] r_sl = 0;
assign o = {r_sd, r_svs, r_sva, r_sgs, r_sga, r_sy, r_stop, r_sl, r_sval};
assign idle = r_st == 0;
