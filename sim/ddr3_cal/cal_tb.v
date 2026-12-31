// The start-up calibration of ddr3_top with the real controller (ddr3_sched) and a stand-in for the PLL and for the PHY with its
// DRAM, which holds one line and gives it back right only at the sample points +first=<P> .. +first + +len - 1; before the
// controller has been reset +bad=<n> times by the calibration, or with +stuck, at none; and only when the controller has
// written the four mode registers since the DRAM's last reset.  (The real PHY and Micron's DRAM: ../ddr3_island, xsim.)
`timescale 1ns / 1ps
module ddr3_pll #(parameter CLK114 = 1) (input clkref_i, input rst_i, output clk100_o, clk400_o, clk200_o, clk400_90_o, output reg locked_o = 1'b0);
    assign clk100_o = clkref_i;
    assign {clk400_o, clk200_o, clk400_90_o} = 3'd0;
    initial #300 locked_o = 1'b1;
endmodule

module ddr3_dfi_phy #(parameter REFCLK_FREQUENCY = 200.0, DQ_TAP_DELAY_INIT = 0, TPHY_RDLAT = 5, RDSEL_INIT = 11) (
    input clk_i, clk_ddr_i, clk_ddr90_i, clk_ref_i, rst_i, cfg_valid_i, input [31:0] cfg_i,
    input [14:0] dfi_address_i, input [2:0] dfi_bank_i, input dfi_cas_n_i, dfi_cke_i, dfi_cs_n_i, dfi_odt_i, dfi_ras_n_i, dfi_reset_n_i, dfi_we_n_i,
    input [31:0] dfi_wrdata_i, input dfi_wrdata_en_i, input [3:0] dfi_wrdata_mask_i, input dfi_rddata_en_i,
    output reg [31:0] dfi_rddata_o, output reg dfi_rddata_valid_o, output [1:0] dfi_rddata_dnv_o,
    output ddr3_ck_p_o, ddr3_ck_n_o, ddr3_cke_o, ddr3_reset_n_o, ddr3_ras_n_o, ddr3_cas_n_o, ddr3_we_n_o, ddr3_cs_n_o, ddr3_odt_o,
    output [2:0] ddr3_ba_o, output [13:0] ddr3_addr_o, output [1:0] ddr3_dm_o, inout [1:0] ddr3_dqs_p_io, ddr3_dqs_n_io, inout [15:0] ddr3_dq_io);
    integer first = 51, len = 4, bad = 0, inits = 0, resets = 0, low = 0, minlow = 100000;
    reg [127:0] line = 128'd0;
    reg [1:0]   wb = 2'd0, rb = 2'd0;
    reg [4:0]   en = 5'd0;
    reg [5:0]   p;
    reg         rst_d = 1'b0;
    wire        eye = p >= first && p < first + len && resets > bad && inits == 4 && !$test$plusargs("stuck");
    assign dfi_rddata_dnv_o = 2'b00;
    initial begin
        if ($value$plusargs("first=%d", first)) ; if ($value$plusargs("len=%d", len)) ; if ($value$plusargs("bad=%d", bad)) ;
    end
    always @(posedge clk_i) begin
        rst_d <= rst_i;
        if (rst_i) begin
            if (rst_d !== 1'b1) begin resets = resets + 1; low = 0; end
            low = low + 1; inits = 0; {wb, rb, en} <= 9'd0; dfi_rddata_valid_o <= 1'b0; line <= 128'd0;       // (and the DRAM forgets)
        end else begin
            if (rst_d && resets > 1 && low < minlow) minlow = low;
            if ({dfi_cs_n_i, dfi_ras_n_i, dfi_cas_n_i, dfi_we_n_i} == 4'd0) inits = inits + 1;
            if (cfg_valid_i) p <= {cfg_i[10:8], cfg_i[2:0]};
            if (dfi_wrdata_en_i) begin line[32 * wb +: 32] <= dfi_wrdata_i; wb <= wb + 2'd1; end
            en <= {en[3:0], dfi_rddata_en_i};
            dfi_rddata_valid_o <= en[4];
            if (en[4]) begin dfi_rddata_o <= eye ? line[32 * rb +: 32] : ~line[32 * rb +: 32]; rb <= rb + 2'd1; end
        end
    end
endmodule

module cal_tb;
reg clk = 1'b0; always #4.4 clk = !clk;
reg rst_n = 1'b0;
wire done; wire [13:0] st;
`ifndef OLD
wire [2:0] again;
`else
wire [2:0] again = 3'd0;
`endif
reg  vid = 1'b0; wire vacc, vrsp;
ddr3_top #(.BIST(0)) dut (.clk_50(1'b0), .clk_114(clk), .clk_114_locked(1'b1), .reset_n(rst_n), .init_done(done), .cal_status(st),
`ifndef OLD
    .cal_again(again),
`endif
    .req_valid(1'b0), .req_wr(16'd0), .req_addr(32'd0), .req_wdata(128'h3C5A_96E1_0FD2_7B84_C3A5_691E_F02D_84B7),    // ddr3_fastram's in reset
    .vid_req_valid(vid), .vid_req_addr(32'd0), .vid_req_accept(vacc), .vid_resp_valid(vrsp),
    .rtg_req_valid(1'b0), .rtg_req_wr(16'd0), .rtg_req_addr(32'd0), .rtg_req_wdata(128'd0),
    .bist_start(1'b0), .bist_pattern(3'd0), .bist_range_log2(5'd0), .bist_mode(1'b0), .phy_cfg_valid(1'b0), .phy_dqs_inc(2'd0), .phy_dqs_rst(2'd0),
    .phy_dq_inc(2'd0), .phy_dq_rst(2'd0), .phy_rdlat(3'd0), .phy_rdsel(4'd0));
integer n = 0, early = 0;
reg trace; initial trace = $test$plusargs("trace");
always @(posedge clk) begin
    n = n + 1;
    if (vacc && !st[13]) early = early + 1;
    // every clock in which the controller or the calibration does anything
    if (trace && rst_n && (dut.dfi_cs_n_w === 1'b0 || dut.phy_cfg_valid_m || done !== dut.init_done_q || dut.dfi_rddata_valid_w === 1'b1))
        $display("T %0d %b %h %h %b %h %h", n, {dut.dfi_ras_n_w, dut.dfi_cas_n_w, dut.dfi_we_n_w}, dut.dfi_bank_w, dut.dfi_address_w, dut.phy_cfg_valid_m, dut.phy_cfg_m, dut.dfi_rddata_valid_w ? dut.dfi_rddata_w : 32'd0);
end
integer hard, t0;
initial begin
    for (hard = 0; hard < 2; hard = hard + 1) begin        // power on, then the board's hard reset
        rst_n = 1'b0; dut.u_phy.resets = 0; repeat (100) @(posedge clk); rst_n = 1'b1; t0 = n; vid = 1'b1;
        while (!st[13] && n < t0 + 600000) @(posedge clk);
        repeat (20) @(posedge clk);
        $display("CAL %0s: done %b fail %b window %0d..%0d, tried again %0d, init_done %b after %0d clocks, set to P %0d, resets %0d, the shortest %0d clocks, early requests %0d",
                 hard ? "hard reset" : "power on", st[13], st[12], st[11:6], st[5:0], again, done, n - t0, dut.u_phy.p, dut.u_phy.resets, dut.u_phy.minlow, early);
        vid = 1'b0;
    end
    $finish;
end
endmodule
