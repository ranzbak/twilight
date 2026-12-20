// rtg_blit2: the RTG fill and copy engine for the DDR3 video memory
// (findings/rtg-review/blit-engine2.md).  rtg_blit.v's registers and
// semantics, one module straight onto ddr3_sched p2 (ddr3_top rtg_*): no
// 16-bit line port, so a 16-byte DDR3 line costs the engine 2 clocks a side
// instead of 8 + 9.
//
// Registers: as rtg_blit.v ($B801C0-$B801DF, STATUS $B100 | busy).
//
// One row at a time, as rtg_blit: copy reads the whole source row into the
// row buffer (512 x 64 bits, one RAMB36), then writes the destination row,
// so a row overlapping itself is right; bottom-up (CTRL bit 1) handles
// vertical overlap.  Fill writes only.
//   read   the requests go out back to back (the scheduler's read queue is the
//          only limit); each 128-bit line that comes back is two buffer words
//          (low half in its ack clock, high half the next: an ack comes at
//          most every 4 clocks).  Invert is applied here.
//   write  the buffer is read in order, word k and k+1 side by side; a 64-bit
//          half of the destination line is bytes sh..sh+7 of that pair
//          (sh = buffer byte offset mod 8: an 8:1 byte mux, the only shifter).
//          Two halves make the line in asm, which is the request's data.
//          Fill: the pattern is written to buffer words 0 and 1 at the start
//          and asm is built from them once; it then stays valid.
// p2's acknowledge is a read's data or a posted write's ack, so the two are
// never pending at once (as rtg_blit_ddr3): a row's writes start after all its
// read data is in, its reads after the previous write's ack.  Ordering: the
// fence (CPU writes before the start are in the controller: ddr3_fastram has
// none pending), the scheduler's RAW/WAR for the engine's own lines.  hold
// (the scan-out FIFO is low) stops new requests, as in rtg_blit_ddr3.
//
// Everything is clk_114 (the island's clock).
module rtg_blit2 #(
    parameter [3:0] BASE = 4'hF
) (
    input              clk,       // CLK_114
    input              reset_n,
    // akiko's window (level while akiko_req; low between two writes)
    input              reg_we,
    input      [4:1]   a,
    input      [15:0]  d,
    output             busy,
    output     [15:0]  status,
    input              cpu_wr_idle,  // ddr3_fastram: no CPU write pending
    input              hold,         // rtg_fetch_ddr3: the scan-out FIFO is low, no new request
    // ddr3_top rtg_* (ddr3_sched p2)
    output             req_valid,
    output     [15:0]  req_wr,
    output     [31:0]  req_addr,
    output     [127:0] req_wdata,
    input              req_accept,
    input              resp_valid,
    input      [127:0] resp_rdata
);

// CPU side: one register stage, one strobe per word write
reg        we_r = 1'b0, we_rr = 1'b0;
reg [4:1]  a_r;
reg [15:0] d_r;
always @(posedge clk) begin
    we_r  <= reg_we;
    we_rr <= we_r;
    a_r   <= a;
    d_r   <= d;
end
wire wstb = we_r && !we_rr;

localparam [2:0] S_IDLE = 3'd0, S_FENCE = 3'd1, S_ROW = 3'd2, S_RD = 3'd3,
                 S_WR = 3'd4, S_NEXT = 3'd5, S_DRAIN = 3'd6;
reg [2:0] st = S_IDLE;
assign busy   = st != S_IDLE;
assign status = {8'hB1, 7'd0, busy};
wire fence_ok = cpu_wr_idle;   // CPU writes made before the start are in the controller

reg [23:0] r_dst, r_src;
reg [15:0] r_dstr, r_sstr;
reg [13:0] r_w;
reg [11:0] r_h;
reg [31:0] r_pat;
always @(posedge clk)
    if (wstb && st == S_IDLE)
        case (a_r)
            4'h0: r_dst[23:16] <= d_r[7:0];
            4'h1: r_dst[15:0]  <= d_r;
            4'h2: r_src[23:16] <= d_r[7:0];
            4'h3: r_src[15:0]  <= d_r;
            4'h4: r_dstr       <= d_r;
            4'h5: r_sstr       <= d_r;
            4'h6: r_w          <= d_r[13:0];
            4'h7: r_h          <= d_r[11:0];
            4'h8: r_pat[31:16] <= d_r;
            4'h9: r_pat[15:0]  <= d_r;
            default: ;
        endcase

// a line's 16-bit word k is [16k+15:16k], its high byte the even address; in
// the buffer byte p of a word is at [8p+7:8p] (swap the bytes of each word)
function [63:0] sw(input [63:0] x);
    sw = {x[55:48], x[63:56], x[39:32], x[47:40], x[23:16], x[31:24], x[7:0], x[15:8]};
endfunction

reg        c_copy, c_up, c_inv;
reg [23:0] drow, srow;      // this row's first byte
reg [11:0] rows;            // rows left, this one included
reg [3:0]  dhi;             // end of the row in its last line mod 16 (0: whole line)
reg [10:0] jleft;           // destination lines left in this row
reg [8:0]  iss;             // source lines still to request
reg [8:0]  ret;             // source lines still to come back
reg [19:0] adr;             // the next line (read phase: source, write phase: destination)
reg        wpend = 1'b0;    // a write's ack still to come
reg        hi_wr = 1'b0;    // write the held high half this clock
reg [63:0] hi_q;
reg [8:0]  wptr;            // buffer word written next
reg [8:0]  ra;              // buffer word read next
reg [2:0]  sh;              // byte offset of the destination line in the buffer, mod 8
reg [1:0]  prime;           // buffer reads before the first half is in the pair
reg        hc;              // asm holds the line's low half
reg        wv = 1'b0;       // asm is a whole line: the request
reg [127:0] asm;
reg [15:0] be;              // its byte enables

