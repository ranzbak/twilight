// rtg_blit: hardware fill and copy for the RTG card (findings/rtg-review/
// r8-blitter.md, report.md R8).  Driver: amiga_sw/rtg/minimig.card.
//
// Memory-agnostic: it reads and writes 16-byte lines of the video memory
// through the line port below (offsets in the video memory, bits 23:4);
// rtg_blit_sdram.v adapts that to sdram_ctrl.  Pixel-agnostic: widths and
// strides are bytes, the fill pattern is 32 bits with the byte at address A
// being pattern byte (A mod 4).
//
// Registers (akiko.vhd decodes $B801C0-$B801DF; word writes, a = addr(4:1)):
//   0 $1C0 DST hi (7:0 = offset 23:16)   1 $1C2 DST lo
//   2 $1C4 SRC hi                        3 $1C6 SRC lo
//   4 $1C8 DSTRIDE (bytes)               5 $1CA SRCSTRIDE
//   6 $1CC WIDTH (13:0 bytes; copy at most 4080)
//   7 $1CE HEIGHT (11:0 rows)
//   8 $1D0 PAT hi (31:16)                9 $1D2 PAT lo
//   A $1D4 CTRL, starts: bit 0 copy (0 fill), bit 1 bottom-up (DST/SRC are
//          the last rows, the strides step back), bit 2 invert (copy)
//   read anywhere in the window: STATUS = $B100 | busy (akiko.vhd; $B1 tells
//          the driver the engine is built in: without it the window reads 0)
// Writes while busy are ignored.
//
// One row at a time.  Copy: the source row's lines into the row buffer, then
// the destination row's lines, each assembled word by word from the buffer at
// byte offset (src mod 16) - (dst mod 16).  The buffer is two 2048 x 8 RAMs,
// even and odd bytes, so a word at an odd offset is two reads at two
// addresses and a swap: no barrel shifter.  The whole source row is in the
// buffer before the destination row is written, so a row overlapping itself
// is right; bottom-up handles vertical overlap.
//
// Everything is clk_114.  Cost: ~300 LUT, ~330 FF, one RAMB36 (inferred).
module rtg_blit (
    input              clk,       // CLK_114
    input              reset_n,
    // akiko's window (level while akiko_req; low between two writes)
    input              reg_we,
    input      [4:1]   a,
    input      [15:0]  d,
    output             busy,
    output     [15:0]  status,
    // the line port (r8-blitter.md): read
    output reg         rd_req = 1'b0,   // rd_adr is set the clock before it rises
    output reg [23:4]  rd_adr,
    input              rd_ack,          // pulse: taken
    input              rd_valid,        // 8 beats per line, word 0 first
    input      [15:0]  rd_dat,
    // write: word k at [16k+15:16k], byte enables {hi, lo} of word k at [2k+1:2k]
    output reg         wr_req = 1'b0,
    output reg [23:4]  wr_adr,
    output reg [127:0] wr_dat,
    output reg [15:0]  wr_be,
    input              wr_ack,          // pulse: taken
    // ordering: CPU writes before the start come first; done = all in memory
    output             fence,
    input              fence_ok,
    input              wr_idle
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
                 S_ASM = 3'd4, S_WR = 3'd5, S_NEXT = 3'd6, S_DRAIN = 3'd7;
reg [2:0] st = S_IDLE;
assign busy  = st != S_IDLE;
assign status = {8'hB1, 7'd0, busy};
assign fence = st == S_FENCE;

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

// the blit
reg        c_copy, c_up, c_inv;
reg [23:0] drow, srow;      // this row's first byte
reg [11:0] rows;            // rows left, this one included
reg [3:0]  dlo;             // drow mod 16
reg [4:0]  dhi;             // end of the row in its last line, 1..16
reg [10:0] jleft;           // destination lines left in this row
reg        first;           // the current destination line is the row's first
reg [8:0]  iss;             // source lines still to request
reg [11:0] ret;             // source words still to come
reg [10:0] wptr;            // row buffer word written next
reg [11:0] base;            // buffer byte of the current line's byte 0 (mod 4096)
reg        par;             // base is odd: every word straddles two buffer words
reg [3:0]  acnt;            // assembly step 0..8

wire [14:0] dend = drow[3:0] + r_w;
wire [14:0] send = srow[3:0] + r_w;
wire [10:0] nd   = (dend + 15'd15) >> 4;
wire [8:0]  ns   = (send + 15'd15) >> 4;   // copy: at most 256

// row buffer: even and odd bytes; reads at (e+1)/2 and e/2 for buffer byte e
reg  [7:0]  bev [0:2047];
reg  [7:0]  bod [0:2047];
reg  [7:0]  ev_q, od_q;
wire [11:0] e     = base + {7'd0, acnt[2:0], 1'b0};
wire [10:0] od_ra = e[11:1];
wire [10:0] ev_ra = e[11:1] + {10'd0, par};
always @(posedge clk) begin
    if (rd_valid) begin
        bev[wptr] <= rd_dat[15:8];
        bod[wptr] <= rd_dat[7:0];
    end
    ev_q <= bev[ev_ra];
    od_q <= bod[od_ra];
end
wire [15:0] aword = (par ? {od_q, ev_q} : {ev_q, od_q}) ^ {16{c_inv}};

// byte p of the line is written if inside the row: from dlo in the first
// line, below dhi in the last (dqm layout: byte p at bit p ^ 1)
wire [15:0] be_w;
genvar p;
generate for (p = 0; p < 16; p = p + 1) begin : g_be
    assign be_w[p ^ 1] = (!first || p >= dlo) && (jleft != 11'd1 || p < dhi);
end endgenerate

always @(posedge clk) begin
    if (!reset_n) begin
        st     <= S_IDLE;
        rd_req <= 1'b0;
        wr_req <= 1'b0;
    end else case (st)
        S_IDLE: if (wstb && a_r == 4'hA) begin
            c_copy <= d_r[0];
            c_up   <= d_r[1];
            c_inv  <= d_r[2] & d_r[0];
            drow   <= r_dst;
            srow   <= r_src;
            rows   <= r_h;
            // fill: the line is the pattern, word 0 = bytes 0 and 1 of it
            if (!d_r[0]) wr_dat <= {4{r_pat[15:0], r_pat[31:16]}};
            if (r_h != 12'd0 && r_w != 14'd0) st <= S_FENCE;
        end
        S_FENCE: if (fence_ok) st <= S_ROW;
        S_ROW: begin
            dlo    <= drow[3:0];
            dhi    <= {dend[3:0] == 4'd0, dend[3:0]};
            jleft  <= nd;
            first  <= 1'b1;
            iss    <= ns;
            ret    <= {ns, 3'b000};
            wptr   <= 11'd0;
            base   <= {8'd0, srow[3:0]} - {8'd0, drow[3:0]};
            par    <= srow[0] ^ drow[0];
            rd_adr <= srow[23:4];
            wr_adr <= drow[23:4];
            acnt   <= 4'd0;
            st     <= c_copy ? S_RD : S_WR;
        end
        S_RD: begin
            if (rd_ack) begin
                rd_req <= 1'b0;
                rd_adr <= rd_adr + 20'd1;
            end else if (!rd_req && iss != 9'd0) begin
                rd_req <= 1'b1;
                iss    <= iss - 9'd1;
            end
            if (rd_valid) begin
                wptr <= wptr + 11'd1;
                ret  <= ret - 12'd1;
            end
            if (ret == 12'd0) st <= S_ASM;
        end
        S_ASM: begin
            acnt <= acnt + 4'd1;
            if (acnt != 4'd0) wr_dat <= {aword, wr_dat[127:16]};
            if (acnt == 4'd8) st <= S_WR;
        end
        S_WR: begin
            if (!wr_req) begin
                wr_req <= 1'b1;
                wr_be  <= be_w;
            end else if (wr_ack) begin
                wr_req <= 1'b0;
                wr_adr <= wr_adr + 20'd1;
                first  <= 1'b0;
                jleft  <= jleft - 11'd1;
                base   <= base + 12'd16;
                acnt   <= 4'd0;
                st     <= jleft == 11'd1 ? S_NEXT : c_copy ? S_ASM : S_WR;
            end
        end
        S_NEXT: begin
            rows <= rows - 12'd1;
            drow <= c_up ? drow - {8'd0, r_dstr} : drow + {8'd0, r_dstr};
            srow <= c_up ? srow - {8'd0, r_sstr} : srow + {8'd0, r_sstr};
            st   <= rows == 12'd1 ? S_DRAIN : S_ROW;
        end
        S_DRAIN: if (wr_idle) st <= S_IDLE;
    endcase
end

endmodule
