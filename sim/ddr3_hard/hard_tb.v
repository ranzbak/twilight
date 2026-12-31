// Hard resets and CPU resets at random moments, with the real controller: ddr3_top (its calibration and new tries), ddr3_fastram (DDR3_POST),
// eaga_fetch with Natty's lines or (-DVID_RTG) rtg_fetch_ddr3, honig_mem with rtg_blit2, ap68080_reset; ddr3_rst as in minimig_virtual_top.
// The PHY and the DRAM are a stand-in at the DFI: 16 bytes a line, right data only while +bad resets have been seen.
// Checked: every unit's data; no answer that nobody waits for; after each reset all units work again.
//   +rounds=<n> +seed=<n> +hold=<longest hard reset, in clk_28>   +pll: the DDR3's own PLL loses its lock in place of the hard reset (expected to FAIL, see run.sh)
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
    output ddr3_ck_p_o, ddr3_ck_n_o, output reg ddr3_cke_o, output reg ddr3_reset_n_o, output ddr3_ras_n_o, ddr3_cas_n_o, ddr3_we_n_o, ddr3_cs_n_o, ddr3_odt_o,
    output [2:0] ddr3_ba_o, output [13:0] ddr3_addr_o, output [1:0] ddr3_dm_o, inout [1:0] ddr3_dqs_p_io, ddr3_dqs_n_io, inout [15:0] ddr3_dq_io);
    integer bad = 0, resets = 0, low = 0, minlow = 100000, errs = 0, i, k;
    reg [127:0] mem [0:65535];
    reg [13:0]  row [0:7];
    reg [7:0]   opn;
    reg [15:0]  wq [0:15], rq [0:15];
    reg [3:0]   ww = 0, wr = 0, rw = 0, rr = 0;
    reg [1:0]   wb = 0, rb = 0;
    reg [4:0]   en = 0;
    reg [5:0]   p;
    reg         rd = 1'b0;
    integer     inits = 0;                                  // mode registers written since the reset
    wire        eye = p >= 51 && p < 55 && resets > bad;
    wire [3:0]  c = {dfi_cs_n_i, dfi_ras_n_i, dfi_cas_n_i, dfi_we_n_i};
    wire [23:0] la = {row[dfi_bank_i], dfi_bank_i, dfi_address_i[9:3]};
    assign dfi_rddata_dnv_o = 2'b00;
    task fresh; for (i = 0; i < 65536; i = i + 1) for (k = 0; k < 8; k = k + 1) mem[i][16 * k +: 16] = {i[12:0], k[2:0]}; endtask
    initial fresh;
    always @(posedge clk_i) begin
        rd <= rst_i;
        ddr3_cke_o <= !rst_i && dfi_cke_i; ddr3_reset_n_o <= !rst_i && dfi_reset_n_i;
        if (rst_i) begin
            if (!rd) begin resets = resets + 1; low = 0; end
            low = low + 1; {ww, wr, rw, rr, wb, rb, en, opn} <= 0; dfi_rddata_valid_o <= 1'b0; inits = 0; p <= 6'd43;
        end else begin
            if (rd && low < minlow) minlow = low;
            if (cfg_valid_i) p <= {cfg_i[10:8], cfg_i[2:0]};
            if (c == 4'b0000) inits = inits + 1;
            if (c == 4'b0011) begin row[dfi_bank_i] <= dfi_address_i[13:0]; opn[dfi_bank_i] <= 1'b1; end
            if (c == 4'b0010) begin if (dfi_address_i[10]) opn <= 8'd0; else opn[dfi_bank_i] <= 1'b0; end
            if ((c == 4'b0100 || c == 4'b0101) && (!opn[dfi_bank_i] || inits != 4)) begin errs = errs + 1; $display("DRAM: a column command to a closed bank or before its start, %0t", $time); end
            if (c == 4'b0100) begin wq[ww] <= {la[23], la[14:0]}; ww <= ww + 1; end
            if (c == 4'b0101) begin rq[rw] <= {la[23], la[14:0]}; rw <= rw + 1; end
            if (dfi_wrdata_en_i) begin
                for (i = 0; i < 4; i = i + 1) if (!dfi_wrdata_mask_i[i]) mem[wq[wr]][32 * wb + 8 * i +: 8] = dfi_wrdata_i[8 * i +: 8];
                wb <= wb + 1; if (wb == 3) wr <= wr + 1;
            end
            en <= {en[3:0], dfi_rddata_en_i};
            dfi_rddata_valid_o <= en[4];
            if (en[4]) begin dfi_rddata_o <= mem[rq[rr]][32 * rb +: 32] ^ {32{!eye}}; rb <= rb + 1; if (rb == 3) rr <= rr + 1; end
        end
    end
endmodule

`ifndef L64
`define L64 0       // 1: ddr3_fastram LINE64, lines of 64 bytes, each block and the long word its register shows a clock later
`endif
module hard_tb;
reg clk = 1'b0; always #4.4 clk = !clk;
reg [1:0] ph = 0; always @(posedge clk) ph <= ph + 1;
integer seed = 1, rounds = 40, holdmax = 40, errs = 0;
function integer rnd(input integer n); rnd = $unsigned($random(seed)) % n; endfunction

// ------------------------------------------------ the resets, as minimig_openaars_top and minimig_virtual_top
reg  want_n = 1'b0, reset_n = 1'b0, chip_n = 1'b0;          // clk_28: gen_reset; the chipset's _cpu_reset
always @(posedge clk) if (ph == 3) reset_n <= want_n;
wire sdctl_rst = reset_n;
reg  ddr3_rst = 1'b1, ddr3_rst_l = 1'b1;
always @(posedge clk) begin ddr3_rst <= !sdctl_rst; ddr3_rst_l <= ddr3_rst; end
wire cpu_rst, rst_req, hurry; reg tg68_rst_114 = 1'b0, nt_reset_n = 1'b0;
ap68080_reset #(.LIMIT(8), .HURRY(6)) rst080 (.clk(clk), .ram_ok(sdctl_rst), .nreset_in(chip_n), .nreset(cpu_rst), .rst_req(rst_req), .rst_ack(1'b0), .hurry(hurry));
always @(posedge clk) begin tg68_rst_114 <= cpu_rst; nt_reset_n <= chip_n; end
wire cpu_n = tg68_rst_114;
`ifdef M_LATE
wire mr = ddr3_rst_l && ddr3_rst;       // starts a clock late
`elsif M_LATEEND
wire mr = ddr3_rst_l || ddr3_rst;
`elsif M_CPU
wire mr = ddr3_rst || !tg68_rst_114;
`elsif M_CPUONLY
wire mr = !tg68_rst_114;
`else
wire mr = ddr3_rst;
`endif

// ------------------------------------------------ the island
wire f_v, f_acc, f_rv; wire [15:0] f_wr; wire [31:0] f_a; wire [127:0] f_wd, f_q; wire [1:0] f_go;
wire v_v, v_acc, v_rv; wire [31:0] v_a; wire [127:0] s_q;
wire h_v, h_acc, h_rv, h_rd; wire [15:0] h_wr; wire [31:0] h_a; wire [127:0] h_wd;
wire done, island_rst; wire [13:0] st; wire [2:0] again;
ddr3_top #(.BIST(0), .CAL_READS_LOG2(1)) isl (.clk_50(1'b0), .clk_114(clk), .clk_114_locked(1'b1), .reset_n(reset_n), .init_done(done), .cal_status(st), .cal_again(again), .rst100(island_rst),
    .req_valid(f_v), .req_wr(f_wr), .req_addr(f_a), .req_wdata(f_wd), .req_accept(f_acc), .resp_valid(f_rv), .resp_rdata(f_q), .req_go(f_go),
    .vid_req_valid(v_v), .vid_req_addr(v_a), .vid_req_accept(v_acc), .vid_resp_valid(v_rv),
    .rtg_req_valid(h_v), .rtg_req_wr(h_wr), .rtg_req_addr(h_a), .rtg_req_wdata(h_wd), .rtg_req_accept(h_acc), .rtg_resp_valid(h_rv), .rtg_resp_rd(h_rd), .rtg_resp_rdata(s_q),
    .bist_start(1'b0), .bist_pattern(3'd0), .bist_range_log2(5'd0), .bist_mode(1'b0), .phy_cfg_valid(1'b0), .phy_dqs_inc(2'd0), .phy_dqs_rst(2'd0),
    .phy_dq_inc(2'd0), .phy_dq_rst(2'd0), .phy_rdlat(3'd0), .phy_rdsel(4'd0));

// every port's own account
integer nf = 0, nv = 0, nr = 0, nw = 0;
always @(posedge clk) begin
    if (ddr3_rst && (f_acc && f_v || v_acc && v_v || h_acc && h_v) && ddr3_rst_l) begin errs = errs + 1; $display("ACCOUNT: a request taken in the reset, %0t", $time); end
    if (ddr3_rst) begin nf = 0; nv = 0; nr = 0; nw = 0; if (ddr3_rst_l && (f_rv || v_rv || h_rv)) begin errs = errs + 1; $display("ACCOUNT: an answer in the reset, %0t", $time); end end
    else begin
        if (f_rv) nf = nf - 1; if (v_rv) nv = nv - 1; if (h_rv && h_rd) nr = nr - 1; if (h_rv && !h_rd) nw = nw - 1;
        if (nf < 0 || nf > 4 || nv < 0 || nr < 0 || nw < 0) begin errs = errs + 1; $display("ACCOUNT: an answer to nobody %0d %0d %0d %0d, %0t", nf, nv, nr, nw, $time); nf = 0; nv = 0; nr = 0; nw = 0; end
        if (f_v && f_acc) nf = nf + 1; if (v_v && v_acc) nv = nv + 1;
        if (h_v && h_acc) if (h_wr == 0) nr = nr + 1; else nw = nw + 1;
    end
end

// ------------------------------------------------ p0: ddr3_fastram: four stores, the line back; a line of the pattern
integer nd [0:5]; integer ed [0:5]; integer u;
initial for (u = 0; u < 6; u = u + 1) begin nd[u] = 0; ed[u] = 0; end
wire rdy, cack, lack, lbeat; reg [2:0] lb = 0; reg [31:0] lw_e = 0; reg lw_v = 0; wire [127:0] lq; wire [31:0] cq;
reg  creq = 0, cwe = 0, lreq = 0; reg [27:1] wadr = 0; reg [31:0] wdat = 0; reg [15:0] cn = 0; reg [3:0] cs = 0; reg [27:4] pl = 24'h15;
ddr3_fastram #(.L2(0), .POST(1), .LINE64(`L64), .RTG_WIN(4'hF)) fr (.sysclk(clk), .reset_in(sdctl_rst), .cache_rst(cpu_n), .cacheline_clr(1'b0), .cpu_cache_ctrl(4'd0),
    .ddr_ready(rdy), .wr_idle(), .wr_took(), .wr_sent(), .wr_push(1'b0), .rtg_wr(h_v && h_acc && h_wr != 0), .cpu_req(creq), .cpu_we(cwe), .cpu_ir(1'b0),
    .cpu_wadr(wadr), .cpu_bs(4'hF), .cpu_wdat(wdat), .cpu_rdat(cq), .cpu_ack(cack), .line_req(lreq), .line_ack(lack), .line_rdat(lq), .line_all(`L64 != 0), .line_go(f_go), .line_beat(lbeat),
    .clk_mem(clk), .init_done(done), .req_valid(f_v), .req_wr(f_wr), .req_addr(f_a), .req_wdata(f_wd), .req_accept(f_acc), .resp_valid(f_rv), .resp_rdata(f_q));
reg [23:0] sl;
always @(posedge clk)
    if (!cpu_n) begin creq <= 0; lreq <= 0; cs <= 0; lb <= 0; end
    else if (`L64 != 0 && rdy && (cs == 9 || cs == 11)) begin
        if (lb == 0 && !lreq) lreq <= 1;
        if (lbeat) begin
            lreq <= 0; lb <= lb + 1; nd[0] = nd[0] + 1;
            if (cs == 9 ? lb == 0 && lq !== {16'd3, cn, 16'd2, cn, 16'd1, cn, 16'd0, cn} : lq[15:0] !== {pl[16:6], pl[5:4] + lb[1:0], 3'd0})
                begin ed[0] = ed[0] + 1; $display("CPU line, block %0d: %h, %0t", lb, lq, $time); end
            if (lb == 3) begin lb <= 0; cs <= cs + 1; end end end
    else if (rdy) case (cs)
        0: begin sl = 24'h004000 + (cn % 4096); wadr <= {sl, 3'd0}; wdat <= {cn, 16'h0000}; cwe <= 1; cs <= 1; end
        1, 3, 5, 7: begin creq <= 1; if (creq && cack) begin creq <= 0; cs <= cs + 1; wadr[3:2] <= wadr[3:2] + 1; wdat <= wdat + 1; end end
        2, 4, 6: cs <= cs + 1;
        8: begin wadr <= {sl, 3'd0}; cwe <= 0; cs <= 9; end
        9: begin lreq <= 1; if (lreq && lack) begin lreq <= 0; cs <= 10; nd[0] = nd[0] + 1;
               if (lq !== {16'd3, cn, 16'd2, cn, 16'd1, cn, 16'd0, cn}) begin ed[0] = ed[0] + 1; $display("CPU: %h for %h, %0t", lq, cn, $time); end end end
        10: begin wadr <= {pl, 3'd0}; if (!lack) cs <= 11; end
        11: begin lreq <= 1; if (lreq && lack) begin lreq <= 0; cs <= 12; nd[0] = nd[0] + 1; if (lq[15:0] !== {pl[16:4], 3'd0}) begin ed[0] = ed[0] + 1; $display("CPU line: %h, %0t", lq, $time); end end end
        default: if (!lack) begin cs <= 0; cn <= cn + 1; pl <= pl == 24'h15 * 60 ? 24'h15 : pl + 24'h15; end
    endcase

always @(posedge clk) begin lw_v <= cpu_n && lbeat; lw_e <= {lq[15:0], lq[31:16]}; if (lw_v && cpu_n && cq !== lw_e) begin ed[0] = ed[0] + 1; $display("CPU line's long word %h for %h, %0t", cq, lw_e, $time); end end

// ------------------------------------------------ p1: the picture and Natty; a picture's end every 3000 clocks, none while the chipset is in reset
integer fc = 0; reg frame_n = 0;
always @(posedge clk) begin fc = fc == 2999 ? 0 : fc + 1; frame_n <= chip_n && fc > 20; end
`ifndef VID_RTG
wire e_xacc, e_xv, e_we; wire [35:0] e_wd; wire [6:0] e_wl; reg [6:0] e_rl = 0; reg x = 0, xo = 0; reg [27:4] xa = 24'h001000; integer xc = 0; reg [12:0] pw = 0; reg pv = 0;
reg [3:0] pace = 0; always @(posedge clk) pace <= pace == 11 ? 0 : pace + 1;       // 40 % of the bus
wire e_free = e_rl != e_wl && pace == 0;
eaga_fetch u0(.clk(clk), .reset_n(frame_n), .stream(1'b0), .fmt32(1'b0), .show(1'b1), .card(1'b0),
    .ln_addr(28'h0020000), .ln_bytes(13'd512), .ln_valid(1'b1), .ln_next(), .vreq(v_v), .vaddr(v_a), .vaccept(v_acc),
    .vvalid(v_rv), .vdata(s_q), .aux_req(x), .aux_addr(xa), .aux_accept(e_xacc), .aux_valid(e_xv),
    .we(e_we), .waddr(), .wd(e_wd), .wline(e_wl), .line_free(e_free), .low(), .mem_rst(mr));
// natty_mem: `asked` and `got`, one line at a time
always @(posedge clk) begin
    e_rl <= frame_n ? e_rl + e_free : 7'd0;
    if (!nt_reset_n) begin x <= 0; xo <= 0; end
    else begin
        if (x && e_xacc) begin x <= 0; xo <= 1; end
        if (!x && !xo && rnd(30) == 0) begin x <= 1; xa[11:4] <= xa[11:4] + 1; end
        if (xo && e_xv) begin xo <= 0; nd[2] = nd[2] + 1; if (s_q[15:0] !== {xa[16:4], 3'd0}) begin ed[2] = ed[2] + 1; $display("NATTY: %h for line %h, %0t", s_q[15:0], xa, $time); end end
    end
    // the picture: 128 long words a row, each {row's line, word}
    if (!frame_n) pw <= 0;
    else if (e_we) begin pw <= pw + 1; nd[1] = nd[1] + 1;
        if (e_wd[31:0] !== {6'd0, 2'd0, pw[6:2], pw[1:0], 1'b0, 6'd0, 2'd0, pw[6:2], pw[1:0], 1'b1}) begin ed[1] = ed[1] + 1; if (ed[1] < 5) $display("PICTURE: %h at %h, %0t", e_wd, pw, $time); end end
end
`else
wire r_we; wire [15:0] r_wd; reg [9:0] rn = 0;
rtg_fetch_ddr3 u1(.clk(clk), .reset_n(frame_n), .enable(1'b1), .ln_addr(25'd0), .ln_words(12'd64), .ln_next(), .vreq(v_v), .vaddr(v_a),
    .vaccept(v_acc), .vvalid(v_rv), .vdata(s_q), .we(r_we), .wd(r_wd), .level(11'd0), .low(), .mem_rst(mr));
always @(posedge clk) begin nd[2] = nd[2] + 1;
    if (!frame_n) rn <= 0;
    else if (r_we) begin rn <= rn + 1; nd[1] = nd[1] + 1; if (r_wd !== {10'd0, rn[5:0]}) begin ed[1] = ed[1] + 1; if (ed[1] < 5) $display("PICTURE: %h at %h, %0t", r_wd, rn, $time); end end
end
`endif

// ------------------------------------------------ p2: Honig's reads (t), its writes and reads back (z), the blitter
wire b_busy, b_v, b_acc, b_rv; wire [15:0] b_wr; wire [31:0] b_a; wire [127:0] b_wd, b_q;
reg r_we2 = 0; reg [5:0] r_a = 0; reg [31:0] r_d = 0;
rtg_blit2 bl(.clk(clk), .reset_n(cpu_n), .reg_we(1'b0), .a(4'd0), .d(16'd0), .reg_we32(r_we2), .a32(r_a), .d32(r_d),
    .busy(b_busy), .status(), .cpu_wr_idle(1'b1), .hold(1'b0), .req_valid(b_v), .req_wr(b_wr), .req_addr(b_a),
    .req_wdata(b_wd), .req_accept(b_acc), .resp_valid(b_rv), .resp_rdata(b_q), .mem_rst(mr));
reg [3:0] bs = 0;
always @(posedge clk) begin
    r_we2 <= 0;
    if (!cpu_n) bs <= 0;
    else if (bs < 5) begin r_we2 <= 1; bs <= bs + 1;
        case (bs) 0: begin r_a <= 0; r_d <= 32'h1000; end 1: begin r_a <= 1; r_d <= 32'h4000; end 2: begin r_a <= 2; r_d <= 32'h01000100; end
            3: begin r_a <= 3; r_d <= {16'd128, 16'd2}; end default: begin r_a <= 5; r_d <= 1; end endcase end
    else if (bs < 9) bs <= bs + 1;
    else if (!b_busy) begin bs <= 0; nd[4] = nd[4] + 1; end
    if (b_v && b_acc && b_wr != 0 && b_wd[15:0] !== {1'b0, b_a[15:4] + 12'h300, 3'd0}) begin ed[4] = ed[4] + 1; if (ed[4] < 5) $display("BLIT: %h to %h, %0t", b_wd, b_a, $time); end
end
wire t_acc, t_rv, z_acc, z_rv; wire [127:0] t_q, z_q; reg [7:0] ta = 0, tn = 0; reg [3:0] zi = 0, zr = 0; reg zw = 1; reg [15:0] zg = 0;
honig_mem hm(.clk(clk), .reset_n(cpu_n), .z3_base(32'd0), .z3_ena(4'd0), .rtg_ena(1'b1), .hold(1'b0), .hurry(1'b0), .bad_addr(), .bad_clr(1'b0),
    .t_req_valid(cpu_n && ta[2:0] - tn[2:0] != 3'd7), .t_req_wr(16'd0), .t_req_addr({20'h40000, ta, 4'd0}), .t_req_wdata(128'd0), .t_req_accept(t_acc), .t_resp_valid(t_rv), .t_resp_rdata(t_q), .t_idle(),
    .z_req_valid(cpu_n && !zi[3]), .z_req_wr({16{zw}}), .z_req_addr({20'h40040, 1'b0, zi[2:0], 8'd0}), .z_req_wdata({8{zg + {13'd0, zi[2:0]}}}), .z_req_accept(z_acc), .z_resp_valid(z_rv), .z_resp_rdata(z_q), .z_idle(),
    .d_req_valid(1'b0), .d_req_wr(16'd0), .d_req_addr(32'd0), .d_req_wdata(128'd0), .d_req_accept(), .d_resp_valid(), .d_resp_rdata(), .d_idle(),
    .b_req_valid(b_v), .b_req_wr(b_wr), .b_req_addr(b_a), .b_req_wdata(b_wd), .b_req_accept(b_acc), .b_resp_valid(b_rv), .b_resp_rdata(b_q),
    .req_valid(h_v), .req_wr(h_wr), .req_addr(h_a), .req_wdata(h_wd), .req_accept(h_acc), .resp_valid(h_rv), .resp_rd(h_rd), .resp_rdata(s_q), .mem_rst(mr));
always @(posedge clk)
    if (!cpu_n) begin ta <= 0; tn <= 0; zi <= 0; zr <= 0; zw <= 1; end
    else begin
        if (t_acc) ta <= ta + 1;
        if (t_rv) begin tn <= tn + 1; nd[3] = nd[3] + 1; if (t_q[15:0] !== {5'd0, tn, 3'd0}) begin ed[3] = ed[3] + 1; if (ed[3] < 5) $display("HONIG t: %h for %h, %0t", t_q, tn, $time); end end
        if (z_acc) zi <= zi + 1;
        if (zw && zi[3]) begin zw <= 0; zi <= 0; end
        if (z_rv) begin zr <= zr + 1; if (z_q !== {8{zg + {13'd0, zr[2:0]}}}) begin ed[5] = ed[5] + 1; if (ed[5] < 5) $display("HONIG z: %h for %h+%h, %0t", z_q, zg, zr, $time); end
            if (zr == 7) begin zr <= 0; zi <= 0; zw <= 1; zg <= zg + 8; nd[5] = nd[5] + 1; end end
    end

// ------------------------------------------------ the rounds
integer n, w, kind, t0, dead, nh = 0, nc = 0, nb = 0, rel, was [0:5], hangs [0:5], deadcal = 0, gap, m;
reg pll; reg live;
task newcal; begin isl.u_phy.resets = 1; isl.u_phy.bad = rnd(3) == 0 ? rnd(4) : 0; end endtask        // (in the reset) how many tries it will need
initial begin
    if ($value$plusargs("seed=%d", seed)) ; if ($value$plusargs("rounds=%d", rounds)) ; if ($value$plusargs("hold=%d", holdmax)) ; pll = $test$plusargs("pll");
    for (u = 0; u < 6; u = u + 1) hangs[u] = 0;
    repeat (120) @(posedge clk);
    want_n = 1; repeat (60) @(posedge clk); chip_n = 1;
    for (n = 0; n < rounds; n = n + 1) begin
        // all of it must run
        t0 = 0; while (!st[13] && t0 < 60000) begin @(posedge clk); t0 = t0 + 1; end
        if (done !== 1'b1) begin repeat (5) @(posedge clk); end
        for (u = 0; u < 6; u = u + 1) was[u] = nd[u];
        t0 = 0; live = 0;
        while (!live && t0 < 40000) begin @(posedge clk); t0 = t0 + 1; live = 1; for (u = 0; u < 6; u = u + 1) if (nd[u] - was[u] < 2) live = 0; end
        for (u = 0; u < 6; u = u + 1) if (nd[u] - was[u] < 2) begin hangs[u] = hangs[u] + 1; if (hangs[u] < 3) $display("HANG: unit %0d in round %0d (the last reset: kind %0d), %0t", u, n, kind, $time); end
        repeat (rnd(1500)) @(posedge clk);
        kind = rnd(11); if (kind > 7) kind = 0;            // 0: the CPU's alone; 1 to 3: hard, the chipset's soon after; 4: hard in the CPU's; 5: two hard ones close together; 6: hard again in the calibration or a new try; 7: hard, the CPU's end first
        if (kind == 0) begin chip_n = 0; repeat (60 + rnd(300)) @(posedge clk); chip_n = 1; nc = nc + 1; end
        else begin
            nh = nh + 1;
            if (kind == 4) begin chip_n = 0; repeat (rnd(400)) @(posedge clk); end
            if (pll) begin isl.u_pll.locked_o = 0; repeat (8) @(posedge clk); newcal; repeat (12 + rnd(400)) @(posedge clk); isl.u_pll.locked_o = 1; end
            else begin
                @(negedge clk); want_n = 0;
                if (rnd(2)) begin repeat (rnd(12)) @(posedge clk); chip_n = 0; repeat (8) @(posedge clk); newcal; end
                else begin repeat (8) @(posedge clk); newcal; repeat (rnd(200)) @(posedge clk); chip_n = 0; end
                repeat (4 * (2 + rnd(holdmax))) @(posedge clk);
                want_n = 1;
                if (kind == 5) begin repeat (4 + rnd(40)) @(posedge clk); want_n = 0; repeat (8) @(posedge clk); newcal; repeat (4 * (2 + rnd(holdmax))) @(posedge clk); want_n = 1; end
                if (kind == 6) begin nb = nb + 1; repeat (rnd(14000)) @(posedge clk); want_n = 0; repeat (8) @(posedge clk); newcal; repeat (4 * (2 + rnd(holdmax))) @(posedge clk); want_n = 1; end
                if (kind != 7) repeat (rnd(300)) @(posedge clk);
                if (kind == 3) repeat (9000) @(posedge clk);
                chip_n = 1;
            end
        end
    end
    m = 0;
    for (u = 0; u < 6; u = u + 1) begin
`ifdef VID_RTG
        if (u != 2)                 // (no Natty here: a clock counter in its place)
`endif
        $display("%s %0d done, %0d wrong, %0d hung", u == 0 ? "CPU stores, lines" : u == 1 ? "picture          " : u == 2 ? "Natty's lines    " : u == 3 ? "Honig's reads    " : u == 4 ? "blitter          " : "Honig's writes   ", nd[u], ed[u], hangs[u]);
        m = m + ed[u] + hangs[u];
    end
    $display("HARD TB: %0d hard resets (%0d in a calibration), %0d of the CPU alone, shortest DRAM reset %0d clocks, DRAM errors %0d, account errors %0d: %s",
             nh, nb, nc, isl.u_phy.minlow, isl.u_phy.errs, errs, m + errs + isl.u_phy.errs == 0 ? "PASS" : "FAIL");
    $finish;
end
endmodule
