// maggie_pix: filter, light, depth test, blend and the lines of the depth buffer and the target (plan/maggie/M02; doc/maggie.md).
//
//   front    the addresses of a pixel ask for its lines at once, long before its texels are there; what the back needs waits in a FIFO
//            (up to 120 pixels, block RAM: so far ahead the reads can run)
//   colour   texels -> filter (columns, then rows) -> light -> light colour, never stops: 20 clocks into a FIFO that has the room (q_room)
//   back     old depth and old colour from the lines read, compare, blend, into the write buffers (maggie_line)
module maggie_pix #(
    parameter BILINEAR = 1,
    parameter BLEND = 1
) (
    input              clk,
    input              rst,
    input              b_z, b_nozw, b_16, b_add, b_mul,     // TEXMODE; only change while no_pixel
    input      [23:0]  b_col,
    input              px_take,
    output             px_ready,
    input              px_first,
    input      [15:0]  px_z,
    input      [31:0]  px_zaddr,
    input      [31:0]  px_daddr,
    output             empty,         // no pixel here and nothing left to write
    output             no_pixel,
    input              hurry,         // write at once
    // maggie_tex
    output             q_room,
    input              q_issue,
    input              q_valid,
    input      [131:0] q_t8,
    input      [8:0]   q_fx,
    input      [8:0]   q_fy,
    input              q_opaque,
    input      [7:0]   q_light,
    // memory
    output             z_req_valid, d_req_valid,
    output     [15:0]  z_req_wr, d_req_wr,
    output     [27:0]  z_req_line, d_req_line,
    output     [127:0] z_req_wdata, d_req_wdata,
    input              z_req_accept, d_req_accept,
    input              z_resp_valid, d_resp_valid,
    input      [127:0] z_resp_rdata, d_resp_rdata
);
wire blend = BLEND != 0 && (b_add || b_mul);

// ---- front ----
reg         a_v, a_znew, a_dnew;
reg  [15:0] a_z;
reg  [30:0] a_za, a_da;               // addresses / 2
wire        z_ok, d_ok, z_new, d_new;
reg         p_room;
wire        a_go = a_v && z_ok && d_ok && p_room;
assign px_ready = !a_v || a_go;
always @(posedge clk) begin
    if (px_take) begin
        a_z <= px_z; a_za <= px_zaddr[31:1]; a_da <= px_daddr[31:1];
        a_znew <= px_first || px_zaddr[31:4] != a_za[30:3];
        a_dnew <= px_first || px_daddr[31:4] != a_da[30:3];
    end
    a_v <= !rst && (px_take || (a_v && !a_go));
end
wire        i_v, r_pop, i_znew, i_dnew, i_room;
wire [15:0] i_z;
wire [2:0]  i_zp, i_dp;
maggie_fifo #(.W(24), .A(7), .LIMIT(128), .STYLE("block")) u_wait (
    .clk(clk), .rst(rst), .wr(a_go), .d({z_new, d_new, a_z, a_za[2:0], a_da[2:0]}), .room(i_room),
    .valid(i_v), .q({i_znew, i_dnew, i_z, i_zp, i_dp}), .rd(r_pop));

// ---- colour ----
reg  [5:0]  ccnt;                     // pixels between maggie_tex's memories and the back
reg         c_room;
assign q_room = c_room;
always @(posedge clk) begin
    if (rst) ccnt <= 6'd0;
    else if (q_issue != r_pop) ccnt <= q_issue ? ccnt + 6'd1 : ccnt - 6'd1;
    c_room <= ccnt < 6'd30;
end

