//-----------------------------------------------------------------
// ddr3_top - the DDR3 "island"
//
// Self-contained 256 MB DDR3 subsystem: its own PLL, its own reset, the
// vendored ultra-embedded DLL-off controller and its Xilinx 7-series DFI PHY,
// and a bring-up BIST.  Everything inside runs on clk100; the only signals
// that leave the island are the native 128-bit request port (also clk100),
// the status/control bundle for a VIO, and the 47 DDR3 board pins.
//
// CLK114 = 1 (default, findings/ddr3/step1-clk114.md): the PLL takes clk_114
// and "clk100" is its 113.4375 MHz output, phase-locked to clk_114.  Vivado
// times every path between the two as synchronous, so the request port is a
// plain registered interface to the clk_114 side (no ddr3_cdc).  The
// controller runs at DDR_MHZ 113 (DLL-off, tCK 8.815 ns >= 8 ns) and the read
// sample point is FOUND at start-up (read calibration below) instead of the
// board-measured TPHY_RDLAT/RDSEL_INIT constants, which are only the values
// the PHY holds until calibration has run.
// CLK114 = 0: the 100 MHz island off clk_50 exactly as before (async to
// clk_114, ddr3_cdc in ddr3_fastram, fixed sample point, no calibration);
// it also needs fpga/openaars/aars_v5.0/xc7a100t/ddr3_clk100.xdc.
//
// See findings/ddr3/design.md and lib/core_ddr3_controller/README.md.
// The parameter values below are the ones proven by the vendored testbench on
// this exact core/PHY pair; do not change them without re-running that bench.
//
// Request port contract (clk100 domain), matching rtl/ddr3/ddr3_cdc.v:
//   * req_valid is HELD until req_accept (valid/ready), it is not a pulse;
//     req_wr / req_addr / req_wdata must be stable for that whole time.
//   * req_wr == 0 with req_valid is a read; req_wr != 0 is a write with
//     those 16 active-high byte enables.  Never both.
//   * resp_valid pulses exactly once per accepted request, for writes as
//     well as reads.  For a read, resp_rdata is valid from that cycle until
//     the next read's resp_valid (ddr3_fastram's B_DELIVER relies on that).
//     For a write, NEWCTRL = 1: the write is posted (acked the cycle after
//     accept; a later read of the line sees it); NEWCTRL = 0: the command
//     was issued to the DRAM.
//   * resp_valid can never be asserted in the same cycle as req_accept
//     while one request at a time is in flight (ddr3_fastram, BIST,
//     calibration).  NEWCTRL = 1 takes more: reads return in order, a
//     posted write ack may come before the data of an earlier read.
//   * req_addr is a byte address and must be 16-byte aligned; bits [3:0] are
//     ignored by the controller.
//
// While the BIST is running (bist_busy) the external port is held off
// (req_accept low) and the BIST owns the controller.  The external requester
// is expected to be idle during bring-up.
//
// rst100 is asserted whenever the board reset is asserted or the island PLL
// is unlocked, and is released synchronously to clk100 four cycles later.
// It is deliberately NOT a runtime-controllable reset: the cache backend ties
// its CDC destination reset to 0, so resetting the island mid-request would
// let a stale response through.  Power-on and the board's hard reset only:
// what was asked before it is never answered (minimig_virtual_top's ddr3_rst).
//-----------------------------------------------------------------
`timescale 1ns / 1ps

module ddr3_top
#(
     parameter CLK114         = 1   // 1: PLL off clk_114, calibration on; 0: the old island
    ,parameter BIST           = 1   // 0: no BIST (its controls must then be constants)
    ,parameter CAL_READS_LOG2 = 4   // calibration: reads of the test line per sample point, log2
    ,parameter CAL_MIN_W      = 2   // calibration: narrowest window accepted, in samples
    ,parameter NEWCTRL        = 1   // 1: ddr3_sched (step 2, pipelined); 0: the vendored ddr3_core
)
(
    // Clock / reset
     input           clk_50          // 50 MHz board oscillator (CLK114 = 0 only)
    ,input           clk_114         // the Minimig clk_114 (CLK114 = 1 only)
    ,input           clk_114_locked  // its MMCM's LOCKED: holds the cascaded PLL in reset
    ,input           reset_n         // asynchronous, active low, board reset chain

    // Island clock and reset, for the user of the request port
    ,output          clk100
    ,output          rst100
    ,output          init_done       // controller init done AND read calibration passed
    ,output          pll_locked
    // Read calibration result (clk100): {done, fail, first[5:0], last[5:0]} of
    // the widest passing sample-point window; position P = 8*rdlat + rdsel[2:0].
    // fail = no window of CAL_MIN_W samples: init_done then STAYS LOW, so the
    // fast RAM is never released with a read path that does not work (the CPU
    // stalls on its first board-3 access instead of running on corrupt RAM).
    ,output [ 13:0]  cal_status
    ,output [  2:0]  cal_again       // how often the calibration was started again (CAL_AGAIN)

    // Native 128-bit request port (clk100 domain)
    ,input           req_valid
    ,input  [ 15:0]  req_wr
    ,input  [ 31:0]  req_addr
    ,input  [127:0]  req_wdata
    ,output          req_accept
    ,output          resp_valid
    ,output [127:0]  resp_rdata
    ,output [  1:0]  req_go          // before a second read is sent behind one under way: ddr3_sched p0_go_o

    // RTG ports (ddr3_sched only, NEWCTRL = 1; findings/ddr3/step2-scheduler.md).
    // Not wired yet: tie the valids low.  Same clock as the port above.
    // vid: stream reads (scan-out), one 16-byte line per request, in order.
    ,input           vid_req_valid
    ,input  [ 31:0]  vid_req_addr
    ,output          vid_req_accept
    ,output          vid_resp_valid  // the line is on rtg_resp_rdata this cycle
    // rtg: line reads/writes (write-combine, blitter), as the port above
    ,input           rtg_req_valid
    ,input  [ 15:0]  rtg_req_wr
    ,input  [ 31:0]  rtg_req_addr
    ,input  [127:0]  rtg_req_wdata
    ,output          rtg_req_accept
    ,output          rtg_resp_valid
    ,output          rtg_resp_rd     // rtg_resp_valid is a read's data, not a write's ack
    ,output [127:0]  rtg_resp_rdata  // vid/rtg read data, valid in the resp cycle only

    // BIST / PHY control bundle (clk100 domain; plain registers for a VIO)
    ,input           bist_start
    ,input  [  2:0]  bist_pattern
    ,input  [  4:0]  bist_range_log2
    ,input           bist_mode
    ,output          bist_busy
    ,output          bist_done
    ,output [ 31:0]  bist_err_count
    ,output [ 31:0]  bist_first_err_addr
    ,output [ 31:0]  bist_first_err_xor
    ,output [ 31:0]  bist_lines_done
    ,input           phy_cfg_valid
    ,input  [  1:0]  phy_dqs_inc
    ,input  [  1:0]  phy_dqs_rst
    ,input  [  1:0]  phy_dq_inc
    ,input  [  1:0]  phy_dq_rst
    ,input  [  2:0]  phy_rdlat
    ,input  [  3:0]  phy_rdsel

    // DDR3 pins (names as in the QMTECH XC7A100T core board DDR3.ucf)
    ,output [ 13:0]  ddr3_addr
    ,output [  2:0]  ddr3_ba
    ,output          ddr3_ras_n
    ,output          ddr3_cas_n
    ,output          ddr3_we_n
    ,output          ddr3_cs_n      // no board pin on the QMTECH module (CS# is
                                    // strapped low); brought out for simulation
                                    // and for boards that do route it.
    ,output          ddr3_cke
    ,output          ddr3_odt
    ,output          ddr3_reset_n
    ,output          ddr3_ck_p
    ,output          ddr3_ck_n
    ,output [  1:0]  ddr3_dm
    ,inout  [ 15:0]  ddr3_dq
    ,inout  [  1:0]  ddr3_dqs_p
    ,inout  [  1:0]  ddr3_dqs_n
);

//-----------------------------------------------------------------
// Clocking
//-----------------------------------------------------------------
wire clk100_w;
wire clk400_w;
wire clk200_w;
wire clk400_90_w;
wire pll_locked_w;

ddr3_pll #(.CLK114(CLK114)) u_pll
(
     .clkref_i(CLK114 ? clk_114 : clk_50)
    ,.rst_i(CLK114 && !clk_114_locked) // a cascaded PLL must start from a stable
                                   // input (UG472); otherwise it free-runs.  The
                                   // fabric is held in reset by rst100_w until
                                   // LOCKED is high.
    ,.clk100_o(clk100_w)
    ,.clk400_o(clk400_w)
    ,.clk200_o(clk200_w)
    ,.clk400_90_o(clk400_90_w)
    ,.locked_o(pll_locked_w)
);

assign clk100     = clk100_w;
assign pll_locked = pll_locked_w;

//-----------------------------------------------------------------
// Reset synchroniser
//
// Asynchronous assert (board reset low, or PLL unlocked), synchronous release
// four clk100 cycles after both conditions clear.
//-----------------------------------------------------------------
wire arst_w = (~reset_n) | (~pll_locked_w);

(* ASYNC_REG = "TRUE" *) reg [3:0] rst_sync_q = 4'hF;

always @(posedge clk100_w or posedge arst_w)
if (arst_w)
    rst_sync_q <= 4'hF;
else
    rst_sync_q <= {rst_sync_q[2:0], 1'b0};

wire rst100_w = rst_sync_q[3];
assign rst100 = rst100_w;

// The reset of the controller, the PHY and (its RESET#, 100 ns or longer) the DRAM: released with rst100_w,
// and again for 31 clocks (273 ns) before each new try of the calibration.  No asynchronous set, so it needs no constraint
reg  [4:0] cal_rst_q;
reg  core_rst_q = 1'b1;
always @(posedge clk100_w) core_rst_q <= rst_sync_q[2] | (cal_rst_q != 5'd0);

//-----------------------------------------------------------------
// BIST
//-----------------------------------------------------------------
wire [ 15:0] bist_wr_w;
wire         bist_rd_w;
wire [ 31:0] bist_addr_w;
wire [127:0] bist_wdata_w;
wire         bist_busy_w;
wire         phy_cfg_valid_w;
wire [ 31:0] phy_cfg_w;

wire         mem_accept_w;
wire         mem_ack_w;
wire [127:0] mem_read_data_w;

//-----------------------------------------------------------------
// init_done, registered before it leaves the island
//
// ddr3_core drives init_done_o combinationally from its state register.  Its
// only consumer is the two-flop synchroniser in rtl/ddr3/ddr3_fastram.v
// (init_sync), and combinational logic immediately in front of a synchroniser
// is a real hazard -- a decode glitch can be captured as a spurious "ready" --
// as well as a Critical report_cdc finding (CDC-10, "combinational logic
// detected before a synchronizer").  One clk100 flop here fixes both.  The
// signal goes high once, after calibration, and never changes again, so the
// extra cycle of latency is free.
//-----------------------------------------------------------------
wire         init_done_w;
reg          init_done_q;

wire         cal_ok_w;

always @(posedge clk100_w)
if (rst100_w)
    init_done_q <= 1'b0;
else
    init_done_q <= init_done_w & cal_ok_w;

assign init_done = init_done_q;

//-----------------------------------------------------------------
// Read calibration (CLK114 = 1; findings/ddr3/step1-clk114.md)
//
// The PHY oversamples every DQ 8x per clk100 (ddr3_dfi_phy.v, "Read data
// assembly"), so a sample point is P = 8*rdlat + sel, one step = 1/8 cycle
// (1.10 ns at 113 MHz), and rdsel[2:0] = sel with rdsel[3] = 0 reaches every
// P once.  After the controller's init, before init_done is released:
//   1. write ONE line: address req_addr, data req_wdata, all 16 bytes.  The
//      external requester is idle and in reset until init_done, and
//      ddr3_fastram (SYNC) holds its request registers at address 0 and data
//      CAL_LINE in reset -- so the pattern costs no data mux here,
//   2. for P = 24 .. 63 (rdlat 3..7, the ddr3_bist.tcl grid): set rdlat/rdsel,
//      read the line 2^CAL_READS_LOG2 times; P passes if every read == CAL_LINE,
//   3. keep the widest run of passing P, apply its centre (first + (len-1)/2,
//      the lower middle of an even window, as rdsel 11 of 6..9 on the board).
// CAL_LINE has a different word in every beat, so a wrong beat pairing or a
// wrong rdlat reads shifted data and fails; only the true eye passes.  The
// window must be CAL_MIN_W samples wide or the calibration fails (cal_status).
// A failed one starts again, CAL_AGAIN times, from the reset of the DRAM, the
// PHY and the controller (core_rst_q); only the PLL keeps running.
// It deliberately does not use the BIST: that costs ~400 LUTs once it is
// live, and production builds (no VIO) leave it out (parameter BIST).
//-----------------------------------------------------------------
// MUST equal ddr3_fastram.v's CAL_LINE (every bench fails the calibration otherwise)
localparam [127:0] CAL_LINE = 128'h3C5A_96E1_0FD2_7B84_C3A5_691E_F02D_84B7;
localparam [2:0] C_INIT = 3'd0, C_WR = 3'd1, C_WACK = 3'd2, C_SET = 3'd3, C_RD = 3'd4,
                 C_RACK = 3'd5, C_APPLY = 3'd6, C_DONE = 3'd7;
localparam [5:0] CAL_P_FIRST = 6'd24, CAL_P_LAST = 6'd63;
localparam [2:0] CAL_AGAIN = 3'd3;

reg  [2:0] cal_st_q;
reg        cal_cfg_q, cal_fail_q, bad_q, in_run_q;
reg  [CAL_READS_LOG2-1:0] cal_n_q;
reg  [5:0] cal_p_q, run_first_q, best_first_q;
reg  [6:0] best_len_q;
reg  [2:0] cal_try_q;
wire       cal_busy_w = CLK114 && ((cal_st_q != C_DONE) || cal_cfg_q);  // incl. the final apply
wire       cal_wr_w   = CLK114 && (cal_st_q == C_WR);
wire       cal_rd_w   = CLK114 && (cal_st_q == C_RD);
wire       pass_w     = !bad_q && (mem_read_data_w == CAL_LINE);   // this read and the earlier ones
wire [6:0] run_len_w  = {1'b0, cal_p_q} - {1'b0, run_first_q} + 7'd1;
wire [5:0] best_last_w = best_first_q + best_len_q[5:0] - 6'd1;
wire [5:0] centre_w   = best_first_q + ((best_len_q[5:0] - 6'd1) >> 1)
`ifdef DDR3_CAL_MUTANT
                        + 6'd4      // mutant: one beat late, the benches must fail
