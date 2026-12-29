// maggie_tex: the texels of a pixel (plan/maggie/M02; the rules: doc/maggie.md).
//
//   coordinates   U, V -> texel and fraction: the shift by the level's size is a multiplication, wrap and clamp; 4 clocks, then a FIFO
//   look-up       one tag a clock for each 16-byte line the pixel needs and the pixel before did not; a miss asks for the line and
//                 leaves a "fill" in the FIFO before the pixel (128 deep, block RAM: the reads run that far ahead)
//   head          fills write their line when it is there, pixels read: a line is replaced only when no earlier pixel needs it
//   decode        8 * colour of the four texels of the filter, each c0 * w + c1 * (8 - w)
//
// The cache: 256 lines = 512 DXT1 blocks, at the block's low coordinates (32 x 16 blocks), so no address is needed to look a line up; the
// tag is the rest of the coordinates and the level.  Emptied with b_new: the tags have the number of the texture (gen) too, so that only
// every 16th time the memory is really cleared, in 256 clocks.  With BILINEAR four memories hold a texel parity each (columns
// even / odd, rows even / odd): the 2 x 2 texels of a filter are always one of each, so nothing has to be turned round but the weights.
//
// Without a miss a pixel takes one clock, and one more for each line beyond the first that the filter newly reaches.
module maggie_tex #(
    parameter BILINEAR = 1,
    parameter MIP = 1
) (
    input              clk,
    input              rst,
    input              b_new,         // the texture may be another: empty the cache.  Only while no pixel is here
    input      [27:0]  b_tex,         // its address / 16
    input      [3:0]   b_top,         // log2 of its size
    input              b_bil,
    input              b_clamp,
    output             flushing,
    input              px_take,
    output             px_room,
    input      [31:0]  px_u,
    input      [31:0]  px_v,
    input      [3:0]   px_size,
    input      [7:0]   px_light,
    // memory, reads only
    output reg         t_req_valid,
    output reg [27:0]  t_req_line,
    input              t_req_accept,
    input              t_resp_valid,
    input      [127:0] t_resp_rdata,
    // texels, no way to stop them: q_room says that there is space for one more
    input              q_room,
    output             q_issue,       // a pixel is on its way
    output             q_valid,
    output     [131:0] q_t8,          // {row odd: {col odd, col even}, row even: {...}} x {R, G, B} x 11 bits; without BILINEAR only the lowest 33
    output     [8:0]   q_fx,          // weight of the odd columns, 0 .. 256
    output     [8:0]   q_fy,          // weight of the odd rows
    output             q_opaque,
    output     [7:0]   q_light
);