wire        l0_v, l0_o;
wire [7:0]  l0_l;
wire [23:0] l0_c;
genvar g;
generate if (BILINEAR != 0) begin : g_f
    // {opaque, light, fy} go round the first blend
    reg  [7:0]  v;
    reg  [8:0]  s1, s2, s3, s4, s5, s6, s7, s8;
    reg  [8:0]  y1, y2, y3, y4;
    always @(posedge clk) begin
        v  <= rst ? 8'd0 : {v[6:0], q_valid};
        s1 <= {q_opaque, q_light}; s2 <= s1; s3 <= s2; s4 <= s3; s5 <= s4; s6 <= s5; s7 <= s6; s8 <= s7;
        y1 <= q_fy; y2 <= y1; y3 <= y2; y4 <= y3;
    end
    for (g = 0; g < 3; g = g + 1) begin : g_c
        wire [18:0] even, odd;        // rows
        wire [26:0] sum;
        maggie_lerp #(.W(11)) u_e (.clk(clk), .a(q_t8[11 * g +: 11]),      .b(q_t8[33 + 11 * g +: 11]), .f(q_fx), .q(even));
        maggie_lerp #(.W(11)) u_o (.clk(clk), .a(q_t8[66 + 11 * g +: 11]), .b(q_t8[99 + 11 * g +: 11]), .f(q_fx), .q(odd));
        maggie_lerp #(.W(19)) u_y (.clk(clk), .a(even), .b(odd), .f(y4), .q(sum));
        assign l0_c[8 * g +: 8] = sum[26:19];
    end
    assign l0_v = v[7];
    assign {l0_o, l0_l} = s8;
end else begin : g_p
    assign l0_v = q_valid;
    assign {l0_o, l0_l} = {q_opaque, q_light};
    assign l0_c = {q_t8[32:25], q_t8[21:14], q_t8[10:3]};
end endgenerate

// c * (light + 1) >> 8, then c * (light colour + 1) >> 8: c * l + c in a multiplier with its adder
wire [23:0] l3_c, l6_c;
reg  [5:0]  lv, lo;
always @(posedge clk) begin
    lv <= rst ? 6'd0 : {lv[4:0], l0_v};
    lo <= {lo[4:0], l0_o};
