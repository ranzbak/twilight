//-----------------------------------------------------------------
// ddr3_island_tb - bench for rtl/ddr3/ddr3_top.v (task 2, hardware stage A gate)
//
// DUT: the whole island (ddr3_pll + ddr3_bist + ddr3_core + ddr3_dfi_phy)
// against the Micron 2Gb DDR3 model that ships with the vendored controller
// (lib/core_ddr3_controller/tb/ddr3_core_xc7/ddr3.v).  The model is
// instantiated exactly as the vendored testbench does: no `x16`/`sgNNN`
// defines, which selects the x16 organisation (14 row / 10 column bits,
// 2 DQS groups) and the sg25 / DDR3-800 timing bin - the slowest bin, hence
// the strictest set of minimum timings for a 100 MHz DLL-off controller.
//
// Caveat inherited from the vendored bench: the model prints
// "Load Mode 1 DLL off mode is not fully modeled".  This proves the command
// sequencing, the PHY gearing and the data path.  It does not prove DLL-off
// behaviour on the real part; that is hardware stage A.
//
// DQ / DQS SKEW MODEL (added for the read-path rework)
// ----------------------------------------------------
// The model's DQ and DQS outputs reach the FPGA through a TRANSPORT delay of
// DQS_SKEW_PS picoseconds (parameter, overridable with +SKEW_PS=<ps>).  It
// stands in for tDQSCK with the DRAM DLL disabled (the datasheet allows
// 1 ns .. 10 ns) plus board flight time.  Only the memory -> FPGA direction is
// delayed; writes reach the model undelayed so its own write timing checks
// still see a clean bus.  The direction is taken from the PHY's own DQ/DQS
// tristate control.
//
// Because the read path no longer captures with DQS (see ddr3_dfi_phy.v), the
// skew is what moves the passing RDSEL window: the bench is meant to be run at
// several values (1000 / 4000 / 8000 ps) and the module defaults chosen so that
// all of them pass.
//
// DDR3 step 1 (findings/ddr3/step1-clk114.md): the island now runs from
// clk_114 (113.4375 MHz, generated here) and calibrates its read sample point
// before init_done.  Built with -d OLDCLK the island is the old 100 MHz one
// off clk_50 (CLK114 = 0, no calibration); only the +QUICK smoke run is
// meaningful then.  -d DDR3_CAL_MUTANT moves the calibrated point one beat
// late: that run MUST fail (run.sh MUTANT=1).  +CALSTUCK holds DQ[0] low
// through the calibration: it MUST report "calibration failed" and keep
// init_done low (a negative control, it passes when that happens).
//
// THE WAY OF T (+TE_X=<ps>)
// -------------------------
// T of the 18 DQ and DQS pads is a flip-flop's output that passes the OSERDESE2
// without a clock (DATA_RATE_TQ = BUF), so on the board it reaches the pads when
// the router lets it, and the models here have no delay at all.  x is the way
// flip-flop -> T1 -> TQ -> pad less the way CLK -> OQ -> pad.  A pad switches off
// 0.5 to 0.9 ns slower than on; slow corner, placed images: on 1.5 to 4.4 ns, off
// 2.3 to 5.2; fast corner from 0.3 and 0.8.  The checks at the memory's pins print an ERROR when a
// strobe starts high, is let go while high, has an edge without data and without
// the mask, or when the FPGA drives while read data is under way.  The memory
// model itself does not see an undriven strobe.
//
// Tests
//   1  PLL locks
//   2  controller init completes (CLK114: after the read calibration passed)
//   2b the calibration reports done, no fail, a window of >= 2 samples
//   3  the calibrated sample point reads LFSR data back clean, at EVERY skew
//   4b the calibration's window is the widest passing run of the sweep below
//   3  module reset defaults (no cfg write at all) are exercised and reported
//   4  alignment sweep: rdlat 3..7 x rdsel 0..15, BIST pattern 3 over 4 KB,
//      printed as GRID lines in the same format as tools/vivado/ddr3_bist.tcl;
//      some (rdlat,rdsel) must pass, and the module defaults must be within
//      one beat of a passing sample point (see SIM_RDSEL below for why it is
//      "within one beat" and not "equal")
//   5..9   BIST patterns 0..4 over 64 KB at the swept alignment, zero errors
//   10 fault injection: DQ[0] forced low for a read-only pass -> exactly one
//      error at the expected address with the expected XOR
//   11 external request port through the arbiter: 4 writes then 4 reads
//   12..15  the DM (data mask) modes, BIST patterns 5 and 6, over 4 KB:
//      masked write + verify, verify-only re-read, 16-bit word writes +
//      verify, verify-only re-read, then a negative control that forces
//      DM[0] low and checks that pattern 5 sees exactly the corruption that
//      causes.  These are the CPU-path proof: patterns 0..4 only ever write
//      whole lines with all 16 byte enables set, so before this the DDR3 DM
//      lanes were never exercised.
//
// Plusargs
//   +SKEW_PS=<n>     override DQS_SKEW_PS
//   +QUICK           skip the sweep and use 4 KB instead of 64 KB (smoke run)
//   +CALSTUCK        DQ[0] held low through the calibration (negative control)
//   +CALDBG          print the calibration's write and the first read of every point
//   +SWEEP_LOG2=<n>  BIST range for the sweep, log2 bytes (default 12 = 4 KB)
//   +SWEEPONLY       stop after the sweep (exploration run)
//   +TE_X=<ps>       the way of T (the pads' output enable), see above
//   +TE_OFF=<ps>     the same for switching off, if it is another
//   +TE_PADS=<file>  the same per pad: 18 numbers in ps, DQ0..DQ15, DQS0, DQS1;
//                    18 more: for switching off
//   +TE_AFTER        these delays only after the calibration (1000 ps before)
//   +CK_X=<ps>       the clock later (or earlier, < 0) at the memory's pins
//   +SHORT           a quarter of the traffic, no check of the speed
//   +MASKONLY        run ONLY the DM tests (12..15) over 4 KB and stop.  No
//                    80-point alignment grid, so it finishes in a couple of
//                    minutes; this is what produces xsim_run_masked.log.
//-----------------------------------------------------------------
`timescale 1ns / 1ps

module ddr3_island_tb;

//-----------------------------------------------------------------
// Skew configuration
//-----------------------------------------------------------------
parameter integer DQS_SKEW_PS = 4000;

real    skew_ns = DQS_SKEW_PS / 1000.0;
integer skew_ps_arg;
integer quick = 0;
integer sweeponly = 0;
integer maskonly = 0;
integer sweep_log2 = 12;
integer calstuck = 0;
integer caldbg = 0;
integer bwonly = 0;
integer bwshort = 0;

initial
begin
    if ($value$plusargs("SKEW_PS=%d", skew_ps_arg))
        skew_ns = skew_ps_arg / 1000.0;
    if ($test$plusargs("QUICK"))
        quick = 1;
    if ($test$plusargs("SWEEPONLY"))
        sweeponly = 1;
    if ($test$plusargs("MASKONLY"))
        maskonly = 1;
    void'($value$plusargs("SWEEP_LOG2=%d", sweep_log2));
    if ($test$plusargs("CALSTUCK"))
        calstuck = 1;
    if ($test$plusargs("CALDBG"))
        caldbg = 1;
    if ($test$plusargs("BWONLY"))
        bwonly = 1;
    if ($test$plusargs("SHORT"))
        bwshort = 1;
    $display("INFO: DQS_SKEW_PS = %0d ps, quick = %0d", $rtoi(skew_ns * 1000.0), quick);
end

// The module defaults, i.e. what the bitstream boots with.  These MUST match
// ddr3_dfi_phy's TPHY_RDLAT / RDSEL_INIT as instantiated by rtl/ddr3/ddr3_top.v.
// They are the values MEASURED ON THE BOARD, not the ones this bench prefers.
localparam [2:0] DEF_RDLAT = 3'd5;
localparam [3:0] DEF_RDSEL = 4'd11;

// The same physical sample point ONE BEAT (4 oversamples = 5 ns) later, which
// is where the Micron model puts the read data.  RDSEL 11 -> sel 7, RDSEL 15 ->
// sel 11.  The bench uses this for its own data-integrity runs; the difference
// between the two is the model's unrepresentative DLL-off strobe timing, see
// findings/ddr3/bringup.md, "Read-path rework".
localparam [2:0] SIM_RDLAT = 3'd5;
localparam [3:0] SIM_RDSEL = 4'd15;

// How far the module defaults may sit from the passing window in simulation
// and still be accepted: one beat, in oversamples.
localparam integer SIM_HW_TOL = 4;

// The skew the defaults are chosen for.  tDQSCK with the DDR3 DLL disabled is
// specified as 1 ns .. 10 ns, so 4 ns is the middle of the range the bench
// runs (1000 / 4000 / 8000 ps).
localparam integer NOM_SKEW_PS = 4000;

// sel() of an RDSEL code, exactly as the PHY computes it:
//   sel = RDSEL[2:0] + (RDSEL[3] ? 4 : 0)
function integer rdsel_to_sel(input integer rs);
begin
    rdsel_to_sel = (rs % 8) + ((rs >= 8) ? 4 : 0);
end
endfunction

//-----------------------------------------------------------------
// Scoreboard
//-----------------------------------------------------------------
integer pass_cnt = 0;
integer fail_cnt = 0;

task check(input [511:0] name, input cond);
begin
    if (cond) begin pass_cnt = pass_cnt + 1; $display("PASS: %0s", name); end
    else      begin fail_cnt = fail_cnt + 1; $display("FAIL: %0s", name); end
end
endtask

//-----------------------------------------------------------------
// Board clock and reset
//-----------------------------------------------------------------
reg clk_50 = 1'b0;
always #10 clk_50 = ~clk_50;      // 50 MHz

reg clk_114 = 1'b0;               // 113.4375 MHz, the Minimig system clock
always begin #4.407 clk_114 = 1'b1; #4.408 clk_114 = 1'b0; end
reg clk_114_locked = 1'b0;        // its MMCM's LOCKED
initial #300 clk_114_locked = 1'b1;
`ifdef OLDCLK
localparam CLK114 = 0;
`else
localparam CLK114 = 1;
`endif

