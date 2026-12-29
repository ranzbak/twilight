// maggie_line: one stream of 16-byte lines, for the depth buffer and for the target (maggie_pix has one each).
//
//   front   a pixel that needs another line than the one before it (p_new) waits until no write of that line can be on its way (by a
//           6-bit hash of the address), then the line is read if the pixels need its contents; up to 13 reads may wait for maggie_mem,
//           so that the pixels go on while it sends a batch of writes
//   back    r_*: a pixel looks its old value up in the line read;  w_*: the pixel's new value goes into the write buffer, and a new line
//           sends the buffer off.  drain does the same when no pixel comes; the next pixel must then fetch its line again (force_new)
//
// A position is written once while its line is here, so the old value is always the one read.
module maggie_line #(
    parameter READ = 1
) (
    input              clk,
    input              rst,
    // front
    input              en,            // the stream is used at all
    input              rd_en,         // its contents are needed
    input              p_v,
    input              p_new,         // first pixel of a job, or another line than the last pixel's
    input      [27:0]  p_line,
    output             p_ok,          // the pixel can go
    input              p_go,
    output             p_isnew,       // travels with the pixel: r_new, w_new
    // back, read side
    input              ce,
    input              r_new,
    output             r_ok,          // r_new: the line is here
    input              r_go,
    input              r_half,
    output reg [63:0]  r_q,           // a clock (of ce) after r_go
    // back, write side
    input              w_v,
    input              w_new,
    output             w_stall,
    input      [7:0]   w_be,          // 16-bit words
    input      [127:0] w_d,
    input              drain,
    output             clean,         // nothing here that memory does not have
    // memory
    output             req_valid,
    output     [15:0]  req_wr,
    output     [27:0]  req_line,
    output     [127:0] req_wdata,
    input              req_accept,
    input              resp_valid,
    input      [127:0] resp_rdata
);
wire rd = READ != 0 && rd_en;

// ---- front ----
// a line is under way while a and b differ: a is turned when its pixel goes, b when its write is accepted (or it had none)
function [5:0] hash(input [27:0] l);
    hash = l[5:0] ^ l[11:6] ^ l[17:12];
endfunction
reg  [6:0]  clr;                       // after a reset: both to 0
reg         ma [0:63], mb [0:63];
reg         force_new;
wire        rq_v;
wire [27:0] rq_line;
reg         h_v;                       // a line that leaves
reg  [27:0] h_line;
wire        h_done;
wire [5:0]  ph = hash(p_line), hh = hash(h_line);
wire        va = ma[ph], vb = mb[ph], vh = mb[hh];
wire        busy = va != vb;
wire        lf_room;
wire        rq_acc;
assign p_isnew = en && (p_new || force_new);
assign p_ok    = !p_isnew || (!busy && lf_room && clr[6]);
wire        p_push = p_go && p_isnew;
wire [5:0]  wa = clr[6] ? ph : clr[5:0], wb = clr[6] ? hh : clr[5:0];
always @(posedge clk) begin
    if (!clr[6] || p_push) ma[wa] <= clr[6] && !va;
    if (!clr[6] || h_done) mb[wb] <= clr[6] && !vh;
    if (rst) clr <= 7'd0;
    else if (!clr[6]) clr <= clr + 7'd1;
    if (rst || drain) force_new <= 1'b1;
    else if (p_push) force_new <= 1'b0;
end
wire        rq_room;                   // not used: never more lines in there than in u_lines
maggie_fifo #(.W(28), .A(4), .LIMIT(16)) u_reads (
    .clk(clk), .rst(rst), .wr(p_push && rd), .d(p_line), .room(rq_room), .valid(rq_v), .q(rq_line), .rd(rq_acc));
wire        lf_v;
wire [27:0] lf_q;
wire        w_take = ce && w_v && w_new;
maggie_fifo #(.W(28), .A(4), .LIMIT(12)) u_lines (
    .clk(clk), .rst(rst), .wr(p_push), .d(p_line), .room(lf_room), .valid(lf_v), .q(lf_q), .rd(w_take));

// ---- back, read side: the last 16 lines read, as 64-bit halves ----
generate if (READ != 0) begin : g_r
    (* ram_style = "distributed" *) reg [63:0] mem [0:31];
    reg  [63:0] hi;
    reg         hi_v;
    reg  [3:0]  wl, rl;                // line being written; the last pixel's line
    reg  [4:0]  n;                     // lines here that no pixel has asked for
    wire        arr = hi_v;
    wire        use_new = r_go && r_new;
    wire [3:0]  rl_n = rl + 4'd1;
    always @(posedge clk) begin
        if (resp_valid) hi <= resp_rdata[127:64];
        if (resp_valid || hi_v) mem[{wl, hi_v}] <= hi_v ? hi : resp_rdata[63:0];
        if (ce) r_q <= mem[{r_new ? rl_n : rl, r_half}];
        if (rst) begin
            hi_v <= 1'b0; wl <= 4'd1; rl <= 4'd0; n <= 5'd0;
        end else begin
            hi_v <= resp_valid;
            if (arr) wl <= wl + 4'd1;
            if (use_new && rd) rl <= rl_n;
            if (arr != (use_new && rd)) n <= arr ? n + 5'd1 : n - 5'd1;
        end
    end
    assign r_ok = !r_new || !rd || n != 5'd0;
end else begin : g_nr
    always @(posedge clk) r_q <= 64'd0;
    assign r_ok = 1'b1;
end endgenerate

// ---- back, write side ----
reg         c_v;                       // the buffer has a line
reg  [27:0] c_line;
reg  [7:0]  c_be;
reg  [127:0] c_d;
reg  [7:0]  h_be;
reg  [127:0] h_d;
reg         h_w;                       // it has something to write
assign w_stall = w_v && w_new && c_v && h_v;          // not while the port decides: that path would be long
wire        leave = (w_take || drain) && c_v && !h_v;
integer     i;
always @(posedge clk) begin
    if (leave) begin
        h_line <= c_line; h_be <= c_be; h_d <= c_d; h_w <= |c_be;
    end
    if (w_take) c_line <= lf_q;
    if (ce && w_v && en) c_be <= w_be | (w_new ? 8'd0 : c_be);
    for (i = 0; i < 8; i = i + 1) if (ce && w_v && w_be[i]) c_d[16 * i +: 16] <= w_d[16 * i +: 16];
    if (rst) begin
        c_v <= 1'b0; h_v <= 1'b0;
    end else begin
        c_v <= w_take || (c_v && !leave);
        h_v <= leave || (h_v && !h_done);
    end
end
assign clean = !c_v && !h_v && !rq_v;

// ---- the port: a write first; a request that is there stays ----
reg         lock_r;
wire        w_req = h_v && h_w;
wire        sel_r = rq_v && (lock_r || !w_req);
assign req_valid = w_req || rq_v;
assign req_wr    = sel_r ? 16'd0 : {{2{h_be[7]}}, {2{h_be[6]}}, {2{h_be[5]}}, {2{h_be[4]}}, {2{h_be[3]}}, {2{h_be[2]}}, {2{h_be[1]}}, {2{h_be[0]}}};
assign req_line  = sel_r ? rq_line : h_line;
assign req_wdata = h_d;
assign rq_acc    = sel_r && req_accept;
assign h_done    = h_v && (!h_w || (!sel_r && req_accept));
always @(posedge clk) lock_r <= !rst && sel_r && !req_accept;
endmodule
