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
//
// Hardware hooks (findings/rtg-review/hw-hooks.md), each behind its own
// parameter; 0 builds the engine as before:
//   FASTREG  the long-word register window $B80800-$B8083F (TG68K.vhd decodes
//            it off Akiko, one strobe per long write); the hooks below are
//            programmed only there
//   TMPL     BlitTemplate: the CPU feeds 1-bit rows into the template RAM, the
//            engine expands them with FG/BG (JAM2), byte-enables them (JAM1)
//            or inverts the destination under them (COMPLEMENT = copy onto
//            itself, inverted, byte-enabled)
//   PATT     BlitPattern: the same with the 16-pixel pattern rows in the RAM,
//            a row per destination row (mod the period) and an X rotation
//   P2C      BlitPlanar2Chunky: up to 8 plane longs per 32 pixels, corner-turned
//            into 8-bit pixels
//   LINE     DrawLine: solid Bresenham lines, the pixels of one 16-byte line
//            combined into one byte-enabled write
module rtg_blit2 #(
    parameter [3:0] BASE = 4'hF,
    parameter       FASTREG = 1,
    parameter       TMPL = 1,
    parameter       PATT = 1,
    parameter       P2C = 1,
    parameter       LINE = 1
) (
    input              clk,       // CLK_114
    input              reset_n,
    // akiko's window (level while akiko_req; low between two writes)
    input              reg_we,
    input      [4:1]   a,
    input      [15:0]  d,
    // the long-word window (TG68K.vhd: one-clock strobe per long write)
    input              reg_we32,
    input      [5:0]   a32,       // long-word index ($B80800 + 4 * a32)
    input      [31:0]  d32,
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
    input      [127:0] resp_rdata,
    input              mem_rst       // 1: the DDR3 controller is in reset and answers nothing it was asked before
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
                 S_WR = 3'd4, S_NEXT = 3'd5, S_DRAIN = 3'd6, S_LINE = 3'd7;
reg [2:0] st = S_IDLE;
assign busy   = st != S_IDLE;
// bits 5:1: what is built in (FASTREG TMPL PATT P2C LINE); drivers before 0.6
// look at the high byte and bit 0 only
assign status = {8'hB1, 2'd0, LINE != 0, P2C != 0, PATT != 0, TMPL != 0, FASTREG != 0, busy};
wire fence_ok = cpu_wr_idle;   // CPU writes made before the start are in the controller

// the long-word window: a write strobe while the engine is idle (as the words)
wire f_we = FASTREG != 0 && reg_we32 && st == S_IDLE;

reg [23:0] r_dst, r_src;
reg [15:0] r_dstr, r_sstr;
reg [13:0] r_w;
reg [11:0] r_h;
reg [31:0] r_pat;
reg [31:0] r_bg;            // the background pen (JAM2), as r_pat
reg [8:0]  r_tstr;          // template / planes: RAM longs a row
reg [2:0]  r_depth;         // planes - 1
reg [3:0]  r_pxo;           // pattern: column of the rectangle's first pixel
reg [7:0]  r_p0, r_pmask;   // pattern: its first row, rows - 1
reg [23:0] r_lmaj, r_lmin;  // line: byte steps, major and minor (two's complement)
reg [15:0] r_le0, r_lcnt;   // line: the work variable at the first pixel, pixels
reg [15:0] r_l2s, r_l2l;    // line: 2|sDelta|, 2|lDelta|
// One write bus for both windows: the word registers are the halves of the
// long ones (word 2k the high half of long k), so a word write is a long
// write with one half enabled.  A hook's registers exist only with the hook.
localparam GEN = TMPL != 0 || PATT != 0 || P2C != 0;
wire        w_go = (wstb && st == S_IDLE) || f_we;
wire [5:0]  w_l  = f_we ? a32 : {3'd0, a_r[4:2]};
wire [31:0] wd   = f_we ? d32 : {d_r, d_r};
wire        w_hi = w_go && (f_we || !a_r[1]);
wire        w_lo = w_go && (f_we || a_r[1]);
always @(posedge clk) begin
    if (w_hi)
        case (w_l)
            6'd0: r_dst[23:16] <= wd[23:16];
            6'd1: r_src[23:16] <= wd[23:16];
            6'd2: r_dstr       <= wd[31:16];
            6'd3: r_w          <= wd[29:16];
            6'd4: r_pat[31:16] <= wd[31:16];
            default: ;
        endcase
    if (w_lo)
        case (w_l)
            6'd0: r_dst[15:0]  <= wd[15:0];
            6'd1: r_src[15:0]  <= wd[15:0];
            6'd2: r_sstr       <= wd[15:0];
            6'd3: r_h          <= wd[11:0];
            6'd4: r_pat[15:0]  <= wd[15:0];
            default: ;
        endcase
    if (f_we) begin
        if (a32 == 6'd6 && (TMPL || PATT)) r_bg <= d32;
        if (a32 == 6'd8 && (TMPL || P2C))  r_tstr  <= d32[8:0];
        if (a32 == 6'd8 && P2C)            r_depth <= d32[14:12];
        if (a32 == 6'd8 && PATT)           r_pxo   <= d32[19:16];
        if (a32 == 6'd9 && PATT)           {r_pmask, r_p0} <= d32[15:0];
        if (LINE)
            case (a32)
                6'd10: r_lmaj <= d32[23:0];
                6'd11: r_lmin <= d32[23:0];
                6'd12: {r_le0, r_lcnt} <= d32;
                6'd13: {r_l2s, r_l2l} <= d32;
                default: ;
            endcase
    end
end
// CTRL ($B801D4 word, $B80814 long): starts the blit.  15:0 of the long:
//   0 copy, 1 rows bottom-up, 2 invert (copy only)  -- as before
//   3 JAM1: byte enables from the expanded bits
//   6:4 mode: 0 rectangle, 1 template, 2 pattern, 3 planar to chunky, 4 line
//   7 INVERSVID: the expanded bits inverted
//   8 ignored (the driver's CTRL_TOPDOWN)
//   10:9 log2 bytes per pixel
wire        ctl_go = (wstb && a_r == 4'hA) || (f_we && a32 == 6'd5);
wire [15:0] ctl    = (f_we && a32 == 6'd5) ? d32[15:0] : d_r;

// a line's 16-bit word k is [16k+15:16k], its high byte the even address; in
// the buffer byte p of a word is at [8p+7:8p] (swap the bytes of each word)
function [63:0] sw(input [63:0] x);
    sw = {x[55:48], x[63:56], x[39:32], x[47:40], x[23:16], x[31:24], x[7:0], x[15:8]};
endfunction

reg        c_copy, c_up, c_inv;
reg        c_jam1, c_invb;  // JAM1, INVERSVID
reg [2:0]  c_mode;
reg [1:0]  c_lb;            // log2 bytes per pixel
wire       m_tmpl = TMPL != 0 && c_mode == 3'd1;
wire       m_pat  = PATT != 0 && c_mode == 3'd2;
wire       m_p2c  = P2C  != 0 && c_mode == 3'd3;
wire       m_line = LINE != 0 && c_mode == 3'd4;
wire       gen    = m_tmpl || m_pat || m_p2c;   // the write data / enables come from the generator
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

// ---------------------------------------------------------------- the generator
// Template / pattern / planes RAM: 512 longs (one RAMB18), written by the CPU
// through TDATA ($B8081C) while the engine is idle, from long 0 on (the
// pointer goes back to 0 when a blit starts).  Per destination line (16
// bytes) the generator reads it and builds texp (the line's data) and tbe
// (its byte enables), tgv once they are there:
//   template  row r is longs r * TSTRIDE on, bit 31 of the first the pixel at
//             the row's first 16-byte line boundary; a line takes 16 >> lb bits
//   pattern   long (P0 + r) & PMASK holds the row in bits 15:0; a line's bits
//             start at column (PXO - lead + line * (16 >> lb)) mod 16
//   planes    32 pixels at a time, a long per plane (plane 0 first), from the
//             row's first line boundary; byte = {plane 7 .. plane 0} bits
(* ram_style = "block" *) reg [31:0] tram [0:511];   // else 352 LUTs
reg  [31:0] tq;
reg  [8:0]  tptr;           // RAM long written next
reg  [8:0]  trow;           // this row's first long
reg  [8:0]  twp;            // this line's first long (template, planes)
reg  [7:0]  prow;           // pattern row of this row
reg  [3:0]  pcol;           // pattern column at this row's first line
reg  [10:0] jl;             // line in this row
reg  [2:0]  gk;             // RAM reads issued for this line
reg         gall = 1'b0;    // all issued
reg         gr = 1'b0;      // tq holds the read issued last clock
reg  [2:0]  grk;            // ... which one
reg         gx = 1'b0;      // build texp / tbe this clock
reg         gv = 1'b0;      // texp / tbe are this line's
reg  [15:0] tb;             // the line's bits, the first pixel in bit 15
reg  [15:0] pl [0:7];       // planes: the line's 16 bits of each
reg  [127:0] texp;
reg  [15:0] tbe;
wire [2:0]  gn   = m_p2c ? r_depth : 3'd0;   // reads a line - 1
wire [8:0]  ta   = m_pat ? {1'b0, prow} : twp + {6'd0, gk};
wire        gi   = st == S_WR && gen && !gv && !gall;
always @(posedge clk) begin
    if (f_we && a32 == 6'd7 && GEN) tram[tptr] <= d32;
    if (gi) tq <= tram[ta];
end
// template: the line's chunk of its long; pattern: the row's 16 bits doubled,
// rotated to the line's first column
wire [4:0]  sh_t = c_lb == 2'd0 ? {jl[0], 4'b0} : c_lb == 2'd1 ? {jl[1:0], 3'b0} : {jl[2:0], 2'b0};
wire [3:0]  col  = pcol + sh_t[3:0];
// the line uses the last bits of its long (planes: 8 bit, two lines a long)
wire        tlast = c_lb == 2'd0 ? jl[0] : c_lb == 2'd1 ? &jl[1:0] : &jl[2:0];
wire [31:0] tws  = (m_pat ? {tq[15:0], tq[15:0]} : tq) << (m_pat ? {1'b0, col} : sh_t);

// the expansion: byte p of the line is pixel p >> lb
function [7:0] pbyte(input [31:0] pen, input integer p);
    pbyte = pen[8 * (3 - (p & 3)) +: 8];
endfunction
reg  [15:0] bitp;
reg  [127:0] xd;
integer p, k;
always @* begin
    for (p = 0; p < 16; p = p + 1) begin
        bitp[p] = (m_line || m_p2c) ? 1'b1 : tb[15 - (p >> c_lb)] ^ c_invb;
        xd[16 * (p >> 1) + ((p & 1) ? 0 : 8) +: 8] = bitp[p] ? pbyte(r_pat, p) : pbyte(r_bg, p);
        if (m_p2c)
            for (k = 0; k < 8; k = k + 1)
                xd[16 * (p >> 1) + ((p & 1) ? 0 : 8) + k] = k <= r_depth && pl[k][15 - p];
    end
end

// ---------------------------------------------------------------- the line
reg  [23:0] lad;            // this pixel's byte
reg  [17:0] le;             // the work variable (negative: a major step only)
reg  [15:0] lcnt;           // pixels left
reg  [19:0] acc_l;          // the line its pixels are combined in
reg  [15:0] acc_be;
reg         acc_v = 1'b0;
wire [3:0]  lnext = lad[3:0] + (4'd1 << c_lb);
wire [15:0] pm    = from(lad[3:0]) & below(lnext);
wire        lsame = acc_v && lad[23:4] == acc_l;

// the port: reads while the row is read, writes while it is written
wire [15:0] wbe   = gen && c_jam1 ? be & tbe : be;
wire wr_rdy = (st == S_WR || st == S_LINE) && wv && (!gen || gv);
wire skip   = wr_rdy && wbe == 16'd0;      // JAM1: nothing in this line
wire rd_go  = st == S_RD && iss != 9'd0 && !wpend;
wire wr_go  = wr_rdy && !skip;
assign req_valid = (rd_go || wr_go) && !hold;
assign req_wr    = st == S_RD ? 16'h0000 : wbe;
assign req_addr  = {4'd0, BASE, adr, 4'b0000};
assign req_wdata = (gen && !c_copy) || m_line ? texp : asm;
wire   take = req_valid && req_accept;
wire   wdone = (take && st != S_RD) || skip;   // the line is out (or need not be)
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
    if (take && st != S_RD) wpend <= 1'b1;
    else if (resp_valid)    wpend <= 1'b0;
    if (mem_rst) wpend <= 1'b0;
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

    // the generator: reads, then the bits, then the line
    if (f_we && a32 == 6'd7) tptr <= tptr + 9'd1;
    gr  <= gi;
    grk <= gk;
    if (gi) begin
        gk <= gk + 3'd1;
        if (gk == gn) gall <= 1'b1;
    end
    gx <= gr && grk == gn;
    if (gr) begin
        tb <= tws[31:16];
        pl[grk] <= jl[0] ? tq[15:0] : tq[31:16];
    end
    if (gx) begin
        texp <= xd;
        tbe  <= {bitp[14], bitp[15], bitp[12], bitp[13], bitp[10], bitp[11], bitp[8], bitp[9],
                 bitp[6], bitp[7], bitp[4], bitp[5], bitp[2], bitp[3], bitp[0], bitp[1]};
        gv   <= gen;
    end
    if (wdone && st == S_WR && gen) begin
        gv   <= 1'b0;
        gall <= 1'b0;
        gk   <= 3'd0;
        jl   <= jl + 11'd1;
        if (tlast) twp <= twp + (m_p2c ? {6'd0, r_depth} + 9'd1 : 9'd1);
    end

    if (!reset_n) begin
        st   <= S_IDLE;
        wv   <= 1'b0;
        tptr <= 9'd0;
        gv   <= 1'b0;
        gx   <= 1'b0;
    end else case (st)
        S_IDLE: if (ctl_go) begin
            c_copy <= ctl[0];
            c_up   <= ctl[1];
            c_inv  <= ctl[2] & ctl[0];
            c_jam1 <= ctl[3];
            c_mode <= ctl[6:4];
            c_invb <= ctl[7];
            c_lb   <= ctl[10:9];
            drow   <= r_dst;
            srow   <= r_src;
            rows   <= r_h;
            wptr   <= 9'd0;
            wv     <= 1'b0;
            tptr   <= 9'd0;
            trow   <= 9'd0;
            prow   <= r_p0;
            lad    <= r_dst;
            le     <= {{2{r_le0[15]}}, r_le0};
            lcnt   <= r_lcnt;
            acc_v  <= 1'b0;
            tb     <= 16'hFFFF;     // line: texp is the pen
            gx     <= 1'b1;
            if (LINE != 0 && ctl[6:4] == 3'd4 ? r_lcnt != 16'd0 : r_h != 12'd0 && r_w != 14'd0)
                st <= S_FENCE;
        end
        // fill: the pattern into buffer words 0 and 1 (bwe) meanwhile
        S_FENCE: if (fence_ok && (c_copy || wptr[1])) st <= m_line ? S_LINE : S_ROW;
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
            jl    <= 11'd0;
            twp   <= trow;
            pcol  <= r_pxo - (drow[3:0] >> c_lb);
            gv    <= 1'b0;
            gall  <= 1'b0;
            gk    <= 3'd0;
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
        S_WR: if (wdone) begin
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
            trow <= trow + r_tstr;
            prow <= (prow + 8'd1) & r_pmask;
            st   <= rows == 12'd1 ? S_DRAIN : S_ROW;
        end
        S_DRAIN: if (!wpend) st <= S_IDLE;
        // one pixel a clock into the line being combined; a pixel in another
        // line hands the combined one to the port first (when it is free)
        S_LINE: if (LINE) begin
            if (take) wv <= 1'b0;
            if (lcnt != 16'd0 && (lsame || !wv)) begin
                if (lsame) acc_be <= acc_be | pm;
                else begin
                    if (acc_v) begin
                        adr <= acc_l;
                        be  <= acc_be;
                        wv  <= 1'b1;
                    end
                    acc_l  <= lad[23:4];
                    acc_be <= pm;
                    acc_v  <= 1'b1;
                end
                if (!le[17]) begin
                    lad <= lad + r_lmaj + r_lmin;
                    le  <= le + {2'b00, r_l2s} - {2'b00, r_l2l};
                end else begin
                    lad <= lad + r_lmaj;
                    le  <= le + {2'b00, r_l2s};
                end
                lcnt <= lcnt - 16'd1;
            end else if (lcnt == 16'd0 && !wv) begin
                if (acc_v) begin
                    adr   <= acc_l;
                    be    <= acc_be;
                    wv    <= 1'b1;
                    acc_v <= 1'b0;
                end else st <= S_DRAIN;
            end
        end
        default: st <= S_IDLE;
    endcase
end

endmodule
