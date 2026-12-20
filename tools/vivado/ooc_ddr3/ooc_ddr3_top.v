// ooc_ddr3_top.v -- DDR3 step 1 test design (findings/ddr3/step1-clk114.md):
// the Minimig MMCM (amiga_clk_xilinx) from clk_50, the DDR3 island
// (ddr3_top: PLL + controller + PHY + BIST + read calibration) on the real
// package pins, and ddr3_fastram (cpu_cache_new + backend) on clk_114 exactly
// as minimig_virtual_top wires it.  The CPU port is driven by an LFSR and every
// output is folded into one pin, so nothing is pruned.  Timing and size only;
// it does nothing useful on a board.  The BIST/PHY controls are the constants
// of minimig_openaars_top's g_no_ddr3_vio.  Instance names match the board's
// (ddr3_island, myReset/nresetLoc) so ddr3.xdc applies unchanged.
`timescale 1ns / 1ps
module ooc_ddr3_top #(parameter CLK114 = 1, parameter NEWCTRL = 1, parameter RTGPORTS = 1) (
  input  wire        clk_50,
  output wire        led,
  output wire [13:0] ddr3_addr,
  output wire [2:0]  ddr3_ba,
  output wire        ddr3_ras_n, ddr3_cas_n, ddr3_we_n, ddr3_cke, ddr3_odt,
  output wire        ddr3_reset_n, ddr3_ck_p, ddr3_ck_n,
  output wire [1:0]  ddr3_dm,
  inout  wire [15:0] ddr3_dq,
  inout  wire [1:0]  ddr3_dqs_p, ddr3_dqs_n
);
wire clk_114, clk_28, locked;
amiga_clk_xilinx amiga_clk_i (.areset(1'b0), .inclk0(clk_50), .c0(clk_114),
  .c1(clk_28), .c2(), .c3(), .locked(locked));

// board reset as gen_reset makes it: a clk_28 register
wire reset_n;
ooc_reset myReset (.clk(clk_28), .locked(locked), .reset_n(reset_n));

wire         clk100, init_done;
wire [13:0]  cal_status;
wire         req_valid, req_accept, resp_valid;
wire [15:0]  req_wr;
wire [31:0]  req_addr;
wire [127:0] req_wdata, resp_rdata;

// DDR3 step 2: RTGPORTS = 1 drives the vid/rtg ports from a second LFSR (the
// size once RTG is wired), 0 ties them off (today's image, logic pruned).
reg [63:0] lfsr2 = 64'h5;
always @(posedge clk100) lfsr2 <= {lfsr2[62:0], lfsr2[63] ^ lfsr2[62] ^ lfsr2[60] ^ lfsr2[59]};
wire         vid_acc, vid_rv, rtg_acc, rtg_rv;
wire [127:0] rtg_rd;
ddr3_top #(.CLK114(CLK114), .BIST(0), .NEWCTRL(NEWCTRL)) ddr3_island (   // BIST(0): as production (no VIO)
  .clk_50(clk_50), .clk_114(clk_114), .clk_114_locked(locked), .reset_n(reset_n),
  .clk100(clk100), .rst100(), .init_done(init_done), .pll_locked(), .cal_status(cal_status),
  .req_valid(req_valid), .req_wr(req_wr), .req_addr(req_addr), .req_wdata(req_wdata),
  .req_accept(req_accept), .resp_valid(resp_valid), .resp_rdata(resp_rdata),
  .vid_req_valid(RTGPORTS ? lfsr2[0] : 1'b0), .vid_req_addr({4'd0, lfsr2[27:0]}),
  .vid_req_accept(vid_acc), .vid_resp_valid(vid_rv),
  .rtg_req_valid(RTGPORTS ? lfsr2[1] : 1'b0), .rtg_req_wr(lfsr2[47:32]),
  .rtg_req_addr({4'd0, lfsr2[63:36]}), .rtg_req_wdata({lfsr2, lfsr}),
  .rtg_req_accept(rtg_acc), .rtg_resp_valid(rtg_rv), .rtg_resp_rdata(rtg_rd),
  .bist_start(1'b0), .bist_pattern(3'd0), .bist_range_log2(5'd28), .bist_mode(1'b0),
  .bist_busy(), .bist_done(), .bist_err_count(), .bist_first_err_addr(),
  .bist_first_err_xor(), .bist_lines_done(),
  .phy_cfg_valid(1'b0), .phy_dqs_inc(2'b0), .phy_dqs_rst(2'b0), .phy_dq_inc(2'b0),
  .phy_dq_rst(2'b0), .phy_rdlat(3'd5), .phy_rdsel(4'd0),
  .ddr3_addr(ddr3_addr), .ddr3_ba(ddr3_ba), .ddr3_ras_n(ddr3_ras_n), .ddr3_cas_n(ddr3_cas_n),
  .ddr3_we_n(ddr3_we_n), .ddr3_cs_n(), .ddr3_cke(ddr3_cke), .ddr3_odt(ddr3_odt),
  .ddr3_reset_n(ddr3_reset_n), .ddr3_ck_p(ddr3_ck_p), .ddr3_ck_n(ddr3_ck_n), .ddr3_dm(ddr3_dm),
  .ddr3_dq(ddr3_dq), .ddr3_dqs_p(ddr3_dqs_p), .ddr3_dqs_n(ddr3_dqs_n));

// CPU port stimulus (clk_114)
reg [63:0] lfsr = 64'h1;
always @(posedge clk_114) lfsr <= {lfsr[62:0], lfsr[63] ^ lfsr[62] ^ lfsr[60] ^ lfsr[59]};
wire [31:0] cpu_rdat;
wire        cpu_ack, cpu_hit, ddr_ready;
ddr3_fastram #(.SYNC(CLK114)) ddr3_fastram_i (
  .sysclk(clk_114), .reset_in(locked), .cache_rst(1'b1), .cacheline_clr(lfsr[40]),
  .cpu_cache_ctrl(lfsr[44:41]), .ddr_ready(ddr_ready),
  .cpu_req(lfsr[0]), .cpu_we(lfsr[1]), .cpu_ir(lfsr[2]), .cpu_wadr(lfsr[29:3]),
  .cpu_bs(lfsr[33:30]), .cpu_wdat(lfsr[63:32]), .cpu_rdat(cpu_rdat), .cpu_ack(cpu_ack),
  .cpu_hit(cpu_hit),
  .clk_mem(clk100), .init_done(init_done), .req_valid(req_valid), .req_wr(req_wr),
  .req_addr(req_addr), .req_wdata(req_wdata), .req_accept(req_accept),
  .resp_valid(resp_valid), .resp_rdata(resp_rdata),
  .dbg_bstate(), .dbg_cdc_ready(), .dbg_cdc_req(), .dbg_cdc_done(), .dbg_req_rd(),
  .dbg_req_be(), .dbg_req_addr(), .dbg_req_wdata(), .dbg_req_tgl(), .dbg_resp_rdata(),
  .dbg_ack_tgl(), .dbg_sdr_read_req(), .dbg_sdr_read_ack(), .dbg_sdr_dat_r(),
  .dbg_sdr_write_req(), .dbg_sdr_write_ack(), .dbg_sdr_adr(), .dbg_sdr_dat_w(),
  .dbg_sdr_dqm_w());

reg led_q = 1'b0;
always @(posedge clk_114) led_q <= ^{cpu_rdat, cpu_ack, cpu_hit, ddr_ready};
reg cal_q = 1'b0;
always @(posedge clk100) cal_q <= ^{cal_status, vid_acc, vid_rv, rtg_acc, rtg_rv, rtg_rd};
assign led = led_q ^ cal_q;
endmodule

module ooc_reset (input wire clk, input wire locked, output wire reset_n);
reg [7:0] cnt = 8'd0;
reg nresetLoc = 1'b0;
always @(posedge clk)
  if (!locked) begin cnt <= 8'd0; nresetLoc <= 1'b0; end
  else if (&cnt) nresetLoc <= 1'b1;
  else cnt <= cnt + 8'd1;
assign reset_n = nresetLoc;
endmodule
