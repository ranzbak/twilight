// natty: 16 sound channels, register compatible with Apollo's Arne (doc/natty.md).
// The channels one after another, 16 clocks each; a pass is 256 clocks = 8
// colour clocks.  Clock: clk_114.
//
// One block RAM, 32 words a channel; the engine has one port, the CPU's writes
// and the memory's answers the other:
//   0 PTR  1 LEN  2 VOL,CTRL  3 PER,-   as the program wrote them
//   4 CUR  the next sample's address    5 REM  pairs left, this one included
//   6 state (st)                        7 HOLD the sample that sounds, L and R
//   8-15 two lines of 16 bytes, by address bit 4
//   16 which reading each line holds: line 0 in 17-16, line 1 in 1-0
// A line is there when that number is the one the state asked for last; so an
// answer to a stopped channel or an older block is never taken for a new one.
//
// The clocks of a channel (ad = address on the engine's port, its word is in q
// one clock later):
//   0 STATE  1 CUR  2 TAG  3 VOL,CTRL, and what to do is decided
//   4 CUR or PTR  5 REM or LEN  6 CUR written  7 REM written, a reading asked for
//   8 the sample  9 PER  10 HOLD written  11 STATE written  12 HOLD
//   13-15 multiplied and added
// What is done, at most one a pass (a sample lasts at least four passes):
//   latch  PTR and LEN taken: at the start, and when the last sample of a block sounds
//   step   the next sample is due and there
//   late   it is due and not there: everything after it moves on by a pass
//   fetch  a line is missing (also beside late).  A channel's second line waits while any
//          channel lacks its first: 16 blocks may begin together, and a sample is short
//   fini   the last sample of a block that plays once is over
`default_nettype none
module natty (
  input  wire         clk,
  input  wire         reset_n,
  // registers: a = address bits 10-1 in $DFF000; a long only in the channels' window.
  // we while busy is low; busy rises with it.  q follows a.
  input  wire         we,
  input  wire         lng,
  input  wire [10:1]  a,
  input  wire [31:0]  d,
  output wire         busy,
  output wire [15:0]  q,
  // the Copper's words (rtl/eaga/eaga_tap.v): x_tgl changes with each, x_hit: [1] a channel's register, [0] $290-$29F, at x_a; x_hi: a long's high word.
  // They stand until the next one, 64 clocks at least.  PTR and LEN are written with their low word, both halves
  input  wire         x_tgl,
  input  wire [1:0]   x_hit,
  input  wire [7:1]   x_a,
  input  wire [15:0]  x_d,
  input  wire [15:0]  x_hi,
  // channels 0-3, which DMACON and Paula's INTREQ serve (natty_paula)
  input  wire [3:0]   c_set,
  input  wire [3:0]   c_clr,
  output wire [3:0]   c_new,      // one clock: written to
  output wire [3:0]   c_req,      // one clock: a block has started, or a channel has ended
  output wire [3:0]   c_end,      // one clock: a channel that plays once has ended
  // channels 4-15.  Level 4, vector 20; for a core that takes the vector
  input  wire         inten,      // Paula's master enable
  output reg          irq,
  // memory: one line of 16 bytes; rd_req and rd_addr stay until f_last
  output reg          rd_req,
  output reg  [31:4]  rd_addr,
  output reg          hurry,      // a sample is due soon and its line is not here: do not wait for the CPU's cache (natty_mem)
  input  wire         f_we,       // eight times, the last with f_last
  input  wire [2:0]   f_idx,
  input  wire [15:0]  f_d,
  input  wire         f_last,
  // sound, new once a pass
  output reg signed [19:0] left,
  output reg signed [19:0] right
);
  localparam [4:0] W_PTR = 5'd0, W_LEN = 5'd1, W_VOL = 5'd2, W_PER = 5'd3, W_CUR = 5'd4, W_REM = 5'd5,
                   W_ST = 5'd6, W_HOLD = 5'd7, W_TAG = 5'd16;

  reg  [3:0]  t;                   // the clock, the channel, the time in passes
  reg  [3:0]  ch;
  reg  [16:3] now;
  wire        pass_end = &{ch, t};

  // ---- DMA and interrupt registers
  reg  [15:0] dma, run;            // run: started and not stopped since
  reg  [15:4] ena, req;
  wire        w_ch  = we && a[10:8] == 3'b100;
  reg         x_seen = 1'b0, x_due = 1'b0;        // the Copper's word: in at most 36 clocks, whatever the CPU does
  wire        x_new = x_tgl != x_seen;
  wire        x_reg = x_due && x_hit[0] && !we;   // (the CPU's strobe is one clock)
  wire        x_ch;
  wire [2:0]  g_a   = x_reg ? x_a[3:1] : a[3:1];
  wire [15:0] g_d   = x_reg ? x_d : d[15:0];
  wire        g_we  = x_reg || (we && a[10:4] == 7'h29);
  wire        w_dma = g_we && g_a == 3'd3;        // $296
  wire        w_ena = g_we && g_a == 3'd5;        // $29A
  wire        w_req = g_we && g_a == 3'd6;        // $29C
  wire [15:0] set   = {{12{w_dma &&  g_d[15]}} & g_d[11:0], c_set};
  wire [15:0] clr   = {{12{w_dma && !g_d[15]}} & g_d[11:0], c_clr};
  reg         ev_req, ev_end;
  wire [15:0] me    = 16'd1 << ch;
  reg         start;
  assign q     = {4'd0, !a[4] ? dma[15:4] : a[1] ? req : ena};       // $202, $21C, $21E
  assign c_new = ({4{w_ch && a[7:6] == 2'b00}} & (4'd1 << a[5:4])) | ({4{x_ch && x_a[7:6] == 2'b00}} & (4'd1 << x_a[5:4]));
  assign c_req = {4{ev_req}} & me[3:0];
  assign c_end = {4{ev_end}} & me[3:0];
  always @(posedge clk) begin
    x_seen <= x_tgl;
    x_due  <= reset_n && (x_new ? x_hit[0] || (x_hit[1] && (x_a[3] || x_a[1])) : x_due && !x_reg && !x_ch);
    dma <= (dma | set) & ~clr & ~({16{ev_end}} & me);
    run <= (run | ({16{start && t == 4'd3}} & me)) & ~clr & ~({16{ev_end}} & me);
    if (w_ena) ena <= g_d[15] ? ena | g_d[11:0] : ena & ~g_d[11:0];
    req <= (w_req ? (g_d[15] ? req | g_d[11:0] : req & ~g_d[11:0]) : req) | ({12{ev_req}} & me[15:4]);
    irq <= inten && |(req & ena);
    if (!reset_n) begin dma <= 16'd0; run <= 16'd0; ena <= 12'd0; req <= 12'd0; irq <= 1'b0; end
  end

  // ---- the CPU's side of the RAM.  A write to a channel waits while the engine
  // is at it, and while a start of that channel has not been taken (a pass at
  // most): the start takes PTR and LEN as they were.  Starts of other channels do
  // not count, or a Copper list full of them would keep the CPU waiting for ever.
  // The Copper cannot wait: its word only keeps clear of the engine and of the memory's words, and goes before the CPU's.
  reg         pend, tag_we, r_line;
  reg  [3:0]  p_ch, r_ch;
  reg  [1:0]  p_wd, p_be, r_seq;
  reg         p_wait;              // (in a write's first clock too: p_ch is new then)
  reg  [31:0] p_d;
  assign busy = we || pend;
  wire        x_at  = x_due && x_hit[1] && !f_we && !tag_we;
  assign      x_ch  = x_at && x_a[7:4] != ch;
  wire        p_go  = pend && !p_wait && !f_we && !tag_we && p_ch != ch && !x_at;
  wire [8:0]  aa    = x_at ? {x_a[7:4], 3'd0, x_a[3:2]} : p_go ? {p_ch, 3'd0, p_wd} : tag_we ? {r_ch, W_TAG} : {r_ch, 2'b01, r_line, f_idx[2:1]};
  wire [31:0] da    = x_at ? {x_a[3] ? x_d : x_hi, x_d} : p_go ? p_d : tag_we ? {2{14'd0, r_seq}} : {2{f_d}};
  wire [1:0]  wa    = x_at ? {2{x_ch}} & {!(x_a[3] && x_a[1]), x_a[1]} : p_go ? p_be : tag_we ? {!r_line, r_line} : {f_we && !f_idx[0], f_we && f_idx[0]};
  always @(posedge clk) begin
    if (w_ch) begin
      p_ch <= a[7:4]; p_wd <= a[3:2]; p_be <= {lng || !a[1], lng || a[1]};
      p_d  <= lng ? d : {2{d[15:0]}};
    end
    pend <= w_ch || (pend && !p_go);
    p_wait <= w_ch || (dma[p_ch] && !run[p_ch]);
    if (!reset_n) pend <= 1'b0;
  end

  // ---- the RAM
  reg  [4:0]  wd;                  // the engine's word
  reg         wb;
  wire [8:0]  ab = {ch, wd};
  reg  [31:0] db;
  wire [31:0] qb;
  natty_ram ram_h (.clk(clk), .a_we(wa[1]), .a_a(aa), .a_d(da[31:16]), .b_we(wb), .b_a(ab), .b_d(db[31:16]), .b_q(qb[31:16]));
  natty_ram ram_l (.clk(clk), .a_we(wa[0]), .a_a(aa), .a_d(da[15:0]),  .b_we(wb), .b_a(ab), .b_d(db[15:0]),  .b_q(qb[15:0]));

  // ---- the state of the channel at hand
  reg  [16:0] next;                // when its next sample is due, in colour clocks
  reg         odd, new_blk, fin, have, first;      // second of a pair; a block to take; the last sample sounds; HOLD is valid; no sample of the block yet
  reg         c16, once, stereo;                   // CTRL when the block was taken
  reg  [1:0]  ask, seq0, seq1;                     // each line: asked for; the number of the reading
  reg  [15:0] vol;
  reg  [4:0]  lo;                  // CUR's low bits
  reg         due, last, over;
  reg         latch, step, late, fetch, fini, other, starved, hungry;
  wire [31:0] st = {1'b0, seq1, seq0, ask, stereo, once, c16, first, have, fin, new_blk, odd, next};

  wire [16:0] age   = {now, 3'd0} - next;
  wire [1:0]  full  = ask & {qb[1:0] == seq1, qb[17:16] == seq0};
  wire        going = run[ch] && !new_blk && !fin;
  wire        here  = lo[4] ? full[1] : full[0];
  wire        askc  = lo[4] ? ask[1] : ask[0];
  // hurry: a pass (256 clocks) before a sample is due whose line is missing; one more when another channel's line is being read, up to eight with
  // many such channels, as they are read one after another.  Not for a channel's first sample ever: that one can wait, as long as natty_mem lets it
  reg  [4:0]  lack, lacks;         // such channels in this pass, in the last
  reg         soon;
  wire        gap   = going && !here && have;
  wire        close = gap && (!age[16] || (&age[16:6] && {1'b0, ~age[5:3]} <= {3'd0, rd_req && r_ch != ch} + {1'b0, lacks[4:2]} + {2'd0, lacks[4:3]}));

  // CUR + a sample or a line, REM - 1; PTR and LEN pass
  reg  [31:0] s;
  wire [31:0] k = t == 4'd6 ? {32{step && odd}} : {27'd0, fetch && other, 1'b0, step && stereo, step && c16 && !stereo, step && !c16 && !stereo};

  reg  [31:0] smp;
  wire [15:0] half = lo[1] ? qb[15:0] : qb[31:16];
  wire [16:0] per  = {1'b0, qb[31:21] == 11'd0 ? 16'd32 : qb[31:16]};

  always @* begin
    case (t)
      4'd0:    wd = W_ST;
      4'd1:    wd = W_CUR;
      4'd2:    wd = W_TAG;
      4'd3:    wd = W_VOL;
      4'd4:    wd = latch ? W_PTR : W_CUR;
      4'd5:    wd = latch ? W_LEN : W_REM;
      4'd6:    wd = W_CUR;
      4'd7:    wd = W_REM;
      4'd8:    wd = {2'b01, lo[4:2]};
      4'd9:    wd = W_PER;
      4'd11:   wd = W_ST;
      default: wd = W_HOLD;
    endcase
    wb = ((t == 4'd6 || t == 4'd7) && (latch || step)) || (t == 4'd10 && step) || t == 4'd11;
    db = !t[3] ? s : t[0] ? st : smp;
    start = dma[ch] && !run[ch];
  end

  always @(posedge clk) begin
    {now, ch, t} <= {now, ch, t} + 22'd1;
    ev_req <= 1'b0; ev_end <= 1'b0;
    tag_we <= f_we && f_last;
    if (f_we && f_last) rd_req <= 1'b0;
    case (t)
      4'd1: begin {seq1, seq0} <= qb[30:27]; ask <= qb[26:25]; {stereo, once, c16, first, have, fin, new_blk, odd, next} <= qb[24:0]; end
      4'd2: begin lo <= qb[4:0]; due <= !age[16]; end
      4'd3: begin
        latch <= start || (run[ch] && new_blk);
        step  <= going && due && here;
        late  <= going && due && !here;
        fini  <= run[ch] && fin && due;
        fetch <= going && !(due && here) && !rd_req && (!askc || (ask != 2'b11 && !hungry));
        starved <= (starved && ch != 4'd0) || (going && !here);
        if (ch == 4'd15) hungry <= starved || (going && !here);
        lack <= (ch == 4'd0 ? 5'd0 : lack) + {4'd0, gap};
        soon <= (soon && ch != 4'd0) || close;
        if (ch == 4'd15) lacks <= lack + {4'd0, gap};
        if (close) hurry <= 1'b1; else if (ch == 4'd15 && !soon) hurry <= 1'b0;
        other <= askc;
        if (start) begin have <= 1'b0; fin <= 1'b0; next <= {now, 3'd0}; end
      end
      4'd4: begin
        vol <= qb[31:16];
        if (latch) {stereo, once, c16} <= qb[2:0];
        over <= &lo[3:2] && (stereo || (lo[1] && (c16 || lo[0])));
      end
      4'd5: begin
        s <= qb + k;
        if (latch) s[1:0] <= {qb[1] && !stereo && !c16, 1'b0};
      end
      4'd6: begin
        s <= qb + k; last <= qb[31:1] == 31'd0;
        if (fetch) begin
          rd_req <= 1'b1; rd_addr <= s[31:4]; r_ch <= ch; r_line <= s[4];
          r_seq <= (s[4] ? seq1 : seq0) + 2'd1;
          if (s[4]) begin ask[1] <= 1'b1; seq1 <= seq1 + 2'd1; end
          else      begin ask[0] <= 1'b1; seq0 <= seq0 + 2'd1; end
        end
      end
      4'd9: smp <= stereo ? qb : c16 ? {2{half}} : {2{lo[0] ? half[7:0] : half[15:8], 8'd0}};
      4'd10: begin
        next <= next + (step ? per : {13'd0, late || (latch && !have), 3'd0});   // (a start: due in the next pass)
        if (step) begin
          odd <= !odd; have <= 1'b1; first <= 1'b0; ev_req <= first && run[ch];
          if (odd && last) begin fin <= once; new_blk <= !once; end
          if (over) ask[lo[4]] <= 1'b0;
        end
        if (latch) begin new_blk <= 1'b0; odd <= 1'b0; first <= 1'b1; ask <= 2'b00; end
        if (fini && run[ch]) begin ev_req <= 1'b1; ev_end <= 1'b1; end
      end
      default: ;
    endcase
    if (!reset_n) begin rd_req <= 1'b0; tag_we <= 1'b0; ev_req <= 1'b0; ev_end <= 1'b0; {now, ch, t} <= 22'd0; hungry <= 1'b0; hurry <= 1'b0; end
  end

  // ---- volume and sum: 16 products of 16 x 8 bits
  reg  signed [15:0] xl, xr;
  reg  signed [24:0] ml, mr;
  reg  signed [27:0] al, ar;
  always @(posedge clk) begin
    xl <= qb[31:16]; xr <= qb[15:0];
    if (!(have && run[ch])) begin xl <= 16'd0; xr <= 16'd0; end
    ml <= xl * $signed({1'b0, vol[15:8]});
    mr <= xr * $signed({1'b0, vol[7:0]});
    if (t == 4'd15) begin al <= al + {{3{ml[24]}}, ml}; ar <= ar + {{3{mr[24]}}, mr}; end
    if (t == 4'd0 && ch == 4'd0) begin
      left <= al[27:8]; right <= ar[27:8]; al <= 28'd0; ar <= 28'd0;
    end
    if (!reset_n) begin left <= 20'd0; right <= 20'd0; al <= 28'd0; ar <= 28'd0; end
  end
endmodule

// natty_ram: half of the RAM, 512 x 16, two ports, one clock; a read gives the old word on a write, also when the other
// port writes it (the engine can read a line's number in the clock in which it is replaced).  A module of its own:
// inside natty Vivado 2023.2 refused one of the two halves (Synth 8-2914); here both become block RAM, READ_FIRST.
module natty_ram (
  input  wire        clk,
  input  wire        a_we, b_we,
  input  wire [8:0]  a_a, b_a,
  input  wire [15:0] a_d, b_d,
  output reg  [15:0] b_q
);
  (* ram_style = "block" *) reg [15:0] mem [0:511];
  integer i;
  initial for (i = 0; i < 512; i = i + 1) mem[i] = 16'd0;
  always @(posedge clk) begin if (a_we) mem[a_a] <= a_d; end
  always @(posedge clk) begin if (b_we) mem[b_a] <= b_d; b_q <= mem[b_a]; end
endmodule
`default_nettype wire