// ---- coordinates ----
// level - 5; texel = c[23:0] * 2^(level - 5) >> 19, the 8 bits below are the fraction
wire [2:0] in_s = MIP != 0 ? px_size[2:0] - 3'd5 : b_top[2:0] - 3'd5;
reg         f1_v, f2_v, f3_v, f4_v;
reg  [23:0] f1_u, f1_v0;
reg  [5:0]  f1_k;
reg  [29:0] f2_u, f2_v0, f3_u, f3_v0;
reg  [3:0]  f1_c, f2_c, f3_c;         // clamp: {V >= 1, V < 0, U >= 1, U < 0}
reg  [2:0]  f1_s, f2_s, f3_s, f4_s;
reg  [7:0]  f1_l, f2_l, f3_l, f4_l;
reg  [9:0]  f4_x, f4_y;
reg  [7:0]  f4_fu, f4_fv;
reg         f4_nu, f4_nv;             // the fraction is not 0
wire [9:0]  f3_m = {f3_s > 3'd4, f3_s > 3'd3, f3_s > 3'd2, f3_s > 3'd1, f3_s > 3'd0, 5'h1f};
// no filter: point sampled, clamped to an edge, or at the last texel with clamp
wire f3_zu = BILINEAR == 0 || !b_bil || (|f3_c[1:0]) || (b_clamp && (&(f3_u[28:19]  | ~f3_m)));
wire f3_zv = BILINEAR == 0 || !b_bil || (|f3_c[3:2]) || (b_clamp && (&(f3_v0[28:19] | ~f3_m)));
always @(posedge clk) begin
    f1_u  <= px_u[23:0];
    f1_v0 <= px_v[23:0];
    f1_k  <= 6'd1 << in_s;
    f1_c  <= {4{b_clamp}} & {!px_v[31] && (|px_v[30:24]), px_v[31], !px_u[31] && (|px_u[30:24]), px_u[31]};
    f1_s  <= in_s;
    f1_l  <= px_light;
    f2_u  <= f1_u * f1_k;
    f2_v0 <= f1_v0 * f1_k;
    f2_c <= f1_c; f2_s <= f1_s; f2_l <= f1_l;
    f3_u <= f2_u; f3_v0 <= f2_v0;
    f3_c <= f2_c; f3_s <= f2_s; f3_l <= f2_l;
    f4_x  <= (f3_u[28:19]  & {10{!f3_c[0]}}) | (f3_m & {10{f3_c[1]}});
    f4_y  <= (f3_v0[28:19] & {10{!f3_c[2]}}) | (f3_m & {10{f3_c[3]}});
    f4_fu <= f3_u[18:11]  & {8{!f3_zu}};
    f4_fv <= f3_v0[18:11] & {8{!f3_zv}};
    f4_nu <= (|f3_u[18:11])  && !f3_zu;
    f4_nv <= (|f3_v0[18:11]) && !f3_zv;
    f4_s <= f3_s; f4_l <= f3_l;
    if (rst) {f1_v, f2_v, f3_v, f4_v} <= 4'd0;
    else     {f1_v, f2_v, f3_v, f4_v} <= {px_take, f1_v, f2_v, f3_v};
end

wire        fh_v, fh_nu, fh_nv, s_load;
wire [9:0]  fh_x, fh_y;
wire [7:0]  fh_fu, fh_fv, fh_l;
wire [2:0]  fh_s;
maggie_fifo #(.W(49), .A(5), .LIMIT(24)) u_front (
    .clk(clk), .rst(rst), .wr(f4_v), .d({f4_x, f4_y, f4_fu, f4_fv, f4_nu, f4_nv, f4_s, f4_l}), .room(px_room),
    .valid(fh_v), .q({fh_x, fh_y, fh_fu, fh_fv, fh_nu, fh_nv, fh_s, fh_l}), .rd(s_load));