wire [14:0] dend = drow[3:0] + r_w;
wire [14:0] send = srow[3:0] + r_w;
wire [10:0] nd   = (dend + 15'd15) >> 4;
wire [8:0]  ns   = (send + 15'd15) >> 4;   // copy: at most 256
wire [11:0] base = {8'd0, srow[3:0]} - {8'd0, drow[3:0]};   // buffer byte of dest byte 0 (mod 4096)

// byte enables (dqm layout: byte p at bit p ^ 1): bytes from x on, below y
function [15:0] from(input [3:0] x);
    integer p;
    for (p = 0; p < 16; p = p + 1) from[p ^ 1] = p >= x;
endfunction
function [15:0] below(input [3:0] y);   // 0: all
    integer p;
    for (p = 0; p < 16; p = p + 1) below[p ^ 1] = y == 4'd0 || p < y;
endfunction

// the port: reads while the row is read, writes while it is written
wire rd_go = st == S_RD && iss != 9'd0 && !wpend;
wire wr_go = st == S_WR && wv;
assign req_valid = (rd_go || wr_go) && !hold;
assign req_wr    = st == S_RD ? 16'h0000 : be;
assign req_addr  = {4'd0, BASE, adr, 4'b0000};
assign req_wdata = asm;
wire   take = req_valid && req_accept;
wire   rv   = resp_valid && !wpend;   // read data

// the row buffer
reg  [63:0] rbuf [0:511];
reg  [63:0] q, prev;
wire        bwe = rv || hi_wr || (st == S_FENCE && !c_copy && !wptr[1]);
wire [63:0] bwd = !c_copy ? sw({2{r_pat[15:0], r_pat[31:16]}}) :
                  (rv ? sw(resp_rdata[63:0]) : hi_q) ^ {64{c_inv}};
wire        adv = st == S_WR && !wv;   // move the read pipe: a half into asm
always @(posedge clk) begin
    if (bwe) rbuf[wptr] <= bwd;
    if (adv) q <= rbuf[ra];
end
wire [127:0] pair = {q, prev};
wire [63:0]  half = pair >> {sh, 3'b000};

always @(posedge clk) begin
    if (take && st == S_WR) wpend <= 1'b1;
    else if (resp_valid)    wpend <= 1'b0;
    hi_wr <= rv;
    if (rv) hi_q <= sw(resp_rdata[127:64]);
    if (bwe) wptr <= wptr + 9'd1;
    if (adv) begin
        prev <= q;
        ra   <= ra + 9'd1;
        if (prime != 2'd0) prime <= prime - 2'd1;
        else begin
            asm <= {sw(half), asm[127:64]};
            hc  <= !hc;
            if (hc) wv <= 1'b1;
        end
    end

    if (!reset_n) begin
        st <= S_IDLE;
        wv <= 1'b0;
    end else case (st)
        S_IDLE: if (wstb && a_r == 4'hA) begin
            c_copy <= d_r[0];
            c_up   <= d_r[1];
            c_inv  <= d_r[2] & d_r[0];
            drow   <= r_dst;
            srow   <= r_src;
            rows   <= r_h;
            wptr   <= 9'd0;
            wv     <= 1'b0;
            if (r_h != 12'd0 && r_w != 14'd0) st <= S_FENCE;
        end
        // fill: the pattern into buffer words 0 and 1 (bwe) meanwhile
        S_FENCE: if (fence_ok && (c_copy || wptr[1])) st <= S_ROW;
        S_ROW: begin
            dhi   <= dend[3:0];
            jleft <= nd;
            be    <= from(drow[3:0]) & (nd == 11'd1 ? below(dend[3:0]) : 16'hFFFF);
            iss   <= ns;
            ret   <= ns;
            wptr  <= 9'd0;
            adr   <= c_copy ? srow[23:4] : drow[23:4];
            ra    <= c_copy ? base[11:3] : 9'd0;
            sh    <= c_copy ? base[2:0] : 3'd0;
            prime <= 2'd2;
            hc    <= 1'b0;
            st    <= c_copy ? S_RD : S_WR;
        end
        S_RD: begin
            if (take) begin
                iss <= iss - 9'd1;
                adr <= adr + 20'd1;
            end
            if (rv) ret <= ret - 9'd1;
            if (ret == 9'd0 && !hi_wr) begin
                adr <= drow[23:4];
                st  <= S_WR;
            end
        end
        S_WR: if (take) begin
            adr   <= adr + 20'd1;
            jleft <= jleft - 11'd1;
            be    <= jleft == 11'd2 ? below(dhi) : 16'hFFFF;
            if (c_copy) wv <= 1'b0;   // fill: asm stays the pattern
            if (jleft == 11'd1) st <= S_NEXT;
        end
        S_NEXT: begin
            rows <= rows - 12'd1;
            drow <= c_up ? drow - {8'd0, r_dstr} : drow + {8'd0, r_dstr};
            srow <= c_up ? srow - {8'd0, r_sstr} : srow + {8'd0, r_sstr};
            st   <= rows == 12'd1 ? S_DRAIN : S_ROW;
        end
        S_DRAIN: if (!wpend) st <= S_IDLE;
        default: st <= S_IDLE;
    endcase
end

endmodule
