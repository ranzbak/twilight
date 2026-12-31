// honig_mem: the memory side of the Honig 3D unit (plan/honig/README.md,
// task M04).  Three clients (t texture: reads; z depth and d target: reads and
// writes) and the RTG blitter on the DDR3 controller's rtg port (ddr3_top
// rtg_*, ddr3_sched p2), one 16-byte line a request.  Clock: clk_114.
//
//   input   One request of t, z, d at a time into a1, at most one every second
//           clock (the bus needs four a line, and so no path runs from the
//           controller's accept back to a client).  Up to 8 in a row from one
//           client: its lines are mostly in one DRAM row.
//   writes  go into a queue, 16 lines of z and 16 of d, and out as a batch, all
//           of z, then all of d: one turn of the bus and one change of row a
//           batch even when both buffers lie in the same bank.  A batch starts
//           when a queue is full, when a read may want a queued line, or when
//           nothing has happened for 16 clocks (4 with hurry).  The input waits until
//           both queues are empty.
//   reads   go straight out.  The answers come back in order; ids holds whose
//           they are.
//   a queued line read: tags remembers, by a hash of the line, the batch
//           it was last queued in.  Two lines may share a tag and a batch number
//           comes back after 16: that costs an early batch, never a wrong byte.
//   b       the blitter, request by request beside the clients.  Its requests
//           pass through the output register, so an acknowledge is held back
//           while a later write of it is still in there (it clears its wpend
//           with any acknowledge).
//   hold    (the scan-out FIFO is low) no client request enters the output
//           register; the blitter looks at hold itself.
//
// Addresses are the Amiga's; the boards are decoded as TG68K.vhd does
// (z3_ddr3_decode, sel_z3ram).  Outside them a write is dropped, a read is made
// somewhere and answered with zero, and bad_addr is set.
//
// Reset drops what the clients have waiting.  The island is not reset with us:
// what it was asked is still answered, and nothing new is taken until then.
// mem_rst: the island is in reset too.  It answers nothing it was asked before.
module honig_mem #(
    parameter SIZE_LOG2 = 27,       // z3ram3_size_log2: board 0
    parameter EXTRA     = 3         // ddr3_extra_boards
) (
    input              clk,
    input              reset_n,
    // where the OS put the boards (as TG68K.vhd's z3_ddr_base / z3_ddr_ena), and the RTG card
    input      [31:0]  z3_base,
    input      [3:0]   z3_ena,
    input              rtg_ena,
    input              hold,
    input              hurry,          // send the queued writes as soon as nothing else is asked for
    output reg         bad_addr,
    input              bad_clr,

    input              t_req_valid,
    input      [15:0]  t_req_wr,       // must be 0
    input      [31:0]  t_req_addr,
    input      [127:0] t_req_wdata,    // not used
    output             t_req_accept,
    output reg         t_resp_valid,
    output     [127:0] t_resp_rdata,
    output             t_idle,

    input              z_req_valid,
    input      [15:0]  z_req_wr,
    input      [31:0]  z_req_addr,
    input      [127:0] z_req_wdata,
    output             z_req_accept,
    output reg         z_resp_valid,
    output     [127:0] z_resp_rdata,
    output             z_idle,

    input              d_req_valid,
    input      [15:0]  d_req_wr,
    input      [31:0]  d_req_addr,
    input      [127:0] d_req_wdata,
    output             d_req_accept,
    output reg         d_resp_valid,
    output     [127:0] d_resp_rdata,
    output             d_idle,

    // rtg_blit2
    input              b_req_valid,
    input      [15:0]  b_req_wr,
    input      [31:0]  b_req_addr,     // a DDR3 address
    input      [127:0] b_req_wdata,
    output             b_req_accept,
    output             b_resp_valid,
    output     [127:0] b_resp_rdata,

    // ddr3_top rtg_*
    output             req_valid,
    output     [15:0]  req_wr,
    output     [31:0]  req_addr,
    output     [127:0] req_wdata,
    input              req_accept,
    input              resp_valid,
    input              resp_rd,        // this resp_valid is a read's data
    input      [127:0] resp_rdata,
    input              mem_rst
);

localparam [1:0] T = 2'd0, Z = 2'd1, D = 2'd2, B = 2'd3;
localparam [1:0] S_TAKE = 2'd0, S_Z = 2'd1, S_D = 2'd2;

reg  [1:0]   st = S_TAKE;
reg          flush = 1'b0;             // after a reset: the island still owes us answers

// ---------------------------------------------------------------- the request being looked at
reg          a_v = 1'b0;
reg          a_wr;
reg  [1:0]   a_id = T;
reg  [15:0]  a_be;
reg  [31:4]  a_adr;
reg  [7:0]   tag_a;                    // {client, hash of the line}
reg  [127:0] a_dat;
reg  [2:0]   stick = 3'd0;

