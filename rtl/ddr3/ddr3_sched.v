//-----------------------------------------------------------------
// ddr3_sched - scheduling DDR3 controller (DDR3 step 2,
// findings/ddr3/step2-scheduler.md).  Replaces the vendored ddr3_core +
// ddr3_dfi_seq; same DFI side, same PHY, same init sequence and mode
// registers (DLL-off, CL6 / CWL6, BL8), same RBC address map:
//   col[9:3] = a[10:4], bank = a[13:11], row = a[27:14]   (16-byte lines)
//
// Three client ports, one 16-byte line per request, valid held until accept:
//   p0  line port (CPU fast RAM, calibration, BIST): read or write.
//       p0_rdata is HELD from the ack cycle until the next p0 read.
//   p1  stream read port (RTG scan-out): read only.
//   p2  line port (RTG write-combine / blitter): read or write.
//   rdata_o (shared) holds a p1/p2 line in its ack cycle only.
// Reads come back in request order per port (one read queue, in-order
// column issue).  Writes are POSTED: acked the cycle after accept (later
// only if a read of the same port returns in that cycle); a later read of
// the same line sees the write (RAW: the write queue is drained first), and a
// write to a line with a read still queued is not accepted until that read
// has issued (WAR; a write waits at least one clock for that check).  Fixed priority p0 > p1 > p2 at the queue input.
//
// Scheduling, one command per clock:
//   refresh (when due) > column command of the head > PRE/ACT for the head >
//   PRE/ACT for the 2nd and 3rd queue entry in other banks (bank lookahead).
// Open page; a row is closed only on a conflict or for refresh.  Reads have
// priority; writes are batched: write mode when the write queue holds WQ_HI,
// when there is no read, or on a RAW hit; back to waiting reads at <= WQ_LO
// or after WB_MAX writes or once a read has waited RD_AGE clocks (not while
// the RAW hit is still queued); a full write queue then waits for WB_MAX
// reads before the next batch.
// Refresh is postponed (up to REF_URG intervals) while either queue is busy.
//-----------------------------------------------------------------
`timescale 1ns / 1ps

module ddr3_sched
#(
     parameter DDR_MHZ   = 113
    ,parameter TRFC      = 33    // REF -> any, clocks (260 ns at 8 ns: the step-1 value)
    ,parameter TREFI     = 882   // 7.78 us at 113.4375 MHz
    ,parameter REF_URG   = 4     // postponed refreshes before refresh preempts traffic (DDR3 max 8)
    ,parameter WQ_HI     = 6
    ,parameter WQ_LO     = 2
    ,parameter WB_MAX    = 16    // writes per batch while reads wait (a writer refilling
                                 // the queue would otherwise starve every read); was 8
    ,parameter RD_AGE    = 32    // a batch also ends when a read has waited this long in it
                                 // (0: off, as before; findings/rtg-review/sched-tuning.md)
)
(
     input           clk_i
    ,input           rst_i
    ,output          init_done_o

    ,input           p0_valid_i
    ,input  [ 15:0]  p0_wr_i            // byte enables, 0 = read
    ,input  [ 31:0]  p0_addr_i
    ,input  [127:0]  p0_wdata_i
    ,output          p0_accept_o
    ,output          p0_ack_o
    ,output [127:0]  p0_rdata_o
    ,output [  1:0]  p0_go_o            // for a p0 client with several reads of its own to send (ddr3_fastram line_go)

    ,input           p1_valid_i
    ,input  [ 31:0]  p1_addr_i
    ,output          p1_accept_o
    ,output          p1_ack_o

    ,input           p2_valid_i
    ,input  [ 15:0]  p2_wr_i
    ,input  [ 31:0]  p2_addr_i
    ,input  [127:0]  p2_wdata_i
    ,output          p2_accept_o
    ,output          p2_ack_o
    ,output          p2_ack_rd_o        // the ack is a read's data (honig_mem has both under way)

    ,output [127:0]  rdata_o

    ,output [ 14:0]  dfi_address_o
    ,output [  2:0]  dfi_bank_o
    ,output          dfi_cas_n_o
    ,output          dfi_cke_o
    ,output          dfi_cs_n_o
    ,output          dfi_odt_o
    ,output          dfi_ras_n_o
    ,output          dfi_reset_n_o
    ,output          dfi_we_n_o
    ,output [ 31:0]  dfi_wrdata_o
    ,output          dfi_wrdata_en_o
    ,output [  3:0]  dfi_wrdata_mask_o
    ,output          dfi_rddata_en_o
    ,input  [ 31:0]  dfi_rddata_i
    ,input           dfi_rddata_valid_i
    ,input  [  1:0]  dfi_rddata_dnv_i
);

//-----------------------------------------------------------------
// Timing, in clocks of 8.815 ns (DLL-off, CL 6, CWL 6, BL8 = 4 clocks)
//-----------------------------------------------------------------
localparam TRCD = 2, TRP = 2, TRAS = 5, TRRD = 4;   // tRRD = max(4 CK, 10 ns); tFAW (50 ns)
                                                     // never binds: 4 ACTs span >= 12 CK
localparam TRTP = 4;                                 // READ -> PRE
localparam TWRP = 6 + 4 + 2;                         // WRITE -> PRE: CWL + BL/2 + tWR
localparam TCCD = 4;
localparam TRTW = 8;     // READ -> WRITE: CL + tCCD + 2 - CWL = 6, +2 for tDQSCK(DLL-off) <= 10 ns
localparam TWTR = 6 + 4 + 4;                         // WRITE -> READ: CWL + BL/2 + tWTR
localparam tPHY_WRLAT = 3, tPHY_RDLAT = 3;           // as ddr3_dfi_seq with DDR_*_LATENCY 4

`ifdef XILINX_SIMULATOR
localparam START_DELAY = 60000 / (1000 / DDR_MHZ);   // 60 us
`else
localparam START_DELAY = 600000 / (1000 / DDR_MHZ);  // 600 us
`endif