end
generate for (g = 0; g < 3; g = g + 1) begin : g_l
    wire [15:0] p, t;
    maggie_mul1 u_l (.clk(clk), .ce(1'b1), .a(l0_c[8 * g +: 8]), .b(l0_l), .q(p));
    maggie_mul1 u_t (.clk(clk), .ce(1'b1), .a(p[15:8]), .b(b_col[8 * g +: 8]), .q(t));
    assign l3_c[8 * g +: 8] = p[15:8];
    assign l6_c[8 * g +: 8] = t[15:8];
end endgenerate
wire        c_v, c_o, cf_room;
wire [23:0] c_c;
maggie_fifo #(.W(25), .A(5), .LIMIT(32)) u_colour (
    .clk(clk), .rst(rst), .wr(lv[5]), .d({lo[5], l6_c}), .room(cf_room), .valid(c_v), .q({c_o, c_c}), .rd(r_pop));

// ---- back ----
wire        zr_ok, dr_ok, z_stall, d_stall;
wire        ce = !(z_stall || d_stall);
assign r_pop = ce && i_v && c_v && zr_ok && dr_ok;
wire [63:0] zq, dq;

// r1: the halves of the old lines
reg         r1_v, r1_o, r1_zn, r1_dn;
reg  [23:0] r1_c;
reg  [15:0] r1_z;
reg  [2:0]  r1_zp, r1_dp;
// r2: the test done, the old colour as 8 bits a channel
reg         r2_v, r2_o, r2_zn, r2_dn;
reg  [23:0] r2_c, r2_d;
reg  [15:0] r2_z;
reg  [2:0]  r2_zp, r2_dp;
wire [15:0] zold = zq[16 * r1_zp[1:0] +: 16];
wire [15:0] d16  = dq[16 * r1_dp[1:0] +: 16];
wire [31:0] d32  = r1_dp[1] ? {dq[47:32], dq[63:48]} : {dq[15:0], dq[31:16]};
always @(posedge clk) if (ce) begin
    r1_o <= c_o; r1_c <= c_c; r1_z <= i_z; r1_zp <= i_zp; r1_dp <= i_dp; r1_zn <= i_znew; r1_dn <= i_dnew;
    r2_o <= r1_o && (!b_z || r1_z <= zold);
    r2_c <= r1_c; r2_z <= r1_z; r2_zp <= r1_zp; r2_dp <= r1_dp; r2_zn <= r1_zn; r2_dn <= r1_dn;
    r2_d <= b_16 ? {d16[15:11], d16[15:13], d16[10:5], d16[10:9], d16[4:0], d16[4:2]} : d32[23:0];
end

wire        e_v, e_o, e_zn, e_dn;     // r2 again, or after the blend
wire [23:0] e_c;
wire [15:0] e_z;
wire [2:0]  e_zp, e_dp;
wire        bl_busy;
generate if (BLEND != 0) begin : g_b
    reg  [2:0]  v;
    reg  [24:0] s1, s2, s3;
    reg  [23:0] c1, c2, c3;
    always @(posedge clk) begin
        if (rst) v <= 3'd0;
        else if (ce) v <= {v[1:0], r2_v};
        if (ce) begin
            s1 <= {r2_o, r2_zn, r2_dn, r2_z, r2_zp, r2_dp}; s2 <= s1; s3 <= s2;
        end
    end
    for (g = 0; g < 3; g = g + 1) begin : g_c
        wire [15:0] m;
        reg  [8:0]  a1;               // the sum; copy: the old colour counts as 0
        reg  [7:0]  a2, a3;
        maggie_mul1 u_m (.clk(clk), .ce(ce), .a(r2_d[8 * g +: 8]), .b(r2_c[8 * g +: 8]), .q(m));
        always @(posedge clk) if (ce) begin
            a1 <= {1'b0, r2_c[8 * g +: 8]} + {1'b0, r2_d[8 * g +: 8] & {8{b_add}}};
            a2 <= a1[7:0] | {8{a1[8]}};
            a3 <= a2;
        end
        assign e_c[8 * g +: 8] = b_mul ? m[15:8] : a3;
    end
    assign e_v = v[2];
    assign bl_busy = |v;
    assign {e_o, e_zn, e_dn, e_z, e_zp, e_dp} = s3;
end else begin : g_nb
    assign {e_v, e_o, e_zn, e_dn, e_c, e_z, e_zp, e_dp} = {r2_v, r2_o, r2_zn, r2_dn, r2_c, r2_z, r2_zp, r2_dp};
    assign bl_busy = 1'b0;
end endgenerate

// w: into the write buffers
reg         w_v, w_zn, w_dn;
reg  [15:0] w_z;
reg  [31:0] w_d;
reg  [7:0]  w_zb, w_db;
always @(posedge clk) begin
    if (rst) {r1_v, r2_v, w_v} <= 3'd0;
    else if (ce) {r1_v, r2_v, w_v} <= {r_pop, r1_v, e_v};
    if (ce) begin
        w_zn <= e_zn; w_dn <= e_dn;
        w_z  <= e_z;
        w_zb <= (e_o && b_z && !b_nozw) ? 8'd1 << e_zp : 8'd0;
        w_db <= !e_o ? 8'd0 : b_16 ? 8'd1 << e_dp : 8'd3 << {e_dp[2:1], 1'b0};
        // word 0 of a long is its high half
        w_d  <= b_16 ? {2{e_c[23:19], e_c[15:10], e_c[7:3]}} : {e_c[15:0], 8'd0, e_c[23:16]};
    end
end

// ---- when nothing comes any more, what is in the write buffers goes out ----
// 16 clocks after the last pixel, or at once if the next one waits for just that, or its job (hurry)
reg  [7:0]  pcnt;                     // pixels between the front and the write buffers
reg  [3:0]  tmo;
reg         a_wait;
wire        w_out = ce && w_v;
wire        none = pcnt == 8'd0;
wire        drain = none && ((!a_v && (hurry || (&tmo))) || (a_v && a_wait && !a_go));
always @(posedge clk) begin
    if (rst) pcnt <= 8'd0;
    else if (a_go != w_out) pcnt <= a_go ? pcnt + 8'd1 : pcnt - 8'd1;
    p_room <= pcnt < 8'd120;
    a_wait <= a_v && !a_go && none;
    if (!none || a_v || rst) tmo <= 4'd0;
    else if (!(&tmo)) tmo <= tmo + 4'd1;
end
wire z_clean, d_clean;
assign no_pixel = none && !a_v;
assign empty = no_pixel && z_clean && d_clean;

maggie_line #(.READ(1)) u_z (
    .clk(clk), .rst(rst), .en(b_z), .rd_en(1'b1),
    .p_v(a_v), .p_new(a_znew), .p_line(a_za[30:3]), .p_ok(z_ok), .p_go(a_go), .p_isnew(z_new),
    .ce(ce), .r_new(i_znew), .r_ok(zr_ok), .r_go(r_pop), .r_half(i_zp[2]), .r_q(zq),
    .w_v(w_v), .w_new(w_zn), .w_stall(z_stall), .w_be(w_zb), .w_d({8{w_z}}), .drain(drain), .clean(z_clean),
    .req_valid(z_req_valid), .req_wr(z_req_wr), .req_line(z_req_line), .req_wdata(z_req_wdata), .req_accept(z_req_accept),
    .resp_valid(z_resp_valid), .resp_rdata(z_resp_rdata));

maggie_line #(.READ(BLEND)) u_d (
    .clk(clk), .rst(rst), .en(1'b1), .rd_en(blend),
    .p_v(a_v), .p_new(a_dnew), .p_line(a_da[30:3]), .p_ok(d_ok), .p_go(a_go), .p_isnew(d_new),
    .ce(ce), .r_new(i_dnew), .r_ok(dr_ok), .r_go(r_pop), .r_half(i_dp[2]), .r_q(dq),
    .w_v(w_v), .w_new(w_dn), .w_stall(d_stall), .w_be(w_db), .w_d({4{w_d}}), .drain(drain), .clean(d_clean),
    .req_valid(d_req_valid), .req_wr(d_req_wr), .req_line(d_req_line), .req_wdata(d_req_wdata), .req_accept(d_req_accept),
    .resp_valid(d_resp_valid), .resp_rdata(d_resp_rdata));
endmodule

// a * 256 + (b - a) * f, f = 0 .. 256, 4 clocks
module maggie_lerp #(
    parameter W = 11
) (
    input              clk,
    input      [W-1:0] a,
    input      [W-1:0] b,
    input      [8:0]   f,
    output     [W+7:0] q
);
reg signed [W:0] a1, b1, d2;
reg signed [9:0] f1, f2;
reg [W-1:0] a2, a3;
(* use_dsp = "yes" *) reg signed [W+9:0] m, p;
always @(posedge clk) begin
    a1 <= {1'b0, a}; b1 <= {1'b0, b}; f1 <= {1'b0, f};
    d2 <= b1 - a1; f2 <= f1; a2 <= a1[W-1:0];
    m  <= d2 * f2; a3 <= a2;
    p  <= m + $signed({2'b00, a3, 8'd0});
end
assign q = p[W+7:0];
endmodule

// a * (b + 1), 3 clocks
module maggie_mul1 (
    input             clk,
    input             ce,
    input      [7:0]  a,
    input      [7:0]  b,
    output     [15:0] q
);
reg [7:0]  a1, b1, a2;
(* use_dsp = "yes" *) reg [15:0] m, p;
always @(posedge clk) if (ce) begin
    a1 <= a; b1 <= b;
    m  <= a1 * b1; a2 <= a1;
    p  <= m + {8'd0, a2};
end
assign q = p;
endmodule