`endif
                        ;

always @(posedge clk100_w)
if (rst100_w)
begin
    cal_st_q     <= CLK114 ? C_INIT : C_DONE;
    cal_cfg_q    <= 1'b0;
    cal_fail_q   <= 1'b0;
    bad_q        <= 1'b0;
    in_run_q     <= 1'b0;
    cal_n_q      <= 0;
    cal_p_q      <= CAL_P_FIRST;
    run_first_q  <= CAL_P_FIRST;
    best_first_q <= 6'd0;
    best_len_q   <= 7'd0;
    cal_try_q    <= 3'd0;
    cal_rst_q    <= 5'd0;
end
else
begin
    cal_cfg_q <= 1'b0;
    if (cal_rst_q != 5'd0) cal_rst_q <= cal_rst_q - 5'd1;
    case (cal_st_q)
    C_INIT:  if (init_done_w && cal_rst_q == 5'd0 && !core_rst_q) cal_st_q <= C_WR;   // controller init complete
    C_WR:    if (mem_accept_w) cal_st_q <= C_WACK;
    C_WACK:  if (mem_ack_w)    cal_st_q <= C_SET;
    C_SET:   begin                                          // rdlat/rdsel of cal_p_q into the PHY
                 cal_cfg_q <= 1'b1;
                 bad_q     <= 1'b0;
                 cal_st_q  <= C_RD;
             end
    C_RD:    if (mem_accept_w) cal_st_q <= C_RACK;
    C_RACK:  if (mem_ack_w)
             begin
                 bad_q   <= !pass_w;
                 cal_n_q <= cal_n_q + 1'b1;
                 if (cal_n_q != {CAL_READS_LOG2{1'b1}})
                     cal_st_q <= C_RD;
                 else
                 begin                                      // P done: track the widest run
                     if (pass_w)
                     begin
                         if (!in_run_q) run_first_q <= cal_p_q;
                         in_run_q <= 1'b1;
                         if ((in_run_q ? run_len_w : 7'd1) > best_len_q)
                         begin
                             best_first_q <= in_run_q ? run_first_q : cal_p_q;
                             best_len_q   <= in_run_q ? run_len_w : 7'd1;
                         end
                     end
                     else
                         in_run_q <= 1'b0;
                     cal_p_q  <= cal_p_q + 6'd1;
                     cal_st_q <= (cal_p_q == CAL_P_LAST) ? C_APPLY : C_SET;
                 end
             end
    C_APPLY: if (best_len_q < CAL_MIN_W && cal_try_q != CAL_AGAIN)
             begin
                 cal_rst_q    <= 5'd31;
                 cal_try_q    <= cal_try_q + 3'd1;
                 cal_p_q      <= CAL_P_FIRST;
                 in_run_q     <= 1'b0;
                 best_first_q <= 6'd0;
                 best_len_q   <= 7'd0;
                 cal_st_q     <= C_INIT;
             end
             else
             begin                                          // the centre into the PHY
                 cal_p_q    <= centre_w;
                 cal_cfg_q  <= (best_len_q >= CAL_MIN_W);
                 cal_fail_q <= (best_len_q <  CAL_MIN_W);
                 cal_st_q   <= C_DONE;
             end
    default: ;
    endcase
end

assign cal_ok_w   = (cal_st_q == C_DONE) && !cal_fail_q && !cal_cfg_q;
assign cal_status = {cal_st_q == C_DONE, cal_fail_q, best_first_q, best_last_w};
assign cal_again  = cal_try_q;

//-----------------------------------------------------------------
// BIST (BIST = 1: the VIO bring-up builds and the island bench; production
// drives it with constants only, so it is left out there)
//-----------------------------------------------------------------
generate
if (BIST) begin : g_bist
ddr3_bist u_bist
(
     .clk_i(clk100_w)
    ,.rst_i(rst100_w)

    ,.start_i(bist_start)
    ,.pattern_i(bist_pattern)
    ,.range_log2_i(bist_range_log2)
    ,.mode_i(bist_mode)

    ,.busy_o(bist_busy_w)
    ,.done_o(bist_done)
    ,.err_count_o(bist_err_count)
    ,.first_err_addr_o(bist_first_err_addr)
    ,.first_err_xor_o(bist_first_err_xor)
    ,.lines_done_o(bist_lines_done)

    ,.phy_cfg_valid_i(phy_cfg_valid)
    ,.phy_dqs_inc_i(phy_dqs_inc)
    ,.phy_dqs_rst_i(phy_dqs_rst)
    ,.phy_dq_inc_i(phy_dq_inc)
    ,.phy_dq_rst_i(phy_dq_rst)
    ,.phy_rdlat_i(phy_rdlat)
    ,.phy_rdsel_i(phy_rdsel)
    ,.phy_cfg_valid_o(phy_cfg_valid_w)
    ,.phy_cfg_o(phy_cfg_w)

    ,.mem_wr_o(bist_wr_w)
    ,.mem_rd_o(bist_rd_w)
    ,.mem_addr_o(bist_addr_w)
    ,.mem_write_data_o(bist_wdata_w)
    ,.mem_accept_i(mem_accept_w)
    ,.mem_ack_i(mem_ack_w)
    ,.mem_read_data_i(mem_read_data_w)
);
end else begin : g_no_bist
assign bist_busy_w = 1'b0;
assign bist_done = 1'b0;
assign bist_err_count = 32'd0;
assign bist_first_err_addr = 32'd0;
assign bist_first_err_xor = 32'd0;
assign bist_lines_done = 32'd0;
assign phy_cfg_valid_w = 1'b0;
assign phy_cfg_w = 32'd0;
assign bist_wr_w = 16'd0;
assign bist_rd_w = 1'b0;
assign bist_addr_w = 32'd0;
assign bist_wdata_w = 128'd0;
end
endgenerate

assign bist_busy = bist_busy_w;

// PHY configuration: the calibration's while it runs, the BIST/VIO's after.
// Field positions: the `DDR_PHY_CFG_*_R defines in ddr3_dfi_phy.v.
wire        phy_cfg_valid_m = cal_busy_w ? cal_cfg_q : phy_cfg_valid_w;
wire [31:0] phy_cfg_m       = cal_busy_w ? {21'b0, cal_p_q[5:3], 5'b0, cal_p_q[2:0]} : phy_cfg_w;