localparam [3:0] C_MRS = 4'b0000, C_REF = 4'b0001, C_PRE = 4'b0010, C_ACT = 4'b0011,
                 C_WR  = 4'b0100, C_RD  = 4'b0101, C_ZQ  = 4'b0110, C_NOP = 4'b0111;

localparam RQ_D = 4, WQ_D = 8;

genvar g;
integer i;

//-----------------------------------------------------------------
// Init: the vendored core's power-up sequence, unchanged
//-----------------------------------------------------------------
reg [19:0] init_t_q;
reg        init_done_q;
always @(posedge clk_i)
if (rst_i)               begin init_t_q <= START_DELAY; init_done_q <= 1'b0; end
else if (!init_done_q)   begin
    if (init_t_q == 20'd0) init_done_q <= 1'b1;
    else                   init_t_q    <= init_t_q - 20'd1;
end
assign init_done_o = init_done_q;

//-----------------------------------------------------------------
// Queues
//-----------------------------------------------------------------
// read queue: shift register, entry 0 = head
reg [23:0] rq_la [0:RQ_D-1];
reg [ 1:0] rq_id [0:RQ_D-1];
reg [ 2:0] rq_n;
// write queue: addresses in a shift register (searched), data in a FIFO
reg [23:0] wq_la [0:WQ_D-1];
reg [ 3:0] wq_n;
reg [143:0] wd_mem [0:WQ_D-1];       // {byte enables, data}: distributed RAM
reg [ 2:0] wd_wp, wd_rp;
reg [ 3:0] wd_n;                     // entries incl. issued writes whose data is still going out

// ---- port arbitration ----
wire rd0 = p0_wr_i == 16'b0;
wire rd2 = p2_wr_i == 16'b0;
reg  wack0_q, wack2_q;
wire rq_room = rq_n != RQ_D;
wire wq_room = wd_n != WQ_D;

function war (input [23:0] la);       // a queued read of this line
    integer k;
    begin
        war = 1'b0;
        for (k = 0; k < RQ_D; k = k + 1)
            if (k < rq_n && rq_la[k] == la) war = 1'b1;
    end
endfunction

// WAR is judged a clock late (timing): a write is taken only after it has
// waited one clock, against the read queue of that clock (war*_q, entries
// can only have left since) and the read pushed in it (push_rd_q / in_la_q).
reg        war0_q, war2_q, hold0_q, hold2_q, push_rd_q;
reg [23:0] in_la_q;
wire war0 = !hold0_q || war0_q || (push_rd_q && in_la_q == p0_addr_i[27:4]);
wire war2 = !hold2_q || war2_q || (push_rd_q && in_la_q == p2_addr_i[27:4]);
wire can0 = p0_valid_i && (rd0 ? rq_room : (wq_room && !wack0_q && !war0));
wire can1 = p1_valid_i && rq_room;
wire can2 = p2_valid_i && (rd2 ? rq_room : (wq_room && !wack2_q && !war2));
wire g0 = can0;
wire g1 = can1 && !can0;
wire g2 = can2 && !can0 && !can1;
assign p0_accept_o = g0;
assign p1_accept_o = g1;
assign p2_accept_o = g2;

// p0 comes first, so a client that sends reads in a row looks here before each
// but the first: [0] p0 was not the last to be served while another port waits;
// [1] the read queue is at most a quarter full.
reg turn_q, oth_q;
always @(posedge clk_i)
begin
    oth_q <= p1_valid_i || p2_valid_i;
    if (g0)                      turn_q <= 1'b1;
    else if (g1 || g2 || rst_i)  turn_q <= 1'b0;
end
assign p0_go_o = {rq_n <= 3'd1, !(oth_q && turn_q)};

wire        push_rd = (g0 && rd0) || g1 || (g2 && rd2);
wire        push_wr = (g0 && !rd0) || (g2 && !rd2);
wire [23:0] in_la   = g0 ? p0_addr_i[27:4] : g1 ? p1_addr_i[27:4] : p2_addr_i[27:4];
wire [ 1:0] in_id   = g0 ? 2'd0 : g1 ? 2'd1 : 2'd2;
wire [143:0] in_wd  = g0 ? {p0_wr_i, p0_wdata_i} : {p2_wr_i, p2_wdata_i};

always @(posedge clk_i)
begin
    war0_q    <= war(p0_addr_i[27:4]);
    war2_q    <= war(p2_addr_i[27:4]);
    hold0_q   <= p0_valid_i && !g0 && !rst_i;     // the same request is there next clock
    hold2_q   <= p2_valid_i && !g2 && !rst_i;
    push_rd_q <= push_rd && !rst_i;
    in_la_q   <= in_la;
end

//-----------------------------------------------------------------
// Bank state and timers
//-----------------------------------------------------------------
reg [ 7:0] b_open;
reg [13:0] b_row [0:7];
reg [ 2:0] b_t   [0:7];   // closed: PRE -> ACT left;  open: ACT -> column left
reg [ 3:0] b_p   [0:7];   // open: -> PRE left
reg [ 1:0] rrd_q;          // ACT -> ACT left
reg [ 3:0] ccnt_q;         // clocks since the last column command, saturating
reg        clast_wr_q;
reg [ 5:0] rfc_q;          // REF -> anything left
reg [ 9:0] ref_t_q;
reg [ 3:0] ref_pend_q;
reg        ref_go_q;
reg        wr_mode_q;
reg [4:0]  wb_q;           // writes issued in this batch
reg [4:0]  rb_q;           // reads issued since the last batch
reg [5:0]  rage_q;         // write mode: clocks a read has waited (saturating)

//-----------------------------------------------------------------
// The three candidate entries of the active queue
//-----------------------------------------------------------------
wire [23:0] e_la [0:2];
wire [ 2:0] e_v;
assign e_la[0] = wr_mode_q ? wq_la[0] : rq_la[0];
assign e_la[1] = wr_mode_q ? wq_la[1] : rq_la[1];
assign e_la[2] = wr_mode_q ? wq_la[2] : rq_la[2];
assign e_v     = wr_mode_q ? {wq_n > 4'd2, wq_n > 4'd1, wq_n != 4'd0}
                           : {rq_n > 3'd2, rq_n > 3'd1, rq_n != 3'd0};

wire [2:0] e_bank [0:2];
wire [2:0] e_hit, e_pre, e_act;
generate for (g = 0; g < 3; g = g + 1) begin : g_e
    assign e_bank[g] = e_la[g][9:7];
    wire open_w = b_open[e_bank[g]];
`ifdef DDR3_SCHED_MUTANT
    assign e_hit[g] = open_w;     // mutant: an open bank counts as a hit whatever its row
`else
    assign e_hit[g] = open_w && (b_row[e_bank[g]] == e_la[g][23:10]);
`endif
    assign e_pre[g] = e_v[g] && open_w && !e_hit[g] && (b_p[e_bank[g]] == 4'd0);
    assign e_act[g] = e_v[g] && !open_w && (b_t[e_bank[g]] == 3'd0) && (rrd_q == 2'd0);
end endgenerate

// lookahead only in banks the earlier entries do not use
wire la1 = e_bank[1] != e_bank[0];
wire la2 = (e_bank[2] != e_bank[0]) && (e_bank[2] != e_bank[1]);

// RAW: the read at the head of the read queue hits a queued write
reg raw;
always @*
begin
    raw = 1'b0;
    for (i = 0; i < WQ_D; i = i + 1)
        if (i < wq_n && wq_la[i] == rq_la[0] && rq_n != 3'd0) raw = 1'b1;
end

wire bus_ok = wr_mode_q ? (ccnt_q >= (clast_wr_q ? TCCD - 1 : TRTW - 1))
                        : (ccnt_q >= (clast_wr_q ? TWTR - 1 : TCCD - 1));
wire col0 = e_v[0] && e_hit[0] && (b_t[e_bank[0]] == 3'd0) && bus_ok && (wr_mode_q || !raw);

// all-bank state for refresh
reg all_p0, all_t0;
always @*
begin
    all_p0 = 1'b1; all_t0 = 1'b1;
    for (i = 0; i < 8; i = i + 1)
    begin
        if (b_open[i] && b_p[i] != 4'd0) all_p0 = 1'b0;
        if (b_t[i] != 3'd0)              all_t0 = 1'b0;
    end
end

//-----------------------------------------------------------------
// Command choice
//-----------------------------------------------------------------
reg  [3:0]  cmd;
reg  [14:0] cmd_a;
reg  [2:0]  cmd_b;
reg         cke;
reg         is_col, is_act, is_pre, is_prea, is_ref;
reg  [1:0]  sel;            // which entry an ACT/PRE/column is for

always @*
begin
    cmd = C_NOP; cmd_a = 15'd0; cmd_b = 3'd0; cke = 1'b1;
    is_col = 1'b0; is_act = 1'b0; is_pre = 1'b0; is_prea = 1'b0; is_ref = 1'b0;
    sel = 2'd0;
    if (!init_done_q)
    begin
        if (init_t_q > 20'd2500) cke = 1'b0;
        case (init_t_q)
        20'd2400: begin cmd = C_MRS; cmd_b = 3'd2; cmd_a = 15'h0008; end  // MR2: CWL 6
        20'd2300: begin cmd = C_MRS; cmd_b = 3'd3; cmd_a = 15'h0000; end  // MR3
        20'd2200: begin cmd = C_MRS; cmd_b = 3'd1; cmd_a = 15'h0001; end  // MR1: DLL off
        20'd2100: begin cmd = C_MRS; cmd_b = 3'd0; cmd_a = 15'h0120; end  // MR0: CL 6, BL8
        20'd2000: begin cmd = C_ZQ;  cmd_a = 15'h0400; end                // ZQCL
        20'd10:   begin cmd = C_PRE; cmd_a = 15'h0400; end                // precharge all
        default: ;
        endcase
    end
    else if (rfc_q != 6'd0)
        ;
    else if (ref_go_q)
    begin
        if (b_open != 8'd0)
        begin
            if (all_p0) begin cmd = C_PRE; cmd_a = 15'h0400; is_prea = 1'b1; end
        end
        else if (all_t0) begin cmd = C_REF; is_ref = 1'b1; end
    end
    else if (col0)
    begin
        cmd = wr_mode_q ? C_WR : C_RD; is_col = 1'b1;
        cmd_b = e_bank[0];
        cmd_a = {5'd0, e_la[0][6:0], 3'b000};   // A10 = 0: no auto precharge
    end
    else if (e_pre[0] || e_act[0])            sel = 2'd0;
    else if (la1 && (e_pre[1] || e_act[1]))   sel = 2'd1;
    else if (la2 && (e_pre[2] || e_act[2]))   sel = 2'd2;
    else                                      sel = 2'd3;

    if (init_done_q && rfc_q == 6'd0 && !ref_go_q && !col0 && sel != 2'd3)
    begin
        cmd_b = e_bank[sel];
        if (e_pre[sel]) begin cmd = C_PRE; is_pre = 1'b1; end
        else begin cmd = C_ACT; is_act = 1'b1; cmd_a = {1'b0, e_la[sel][23:10]}; end
    end
end

wire pop_rd = is_col && !wr_mode_q;
wire pop_wr = is_col &&  wr_mode_q;

// mode: batch writes
// - read mode: a full write queue waits for WB_MAX reads first, or a writer that
//   keeps it full would leave the reads one clock between batches
// - write mode: RD_AGE bounds a waiting read's delay, so WB_MAX can be long.  The
//   scan-out's fetch has only 8 lines in flight, at 720p 32 bit exactly its rate:
//   a late read is a gap in its FIFO until the line blank
wire wr_mode_d = !wr_mode_q
    ? wq_n != 4'd0 && ((wq_n >= WQ_HI && rb_q >= WB_MAX) || rq_n == 3'd0 || raw)
    : !(wq_n == 4'd0 ||
        (rq_n != 3'd0 && !raw && (wq_n <= WQ_LO || wb_q >= WB_MAX || (RD_AGE != 0 && rage_q >= RD_AGE))) ||
        (pop_wr && wq_n == 4'd1));

//-----------------------------------------------------------------
// State update
//-----------------------------------------------------------------
wire ref_tick = init_done_q && ref_t_q == 10'd0;
wire wd_pop;

always @(posedge clk_i)
if (rst_i)
begin
    rq_n <= 3'd0; wq_n <= 4'd0; wd_n <= 4'd0; wd_wp <= 3'd0;
    b_open <= 8'd0; rrd_q <= 2'd0; ccnt_q <= 4'hF; clast_wr_q <= 1'b0;
    rfc_q <= 6'd0; ref_t_q <= TREFI - 1; ref_pend_q <= 4'd1; ref_go_q <= 1'b0;
    wr_mode_q <= 1'b0; wb_q <= 5'd0; rb_q <= 5'd0; rage_q <= 6'd0; wack0_q <= 1'b0; wack2_q <= 1'b0;
    for (i = 0; i < 8; i = i + 1) begin b_t[i] <= 3'd0; b_p[i] <= 4'd0; end
end
else
begin
    // read queue
    for (i = 0; i < RQ_D; i = i + 1)
        if (pop_rd)
        begin
            if (push_rd && i == rq_n - 1) begin rq_la[i] <= in_la; rq_id[i] <= in_id; end
            else if (i < RQ_D - 1)        begin rq_la[i] <= rq_la[i+1]; rq_id[i] <= rq_id[i+1]; end
        end
        else if (push_rd && i == rq_n) begin rq_la[i] <= in_la; rq_id[i] <= in_id; end
    rq_n <= rq_n + push_rd - pop_rd;

    // write queue addresses
    for (i = 0; i < WQ_D; i = i + 1)
        if (pop_wr)
        begin
            if (push_wr && i == wq_n - 1) wq_la[i] <= in_la;
            else if (i < WQ_D - 1)        wq_la[i] <= wq_la[i+1];
        end
        else if (push_wr && i == wq_n) wq_la[i] <= in_la;
    wq_n <= wq_n + push_wr - pop_wr;
    if (push_wr) wd_wp <= wd_wp + 3'd1;
    wd_n <= wd_n + push_wr - wd_pop;

    // posted write acks
    wack0_q <= (g0 && !rd0) || (wack0_q && rd_ret0);
    wack2_q <= (g2 && !rd2) || (wack2_q && rd_ret2);

    // mode: batch writes
    wr_mode_q <= wr_mode_d;
    if (!wr_mode_q)
    begin
        wb_q      <= 5'd0;
        if (pop_rd && rb_q != 5'h1F) rb_q <= rb_q + 5'd1;
    end
    else
    begin
        if (pop_wr && wb_q != 5'h1F) wb_q <= wb_q + 5'd1;
        rb_q      <= 5'd0;
    end
    if (!wr_mode_q || rq_n == 3'd0) rage_q <= 6'd0;
    else if (rage_q != 6'h3F)       rage_q <= rage_q + 6'd1;

    // bank timers
    for (i = 0; i < 8; i = i + 1)
    begin
        if (b_t[i] != 3'd0) b_t[i] <= b_t[i] - 3'd1;
        if (b_p[i] != 4'd0) b_p[i] <= b_p[i] - 4'd1;
    end
    if (rrd_q != 2'd0) rrd_q <= rrd_q - 2'd1;
    if (ccnt_q != 4'hF) ccnt_q <= ccnt_q + 4'd1;
    if (rfc_q != 6'd0) rfc_q <= rfc_q - 6'd1;

    if (is_act)
    begin
        b_open[cmd_b] <= 1'b1;          // b_row: a clock later, below
        b_t[cmd_b]    <= TRCD - 1;
        b_p[cmd_b]    <= TRAS - 1;
        rrd_q         <= TRRD - 1;
    end
    if (is_pre)
    begin
        b_open[cmd_b] <= 1'b0;
        b_t[cmd_b]    <= TRP - 1;
    end
    if (is_prea)
    begin
        b_open <= 8'd0;
        for (i = 0; i < 8; i = i + 1) b_t[i] <= TRP - 1;
    end
    if (is_col)
    begin
        b_p[cmd_b] <= wr_mode_q ? TWRP - 1 : TRTP - 1;   // always later than tRAS's end
        ccnt_q     <= 4'd0;
        clast_wr_q <= wr_mode_q;
    end
    if (is_ref) rfc_q <= TRFC - 1;

    // refresh: credit every tREFI, spent when idle or when REF_URG are owed
    if (ref_tick) ref_t_q <= TREFI - 1;
    else if (init_done_q) ref_t_q <= ref_t_q - 10'd1;
    ref_pend_q <= ref_pend_q + ref_tick - is_ref;
    if (is_ref)
        ref_go_q <= 1'b0;
    else if (init_done_q && ref_pend_q != 4'd0 &&
             (ref_pend_q >= REF_URG || (rq_n == 3'd0 && wq_n == 4'd0)))
        ref_go_q <= 1'b1;
end

// write data FIFO (no reset: distributed RAM)
always @(posedge clk_i)
    if (push_wr) wd_mem[wd_wp] <= in_wd;


//-----------------------------------------------------------------
// DFI command flops (as ddr3_dfi_seq)
//-----------------------------------------------------------------
reg [3:0]  command_q;
reg [14:0] addr_q;
reg [2:0]  bank_q;
reg        cke_q;
always @(posedge clk_i)
if (rst_i) begin command_q <= C_NOP; addr_q <= 15'd0; bank_q <= 3'd0; cke_q <= 1'b0; end
else       begin command_q <= cmd;   addr_q <= cmd_a; bank_q <= cmd_b; cke_q <= cke;  end

assign dfi_address_o = addr_q;
assign dfi_bank_o    = bank_q;
assign dfi_cs_n_o    = command_q[3];
assign dfi_ras_n_o   = command_q[2];
assign dfi_cas_n_o   = command_q[1];
assign dfi_we_n_o    = command_q[0];
assign dfi_cke_o     = cke_q;
assign dfi_odt_o     = 1'b0;
assign dfi_reset_n_o = 1'b1;

// The row of an ACT is written from the DFI command flops, a clock after the
// ACT (timing).  Safe without a bypass: in that clock the bank's tRCD (b_t)
// blocks a column command and its tRAS (b_p) a PRE, the only uses of b_row.
always @(posedge clk_i)
    if (command_q == C_ACT && init_done_q) b_row[bank_q] <= addr_q[13:0];

//-----------------------------------------------------------------
// Write data (ddr3_dfi_seq's shift register; data from the FIFO head)
//-----------------------------------------------------------------
localparam WR_SHIFT_W = tPHY_WRLAT + 4;
reg [WR_SHIFT_W-1:0] wr_en_q;
always @(posedge clk_i)
if (rst_i)                    wr_en_q <= {WR_SHIFT_W{1'b0}};
else if (cmd == C_WR)         wr_en_q <= {4'b1111, wr_en_q[tPHY_WRLAT:1]};
else                          wr_en_q <= {1'b0, wr_en_q[WR_SHIFT_W-1:1]};
wire wr_en_w = wr_en_q[0];

reg [1:0]  wr_idx_q;
reg [31:0] wrdata_q;
reg [3:0]  wrmask_q;
reg        wrdata_en_q;
wire [143:0] wd_head = wd_mem[wd_rp];
assign wd_pop = wr_en_w && wr_idx_q == 2'd3;
always @(posedge clk_i)
if (rst_i)
begin
    wr_idx_q <= 2'd0; wd_rp <= 3'd0; wrdata_q <= 32'd0; wrmask_q <= 4'd0; wrdata_en_q <= 1'b0;
end
else
begin
    wrdata_en_q <= wr_en_w;
    if (wr_en_w)
    begin
        wrdata_q <= wd_head[wr_idx_q*32 +: 32];
        wrmask_q <= ~wd_head[128 + wr_idx_q*4 +: 4];
        wr_idx_q <= wr_idx_q + 2'd1;
        if (wr_idx_q == 2'd3) wd_rp <= wd_rp + 3'd1;
    end
    else
    begin
        wrdata_q <= 32'd0; wrmask_q <= 4'd0;
    end
end
assign dfi_wrdata_o      = wrdata_q;
assign dfi_wrdata_mask_o = wrmask_q;
assign dfi_wrdata_en_o   = wrdata_en_q;

//-----------------------------------------------------------------
// Read enable and read data (ddr3_dfi_seq's), routed by a port-id FIFO
//-----------------------------------------------------------------
localparam RD_SHIFT_W = tPHY_RDLAT + 4;
reg [RD_SHIFT_W-1:0] rd_en_q;
reg rddata_en_q;
always @(posedge clk_i)
if (rst_i) begin rd_en_q <= {RD_SHIFT_W{1'b0}}; rddata_en_q <= 1'b0; end
else
begin
    rd_en_q     <= (cmd == C_RD) ? {4'b1111, rd_en_q[tPHY_RDLAT:1]} : {1'b0, rd_en_q[RD_SHIFT_W-1:1]};
    rddata_en_q <= rd_en_q[0];
end
assign dfi_rddata_en_o = rddata_en_q;

// port of every read in flight, in issue order
reg [1:0] rid_mem [0:7];
reg [2:0] rid_wp, rid_rp;
wire [1:0] rid_head = rid_mem[rid_rp];

reg [1:0]   rd_idx_q;
reg [127:0] rd_data_q;
reg [127:0] rd_out_q;
reg [127:0] p0_data_q;
reg         rd_valid_q;
wire        last_beat = dfi_rddata_valid_i && rd_idx_q == 2'd3;
always @(posedge clk_i)
if (rst_i)
begin
    rd_idx_q <= 2'd0; rd_valid_q <= 1'b0; rid_wp <= 3'd0; rid_rp <= 3'd0;
end
else
begin
    if (cmd == C_RD) begin rid_mem[rid_wp] <= rq_id[0]; rid_wp <= rid_wp + 3'd1; end
    if (dfi_rddata_valid_i) rd_idx_q <= rd_idx_q + 2'd1;
    rd_valid_q <= last_beat;
    if (rd_valid_q) rid_rp <= rid_rp + 3'd1;
end

always @(posedge clk_i)
    if (dfi_rddata_valid_i) rd_data_q <= {dfi_rddata_i, rd_data_q[127:32]};

// The clients' data leaves on the falling edge in the middle of the ack cycle:
// clk_114 samples it at the end of that cycle.  From the rising edge it was too
// early for clk_114's hold (another PLL), and Vivado put a LUT1 into each of
// 177 lines to delay it.
always @(negedge clk_i)
begin
    rd_out_q <= rd_data_q;
    if (rd_valid_q && rid_head == 2'd0) p0_data_q <= rd_data_q;
end

wire rd_ret0 = rd_valid_q && rid_head == 2'd0;
wire rd_ret1 = rd_valid_q && rid_head == 2'd1;
wire rd_ret2 = rd_valid_q && rid_head == 2'd2;

assign p0_ack_o   = rd_ret0 || wack0_q;
assign p1_ack_o   = rd_ret1;
assign p2_ack_o   = rd_ret2 || wack2_q;
assign p2_ack_rd_o = rd_ret2;
assign p0_rdata_o = p0_data_q;
assign rdata_o    = rd_out_q;

//-----------------------------------------------------------------
// Simulation checks
//-----------------------------------------------------------------
`ifdef DDR3_SCHED_ASSERT
always @(posedge clk_i)
if (!rst_i)
begin
    if (is_col && !b_open[cmd_b]) $display("ERROR: ddr3_sched: column command to a closed bank %0d at %0t", cmd_b, $time);
    if (rd_valid_q && rid_rp == rid_wp) $display("ERROR: ddr3_sched: read data with no read in flight at %0t", $time);
    if (wd_pop && wd_n == 4'd0) $display("ERROR: ddr3_sched: write data with an empty FIFO at %0t", $time);
end
`endif

endmodule