// ---- look-up ----
// Lines of a pixel: 0 its own, 1 the next to the right, 2 below, 3 both.  A line is 8 texels wide and 4 high.
reg  [8:0]  fl;                        // emptying: the index, bit 8 = done
reg  [3:0]  gen;
assign flushing = !fl[8];
wire [6:0]  fh_lx = fh_x[9:3];
wire [7:0]  fh_ly = fh_y[9:2];
wire [6:0]  fh_lx1 = (fh_lx + 7'd1) & {fh_s > 3'd4, fh_s > 3'd3, fh_s > 3'd2, fh_s > 3'd1, fh_s > 3'd0, 2'b11};
wire [7:0]  fh_ly1 = (fh_ly + 8'd1) & {fh_s > 3'd4, fh_s > 3'd3, fh_s > 3'd2, fh_s > 3'd1, fh_s > 3'd0, 3'b111};
wire        fh_cx = (&fh_x[2:0]) && fh_nu;
wire        fh_cy = (&fh_y[1:0]) && fh_nv;
wire [3:0]  fh_all = {fh_cx && fh_cy, fh_cy, fh_cx, 1'b1};

reg         s_v, s_prev;               // a pixel is here; s_* are those of the last pixel since the cache was emptied
reg  [9:0]  s_x, s_y;
reg  [6:0]  s_lx1;
reg  [7:0]  s_ly1;
reg  [7:0]  s_fu, s_fv, s_l;
reg  [2:0]  s_s;
reg  [3:0]  s_all, s_known;            // the lines it needs; those of its first line's neighbours that are in the cache already
reg         s_rv;                      // tag_q is the answer for {s_tag, s_idx}
reg  [9:0]  s_tag;
reg  [7:0]  s_idx;
reg  [2:0]  s_pend;                    // lines 3 to 1, still to be looked up
wire        go;                        // there is room for whatever this clock does

wire        same  = s_prev && fh_lx == s_x[9:3] && fh_ly == s_y[9:2] && fh_s == s_s;
wire [3:0]  known = same ? (s_known | s_all) : 4'd0;
wire [3:0]  need  = fh_all & ~known;

// the next look-up: a line of this pixel, else the first line of the next pixel (asked again until that pixel comes)
wire        nx_x  = s_pend[0] || !s_pend[1];     // line 1 or 3
wire        nx_y  = !s_pend[0];                  // line 2 or 3
wire [6:0]  nx_lx = |s_pend ? (nx_x ? s_lx1 : s_x[9:3]) : fh_lx;
wire [7:0]  nx_ly = |s_pend ? (nx_y ? s_ly1 : s_y[9:2]) : fh_ly;
wire [2:0]  nx_s  = |s_pend ? s_s : fh_s;
wire [9:0]  nx_tag = {nx_s, nx_lx[6:4], nx_ly[7:4]};
wire [7:0]  nx_idx = {nx_ly[3:0], nx_lx[3:0]};

(* ram_style = "block" *) reg [14:0] tags [0:255];
reg  [14:0] tag_q;
wire        hit    = tag_q == {1'b1, gen, s_tag};
wire        s_miss = s_v && go && s_rv && !hit;
wire        s_fire = s_v && go && !(s_rv && !hit) && s_pend == 3'd0;
wire        tag_we = flushing || s_miss;
wire [7:0]  tag_wa = flushing ? fl[7:0] : s_idx;
wire [14:0] tag_wd = {!flushing, gen, s_tag};
assign s_load = fh_v && !flushing && (!s_v || s_fire);
always @(posedge clk) begin
    if (tag_we) tags[tag_wa] <= tag_wd;
    if (!s_v || go) tag_q <= tags[nx_idx];
end
always @(posedge clk) begin
    if (s_load) begin
        s_x <= fh_x; s_y <= fh_y; s_fu <= fh_fu; s_fv <= fh_fv; s_l <= fh_l; s_s <= fh_s;
        s_lx1 <= fh_lx1; s_ly1 <= fh_ly1;
        s_all <= fh_all; s_known <= known;
    end
    if (!s_v || go) begin
        s_tag <= nx_tag; s_idx <= nx_idx;
    end
    if (rst) gen <= 4'd0;
    else if (b_new) gen <= gen + 4'd1;
    if (rst || (b_new && (&gen))) fl <= 9'd0;
    else if (flushing) fl <= fl + 9'd1;
    if (rst || flushing || b_new) begin
        s_v <= 1'b0; s_prev <= 1'b0; s_rv <= 1'b0; s_pend <= 3'd0;
    end else if (s_load) begin
        s_v <= 1'b1; s_prev <= 1'b1; s_rv <= need[0]; s_pend <= need[3:1];
    end else if (s_fire) begin
        s_v <= 1'b0; s_rv <= 1'b0;
    end else if (s_v && go) begin
        s_rv   <= |s_pend;
        s_pend <= s_pend & (s_pend - 3'd1);
    end
end

// ---- the lines to fetch ----
// line = b_tex + (one bit for each larger level | row * 2^(level - 3) | column)
reg  [4:0]  lcnt;                      // lines asked for and not yet written into the cache
reg         l_room;
wire        fill_done;
wire        m_v, m_ce;
wire [2:0]  m_s;
wire [6:0]  m_lx;
wire [7:0]  m_ly;
wire        e_room;
assign go = e_room && l_room;
wire        m_room;                    // not used: never more than lcnt lines in there
maggie_fifo #(.W(18), .A(4), .LIMIT(16)) u_miss (
    .clk(clk), .rst(rst), .wr(s_miss), .d({s_tag, s_idx}), .room(m_room),
    .valid(m_v), .q({m_s, m_lx[6:4], m_ly[7:4], m_ly[3:0], m_lx[3:0]}), .rd(m_ce));
wire [2:0]  top = b_top[2:0] - 3'd5;
reg         a1_v, a2_v, a3_v;
reg  [7:0]  a1_y, a1_k;
reg  [15:0] a1_c, a2_c, a2_m, a3_p;
assign m_ce = !t_req_valid || t_req_accept;
always @(posedge clk) begin
    if (m_ce) begin
        a1_y <= m_ly;
        a1_k <= 8'd4 << m_s;
        a1_c <= {m_s < 3'd5 && top >= 3'd5, 1'b0, m_s < 3'd4 && top >= 3'd4, 1'b0, m_s < 3'd3 && top >= 3'd3, 1'b0,
                 m_s < 3'd2 && top >= 3'd2, 1'b0, m_s < 3'd1 && top >= 3'd1, m_lx};
        a2_m <= a1_y * a1_k;
        a2_c <= a1_c;
        a3_p <= a2_m + a2_c;
        t_req_line <= b_tex + {12'd0, a3_p};
    end
    if (rst) {a1_v, a2_v, a3_v, t_req_valid} <= 4'd0;
    else if (m_ce) {a1_v, a2_v, a3_v, t_req_valid} <= {m_v, a1_v, a2_v, a3_v};
    if (rst) lcnt <= 5'd0;
    else if (s_miss != fill_done) lcnt <= s_miss ? lcnt + 5'd1 : lcnt - 5'd1;
    l_room <= lcnt < 5'd14;
end

// the answers, 16 lines as 64-bit halves (= blocks)
reg         r_hi;
reg  [63:0] r_d;
wire        rf_v, rf_rd, rf_room;
wire [63:0] rf_q;
always @(posedge clk) begin
    r_hi <= t_resp_valid && !rst;
    if (t_resp_valid) r_d <= t_resp_rdata[127:64];
end
maggie_fifo #(.W(64), .A(5), .LIMIT(32)) u_resp (
    .clk(clk), .rst(rst), .wr(t_resp_valid || r_hi), .d(r_hi ? r_d : t_resp_rdata[63:0]), .room(rf_room),
    .valid(rf_v), .q(rf_q), .rd(rf_rd));

// ---- head ----
// a pixel: block column and row for the odd and the even memories, texel in the block, fractions; a fill: the line's index
wire        x3 = &s_x[1:0], y3 = &s_y[1:0];
wire [4:0]  s_xe = !x3 ? s_x[6:2] : s_x[2] ? {s_lx1[3:0], 1'b0} : {s_x[6:3], 1'b1};
wire [3:0]  s_ye = !y3 ? s_y[5:2] : s_ly1[3:0];
wire        e_v, e_fill, e_rd;
wire [4:0]  e_xo, e_xe;
wire [3:0]  e_yo, e_ye;
wire [1:0]  e_x, e_y;
wire [7:0]  e_fu, e_fv, e_l;
generate if (BILINEAR != 0) begin : g_e4
    maggie_fifo #(.W(47), .A(7), .LIMIT(120), .STYLE("block")) u_entry (
        .clk(clk), .rst(rst), .wr(s_miss || s_fire), .room(e_room),
        .d({s_miss, s_miss ? {s_idx[7:4], s_idx[3:0], 1'b0} : {s_y[5:2], s_x[6:2]}, s_ye, s_xe, s_x[1:0], s_y[1:0], s_fu, s_fv, s_l}),
        .valid(e_v), .q({e_fill, e_yo, e_xo, e_ye, e_xe, e_x, e_y, e_fu, e_fv, e_l}), .rd(e_rd));
end else begin : g_e1
    maggie_fifo #(.W(22), .A(5), .LIMIT(28)) u_entry (
        .clk(clk), .rst(rst), .wr(s_miss || s_fire), .room(e_room),
        .d({s_miss, s_miss ? {s_idx[7:4], s_idx[3:0], 1'b0} : {s_y[5:2], s_x[6:2]}, s_x[1:0], s_y[1:0], s_l}),
        .valid(e_v), .q({e_fill, e_yo, e_xo, e_x, e_y, e_l}), .rd(e_rd));
    assign {e_ye, e_xe, e_fu, e_fv} = 25'd0;
end endgenerate
reg         e_half;
wire        fill = e_v && e_fill && rf_v;
assign rf_rd     = fill;
assign fill_done = fill && e_half;
assign q_issue   = e_v && !e_fill && q_room;
assign e_rd      = fill_done || q_issue;
always @(posedge clk) if (rst) e_half <= 1'b0; else if (fill) e_half <= !e_half;

// a block: its two colours (byte 0 is at bits 15:8), whether c0 > c1, 2 bits a texel
wire [15:0] w_c0 = {rf_q[7:0], rf_q[15:8]};
wire [15:0] w_c1 = {rf_q[23:16], rf_q[31:24]};
wire        w_four = w_c0 > w_c1;
wire [31:0] w_i = {rf_q[55:48], rf_q[63:56], rf_q[39:32], rf_q[47:40]};      // texel n at 2n + 1 : 2n
wire [8:0]  w_a = {e_yo, e_xo[4:1], e_half};

function [23:0] rgb(input [15:0] c);
    rgb = {c[15:11], c[15:13], c[10:5], c[10:9], c[4:0], c[4:2]};
endfunction
function [3:0] weight(input four, input [1:0] i);           // eighths of c0
    weight = !i[1] ? {!i[0], 3'd0} : !four ? 4'd4 : i[0] ? 4'd3 : 4'd5;
endfunction

reg         p1_v, p2_v, p3_v, p4_v, p5_v;
reg  [1:0]  p1_x, p1_y;
reg  [7:0]  p1_fu, p1_fv, p1_l, p2_l, p3_l, p4_l, p5_l;
always @(posedge clk) begin
    p1_x <= e_x; p1_y <= e_y; p1_fu <= e_fu; p1_fv <= e_fv; p1_l <= e_l;
    p2_l <= p1_l; p3_l <= p2_l; p4_l <= p3_l; p5_l <= p4_l;
    if (rst) {p1_v, p2_v, p3_v, p4_v, p5_v} <= 5'd0;
    else     {p1_v, p2_v, p3_v, p4_v, p5_v} <= {q_issue, p1_v, p2_v, p3_v, p4_v};
end
assign q_valid = p5_v;
assign q_light = p5_l;

wire [3:0] see;                                             // see-through, one a memory
reg        p2_o, p3_o, p4_o, p5_o;
always @(posedge clk) begin
    p2_o <= !(BILINEAR != 0 ? see[{p1_y[0], p1_x[0]}] : see[0]);
    p3_o <= p2_o; p4_o <= p3_o; p5_o <= p4_o;
end
assign q_opaque = p5_o;

genvar b;
generate if (BILINEAR != 0) begin : g_4
    reg [8:0] p2_fx, p2_fy, p3_fx, p3_fy, p4_fx, p4_fy, p5_fx, p5_fy;
    always @(posedge clk) begin
        p2_fx <= p1_x[0] ? 9'd256 - {1'b0, p1_fu} : {1'b0, p1_fu};
        p2_fy <= p1_y[0] ? 9'd256 - {1'b0, p1_fv} : {1'b0, p1_fv};
        p3_fx <= p2_fx; p4_fx <= p3_fx; p5_fx <= p4_fx;
        p3_fy <= p2_fy; p4_fy <= p3_fy; p5_fy <= p4_fy;
    end
    assign q_fx = p5_fx;
    assign q_fy = p5_fy;
    for (b = 0; b < 4; b = b + 1) begin : g_m               // b[0]: odd columns, b[1]: odd rows
        localparam integer CO = b % 2, RO = b / 2;
        (* ram_style = "block" *) reg [40:0] mem [0:511];
        reg  [40:0] m_q;
        integer     n;                                      // texels with weight 0 may never have been fetched: 0 and not X for a simulator
        initial for (n = 0; n < 512; n = n + 1) mem[n] = 41'd0;
        wire [8:0]  ra = {RO != 0 ? e_yo : e_ye, CO != 0 ? e_xo : e_xe};
        // its four texels: rows RO and RO + 2, columns CO and CO + 2
        localparam integer T = 4 * RO + CO;
        wire [7:0]  wi = {w_i[2 * (T + 10) +: 2], w_i[2 * (T + 8) +: 2], w_i[2 * (T + 2) +: 2], w_i[2 * T +: 2]};
        always @(posedge clk) begin
            if (fill) mem[w_a] <= {w_four, wi, w_c0, w_c1};
            m_q <= mem[ra];
        end
        // the even texel right of (or below) an odd one is in the next pair
        wire        ic = CO != 0 ? p1_x[1] : p1_x[1] ^ p1_x[0];
        wire        ir = RO != 0 ? p1_y[1] : p1_y[1] ^ p1_y[0];
        wire [1:0]  i  = m_q[32 + 2 * {ir, ic} +: 2];
        assign see[b] = !m_q[40] && (&i);
        maggie_mix u_mix (.clk(clk), .c0(rgb(m_q[31:16])), .c1(rgb(m_q[15:0])), .w(weight(m_q[40], i)), .t8(q_t8[33 * b +: 33]));
    end
end else begin : g_1
    (* ram_style = "block" *) reg [64:0] mem [0:511];
    reg  [64:0] m_q;
    always @(posedge clk) begin
        if (fill) mem[w_a] <= {w_four, w_i, w_c0, w_c1};
        m_q <= mem[{e_yo, e_xo}];
    end
    wire [1:0]  i  = m_q[32 + 2 * {p1_y, p1_x} +: 2];
    assign see = {3'd0, !m_q[64] && (&i)};
    assign q_fx = 9'd0;
    assign q_fy = 9'd0;
    assign q_t8[131:33] = 99'd0;
    maggie_mix u_mix (.clk(clk), .c0(rgb(m_q[31:16])), .c1(rgb(m_q[15:0])), .w(weight(m_q[64], i)), .t8(q_t8[32:0]));
end endgenerate
endmodule

// c0 * w + c1 * (8 - w) for three channels, 4 clocks.  Red and blue share a multiplier: red 16 bits up, both results are 0 .. 2040.
module maggie_mix (
    input         clk,
    input  [23:0] c0,
    input  [23:0] c1,
    input  [3:0]  w,
    output [32:0] t8
);
(* use_dsp = "yes" *) reg signed [30:0] rb_m, rb_p;
(* use_dsp = "yes" *) reg signed [13:0] g_m, g_p;
reg signed [24:0] rb_a, rb_b, rb_d;
reg signed [8:0]  g_a, g_b, g_d;
reg signed [4:0]  w1, w2;
reg [23:0] c2, c3;
always @(posedge clk) begin
    rb_a <= {1'b0, c0[23:16], 8'd0, c0[7:0]};
    rb_b <= {1'b0, c1[23:16], 8'd0, c1[7:0]};
    g_a  <= {1'b0, c0[15:8]};
    g_b  <= {1'b0, c1[15:8]};
    w1   <= {1'b0, w};
    rb_d <= rb_a - rb_b;
    g_d  <= g_a - g_b;
    w2   <= w1;
    c2   <= {rb_b[23:16], g_b[7:0], rb_b[7:0]};
    rb_m <= rb_d * w2;
    g_m  <= g_d * w2;
    c3   <= c2;
    rb_p <= rb_m + $signed({4'd0, c3[23:16], 8'd0, c3[7:0], 3'd0});
    g_p  <= g_m + $signed({3'd0, c3[15:8], 3'd0});
end
assign t8 = {rb_p[26:16], g_p[10:0], rb_p[10:0]};
endmodule
