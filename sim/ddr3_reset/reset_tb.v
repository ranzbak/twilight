// The board's hard reset (RESET_N) also resets the DDR3 controller: whatever a unit had asked it is never answered.  The CPU's
// reset alone does not, and then the answers still come.  Every unit that counts them must work again after both.
// The picture and Natty (0, 1) run on through the CPU's reset; the others are reset with it, and their old answers are in long before its end.
//   0 eaga_fetch (picture and Natty's lines)   1 rtg_fetch_ddr3   2 rtg_blit2 alone
//   3 honig_mem with rtg_blit2 behind it       4 rtg_blit_ddr3
//   5 ddr3_fastram's line port, 6 the same with LINE64 (its writes and single reads: ../ddr3, test f)
// Each round: work, a reset at another clock of it, and after it all the work must be right.
`timescale 1ns / 1ns
module mem_port(input clk, input rst, input v, input [15:0] wr, input [31:0] a, output acc,
                output rv, output rd, output [127:0] q, output ready, output [127:0] held);
    // as ddr3_sched: a read's data 24 clocks after the request, a write's ack in the next clock, or after a read's that comes just then;
    // takes nothing for 100 clocks after its reset (the calibration)
    reg [6:0]   cal = 7'd0;
    reg [23:0]  pv = 24'd0;
    reg [23:4]  pa [0:23];
    integer i;
    reg [1:0] ph = 2'd0;                        // a line takes the bus for 4 clocks
    reg         wa = 1'b0;
    assign acc = v && cal == 7'd100 && ph == 2'd0 && !(wa && wr != 16'd0);
    always @(posedge clk) begin
        ph  <= acc ? 2'd3 : ph - (ph != 2'd0);
        cal <= rst ? 7'd0 : cal + (cal != 7'd100);
        pv  <= rst ? 24'd0 : {pv[22:0], acc && wr == 16'd0};
        wa  <= !rst && ((acc && wr != 16'd0) || (wa && rd));
        pa[0] <= a[23:4];
        for (i = 1; i < 24; i = i + 1) pa[i] <= pa[i-1];
    end
    assign rd = pv[23];
    assign rv = rd || wa;
    assign ready = cal == 7'd100;
    reg [127:0] q_r;                            // p0_rdata: until the next read's
    always @(posedge clk) if (rd) q_r <= q;
    assign held = rd ? q : q_r;
    genvar g;                                   // word k: {address bits 16:4, k}
    generate for (g = 0; g < 8; g = g + 1) begin : w
        wire [2:0] k = g;
        assign q[16*g +: 16] = {pa[23][16:4], k};
    end endgenerate
endmodule

module reset_tb;
reg clk = 1'b0;
always #5 clk = !clk;
reg cpu_n = 1'b0, hard = 1'b1;                  // tg68_rst_114; the controller's reset
reg vid_n = 1'b0;                               // units 0 and 1: low in the hard reset only
reg ddr3_rst = 1'b1;                            // minimig_virtual_top's
always @(posedge clk) ddr3_rst <= hard;
`ifdef TEETH
wire mr = 1'b0;                                 // as before the repair
`elsif TOOTH_CPU
wire mr = ddr3_rst || !cpu_n;                   // cleared with the CPU's reset too
`else
wire mr = ddr3_rst;
`endif
`ifdef OLD
`define MR
`else
`define MR ,.mem_rst(mr)
`endif

reg  [6:0] go = 7'd0;                           // start the unit's work
reg  [6:0] ok = 7'd0;                           // it is done
integer    bad [0:6];
reg        r_we = 1'b0; reg [5:0] r_a; reg [31:0] r_d;
integer    k, n, u, fails = 0, late;
initial for (k = 0; k < 7; k = k + 1) bad[k] = 0;