wire [2:0]   v = {d_req_valid, z_req_valid, t_req_valid};
wire         stay = v[a_id] && stick != 3'd7;
wire [1:0]   sel = a_id == T ? (stay ? T : v[Z] ? Z : v[D] ? D : T) :
                   a_id == Z ? (stay ? Z : v[D] ? D : v[T] ? T : Z) :
                               (stay ? D : v[T] ? T : v[Z] ? Z : D);
wire         take = !a_v && !flush && v != 3'd0;
wire [31:4]  sel_adr = sel == T ? t_req_addr[31:4] : sel == Z ? z_req_addr[31:4] : d_req_addr[31:4];
assign t_req_accept = take && sel == T;
assign z_req_accept = take && sel == Z;
assign d_req_accept = take && sel == D;

// ---------------------------------------------------------------- Amiga address to DDR3 address
wire [3:0]   hit;
wire [3:0]   hi [0:3];                 // DDR3 address bits 27:24 in each board
genvar g;
generate for (g = 0; g < 4; g = g + 1) begin : g_board
    if (g <= EXTRA) begin : g_on
        localparam LK  = SIZE_LOG2 - g;
        localparam [5:0] OFF = (6'd1 << (SIZE_LOG2 - 23)) - (6'd1 << (LK - 23));   // boards 0..g-1, in 16 MB
        localparam [4:0] LOW = (5'd1 << (LK - 24)) - 5'd1;
        assign hit[g] = z3_ena[g] && ((a_adr[31:24] ^ z3_base[8 * g +: 8]) & ~{3'd0, LOW}) == 8'd0;
        assign hi[g]  = OFF[3:0] | (a_adr[27:24] & LOW[3:0]);
    end else begin : g_off
        assign hit[g] = 1'b0;
        assign hi[g]  = 4'd0;
    end
end endgenerate
wire         hit_rtg = rtg_ena && a_adr[31:30] == 2'b01 && a_adr[26:24] == 3'b000;
wire         ok  = hit != 4'd0 || hit_rtg;
wire [23:0]  la  = {hit[0] ? hi[0] : hit[1] ? hi[1] : hit[2] ? hi[2] : hit[3] ? hi[3] : 4'hF, a_adr[23:4]};

// ---------------------------------------------------------------- the write queues
reg  [4:0]   zn = 5'd0, dn = 5'd0;     // lines queued since the last batch
reg  [4:0]   rp = 5'd0;                // sent in this batch, of the queue it is at
reg  [3:0]   batch = 4'd1;
reg  [167:0] wq [0:31];                // {line, byte enables, data}; z below, d above
reg  [3:0]   tags [0:255];
integer      i;
initial for (i = 0; i < 256; i = i + 1) tags[i] = 4'd0;

wire         full  = a_id == Z ? zn[4] : dn[4];
wire         queued = a_id != T && tags[tag_a] == batch;
wire         push  = a_v && a_wr && ok && !full && st == S_TAKE;
wire         drop  = a_v && a_wr && !ok;
wire [167:0] wq_q  = wq[{st == S_D, rp[3:0]}];
always @(posedge clk) if (push) begin
    wq[{a_id == D, a_id == D ? dn[3:0] : zn[3:0]}] <= {la, a_be, a_dat};
    tags[tag_a] <= batch;
end

reg  [4:0]   quiet = 5'd0;
wire         full_w = a_v && a_wr && ok && full;
wire         want_q = a_v && !a_wr && queued;

// ---------------------------------------------------------------- the output register
reg          o_v = 1'b0;
reg          o_rd, o_bad;
reg  [1:0]   o_id;
reg  [15:0]  o_be;
reg  [23:0]  o_la;
reg  [127:0] o_dat;
reg          last_b = 1'b0;
reg          wr_b = 1'b0;              // the last write the controller took was the blitter's

wire [4:0]   qn     = st == S_D ? dn : zn;
wire         q_end  = rp == qn;
wire         m_rdy  = !hold && !flush && (st != S_TAKE ? !q_end : a_v && !a_wr && !queued);
wire         b_go   = !o_v && !flush && b_req_valid && (!m_rdy || !last_b);
wire         m_go   = !o_v && m_rdy && !b_go;
wire         rd_go  = m_go && st == S_TAKE;
assign b_req_accept = b_go;

always @(posedge clk) begin
    if (b_go || m_go) begin
        o_v    <= 1'b1;
        last_b <= b_go;
    end else if (req_accept) o_v <= 1'b0;
    if (!o_v) begin                    // free: whatever comes; only o_v says that it counts
        o_rd   <= b_go ? b_req_wr == 16'd0 : st == S_TAKE;
        o_bad  <= !b_go && !ok;
        o_id   <= b_go ? B : st == S_Z ? Z : st == S_D ? D : a_id;
        o_be   <= b_go ? b_req_wr : st == S_TAKE ? 16'd0 : wq_q[143:128];
        o_la   <= b_go ? b_req_addr[27:4] : st == S_TAKE ? la : wq_q[167:144];
        o_dat  <= b_go ? b_req_wdata : wq_q[127:0];
    end
    if (o_v && req_accept && !o_rd) wr_b <= o_id == B;
    if (mem_rst) o_v <= 1'b0;
end
assign req_valid = o_v;
assign req_wr    = o_be;
assign req_addr  = {4'd0, o_la, 4'b0000};
assign req_wdata = o_dat;

// ---------------------------------------------------------------- the answers
// at most 12 reads are under way: the controller's queue (4) and its commands (8)
reg  [2:0]   ids [0:15];               // {bad, client}
reg  [3:0]   ids_w = 4'd0, ids_r = 4'd0;
wire [2:0]   id   = ids[ids_r];
wire         rans = resp_valid && resp_rd;
wire         none = ids_w == ids_r;
always @(posedge clk) begin
    if (o_v && req_accept && o_rd) begin
        ids[ids_w] <= {o_bad, o_id};
        ids_w <= ids_w + 4'd1;
    end
    if (rans) ids_r <= ids_r + 4'd1;
    if (mem_rst) begin
        ids_w <= 4'd0;
        ids_r <= 4'd0;
    end
end

reg  [127:0] rdat;
assign t_resp_rdata = rdat;
assign z_resp_rdata = rdat;
assign d_resp_rdata = rdat;
always @(posedge clk) begin
    if (id[2]) rdat <= 128'd0;
    else       rdat <= resp_rdata;
    t_resp_valid <= rans && reset_n && !flush && id[1:0] == T;
    z_resp_valid <= rans && reset_n && !flush && id[1:0] == Z;
    d_resp_valid <= rans && reset_n && !flush && id[1:0] == D;
end
assign b_resp_rdata = resp_rdata;
assign b_resp_valid = resp_valid && (resp_rd ? id[1:0] == B && !flush
                                             : wr_b && !(o_v && !o_rd && o_id == B));

// ---------------------------------------------------------------- idle
reg  [3:0]   tr = 4'd0, zr = 4'd0, dr = 4'd0;   // reads of each under way
assign t_idle = tr == 4'd0 && !(a_v && a_id == T);
assign z_idle = zr == 4'd0 && !(a_v && a_id == Z) && zn == 5'd0;
assign d_idle = dr == 4'd0 && !(a_v && a_id == D) && dn == 5'd0;

// ---------------------------------------------------------------- control
always @(posedge clk) begin
    if (take) begin
        a_v   <= 1'b1;
        a_id  <= sel;
        stick <= sel == a_id ? stick + 3'd1 : 3'd0;
        a_wr  <= sel == Z ? z_req_wr != 16'd0 : sel == D && d_req_wr != 16'd0;
        a_adr <= sel_adr;
        tag_a <= {sel == Z, sel_adr[10:4] ^ sel_adr[17:11]};
        a_be  <= sel == Z ? z_req_wr : d_req_wr;
        a_dat <= sel == Z ? z_req_wdata : d_req_wdata;
    end else if (push || drop || rd_go) a_v <= 1'b0;

    if (bad_clr) bad_addr <= 1'b0;
    if (a_v && !ok) bad_addr <= 1'b1;

    if (push && a_id == Z) zn <= zn + 5'd1;
    if (push && a_id == D) dn <= dn + 5'd1;
    if (a_v || o_v || !none || (zn == 5'd0 && dn == 5'd0)) quiet <= 5'd0;
    else quiet <= quiet + 5'd1;

    if (m_go && st != S_TAKE) rp <= rp + 5'd1;
    case (st)
        S_TAKE: if (full_w || want_q || quiet[4] || (hurry && quiet[2])) st <= S_Z;
        S_Z: if (q_end) begin
            st <= S_D;
            rp <= 5'd0;
        end
        default: if (q_end && !o_v) begin      // !o_v: the last line is in the controller (idle)
            st    <= S_TAKE;
            rp    <= 5'd0;
            zn    <= 5'd0;
            dn    <= 5'd0;
            batch <= batch + 4'd1;
        end
    endcase

    tr <= tr + {3'd0, rd_go && a_id == T} - {3'd0, t_resp_valid};
    zr <= zr + {3'd0, rd_go && a_id == Z} - {3'd0, z_resp_valid};
    dr <= dr + {3'd0, rd_go && a_id == D} - {3'd0, d_resp_valid};

    flush <= flush && !(none && !o_v);
    if (!reset_n) begin
        flush    <= 1'b1;
        a_v      <= 1'b0;
        st       <= S_TAKE;
        rp       <= 5'd0;
        zn       <= 5'd0;
        dn       <= 5'd0;
        quiet    <= 5'd0;
        bad_addr <= 1'b0;
        tr       <= 4'd0;
        zr       <= 4'd0;
        dr       <= 4'd0;
    end
end

endmodule