//-----------------------------------------------------------------
// Native port arbiter
//
// A plain mux: the BIST owns the port while it is busy, the calibration while
// it writes or reads its line, the external port otherwise.  The external
// requester is idle during BIST (bring-up only) and held in reset during the
// calibration (init_done low), and bist_busy_w only changes while both sides
// are idle, so no transaction can be cut in half.
//-----------------------------------------------------------------
wire [ 15:0] core_wr_w    = bist_busy_w ? bist_wr_w    : cal_wr_w ? 16'hFFFF :
                            (req_valid ? req_wr : 16'b0);
wire         core_rd_w    = bist_busy_w ? bist_rd_w    : cal_rd_w ||
                            (req_valid && (req_wr == 16'b0));
wire [ 31:0] core_addr_w  = bist_busy_w ? bist_addr_w  : req_addr;
wire [127:0] core_wdata_w = bist_busy_w ? bist_wdata_w : req_wdata;

assign req_accept = mem_accept_w & ~bist_busy_w & ~cal_busy_w;
wire   vid_accept_w, rtg_accept_w;
assign vid_req_accept = vid_accept_w;
assign rtg_req_accept = rtg_accept_w;
assign resp_valid = mem_ack_w    & ~bist_busy_w & ~cal_busy_w;
assign resp_rdata = mem_read_data_w;

//-----------------------------------------------------------------
// DFI between core and PHY
//-----------------------------------------------------------------
wire [ 14:0] dfi_address_w;
wire [  2:0] dfi_bank_w;
wire         dfi_cas_n_w;
wire         dfi_cke_w;
wire         dfi_cs_n_w;
wire         dfi_odt_w;
wire         dfi_ras_n_w;
wire         dfi_reset_n_w;
wire         dfi_we_n_w;
wire [ 31:0] dfi_wrdata_w;
wire         dfi_wrdata_en_w;
wire [  3:0] dfi_wrdata_mask_w;
wire         dfi_rddata_en_w;
wire [ 31:0] dfi_rddata_w;
wire         dfi_rddata_valid_w;
wire [  1:0] dfi_rddata_dnv_w;

//-----------------------------------------------------------------
// Controller
//
// cfg_enable_i must be tied high: with it low the core parks in STATE_IDLE.
// cfg_stb_i / cfg_data_i are a raw-command injection port that is only sampled
// while cfg_enable_i is low; the mode registers for DLL-off operation are
// hard-coded inside the core and issued by STATE_INIT.  (README.md, "cfg_* on
// the core is NOT the PHY delay control".)
//-----------------------------------------------------------------
generate
if (NEWCTRL) begin : g_sched
ddr3_sched
#(
     .DDR_MHZ(CLK114 ? 113 : 100)
)
u_core
(
     .clk_i(clk100_w)
    ,.rst_i(core_rst_q)
    ,.init_done_o(init_done_w)

    ,.p0_valid_i(core_rd_w || core_wr_w != 16'b0)
    ,.p0_wr_i(core_wr_w)
    ,.p0_addr_i(core_addr_w)
    ,.p0_wdata_i(core_wdata_w)
    ,.p0_accept_o(mem_accept_w)
    ,.p0_ack_o(mem_ack_w)
    ,.p0_rdata_o(mem_read_data_w)
    ,.p0_go_o(req_go)

    ,.p1_valid_i(vid_req_valid && !bist_busy_w && !cal_busy_w)
    ,.p1_addr_i(vid_req_addr)
    ,.p1_accept_o(vid_accept_w)
    ,.p1_ack_o(vid_resp_valid)

    ,.p2_valid_i(rtg_req_valid && !bist_busy_w && !cal_busy_w)
    ,.p2_wr_i(rtg_req_wr)
    ,.p2_addr_i(rtg_req_addr)
    ,.p2_wdata_i(rtg_req_wdata)
    ,.p2_accept_o(rtg_accept_w)
    ,.p2_ack_o(rtg_resp_valid)
    ,.p2_ack_rd_o(rtg_resp_rd)
    ,.rdata_o(rtg_resp_rdata)

    ,.dfi_address_o(dfi_address_w)
    ,.dfi_bank_o(dfi_bank_w)
    ,.dfi_cas_n_o(dfi_cas_n_w)
    ,.dfi_cke_o(dfi_cke_w)
    ,.dfi_cs_n_o(dfi_cs_n_w)
    ,.dfi_odt_o(dfi_odt_w)
    ,.dfi_ras_n_o(dfi_ras_n_w)
    ,.dfi_reset_n_o(dfi_reset_n_w)
    ,.dfi_we_n_o(dfi_we_n_w)
    ,.dfi_wrdata_o(dfi_wrdata_w)
    ,.dfi_wrdata_en_o(dfi_wrdata_en_w)
    ,.dfi_wrdata_mask_o(dfi_wrdata_mask_w)
    ,.dfi_rddata_en_o(dfi_rddata_en_w)
    ,.dfi_rddata_i(dfi_rddata_w)
    ,.dfi_rddata_valid_i(dfi_rddata_valid_w)
    ,.dfi_rddata_dnv_i(dfi_rddata_dnv_w)
);
end else begin : g_core
assign req_go         = 2'b00;       // one request at a time
assign vid_accept_w   = 1'b0;
assign vid_resp_valid = 1'b0;
assign rtg_accept_w   = 1'b0;
assign rtg_resp_valid = 1'b0;
assign rtg_resp_rd    = 1'b0;
assign rtg_resp_rdata = 128'd0;
ddr3_core
#(
     .DDR_WRITE_LATENCY(4)          // CWL 6 -> tPHY_WRLAT 3 inside ddr3_dfi_seq
    ,.DDR_READ_LATENCY(4)           // CL  6 -> tPHY_RDLAT 3 inside ddr3_dfi_seq
    ,.DDR_MHZ(CLK114 ? 113 : 100)   // integer: 113 -> 8 ns cycle in its maths, safe side
)
u_core
(
     .clk_i(clk100_w)
    ,.rst_i(core_rst_q)

    ,.cfg_enable_i(1'b1)
    ,.cfg_stb_i(1'b0)
    ,.cfg_data_i(32'b0)
    ,.cfg_stall_o()

    ,.init_done_o(init_done_w)

    ,.inport_wr_i(core_wr_w)
    ,.inport_rd_i(core_rd_w)
    ,.inport_addr_i(core_addr_w)
    ,.inport_write_data_i(core_wdata_w)
    ,.inport_req_id_i(16'b0)
    ,.inport_accept_o(mem_accept_w)
    ,.inport_ack_o(mem_ack_w)
    ,.inport_error_o()
    ,.inport_resp_id_o()
    ,.inport_read_data_o(mem_read_data_w)

    ,.dfi_address_o(dfi_address_w)
    ,.dfi_bank_o(dfi_bank_w)
    ,.dfi_cas_n_o(dfi_cas_n_w)
    ,.dfi_cke_o(dfi_cke_w)
    ,.dfi_cs_n_o(dfi_cs_n_w)
    ,.dfi_odt_o(dfi_odt_w)
    ,.dfi_ras_n_o(dfi_ras_n_w)
    ,.dfi_reset_n_o(dfi_reset_n_w)
    ,.dfi_we_n_o(dfi_we_n_w)
    ,.dfi_wrdata_o(dfi_wrdata_w)
    ,.dfi_wrdata_en_o(dfi_wrdata_en_w)
    ,.dfi_wrdata_mask_o(dfi_wrdata_mask_w)
    ,.dfi_rddata_en_o(dfi_rddata_en_w)
    ,.dfi_rddata_i(dfi_rddata_w)
    ,.dfi_rddata_valid_i(dfi_rddata_valid_w)
    ,.dfi_rddata_dnv_i(dfi_rddata_dnv_w)
);
end
endgenerate

//-----------------------------------------------------------------
// PHY
//
// The PHY instantiates its own IDELAYCTRL on clk_ref_i, so the island only has
// to supply the 200 MHz reference.  Do not add a second one.
// cfg_valid_i / cfg_i are the DQ tap, read-latency and read-sample controls;
// the vendored testbench leaves them floating, we drive them from the BIST's
// register block so the bring-up sweep can use a VIO.  The DQS tap fields
// (cfg_i[19:16]) are now no-ops - the read path is oversampled off clk400 and
// clk100, not strobed by DQS (findings/ddr3/bringup.md, "Read-path rework").
// TPHY_RDLAT(5) / RDSEL_INIT(4'd11) are MEASURED ON THE BOARD (stage-A2 JTAG
// BIST): the whole passing window there is rdlat 5 with rdsel 6,7,10,11,12,13
// (plus its alias rdlat 6, rdsel 0,1), and rdsel 11 is its centre.
// sim/ddr3_island finds the same window shape one beat (4 oversamples, 5 ns)
// earlier, because the Micron model's DLL-off strobe timing is not
// representative - hardware is the source of truth for these two numbers.
// See findings/ddr3/bringup.md, "Read-path rework".
//-----------------------------------------------------------------
ddr3_dfi_phy
#(
     .REFCLK_FREQUENCY(CLK114 ? 194.464 : 200.0)   // clk200_w: 1361.25/7 or 1200/6
    ,.DQ_TAP_DELAY_INIT(0)          // per-lane DQ IDELAYE2 start tap (78 ps each);
                                    // the board is clean from tap 0 to 22
    ,.TPHY_RDLAT(5)                 // clk100 cycles, dfi_rddata_en -> rddata_valid
    ,.RDSEL_INIT(4'd11)             // oversample select, see the PHY header
)                                   // DQS_TAP_DELAY_INIT is dead: the read path
                                    // no longer captures with the DQS strobe.
u_phy
(
     .clk_i(clk100_w)
    ,.clk_ddr_i(clk400_w)
    ,.clk_ddr90_i(clk400_90_w)
    ,.clk_ref_i(clk200_w)
    ,.rst_i(core_rst_q)

    ,.cfg_valid_i(phy_cfg_valid_m)
    ,.cfg_i(phy_cfg_m)

    ,.dfi_address_i(dfi_address_w)
    ,.dfi_bank_i(dfi_bank_w)
    ,.dfi_cas_n_i(dfi_cas_n_w)
    ,.dfi_cke_i(dfi_cke_w)
    ,.dfi_cs_n_i(dfi_cs_n_w)
    ,.dfi_odt_i(dfi_odt_w)
    ,.dfi_ras_n_i(dfi_ras_n_w)
    ,.dfi_reset_n_i(dfi_reset_n_w)
    ,.dfi_we_n_i(dfi_we_n_w)

    ,.dfi_wrdata_i(dfi_wrdata_w)
    ,.dfi_wrdata_en_i(dfi_wrdata_en_w)
    ,.dfi_wrdata_mask_i(dfi_wrdata_mask_w)
    ,.dfi_rddata_en_i(dfi_rddata_en_w)

    ,.dfi_rddata_o(dfi_rddata_w)
    ,.dfi_rddata_valid_o(dfi_rddata_valid_w)
    ,.dfi_rddata_dnv_o(dfi_rddata_dnv_w)

    ,.ddr3_ck_p_o(ddr3_ck_p)
    ,.ddr3_ck_n_o(ddr3_ck_n)
    ,.ddr3_cke_o(ddr3_cke)
    ,.ddr3_reset_n_o(ddr3_reset_n)
    ,.ddr3_ras_n_o(ddr3_ras_n)
    ,.ddr3_cas_n_o(ddr3_cas_n)
    ,.ddr3_we_n_o(ddr3_we_n)
    ,.ddr3_cs_n_o(ddr3_cs_n)
    ,.ddr3_ba_o(ddr3_ba)
    ,.ddr3_addr_o(ddr3_addr)
    ,.ddr3_odt_o(ddr3_odt)
    ,.ddr3_dm_o(ddr3_dm)
    ,.ddr3_dqs_p_io(ddr3_dqs_p)
    ,.ddr3_dqs_n_io(ddr3_dqs_n)
    ,.ddr3_dq_io(ddr3_dq)
);

endmodule