// ---------------------------------------------------------------- 0: eaga_fetch
wire e_v, e_acc, e_rv, e_next, e_xacc, e_xv, e_we, e_free;
wire [31:0] e_a; wire [127:0] e_q; wire [35:0] e_wd; wire [8:0] e_wa; wire [6:0] e_wl;
reg  [6:0] e_rl = 7'd0; reg e_x = 1'b0, e_out = 1'b0; reg [27:4] e_xa = 24'h001000; reg [7:0] e_nx = 8'd0, e_np = 8'd0;
assign e_free = e_rl != e_wl;
mem_port m0(clk, hard, e_v, 16'd0, e_a, e_acc, e_rv, , e_q, , );
eaga_fetch u0(.clk(clk), .reset_n(vid_n), .stream(1'b0), .fmt32(1'b0), .show(1'b1), .card(1'b0),
    .ln_addr(28'h0000000), .ln_bytes(13'd512), .ln_valid(1'b1), .ln_next(e_next), .vreq(e_v), .vaddr(e_a), .vaccept(e_acc),
    .vvalid(e_rv), .vdata(e_q), .aux_req(e_x), .aux_addr(e_xa), .aux_accept(e_xacc), .aux_valid(e_xv),
    .we(e_we), .waddr(e_wa), .wd(e_wd), .wline(e_wl), .line_free(e_free), .low() `MR);
always @(posedge clk) begin
    e_rl <= vid_n ? e_rl + e_free : 7'd0;
    e_out <= vid_n && !e_xv && (e_out || e_xacc);          // Natty: one line at a time
    if (e_xacc) begin e_x <= 1'b0; e_xa[7:4] <= e_xa[7:4] + 4'd1; end
    if (!vid_n) {e_x, e_nx, e_np} <= 17'd0;
    else begin
        if (e_xv) begin e_nx <= e_nx + (e_nx != 8'd255); if (!e_q[15]) bad[0] = bad[0] + 1; end       // Natty got a line of the picture
        else if (!e_x && !e_out) e_x <= 1'b1;
        if (e_we) begin e_np <= e_np + (e_np != 8'd255); if (e_wd[31]) bad[0] = bad[0] + 1; end   // the picture got Natty's
        ok[0] <= e_nx >= 8'd8 && e_np == 8'd255;
        if (r_we) {e_nx, e_np} <= 16'd0;                   // new work: count again
    end
end
// ---------------------------------------------------------------- 1: rtg_fetch_ddr3
wire f_v, f_acc, f_rv, f_we; wire [31:0] f_a; wire [127:0] f_q; wire [15:0] f_wd; reg [15:0] f_n = 16'd0, f_k = 16'd0;
mem_port m1(clk, hard, f_v, 16'd0, f_a, f_acc, f_rv, , f_q, , );
rtg_fetch_ddr3 u1(.clk(clk), .reset_n(vid_n), .enable(1'b1), .ln_addr(25'd0), .ln_words(12'd64), .ln_next(), .vreq(f_v), .vaddr(f_a),
    .vaccept(f_acc), .vvalid(f_rv), .vdata(f_q), .we(f_we), .wd(f_wd), .level(11'd0), .low() `MR);
always @(posedge clk)
    if (!vid_n) {f_n, f_k} <= 32'd0;
    else begin
        if (f_we) begin f_n <= f_n + 16'd1; f_k <= f_k + 16'd1; if (f_wd[5:0] !== f_n[5:0]) bad[1] = bad[1] + 1; end
        ok[1] <= f_k > 16'd300;
        if (r_we) f_k <= 16'd0;
    end
// ---------------------------------------------------------------- 2, 3: rtg_blit2, alone and behind honig_mem
wire [1:0]  b_busy, b_v, b_acc, b_rv; wire [15:0] b_wr [0:1]; wire [31:0] b_a [0:1]; wire [127:0] b_wd [0:1], b_q [0:1];
wire        h_v, h_acc, h_rv, h_rd; wire [15:0] h_wr; wire [31:0] h_a; wire [127:0] h_q;
wire        t_acc, t_rv; wire [127:0] t_q; reg [7:0] t_n = 8'd0; reg [15:0] t_a = 16'd0;
genvar g;
generate for (g = 0; g < 2; g = g + 1) begin : bl
    rtg_blit2 b(.clk(clk), .reset_n(cpu_n), .reg_we(1'b0), .a(4'd0), .d(16'd0), .reg_we32(r_we), .a32(r_a), .d32(r_d),
        .busy(b_busy[g]), .status(), .cpu_wr_idle(1'b1), .hold(1'b0), .req_valid(b_v[g]), .req_wr(b_wr[g]), .req_addr(b_a[g]),
        .req_wdata(b_wd[g]), .req_accept(b_acc[g]), .resp_valid(b_rv[g]), .resp_rdata(b_q[g]) `MR);
    always @(posedge clk) if (go[2+g]) begin       // a copy from $4000 to $1000: line for line
        if (b_v[g] && b_acc[g] && b_wr[g] != 16'd0 && b_wd[g][15:0] !== {1'b0, b_a[g][15:4] + 12'h300, 3'd0}) bad[2+g] = bad[2+g] + 1;
        ok[2+g] <= !b_busy[g] && !r_we && (g == 0 || t_n >= 8'd16);
    end
end endgenerate
mem_port m2(clk, hard, b_v[0], b_wr[0], b_a[0], b_acc[0], b_rv[0], , b_q[0], , );
mem_port m3(clk, hard, h_v, h_wr, h_a, h_acc, h_rv, h_rd, h_q, , );
honig_mem u3(.clk(clk), .reset_n(cpu_n), .z3_base(32'd0), .z3_ena(4'd0), .rtg_ena(1'b1), .hold(1'b0), .hurry(1'b0), .bad_addr(), .bad_clr(1'b0),
    .t_req_valid(go[3] && cpu_n), .t_req_wr(16'd0), .t_req_addr({16'h4000, t_a}), .t_req_wdata(128'd0), .t_req_accept(t_acc),
    .t_resp_valid(t_rv), .t_resp_rdata(t_q), .t_idle(),
    .z_req_valid(1'b0), .z_req_wr(16'd0), .z_req_addr(32'd0), .z_req_wdata(128'd0), .z_req_accept(), .z_resp_valid(), .z_resp_rdata(), .z_idle(),
    .d_req_valid(1'b0), .d_req_wr(16'd0), .d_req_addr(32'd0), .d_req_wdata(128'd0), .d_req_accept(), .d_resp_valid(), .d_resp_rdata(), .d_idle(),
    .b_req_valid(b_v[1]), .b_req_wr(b_wr[1]), .b_req_addr(b_a[1]), .b_req_wdata(b_wd[1]), .b_req_accept(b_acc[1]), .b_resp_valid(b_rv[1]), .b_resp_rdata(b_q[1]),
    .req_valid(h_v), .req_wr(h_wr), .req_addr(h_a), .req_wdata(), .req_accept(h_acc), .resp_valid(h_rv), .resp_rd(h_rd), .resp_rdata(h_q) `MR);
always @(posedge clk)
    if (!cpu_n) begin t_a <= 16'd0; t_n <= 8'd0; end
    else if (go[3]) begin
        if (t_acc) t_a <= t_a + 16'd16;
        if (t_rv) begin t_n <= t_n + (t_n != 8'd255); if (t_n != 8'd255 && t_q[15:3] !== {5'd0, t_n}) bad[3] = bad[3] + 1; end
    end
// ---------------------------------------------------------------- 4: rtg_blit_ddr3: four reads, then two writes, for ever
wire o_ra, o_rdv, o_wa, o_idle, o_v, o_acc, o_rv; wire [15:0] o_d, o_wr; wire [31:0] o_a; wire [127:0] o_q;
reg [2:0] o_n = 3'd0; reg [15:0] o_got = 16'd0; reg [3:0] o_w = 4'd0;
mem_port m4(clk, hard, o_v, o_wr, o_a, o_acc, o_rv, , o_q, , );
rtg_blit_ddr3 u4(.clk(clk), .rd_req(go[4] && cpu_n && o_n < 3'd4), .rd_adr({18'd0, o_n[1:0]}), .rd_ack(o_ra), .rd_valid(o_rdv), .rd_dat(o_d),
    .wr_req(go[4] && cpu_n && o_n >= 3'd4), .wr_adr(20'h100), .wr_dat(128'd0), .wr_be(16'hFFFF), .wr_ack(o_wa), .fence(1'b0), .fence_ok(), .wr_idle(o_idle),
    .cpu_wr_idle(1'b1), .hold(1'b0), .req_valid(o_v), .req_wr(o_wr), .req_addr(o_a), .req_wdata(), .req_accept(o_acc), .resp_valid(o_rv), .resp_rdata(o_q) `MR);
always @(posedge clk)
    if (!cpu_n) begin o_n <= 3'd0; o_got <= 16'd0; o_w <= 4'd0; end
    else if (go[4]) begin
        if (o_ra || o_wa) o_n <= o_n == 3'd5 ? 3'd0 : o_n + 3'd1;
        if (o_rdv) begin o_got <= o_got + 16'd1; if (o_d !== {11'd0, o_got[4:0]}) bad[4] = bad[4] + 1; end
        if (o_wa) o_w <= o_w + (o_w != 4'd15);
        ok[4] <= o_got >= 16'd64 && o_w >= 4'd4;
    end

// ---------------------------------------------------------------- 5, 6: ddr3_fastram's line port: one line of 16 bytes (LINE64: 64) after the other
generate for (g = 0; g < 2; g = g + 1) begin : fa
    wire f_v, f_acc, f_rv, f_rdy, l_ack, l_beat, up; wire [15:0] f_wr; wire [31:0] f_a; wire [127:0] f_wd, f_q, l_q;
    reg  l_req = 1'b0; reg [27:4] l_a = 24'd0; reg [1:0] b = 2'd0; reg [5:0] c = 6'd0;
    mem_port m(clk, hard, f_v, f_wr, f_a, f_acc, f_rv, , , f_rdy, f_q);
    ddr3_fastram #(.L2(0), .POST(1), .LINE64(g), .RTG_WIN(4'hF)) f(.sysclk(clk), .reset_in(!hard), .cache_rst(cpu_n), .cacheline_clr(1'b0), .cpu_cache_ctrl(4'd0),
        .ddr_ready(up), .wr_idle(), .wr_took(), .wr_sent(), .wr_push(1'b0), .rtg_wr(1'b0), .cpu_req(1'b0), .cpu_we(1'b0), .cpu_ir(1'b0),
        .cpu_wadr({l_a, 3'd0}), .cpu_bs(4'd0), .cpu_wdat(32'd0), .line_req(l_req), .line_ack(l_ack), .line_rdat(l_q), .line_all(1'b1), .line_go(2'b11), .line_beat(l_beat),
        .clk_mem(clk), .init_done(f_rdy), .req_valid(f_v), .req_wr(f_wr), .req_addr(f_a), .req_wdata(f_wd), .req_accept(f_acc), .resp_valid(f_rv), .resp_rdata(f_q));
    wire got = g == 0 ? l_ack && l_req : l_beat;
    always @(posedge clk)
        if (!cpu_n) begin l_req <= 1'b0; b <= 2'd0; c <= 6'd0; end
        else if (go[5+g]) begin
            if (got && l_q[15:0] !== {l_a[16:6], l_a[5:4] + b, 3'd0}) bad[5+g] = bad[5+g] + 1;
            if (got) b <= g == 0 ? 2'd0 : b + 2'd1;
            if (got && (g == 0 || b == 2'd3)) begin l_req <= 1'b0; l_a <= l_a + 24'h15; c <= c + (c != 6'd63); end
            else if (up && !l_req && !l_ack && b == 2'd0) l_req <= 1'b1;
            ok[5+g] <= c >= 6'd8;
        end
end endgenerate

// ----------------------------------------------------------------
task wreg(input [5:0] a, input [31:0] d); begin r_a <= a; r_d <= d; r_we <= 1'b1; @(posedge clk); end endtask
task work;                                      // starts all of it
begin
    ok = 7'd0;
    wreg(6'd0, 32'h1000); wreg(6'd1, 32'h4000); wreg(6'd2, 32'h01000100); wreg(6'd3, {16'd128, 16'd2}); wreg(6'd5, 32'h1);
    r_we <= 1'b0; @(posedge clk);
    go <= 7'h7F;
end endtask
integer was [0:6], hangs [0:6], wrong [0:6];
initial begin
    for (u = 0; u < 7; u = u + 1) begin hangs[u] = 0; wrong[u] = 0; end
    for (n = 0; n < 240; n = n + 1) begin       // even: the board's reset, odd: the CPU's alone
        if (n == 0) begin repeat (20) @(posedge clk); hard <= 1'b0; repeat (300) @(posedge clk); cpu_n <= 1'b1; vid_n <= 1'b1; end
        repeat (3) @(posedge clk);
        for (u = 0; u < 7; u = u + 1) was[u] = bad[u];
        work;
        late = 0;
        while (ok != 7'h7F && late < 4000) begin @(posedge clk); late = late + 1; end
        for (u = 0; u < 7; u = u + 1) begin
            if (!ok[u]) hangs[u] = hangs[u] + 1;
            if (bad[u] != was[u]) wrong[u] = wrong[u] + 1;
        end
        // the next work, cut off
        go <= 7'd0; cpu_n <= 1'b0; repeat (60) @(posedge clk); cpu_n <= 1'b1; repeat (60) @(posedge clk);
        work;
        repeat (n / 2) @(posedge clk);
        hard <= !n[0]; vid_n <= n[0]; cpu_n <= 1'b0; go <= 7'd0;
        repeat (50) @(posedge clk);
        hard <= 1'b0;
        repeat (200) @(posedge clk);
        cpu_n <= 1'b1; vid_n <= 1'b1;
    end
    for (u = 0; u < 7; u = u + 1) begin
        $display("%s: of 240 rounds %0d without an end, %0d with wrong data", u == 0 ? "eaga_fetch    " : u == 1 ? "rtg_fetch_ddr3" :
                 u == 2 ? "rtg_blit2     " : u == 3 ? "honig_mem     " : u == 4 ? "rtg_blit_ddr3 " : u == 5 ? "ddr3_fastram  " : "  with LINE64 ", hangs[u], wrong[u]);
        if (hangs[u] + wrong[u] != 0) fails = fails + 1;
    end
    $display("DDR3 RESET TB: %0d of 7 units failed", fails);
    $finish;
end
endmodule