reg reset_n = 1'b0;
initial begin
    #500;
    reset_n = 1'b1;
end

//-----------------------------------------------------------------
// DUT connections
//-----------------------------------------------------------------
wire         clk100;
wire         rst100;
wire         init_done;
wire         pll_locked;
wire [ 13:0] cal_status;
wire         cal_done = cal_status[13];
wire         cal_fail = cal_status[12];
wire [  5:0] cal_first = cal_status[11:6];
wire [  5:0] cal_last  = cal_status[5:0];
wire [  6:0] cal_sum    = {1'b0, cal_first} + cal_last;   // 7 bits: 6-bit sums overflow
wire [  5:0] cal_centre = cal_sum[6:1];
always @(posedge u_dut.init_done_w) $display("INFO: controller init sequence done at %0t", $time);
always @(posedge cal_done) $display("INFO: calibration done at %0t: fail %0d window %0d..%0d", $time, cal_fail, cal_first, cal_last);
// +CALDBG: the calibration's write and the first read of every sample point
always @(posedge clk100)
    if (caldbg && u_dut.mem_accept_w && (u_dut.cal_st_q == 3'd1))
        $display("CALDBG %0t write addr %08x wr %04x data %032x", $time, u_dut.core_addr_w, u_dut.core_wr_w, u_dut.core_wdata_w);
    else if (caldbg && u_dut.mem_ack_w && (u_dut.cal_st_q == 3'd5) && (u_dut.cal_n_q == 0))
        $display("CALDBG %0t P %0d read %032x", $time, u_dut.cal_p_q, u_dut.mem_read_data_w);

reg          req_valid  = 1'b0;
reg  [ 15:0] req_wr     = 16'b0;
reg  [ 31:0] req_addr   = 32'b0;
reg  [127:0] req_wdata  = 128'h3C5A_96E1_0FD2_7B84_C3A5_691E_F02D_84B7;  // ddr3_top CAL_LINE: what
                                    // ddr3_fastram shows in reset, the calibration's line
wire         req_accept;
wire         resp_valid;
wire [127:0] resp_rdata;

// RTG ports (step 2, ddr3_sched): driven by the bandwidth legs only
reg          vid_req_valid = 1'b0;
reg  [ 31:0] vid_req_addr  = 32'd0;
wire         vid_req_accept;
wire         vid_resp_valid;
reg          rtg_req_valid = 1'b0;
reg  [ 15:0] rtg_req_wr    = 16'd0;
reg  [ 31:0] rtg_req_addr  = 32'd0;
reg  [127:0] rtg_req_wdata = 128'd0;
wire         rtg_req_accept;
wire         rtg_resp_valid;
wire [127:0] rtg_resp_rdata;

reg          bist_start      = 1'b0;
reg  [  2:0] bist_pattern    = 3'b0;
reg  [  4:0] bist_range_log2 = 5'd12;
reg          bist_mode       = 1'b0;
wire         bist_busy;
wire         bist_done;
wire [ 31:0] bist_err_count;
wire [ 31:0] bist_first_err_addr;
wire [ 31:0] bist_first_err_xor;
wire [ 31:0] bist_lines_done;

reg          phy_cfg_valid = 1'b0;
reg  [  1:0] phy_dqs_inc   = 2'b0;
reg  [  1:0] phy_dqs_rst   = 2'b0;
reg  [  1:0] phy_dq_inc    = 2'b0;
reg  [  1:0] phy_dq_rst    = 2'b0;
reg  [  2:0] phy_rdlat     = DEF_RDLAT;
reg  [  3:0] phy_rdsel     = DEF_RDSEL;

wire [ 13:0] ddr3_addr;
wire [  2:0] ddr3_ba;
wire         ddr3_ras_n;
wire         ddr3_cas_n;
wire         ddr3_we_n;
wire         ddr3_cs_n;
wire         ddr3_cke;
wire         ddr3_odt;
wire         ddr3_reset_n;
wire         ddr3_ck_p;
wire         ddr3_ck_n;
wire [  1:0] ddr3_dm;

// FPGA-side data nets (at the DUT pins)
wire [ 15:0] ddr3_dq;
wire [  1:0] ddr3_dqs_p;
wire [  1:0] ddr3_dqs_n;

// Memory-side data nets (at the DRAM pins)
wire [ 15:0] mem_dq;
wire [  1:0] mem_dqs_p;
wire [  1:0] mem_dqs_n;
wire [  1:0] mem_dm;

`ifdef OLDCTRL
localparam NEWCTRL = 0;     // -d OLDCTRL: the vendored ddr3_core (no RTG ports, no BW legs)
`else
localparam NEWCTRL = 1;
`endif
ddr3_top #(.CLK114(CLK114), .NEWCTRL(NEWCTRL)) u_dut
(
     .clk_50(clk_50)
    ,.clk_114(clk_114)
    ,.clk_114_locked(clk_114_locked)
    ,.reset_n(reset_n)
    ,.cal_status(cal_status)

    ,.clk100(clk100)
    ,.rst100(rst100)
    ,.init_done(init_done)
    ,.pll_locked(pll_locked)

    ,.req_valid(req_valid)
    ,.req_wr(req_wr)
    ,.req_addr(req_addr)
    ,.req_wdata(req_wdata)
    ,.req_accept(req_accept)
    ,.resp_valid(resp_valid)
    ,.resp_rdata(resp_rdata)

    ,.vid_req_valid(vid_req_valid)
    ,.vid_req_addr(vid_req_addr)
    ,.vid_req_accept(vid_req_accept)
    ,.vid_resp_valid(vid_resp_valid)
    ,.rtg_req_valid(rtg_req_valid)
    ,.rtg_req_wr(rtg_req_wr)
    ,.rtg_req_addr(rtg_req_addr)
    ,.rtg_req_wdata(rtg_req_wdata)
    ,.rtg_req_accept(rtg_req_accept)
    ,.rtg_resp_valid(rtg_resp_valid)
    ,.rtg_resp_rdata(rtg_resp_rdata)

    ,.bist_start(bist_start)
    ,.bist_pattern(bist_pattern)
    ,.bist_range_log2(bist_range_log2)
    ,.bist_mode(bist_mode)
    ,.bist_busy(bist_busy)
    ,.bist_done(bist_done)
    ,.bist_err_count(bist_err_count)
    ,.bist_first_err_addr(bist_first_err_addr)
    ,.bist_first_err_xor(bist_first_err_xor)
    ,.bist_lines_done(bist_lines_done)

    ,.phy_cfg_valid(phy_cfg_valid)
    ,.phy_dqs_inc(phy_dqs_inc)
    ,.phy_dqs_rst(phy_dqs_rst)
    ,.phy_dq_inc(phy_dq_inc)
    ,.phy_dq_rst(phy_dq_rst)
    ,.phy_rdlat(phy_rdlat)
    ,.phy_rdsel(phy_rdsel)

    ,.ddr3_addr(ddr3_addr)
    ,.ddr3_ba(ddr3_ba)
    ,.ddr3_ras_n(ddr3_ras_n)
    ,.ddr3_cas_n(ddr3_cas_n)
    ,.ddr3_we_n(ddr3_we_n)
    ,.ddr3_cs_n(ddr3_cs_n)
    ,.ddr3_cke(ddr3_cke)
    ,.ddr3_odt(ddr3_odt)
    ,.ddr3_reset_n(ddr3_reset_n)
    ,.ddr3_ck_p(ddr3_ck_p)
    ,.ddr3_ck_n(ddr3_ck_n)
    ,.ddr3_dm(ddr3_dm)
    ,.ddr3_dq(ddr3_dq)
    ,.ddr3_dqs_p(ddr3_dqs_p)
    ,.ddr3_dqs_n(ddr3_dqs_n)
);

//-----------------------------------------------------------------
// DQ / DQS / DM flight model
//
// The DUT and the DRAM model no longer share a net.  Each direction is a
// separate driver, resolved in ONE always block per direction and scheduled
// with a transport delay:
//
//   memory -> FPGA   delayed by skew_ns   (the tDQSCK + flight time modelled
//                                          here; this is what moves RDSEL)
//   FPGA -> memory   delayed by WR_FLIGHT (10 ps, DQ, DQS and DM together)
//
// Two things matter and both were got wrong first time round:
//
//  * `always @(net) reg <= #d net;` is a TRANSPORT delay - every event is
//    scheduled separately.  `assign #d` is INERTIAL and silently swallows the
//    5 ns beats at an 8 ns skew.
//  * the direction gate and the data must be sampled TOGETHER, inside the
//    always block, and the ternary result scheduled.  Writing it as
//    `assign mem_dq = drv ? ddr3_dq : 16'bz;` looks equivalent but is not: the
//    tristate control and the data both come out of the same OSERDESE2 and
//    change in the same delta, so the continuous assignment evaluates
//    transiently with one operand old.  Those zero-width glitches land on DQS
//    edges and the model latches them, which shows up as WRITES THAT
//    INTERMITTENTLY DO NOT STICK - a very confusing failure, because reads and
//    the read alignment look perfect while later patterns read back whatever
//    the previous pattern left behind.
//
// The FPGA->memory delay must stay small: the DRAM only allows tDQSS of about
// +/- 0.25 tCK (2.5 ns here) between CK and the write strobe, so the write
// bus cannot be given the same flight time as the read bus without the model
// (rightly) complaining.  Only the read direction carries the big skew, which
// is what this bench is about.
//-----------------------------------------------------------------
localparam real WR_FLIGHT_NS = 0.010;

wire fpga_drv_dq  = (u_dut.u_phy.dq_out_en_n_w[0]  === 1'b0);
wire fpga_drv_dqs = (u_dut.u_phy.dqs_out_en_n_w[0] === 1'b0);

// +TE_X: T on its own way to each pad: DQ0..DQ15, DQS0, DQS1
integer te_arg, te_i, te_f;
reg     te = 1'b0, te_after = 1'b0, te_was_init = 1'b0;
real    te_x [0:17], te_xo [0:17];  // switching on, off
string  te_file;
localparam real TE_CK = 8.815;
initial begin
    for (te_i = 0; te_i < 18; te_i = te_i + 1) te_x[te_i] = 0.0;
    if ($value$plusargs("TE_X=%d", te_arg)) begin
        te = 1'b1;
        for (te_i = 0; te_i < 18; te_i = te_i + 1) te_x[te_i] = te_arg / 1000.0;
    end
    for (te_i = 0; te_i < 18; te_i = te_i + 1) te_xo[te_i] = te_x[te_i];
    if ($value$plusargs("TE_OFF=%d", te_arg)) begin
        te = 1'b1;
        for (te_i = 0; te_i < 18; te_i = te_i + 1) te_xo[te_i] = te_arg / 1000.0;
    end
    if ($value$plusargs("TE_PADS=%s", te_file)) begin
        te = 1'b1;
        te_f = $fopen(te_file, "r");
        if (te_f == 0) $fatal(1, "TE_PADS: no file");
        for (te_i = 0; te_i < 18; te_i = te_i + 1) begin
            if ($fscanf(te_f, "%d", te_arg) != 1) $fatal(1, "TE_PADS: 18 numbers wanted");
            te_x[te_i] = te_arg / 1000.0;
            te_xo[te_i] = te_x[te_i];
        end
        for (te_i = 0; te_i < 18 && $fscanf(te_f, "%d", te_arg) == 1; te_i = te_i + 1) te_xo[te_i] = te_arg / 1000.0;
        if (te_i != 0 && te_i != 18) $fatal(1, "TE_PADS: 18 or 36 numbers wanted");
    end
    if ($test$plusargs("TE_AFTER")) te_after = 1'b1;
    if (te) begin
        $display("INFO: TE: x of DQS0 %.3f, DQS1 %.3f, DQ0 %.3f, DQ15 %.3f ns", te_x[16], te_x[17], te_x[0], te_x[15]);
        $display("INFO: TE: switching off:  DQS0 %.3f, DQS1 %.3f, DQ0 %.3f, DQ15 %.3f ns", te_xo[16], te_xo[17], te_xo[0], te_xo[15]);
        if (te_after) $display("INFO: TE: these after the calibration only");
    end
end
// a second initialisation = the calibration did not pass the first time: enough for a run with TE_X
always @(posedge u_dut.init_done_w) if (te) begin
    if (te_was_init) begin
        $display("FAIL: the first try of the calibration did not pass");
        $display("DDR3 ISLAND TB: %0d passed, %0d failed", pass_cnt, fail_cnt + 1);
        $finish;
    end
    te_was_init = 1'b1;
end
// D of the PHY's flip-flop dqs_out_en_n_q: a clock ahead of it, so x may be negative
wire te_next = ~u_dut.u_phy.rst_i & ~u_dut.u_phy.wr_valid_q1;
reg [17:0] te_q = {18{1'b1}};       // T at the pads
genvar tg;
generate for (tg = 0; tg < 18; tg = tg + 1) begin : g_te
    always @(te_next) te_q[tg] <= #(TE_CK + ((te_after && init_done !== 1'b1) ? 1.0 : te_next ? te_xo[tg] : te_x[tg])) te_next;
end endgenerate

// FPGA -> memory
reg [15:0] mem_dq_drv    = 16'bz;
reg [ 1:0] mem_dqs_p_drv =  2'bz;
reg [ 1:0] mem_dqs_n_drv =  2'bz;
reg [ 1:0] mem_dm_drv    =  2'b0;

always @(ddr3_dq    or fpga_drv_dq)  if (!te) mem_dq_drv    <= #(WR_FLIGHT_NS) (fpga_drv_dq  ? ddr3_dq    : 16'bz);
always @(ddr3_dqs_p or fpga_drv_dqs) if (!te) mem_dqs_p_drv <= #(WR_FLIGHT_NS) (fpga_drv_dqs ? ddr3_dqs_p :  2'bz);
always @(ddr3_dqs_n or fpga_drv_dqs) if (!te) mem_dqs_n_drv <= #(WR_FLIGHT_NS) (fpga_drv_dqs ? ddr3_dqs_n :  2'bz);
always @(ddr3_dm)                    mem_dm_drv    <= #(WR_FLIGHT_NS) ddr3_dm;

// +TE_X: the same three, gated by the delayed T
generate for (tg = 0; tg < 16; tg = tg + 1) begin : g_tedq
    always @(u_dut.u_phy.dq_out_w[tg] or te_q[tg]) if (te) mem_dq_drv[tg] <= #(WR_FLIGHT_NS) te_q[tg] ? 1'bz : u_dut.u_phy.dq_out_w[tg];
end
for (tg = 0; tg < 2; tg = tg + 1) begin : g_teqs
    always @(u_dut.u_phy.dqs_out_w[tg] or te_q[16+tg]) if (te) begin
        mem_dqs_p_drv[tg] <= #(WR_FLIGHT_NS) te_q[16+tg] ? 1'bz :  u_dut.u_phy.dqs_out_w[tg];
        mem_dqs_n_drv[tg] <= #(WR_FLIGHT_NS) te_q[16+tg] ? 1'bz : ~u_dut.u_phy.dqs_out_w[tg];
    end
end endgenerate
// where x = 0 is: the first data bit must leave the SERDES a clock after wr_valid_q1 rises, as te_next assumes
real    te_t0 = 0.0;
reg     te_seen = 1'b0;
always @(posedge u_dut.u_phy.wr_valid_q1) if (te_t0 == 0.0) te_t0 = $realtime;
always @(u_dut.u_phy.dq_out_w) if (te && !te_seen && te_t0 != 0.0 && u_dut.u_phy.dq_out_w !== 16'h0) begin
    te_seen = 1'b1;
    $display("INFO: TE: the first data bit leaves %.3f ns from x = 0 (must be about 0)", $realtime - te_t0 - TE_CK);
end

// what the memory's pins must see
reg     te_dv = 1'b0;               // the two beats at the pads are data
reg     te_rd = 1'b0;               // read data at the FPGA's pads
always @(u_dut.u_phy.wr_valid_q1) te_dv <= #(TE_CK) u_dut.u_phy.wr_valid_q1;
always @(u_ram.dqs_out_en_dly)    te_rd <= #(skew_ns) |u_ram.dqs_out_en_dly;
integer te_errs = 0, te_edges = 0;
task te_err(input [511:0] what, input integer l);
begin
    te_errs = te_errs + 1;
    if (te_errs <= 20) $display("ERROR: TE: lane %0d %0s at %0t", l, what, $time);
end
endtask
real te_pre [0:1];                  // the shortest pre- and postamble, ns
real te_post [0:1];
generate for (tg = 0; tg < 2; tg = tg + 1) begin : g_tec
    reg  was = 1'bz;
    reg  first = 1'b0;
    real t_low = 0.0;
    initial begin te_pre[tg] = 1000.0; te_post[tg] = 1000.0; end
    always @(mem_dqs_p_drv[tg]) if (te) begin
        if (init_done === 1'b1 || !te_after) begin
            if (was === 1'bz && mem_dqs_p_drv[tg] === 1'b1) te_err("the strobe starts high", tg);
            if (was === 1'b1 && mem_dqs_p_drv[tg] === 1'bz) te_err("the strobe is let go while high", tg);
            if (was === 1'b0 && mem_dqs_p_drv[tg] === 1'bz && !first && $realtime - t_low < te_post[tg]) te_post[tg] = $realtime - t_low;
            if (was === 1'b0 && mem_dqs_p_drv[tg] === 1'b1 && first && $realtime - t_low < te_pre[tg]) te_pre[tg] = $realtime - t_low;
            if (was !== 1'bz && mem_dqs_p_drv[tg] !== 1'bz) begin
                te_edges = te_edges + 1;
                if (!te_dv && mem_dm[tg] !== 1'b1) te_err("has a strobe edge without data and without the mask", tg);
            end
        end
        if (mem_dqs_p_drv[tg] === 1'b0) t_low = $realtime;
        first = (was === 1'bz);
        was   = mem_dqs_p_drv[tg];
    end
end endgenerate
always @(te_q or te_rd or u_ram.dqs_out_en_dly)
    if (te && te_q !== {18{1'b1}} && (te_rd === 1'b1 || (|u_ram.dqs_out_en_dly) === 1'b1)) te_err("both sides drive", 0);
final if (te) $display("INFO: TE: %0d errors at the pins, %0d strobe edges; shortest preamble %.2f %.2f ns, postamble %.2f %.2f ns",
                       te_errs, te_edges, te_pre[0], te_pre[1], te_post[0], te_post[1]);

assign mem_dq    = mem_dq_drv;
assign mem_dqs_p = mem_dqs_p_drv;
assign mem_dqs_n = mem_dqs_n_drv;
assign mem_dm    = mem_dm_drv;      // dm_tdqs is an inout port, it needs a net

// memory -> FPGA, the modelled skew
reg [15:0] fpga_dq_drv    = 16'bz;
reg [ 1:0] fpga_dqs_p_drv =  2'bz;
reg [ 1:0] fpga_dqs_n_drv =  2'bz;

always @(mem_dq    or fpga_drv_dq)  fpga_dq_drv    <= #(skew_ns) (fpga_drv_dq  ? 16'bz : mem_dq);
always @(mem_dqs_p or fpga_drv_dqs) fpga_dqs_p_drv <= #(skew_ns) (fpga_drv_dqs ?  2'bz : mem_dqs_p);
always @(mem_dqs_n or fpga_drv_dqs) fpga_dqs_n_drv <= #(skew_ns) (fpga_drv_dqs ?  2'bz : mem_dqs_n);

assign ddr3_dq    = fpga_dq_drv;
assign ddr3_dqs_p = fpga_dqs_p_drv;
assign ddr3_dqs_n = fpga_dqs_n_drv;

//-----------------------------------------------------------------
// Micron DDR3 model
//-----------------------------------------------------------------
// +CK_X: a clock that runs steadily, so "earlier" is a period less that much later
integer ck_arg;
real    ck_x = 0.0;
reg     mem_ck_p = 1'b0, mem_ck_n = 1'b1, ck_told = 1'b0;
initial if ($value$plusargs("CK_X=%d", ck_arg)) begin
    ck_x = ck_arg / 1000.0;
    $display("INFO: CK %.3f ns later at the memory", ck_x);
    if (ck_x < 0.0) ck_x = ck_x + TE_CK;
end
always @(ddr3_ck_p) mem_ck_p <= #(ck_x) ddr3_ck_p;
always @(ddr3_ck_n) mem_ck_n <= #(ck_x) ddr3_ck_n;
// where the clock, the strobe and the commands are at the memory's pins
real    ck_t = 0.0, ck_cmd = 0.0, ck_lead = 0.0, ck_su = 1000.0, ck_h = 1000.0;
always @(posedge mem_ck_p) begin
    ck_t = $realtime;
    if (init_done === 1'b1 && ck_t - ck_cmd < ck_su) ck_su = ck_t - ck_cmd;
end
always @(ddr3_ras_n or ddr3_cas_n or ddr3_we_n or ddr3_ba or ddr3_addr) begin
    ck_cmd = $realtime;
    if (init_done === 1'b1 && ck_cmd - ck_t < ck_h) ck_h = ck_cmd - ck_t;
end
always @(posedge mem_dqs_p_drv[0]) if (init_done === 1'b1 && !ck_told && mem_dqs_p_drv[0] === 1'b1) begin
    ck_told = 1'b1;
    ck_lead = ck_t + TE_CK - $realtime;
    if (ck_lead > TE_CK / 2) ck_lead = ck_lead - TE_CK;
    $display("INFO: CK: the strobe rises %.3f ns before it (2.2 allowed, and as much after it)", ck_lead);
end
final $display("INFO: CK: commands at least %.3f ns before and %.3f ns after it", ck_su, ck_h);

ddr3 u_ram
(
     .rst_n(ddr3_reset_n)
    ,.ck(mem_ck_p)
    ,.ck_n(mem_ck_n)
    ,.cke(ddr3_cke)
    ,.cs_n(ddr3_cs_n)
    ,.ras_n(ddr3_ras_n)
    ,.cas_n(ddr3_cas_n)
    ,.we_n(ddr3_we_n)
    ,.dm_tdqs(mem_dm)
    ,.ba(ddr3_ba)
    ,.addr(ddr3_addr)
    ,.dq(mem_dq)
    ,.dqs(mem_dqs_p)
    ,.dqs_n(mem_dqs_n)
    ,.tdqs_n()
    ,.odt(ddr3_odt)
);

// Silence the model's per-command / per-column INFO stream; the bench checks
// the data, not the transcript.  Errors and warnings are still printed.
defparam u_ram.DEBUG = 0;

//-----------------------------------------------------------------
// Helpers
//-----------------------------------------------------------------
// All stimulus uses non-blocking assignment and all DUT outputs are read in
// the active region straight after @(posedge clk100), i.e. sampled AS OF the
// clock edge - the same discipline as the vendored testbench and as any
// synchronous requester.  Sampling after a #delay instead would read the value
// for the *next* cycle and drop the request one cycle too early.
task run_bist(input [2:0] pat, input [4:0] rng, input mode);
begin
    bist_pattern    <= pat;
    bist_range_log2 <= rng;
    bist_mode       <= mode;
    @(posedge clk100);
    bist_start      <= 1'b1;
    @(posedge clk100);
    @(posedge clk100);
    bist_start      <= 1'b0;
    while (!bist_busy) @(posedge clk100);
    while (bist_busy)  @(posedge clk100);
    @(posedge clk100);
end
endtask

// Apply a read alignment exactly as tools/vivado/ddr3_bist.tcl does: zero the
// delay-line controls, set rdlat / rdsel, pulse cfg_valid.
task apply_align(input [2:0] rdlat_i, input [3:0] rdsel_i);
begin
    phy_dqs_inc   <= 2'b0;
    phy_dqs_rst   <= 2'b0;
    phy_dq_inc    <= 2'b0;
    phy_dq_rst    <= 2'b0;
    phy_rdlat     <= rdlat_i;
    phy_rdsel     <= rdsel_i;
    @(posedge clk100);
    phy_cfg_valid <= 1'b1;
    @(posedge clk100);
    @(posedge clk100);
    phy_cfg_valid <= 1'b0;
    @(posedge clk100);
end
endtask

// req_valid is held until req_accept (valid/ready), then dropped; resp_valid is
// awaited for writes as well as reads.  Exactly one request in flight.
task ext_write(input [31:0] a, input [127:0] d);
begin
    req_valid <= 1'b1;
    req_wr    <= 16'hFFFF;
    req_addr  <= a;
    req_wdata <= d;
    @(posedge clk100);
    while (!req_accept) @(posedge clk100);
    req_valid <= 1'b0;
    req_wr    <= 16'h0000;
    while (!resp_valid) @(posedge clk100);   // write ack: command issued
end
endtask

integer lat_cyc;
task ext_read(input [31:0] a, output [127:0] d);
begin
    req_valid <= 1'b1;
    req_wr    <= 16'h0000;
    req_addr  <= a;
    lat_cyc    = 0;
    @(posedge clk100);
    while (!req_accept) begin @(posedge clk100); lat_cyc = lat_cyc + 1; end
    req_valid <= 1'b0;
    while (!resp_valid) begin @(posedge clk100); lat_cyc = lat_cyc + 1; end
    d = resp_rdata;
    $display("INFO: external read %08x: request to response %0d clk100 cycles", a, lat_cyc + 1);
end
endtask

// ---- DM (byte enable) tests: BIST patterns 5 and 6 -------------------
// Run at the SIMULATION alignment, not the module defaults: the Micron model
// puts the read data one beat later than the real DLL-off part, see
// findings/ddr3/bringup.md, "Read-path rework".  SIM_RDLAT/SIM_RDSEL is the
// same physical sample point as the board's rdlat 5 / rdsel 11.
task dm_tests(input [4:0] rng);
    integer dm_lines;
begin
    dm_lines = (1 << rng) / 16;
    if (CLK114)
    begin
        $display("INFO: DM tests at the calibrated rdlat=%0d rdsel=%0d over 2^%0d bytes (%0d lines)",
                 cal_centre[5:3], cal_centre[2:0], rng, dm_lines);
        apply_align(cal_centre[5:3], {1'b0, cal_centre[2:0]});
    end
    else
    begin
        $display("INFO: DM tests at rdlat=%0d rdsel=%0d over 2^%0d bytes (%0d lines)",
                 SIM_RDLAT, SIM_RDSEL, rng, dm_lines);
        apply_align(SIM_RDLAT, SIM_RDSEL);
    end

    // 12. pattern 5: background, masked overwrite, verify.
    run_bist(3'd5, rng, 1'b0);
    $display("INFO: pattern 5 (masked): errors=%0d lines=%0d (expected %0d) first_err_addr=%08x xor=%08x at %0t",
             bist_err_count, bist_lines_done, dm_lines,
             bist_first_err_addr, bist_first_err_xor, $time);
    check("BIST pattern 5 (masked byte-enable write) clean",
          (bist_err_count == 32'd0) && (bist_done === 1'b1) &&
          (bist_lines_done == dm_lines));

    // 13. the same expectation re-read without rewriting: the masked write
    //     really reached the array, it was not a read-path artefact.
    run_bist(3'd5, rng, 1'b1);
    $display("INFO: pattern 5 verify-only: errors=%0d lines=%0d first_err_addr=%08x xor=%08x",
             bist_err_count, bist_lines_done, bist_first_err_addr, bist_first_err_xor);
    check("BIST pattern 5 verify-only (masked data retained) clean",
          (bist_err_count == 32'd0) && (bist_lines_done == dm_lines));

    // 14. pattern 6: background, then eight 16-bit word writes, verify.
    run_bist(3'd6, rng, 1'b0);
    $display("INFO: pattern 6 (wordwr): errors=%0d lines=%0d (expected %0d) first_err_addr=%08x xor=%08x at %0t",
             bist_err_count, bist_lines_done, dm_lines,
             bist_first_err_addr, bist_first_err_xor, $time);
    check("BIST pattern 6 (16-bit word writes) clean",
          (bist_err_count == 32'd0) && (bist_done === 1'b1) &&
          (bist_lines_done == dm_lines));

    run_bist(3'd6, rng, 1'b1);
    $display("INFO: pattern 6 verify-only: errors=%0d lines=%0d first_err_addr=%08x xor=%08x",
             bist_err_count, bist_lines_done, bist_first_err_addr, bist_first_err_xor);
    check("BIST pattern 6 verify-only (word-written data retained) clean",
          (bist_err_count == 32'd0) && (bist_lines_done == dm_lines));

    // 15. negative control.  One line at address 0: mask index c = 0, i.e.
    //     M = 0x0001, only byte 0 is overwritten with the foreground.  With
    //     DM[0] (which masks DQ[7:0], the LOW byte of every beat) forced low
    //     the DRAM writes the low byte of all eight beats, so bytes
    //     2,4,6,..,14 hold F where B was expected.  The low 32 bits of the
    //     XOR cover bytes 3..0, of which only byte 2 is wrong: 0x00FF0000.
    //     If this check fails the masked mode is not actually driving DM.
    force ddr3_dm[0] = 1'b0;
    run_bist(3'd5, 5'd4, 1'b0);
    release ddr3_dm[0];
    $display("INFO: DM[0] stuck-low control: errors=%0d addr=%08x xor=%08x lines=%0d",
             bist_err_count, bist_first_err_addr, bist_first_err_xor, bist_lines_done);
    check("DM negative control: pattern 5 flags the stuck DM lane",
          (bist_err_count == 32'd1) && (bist_first_err_addr == 32'h0000_0000) &&
          (bist_first_err_xor == 32'h00FF_0000));
end
endtask


//-----------------------------------------------------------------
// DDR3 step 2: bandwidth legs (findings/ddr3/step2-scheduler.md)
//
// Pipelined traffic on the two RTG ports (vid = stream reads, rtg = line
// reads/writes) and the CPU port, every read checked against the pattern its
// address was written with.  MB/s = lines * 16 B / (first request .. last
// response) at the clk100 period (8.815 ns; peak 16 B / 4 clocks = 453.75 MB/s).
//-----------------------------------------------------------------
integer cyc = 0;
always @(posedge clk100) cyc <= cyc + 1;
`ifdef OLDCTRL
wire rtg_rd_ret = 1'b0;
`else
wire rtg_rd_ret = u_dut.g_sched.u_core.rd_ret2;
// stall guard for the bandwidth legs: no accept or response for 20000 clocks
integer bw_prog = 0;
reg     bw_on   = 1'b0;
always @(posedge clk100)
    if (vid_resp_valid || rtg_resp_valid || resp_valid || vid_req_accept || rtg_req_accept || req_accept)
        bw_prog <= cyc;
    else if (bw_on && cyc - bw_prog > 20000)
    begin
        $display("FAIL: BW stall at %0t: rq_n %0d wq_n %0d wd_n %0d wr_mode %0d ref_go %0d rfc %0d b_open %02x hold2 %0d war2 %0d wack2 %0d rtg valid %0d wr %04x",
                 $time, u_dut.g_sched.u_core.rq_n, u_dut.g_sched.u_core.wq_n, u_dut.g_sched.u_core.wd_n,
                 u_dut.g_sched.u_core.wr_mode_q, u_dut.g_sched.u_core.ref_go_q, u_dut.g_sched.u_core.rfc_q,
                 u_dut.g_sched.u_core.b_open, u_dut.g_sched.u_core.hold2_q, u_dut.g_sched.u_core.war2_q,
                 u_dut.g_sched.u_core.wack2_q, rtg_req_valid, rtg_req_wr);
        $display("DDR3 ISLAND TB: %0d passed, %0d failed", pass_cnt, fail_cnt + 1);
        $fatal(1, "BW stall");
    end
`endif

function automatic [127:0] pat(input [31:0] a, input [7:0] gen);
    pat = {a ^ {4{gen}}, ~a ^ 32'h0F0F_0F0F, {a[15:0], a[31:16]}, a ^ 32'hC3C3_3C3C ^ {gen, gen, gen, gen}};
endfunction

function automatic real mbs(input integer lines, input integer cycles);
    mbs = (lines * 16.0) * 1000.0 / (cycles * 8.815);
endfunction

reg [31:0] bw_list [0:4095];       // the rtg port's address list
integer    bw_errs = 0;

// n requests on the rtg port: write (gen) or read-and-check, list index k*stride % n
task automatic rtg_run(input integer n, input bit wr, input integer stride, input [7:0] gen,
                       output integer t0, output integer t1);
    integer k, r, ix;
    begin
        t0 = cyc;
        fork
            begin
                k = 0;
                ix = 0;
                rtg_req_valid <= 1'b1;
                rtg_req_wr    <= wr ? 16'hFFFF : 16'h0000;
                rtg_req_addr  <= bw_list[0];
                rtg_req_wdata <= pat(bw_list[0], gen);
                while (k < n)
                begin
                    @(posedge clk100);
                    if (rtg_req_accept)
                    begin
                        k = k + 1;
                        ix = (k * stride) % n;
                        if (k < n) begin rtg_req_addr <= bw_list[ix]; rtg_req_wdata <= pat(bw_list[ix], gen); end
                        else         rtg_req_valid <= 1'b0;
                    end
                end
            end
            begin
                r = 0;
                while (r < n)
                begin
                    @(posedge clk100);
                    if (rtg_resp_valid)
                    begin
                        ix = (r * stride) % n;
                        if (!wr && rtg_resp_rdata !== pat(bw_list[ix], gen))
                        begin
                            bw_errs = bw_errs + 1;
                            if (bw_errs <= 10)
                                $display("INFO: BW rtg read %08x got %032x expected %032x", bw_list[ix], rtg_resp_rdata, pat(bw_list[ix], gen));
                        end
                        r = r + 1;
                    end
                end
            end
        join
        t1 = cyc;
    end
endtask

// n sequential lines from base on the vid (stream) port, checked against gen
task automatic vid_run(input integer n, input [31:0] base, input [7:0] gen,
                       output integer t0, output integer t1);
    integer k, r;
    begin
        t0 = cyc;
        fork
            begin
                k = 0;
                vid_req_valid <= 1'b1;
                vid_req_addr  <= base;
                while (k < n)
                begin
                    @(posedge clk100);
                    if (vid_req_accept)
                    begin
                        k = k + 1;
                        if (k < n) vid_req_addr <= base + k * 16;
                        else       vid_req_valid <= 1'b0;
                    end
                end
            end
            begin
                r = 0;
                while (r < n)
                begin
                    @(posedge clk100);
                    if (vid_resp_valid)
                    begin
                        if (rtg_resp_rdata !== pat(base + r * 16, gen))
                        begin
                            bw_errs = bw_errs + 1;
                            if (bw_errs <= 10)
                                $display("INFO: BW vid read %08x got %032x expected %032x", base + r * 16, rtg_resp_rdata, pat(base + r * 16, gen));
                        end
                        r = r + 1;
                    end
                end
            end
        join
        t1 = cyc;
    end
endtask

// one CPU-port access at a time, as ddr3_fastram: write, read back, and the
// read data must stay put for 8 clocks (B_DELIVER reads it over several)
integer cpu_lat_max, cpu_lat_sum, cpu_n;
task automatic cpu_rw(input integer n, input [31:0] base);
    integer k, t;
    reg [127:0] d;
    begin
        for (k = 0; k < n; k = k + 1)
        begin
            ext_write(base + k * 16, pat(base + k * 16, 8'hC0));
            t = cyc;
            ext_read(base + k * 16, d);
            t = cyc - t;
            cpu_n = cpu_n + 1; cpu_lat_sum = cpu_lat_sum + t;
            if (t > cpu_lat_max) cpu_lat_max = t;
            if (d !== pat(base + k * 16, 8'hC0)) bw_errs = bw_errs + 1;
            repeat (8) @(posedge clk100);
            if (resp_rdata !== d) begin bw_errs = bw_errs + 1; $display("INFO: BW CPU read data not held"); end
        end
    end
endtask

task bw_tests;
    integer t0, t1, t2, t3, i, e0, n;
    integer seq_n, rnd_n;
    reg [127:0] d;
    reg [31:0]  lf;
    begin
        seq_n = bwshort ? 512 : 2048; rnd_n = bwshort ? 256 : 1024;
        bw_errs = 0;
`ifndef OLDCTRL
        bw_prog = cyc;          // the BIST's traffic before this never touched the ports
        bw_on = 1'b1;
`endif
        // ---- latency, idle (row hit after a row miss) ----
        ext_read(32'h0040_0000, d);
        $display("INFO: BW latency idle, row miss: %0d clocks", lat_cyc + 1);
        ext_read(32'h0040_0010, d);
        $display("INFO: BW latency idle, row hit: %0d clocks = %0d ns", lat_cyc + 1, $rtoi((lat_cyc + 1) * 8.815));

        // ---- sequential writes (rtg) then sequential stream reads (vid) ----
        for (i = 0; i < seq_n; i = i + 1) bw_list[i] = 32'h0040_0000 + i * 16;
        rtg_run(seq_n, 1'b1, 1, 8'h11, t0, t1);
        $display("BW: seq write   %0d lines %0d clocks %6.1f MB/s", seq_n, t1 - t0, mbs(seq_n, t1 - t0));
        repeat (50) @(posedge clk100);
        e0 = bw_errs;
        vid_run(seq_n, 32'h0040_0000, 8'h11, t0, t1);
        $display("BW: seq read    %0d lines %0d clocks %6.1f MB/s", seq_n, t1 - t0, mbs(seq_n, t1 - t0));
        check("BW sequential stream reads: data", bw_errs == e0);
        check("BW sequential stream reads >= 400 MB/s", bwshort || mbs(seq_n, t1 - t0) >= 400.0);

        // ---- random lines in 16 MB: writes, then reads in another order ----
        lf = 32'h1234_5678;
        for (i = 0; i < rnd_n; i = i + 1)
        begin
            lf = {lf[30:0], lf[31] ^ lf[21] ^ lf[1] ^ lf[0]};
            bw_list[i] = 32'h0100_0000 | {8'd0, lf[19:0], 4'd0};
        end
        repeat (50) @(posedge clk100);
        rtg_run(rnd_n, 1'b1, 1, 8'h22, t0, t1);
        $display("BW: random write %0d lines %0d clocks %6.1f MB/s", rnd_n, t1 - t0, mbs(rnd_n, t1 - t0));
        repeat (50) @(posedge clk100);
        e0 = bw_errs;
        rtg_run(rnd_n, 1'b0, 7, 8'h22, t0, t1);       // a different order than written
        $display("BW: random read  %0d lines %0d clocks %6.1f MB/s", rnd_n, t1 - t0, mbs(rnd_n, t1 - t0));
        check("BW random line reads: data", bw_errs == e0);

        // ---- mix: stream reads + random writes + the CPU port, all at once ----
        repeat (50) @(posedge clk100);
        e0 = bw_errs;
        cpu_lat_max = 0; cpu_lat_sum = 0; cpu_n = 0;
        fork
            vid_run(seq_n, 32'h0040_0000, 8'h11, t0, t1);
            rtg_run(rnd_n, 1'b1, 3, 8'h33, t2, t3);
            cpu_rw(16, 32'h0300_0000);
        join
        n = seq_n + rnd_n;
        if (t3 > t1) t1 = t3;
        $display("BW: mix (stream read %0d + random write %0d) %0d clocks %6.1f MB/s; CPU read under load avg %0d max %0d clocks",
                 seq_n, rnd_n, t1 - t0, mbs(n, t1 - t0), cpu_lat_sum / cpu_n, cpu_lat_max);
        rtg_run(rnd_n, 1'b0, 5, 8'h33, t0, t1);
        check("BW mix: stream, CPU and written-back random data", bw_errs == e0);
        check("BW mix: no CPU read waits longer than 300 clocks (no starvation)", cpu_lat_max <= 300);

        // ---- ordering on one port: write->read (RAW), read->write (WAR), partial write ----
        e0 = bw_errs;
        bw_list[0] = 32'h0200_0000;
        rtg_run(1, 1'b1, 1, 8'h44, t0, t1);
        fork
            begin                       // write gen 55 then read at once: must see 55
                rtg_req_valid <= 1'b1; rtg_req_wr <= 16'hFFFF; rtg_req_addr <= bw_list[0];
                rtg_req_wdata <= pat(bw_list[0], 8'h55);
                @(posedge clk100); while (!rtg_req_accept) @(posedge clk100);
                rtg_req_wr <= 16'h0000;
                @(posedge clk100); while (!rtg_req_accept) @(posedge clk100);
                // read then write gen 66 at once: the read must still see 55
                rtg_req_wr <= 16'h0000;
                @(posedge clk100); while (!rtg_req_accept) @(posedge clk100);
                rtg_req_wr <= 16'hFFFF; rtg_req_wdata <= pat(bw_list[0], 8'h66);
                @(posedge clk100); while (!rtg_req_accept) @(posedge clk100);
                // partial: bytes 4..7 of gen 77, then read
                rtg_req_wr <= 16'h00F0; rtg_req_wdata <= pat(bw_list[0], 8'h77);
                @(posedge clk100); while (!rtg_req_accept) @(posedge clk100);
                rtg_req_wr <= 16'h0000;
                @(posedge clk100); while (!rtg_req_accept) @(posedge clk100);
                rtg_req_valid <= 1'b0;
            end
            begin
                // three reads, in order: 55, 55, then 66 with bytes 4..7 of 77;
                // three posted write acks in between (white box: rtg_rd_ret
                // tells a read's data from a write's ack)
                n = 0; i = 0;
                while (n < 3 || i < 3)
                begin
                    @(posedge clk100);
                    if (rtg_resp_valid && rtg_rd_ret)
                    begin
                        d = pat(bw_list[0], (n == 2) ? 8'h66 : 8'h55);
                        if (n == 2) d[63:32] = pat(bw_list[0], 8'h77) >> 32;
                        if (rtg_resp_rdata !== d)
                        begin
                            bw_errs = bw_errs + 1;
                            $display("INFO: BW order: read %0d got %032x expected %032x", n, rtg_resp_rdata, d);
                        end
                        n = n + 1;
                    end
                    else if (rtg_resp_valid)
                        i = i + 1;
                end
            end
        join
        check("BW ordering: RAW, WAR and a partial write on one port", bw_errs == e0);
    end
endtask

//-----------------------------------------------------------------
// Stimulus
//-----------------------------------------------------------------
integer      i;
integer      rl;
integer      rs;
integer      timeout;
reg  [  3:0] patnum;
integer      exp_line;
reg [127:0]  rd;
reg [127:0]  exp;
reg          ok;
reg          def_ok;
integer      npass;
string       row;
string       win;
integer      pass_grid [3:7][0:15];
integer      best_rl;
integer      best_rs;
integer      best_run;
integer      run_len;
integer      k;
integer      lin_first;
integer      lin_len;
integer      lin_best_first;
integer      lin_best_len;
integer      p;
reg          is_nominal;
reg          near_ok;

reg [4:0]    sweep_log2_r;                          // 4096 bytes for the grid
integer      sweep_lines;

reg [4:0]    full_log2;
integer      full_lines;

initial
begin
    $display("=== DDR3 ISLAND TB start ===");

    full_log2    = $test$plusargs("QUICK") ? 5'd12 : 5'd16;   // 4 KB or 64 KB
    full_lines   = (1 << full_log2) / 16;
    sweep_log2_r = sweep_log2[4:0];
    sweep_lines  = (1 << sweep_log2_r) / 16;

    if (calstuck) force ddr3_dq[0] = 1'b0;     // through the whole calibration

    // ---- 1. PLL lock -------------------------------------------------
    timeout = 0;
    while ((pll_locked !== 1'b1) && (timeout < 100000)) begin #100; timeout = timeout + 1; end
    check("PLL locks", pll_locked === 1'b1);

    // ---- +CALSTUCK: the calibration must refuse a broken read path -----
    if (calstuck)
    begin
        timeout = 0;
        while ((cal_done !== 1'b1) && (timeout < 100000)) begin #100; timeout = timeout + 1; end
        repeat (100) @(posedge clk100);
        $display("INFO: DQ[0] stuck low: cal_status done %0d fail %0d window %0d..%0d, init_done %0d",
                 cal_done, cal_fail, cal_first, cal_last, init_done);
        check("stuck DQ[0]: calibration completes", cal_done === 1'b1);
        check("stuck DQ[0]: calibration FAILS", cal_fail === 1'b1);
        check("stuck DQ[0]: init_done stays low", init_done === 1'b0);
        release ddr3_dq[0];
        $display("DDR3 ISLAND TB: %0d passed, %0d failed", pass_cnt, fail_cnt);
        $finish;
    end

    // ---- 2. Controller init ------------------------------------------
    timeout = 0;
    while ((init_done !== 1'b1) && !(cal_done === 1'b1 && cal_fail === 1'b1) && (timeout < 100000)) begin #100; timeout = timeout + 1; end
    check("controller init_done", init_done === 1'b1);
    $display("INFO: init_done at %0t", $time);

    if (init_done !== 1'b1)
    begin
        $display("INFO: at the timeout: core init %0d, cal_st %0d P %0d, cal_status done %0d fail %0d window %0d..%0d",
                 u_dut.init_done_w, u_dut.cal_st_q, u_dut.cal_p_q, cal_done, cal_fail, cal_first, cal_last);
        $display("DDR3 ISLAND TB: %0d passed, %0d failed", pass_cnt, fail_cnt);
        $fatal(1, "init never completed");
    end

    // ---- +BWONLY: the step-2 bandwidth legs only ------------------------
    if (bwonly)
    begin
        bw_tests;
        #1000;
        $display("DDR3 ISLAND TB: %0d passed, %0d failed", pass_cnt, fail_cnt);
        $finish;
    end

    // ---- +MASKONLY: the DM modes only, no alignment grid ---------------
    if (maskonly)
    begin
        dm_tests(5'd12);                       // 4 KB = 256 lines
        #1000;
        $display("INFO: skew %0d ps, defaults rdlat=%0d rdsel=%0d",
                 $rtoi(skew_ns * 1000.0), DEF_RDLAT, DEF_RDSEL);
        $display("DDR3 ISLAND TB: %0d passed, %0d failed", pass_cnt, fail_cnt);
        $finish;
    end

    // ---- 3. Module reset defaults, with no cfg write at all -----------
    // Nothing has pulsed phy_cfg_valid yet, so the PHY is running on its own
    // TPHY_RDLAT / RDSEL_INIT reset values.  This is the configuration the
    // bitstream comes up in.  It is only ASSERTED at the nominal skew: the
    // oversampled read window is one beat (4 samples = 5 ns) wide, so no
    // single RDSEL can cover the whole 1..10 ns tDQSCK(DLL off) range.  What
    // must hold at every skew is that SOME (rdlat,rdsel) in the grid passes -
    // that is what the hardware sweep looks for.
    is_nominal = ($rtoi(skew_ns * 1000.0) == NOM_SKEW_PS);

    if (CLK114)
    begin
        // 2b / 3: with the calibration the bitstream boots at the centre it
        // found, not at the defaults, so the read must be clean at EVERY skew.
        $display("INFO: calibration at %0d ps skew: done %0d fail %0d window P %0d..%0d, centre rdlat %0d rdsel %0d",
                 $rtoi(skew_ns * 1000.0), cal_done, cal_fail, cal_first, cal_last,
                 cal_centre[5:3], cal_centre[2:0]);
        check("calibration done, not failed, window >= 2 samples",
              (cal_done === 1'b1) && (cal_fail === 1'b0) && (cal_last >= cal_first + 1));
        run_bist(3'd3, sweep_log2_r, 1'b0);
        $display("INFO: calibrated point: errors=%0d lines=%0d", bist_err_count, bist_lines_done);
        check("calibrated sample point reads LFSR data clean",
              (bist_err_count == 32'd0) && (bist_lines_done == sweep_lines));
    end
    else
    begin
        run_bist(3'd3, sweep_log2_r, 1'b0);
        $display("INFO: reset defaults (rdlat=%0d rdsel=%0d) at %0d ps skew: errors=%0d lines=%0d",
                 DEF_RDLAT, DEF_RDSEL, $rtoi(skew_ns * 1000.0), bist_err_count, bist_lines_done);
        // NOT asserted: the defaults are the board's numbers and this model wants
        // them one beat earlier.  Test 4 checks the distance instead.
    end

    // ---- 4. Alignment sweep ------------------------------------------
    // Same shape as tools/vivado/ddr3_bist.tcl's `grid` mode: for each rdlat,
    // walk rdsel 0..15 and print the error count of one BIST run.
    def_ok   = 1'b0;
    npass    = 0;
    win      = "";
    best_rl  = DEF_RDLAT;
    best_rs  = DEF_RDSEL;
    best_run = 0;

    if (!quick)
    begin
        for (rl = 3; rl <= 7; rl = rl + 1)
        begin
            row = "";
            for (rs = 0; rs <= 15; rs = rs + 1)
            begin
                apply_align(rl[2:0], rs[3:0]);
                run_bist(3'd3, sweep_log2_r, 1'b0);
                row = {row, $sformatf(" %6d", bist_err_count)};
                pass_grid[rl][rs] = (bist_err_count == 32'd0);
                if (bist_err_count == 32'd0)
                begin
                    npass = npass + 1;
                    win   = {win, $sformatf(" (%0d,%0d)", rl, rs)};
                    if ((rl == DEF_RDLAT) && (rs == DEF_RDSEL)) def_ok = 1'b1;
                end
            end
            $display("%0s", $sformatf("GRID rdlat %0d : rdsel 0..15 errors:%0s", rl, row));
        end
        $display("INFO: passing (rdlat,rdsel), %0d of 80:%0s", npass, win);

        // Widest run of consecutive passing rdsel; its centre is the safest
        // alignment for this skew.  Only rdsel 0..7 are scanned because 8..15
        // are the same sample positions shifted by half a cycle (RDSEL bit 3),
        // so a run there is a duplicate of one here.
        for (rl = 3; rl <= 7; rl = rl + 1)
        begin
            run_len = 0;
            for (rs = 0; rs <= 7; rs = rs + 1)
            begin
                if (pass_grid[rl][rs]) run_len = run_len + 1;
                else                   run_len = 0;
                if (run_len > best_run)
                begin
                    best_run = run_len;
                    best_rl  = rl;
                    best_rs  = rs - (run_len - 1) + (run_len / 2);   // centre
                end
            end
        end
        $display("INFO: widest passing run at %0d ps skew: rdlat %0d rdsel %0d..%0d, centre rdsel %0d",
                 $rtoi(skew_ns * 1000.0), best_rl,
                 best_rs - (best_run / 2), best_rs - (best_run / 2) + best_run - 1, best_rs);

        check("alignment sweep: at least one passing (rdlat,rdsel)", npass > 0);

        // 4b. The same grid as linear sample points P = 8*rdlat + rdsel[2:0]
        //     (what the calibration scans): its widest passing run must be
        //     exactly the calibration's window.
        lin_best_first = 0; lin_best_len = 0; lin_len = 0; lin_first = 0;
        for (p = 24; p <= 63; p = p + 1)
        begin
            if (pass_grid[p / 8][p % 8])
            begin
                if (lin_len == 0) lin_first = p;
                lin_len = lin_len + 1;
                if (lin_len > lin_best_len) begin lin_best_len = lin_len; lin_best_first = lin_first; end
            end
            else
                lin_len = 0;
        end
        $display("INFO: sweep, linear: widest passing run P %0d..%0d (%0d samples); calibration %0d..%0d",
                 lin_best_first, lin_best_first + lin_best_len - 1, lin_best_len, cal_first, cal_last);
        if (CLK114)
            check("calibration window = the sweep's widest passing run",
                  (cal_first == lin_best_first) && (cal_last == lin_best_first + lin_best_len - 1));

        // The module defaults are the board's measured alignment.  What the
        // model can honestly check is that they are no further than one beat
        // from a sample point that works here at the same rdlat - i.e. that
        // the PHY's sel arithmetic and the defaults are mutually consistent
        // and the disagreement is exactly the modelling error we expect.
        near_ok = 1'b0;
        for (rs = 0; rs <= 15; rs = rs + 1)
            if (pass_grid[DEF_RDLAT][rs])
            begin
                k = rdsel_to_sel(rs) - rdsel_to_sel(DEF_RDSEL);
                if (k < 0) k = -k;
                if (k <= SIM_HW_TOL) near_ok = 1'b1;
            end
        $display("INFO: module defaults (rdlat %0d rdsel %0d, sel %0d) %0s here; nearest passing sel at that rdlat is within %0d samples: %0s",
                 DEF_RDLAT, DEF_RDSEL, rdsel_to_sel(DEF_RDSEL),
                 def_ok ? "pass" : "do NOT pass", SIM_HW_TOL, near_ok ? "yes" : "no");
        if (is_nominal && !CLK114)
            check("module defaults are within one beat of a passing sample point",
                  near_ok);
    end
    else
        $display("INFO: +QUICK given, alignment sweep skipped");

    if (sweeponly)
    begin
        $display("INFO: skew %0d ps, defaults rdlat=%0d rdsel=%0d",
                 $rtoi(skew_ns * 1000.0), DEF_RDLAT, DEF_RDSEL);
        $display("DDR3 ISLAND TB: %0d passed, %0d failed", pass_cnt, fail_cnt);
        $finish;
    end

    // ---- 5..9. BIST patterns 0..4 -------------------------------------
    // At the nominal skew this is the module default alignment; at the other
    // skews it is the centre of the window the sweep just found, which is what
    // the supervisor would program over JTAG after running `grid`.
    if (CLK114)
    begin
        $display("INFO: full run uses the CALIBRATED alignment rdlat=%0d rdsel=%0d",
                 cal_centre[5:3], cal_centre[2:0]);
        apply_align(cal_centre[5:3], {1'b0, cal_centre[2:0]});
    end
    else if (quick)
    begin
        $display("INFO: full run uses the SIM alignment rdlat=%0d rdsel=%0d (module defaults are rdlat=%0d rdsel=%0d)",
                 SIM_RDLAT, SIM_RDSEL, DEF_RDLAT, DEF_RDSEL);
        apply_align(SIM_RDLAT, SIM_RDSEL);
    end
    else
    begin
        $display("INFO: full run uses the SWEPT alignment rdlat=%0d rdsel=%0d", best_rl, best_rs);
        apply_align(best_rl[2:0], best_rs[3:0]);
    end

    for (i = 0; i <= 4; i = i + 1)
    begin
        run_bist(i[2:0], full_log2, 1'b0);
        ok = (bist_err_count == 32'd0) &&
             (bist_done === 1'b1) &&
             (bist_lines_done == ((i == 4) ? (2*full_lines) : full_lines));
        patnum   = i[3:0];
        exp_line = (i == 4) ? (2*full_lines) : full_lines;
        $display("INFO: pattern %0d: errors=%0d lines=%0d (expected %0d) first_err_addr=%08x xor=%08x at %0t",
                 patnum, bist_err_count, bist_lines_done, exp_line,
                 bist_first_err_addr, bist_first_err_xor, $time);
        case (i)
        0: check("BIST pattern 0 (address-as-data) clean", ok);
        1: check("BIST pattern 1 (5555/AAAA) clean",       ok);
        2: check("BIST pattern 2 (walking ones) clean",    ok);
        3: check("BIST pattern 3 (LFSR-32) clean",         ok);
        4: check("BIST pattern 4 (zeros then ones) clean", ok);
        endcase
    end

    // ---- 10. Fault injection -----------------------------------------
    // Leave the memory holding pattern 1 over one line, then verify-only with
    // DQ[0] stuck low.  Line 0 of pattern 1 is 0x5555 repeated, so bit 0 of
    // every 16-bit word is a one: the stuck bit must show as a single failing
    // line at address 0 with XOR 0x00010001 in the low 32 bits.
    run_bist(3'd1, 5'd4, 1'b0);          // write + verify one line, must be clean
    check("fault injection: pre-check clean", bist_err_count == 32'd0);

    force ddr3_dq[0] = 1'b0;
    run_bist(3'd1, 5'd4, 1'b1);          // verify only, one line
    release ddr3_dq[0];
    $display("INFO: injected fault: errors=%0d addr=%08x xor=%08x lines=%0d",
             bist_err_count, bist_first_err_addr, bist_first_err_xor, bist_lines_done);
    check("fault injection: exactly one error",  bist_err_count == 32'd1);
    check("fault injection: address is 0",       bist_first_err_addr == 32'h0000_0000);
    check("fault injection: XOR is 0x00010001",  bist_first_err_xor == 32'h0001_0001);

    // ---- 11. External request port ------------------------------------
    for (i = 0; i < 4; i = i + 1)
        ext_write(32'h0000_1000 + (i * 16),
                  {32'hCAFE0000 + i, 32'hBEEF0000 + i, 32'h5A5A0000 + i, 32'hA5A50000 + i});

    ok = 1'b1;
    for (i = 0; i < 4; i = i + 1)
    begin
        exp = {32'hCAFE0000 + i, 32'hBEEF0000 + i, 32'h5A5A0000 + i, 32'hA5A50000 + i};
        ext_read(32'h0000_1000 + (i * 16), rd);
        if (rd !== exp)
        begin
            ok = 1'b0;
            $display("INFO: external port mismatch at %08x: got %032x expected %032x",
                     32'h0000_1000 + (i * 16), rd, exp);
        end
    end
    check("external port: 4 writes then 4 reads compare", ok);
    check("external port: BIST idle throughout", bist_busy === 1'b0);

    // ---- 12..15. DM (byte enable) modes -------------------------------
    dm_tests(5'd12);                           // 4 KB = 256 lines

    // ---- step 2: bandwidth legs (the vendored core has no RTG ports) ---
    if (NEWCTRL) bw_tests;

    // ---- Summary -----------------------------------------------------
    #1000;
    $display("INFO: skew %0d ps, defaults rdlat=%0d rdsel=%0d",
             $rtoi(skew_ns * 1000.0), DEF_RDLAT, DEF_RDSEL);
    $display("DDR3 ISLAND TB: %0d passed, %0d failed", pass_cnt, fail_cnt);
    $finish;
end

// Global watchdog
initial
begin
    #60_000_000;   // 60 ms
    $display("DDR3 ISLAND TB: %0d passed, %0d failed", pass_cnt, fail_cnt + 1);
    $fatal(1, "TIMEOUT");
end

endmodule
