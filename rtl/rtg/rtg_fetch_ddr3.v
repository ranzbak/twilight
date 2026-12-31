// RTG scan-out memory side on the DDR3 island's stream port (vid_*, ddr3_sched p1)
// (findings/rtg-review/rtg-ddr3.md).  The DDR3 counterpart of rtg_fetch_sdram:
// the same line interface in (rtg_linegen), the same FIFO interface out
// (rtg_fifo).
//
// The video memory is the 16 MB window at DDR3 {BASE, 24'h0}; a line address
// from rtg_linegen is used modulo 16 MB (the driver writes the SDRAM-era
// address $1000000 + offset, bit 24 is dropped).
//
// Up to eight 16-byte reads are in flight (four cover only ~0.86 of a word a
// clock at the idle latency; the 32-bit 720p line needs one).  Each carries, in a tag FIFO, the
// words of its block that belong to the line (first .. last), so the request
// side runs ahead of the delivery across line ends.  Responses (128 bits, one
// clock) go to an 8-line response FIFO and out one word per clock.  A request
// is made only while the FIFO will have room for everything in flight.
// Responses of requests made before a frame reset are dropped (epoch bit).
module rtg_fetch_ddr3 #(
  parameter [3:0] BASE = 4'hF    // DDR3 address bits 27:24 of the window
) (
  input             clk,
  input             reset_n,     // low in the vertical blank
  input             enable,
  // lines
  input      [25:1] ln_addr,
  input      [11:0] ln_words,
  output            ln_next,
  // ddr3_top vid_* (clk_ddr = clk, phase-locked)
  output            vreq,
  output     [31:0] vaddr,
  input             vaccept,
  input             vvalid,
  input     [127:0] vdata,
  // FIFO
  output            we,
  output     [15:0] wd,
  input      [10:0] level,       // words in the FIFO (negative: underrun)
  output reg        low = 1'b0,  // under half full in a frame: the blitter holds off
  input             mem_rst     // 1: the DDR3 controller is in reset and answers nothing it was asked before
);
  // ---- request side
  reg [23:4] blk;
  reg [9:0]  nblk;               // blocks of this line still to request
  reg [2:0]  kf, kl;             // first word of the next block; last word of the line
  reg        unb, loaded;
  reg [3:0]  cnt = 4'd0;         // requests not yet delivered, at most 8
  reg        room;
  reg        epoch = 1'b0;

  wire [12:0] tot  = {10'd0, ln_addr[3:1]} + {1'b0, ln_words};
  wire        last = !unb && nblk == 10'd1;
  wire        take = vreq && vaccept;
  wire        ld   = !loaded || (take && last);

  assign ln_next = reset_n && ld;
  assign vreq    = reset_n && enable && loaded && room && !cnt[3];
  assign vaddr   = {4'd0, BASE, blk, 4'b0000};

  // registered, so one clock stale: 1000 + 2 x 8 stays under 1024
  // At one word a clock (720p 32 bit) the FIFO only refills in the line blank,
  // and the blitter's write batches cost the reads their turnarounds.
  always @(posedge clk) low <= reset_n && enable && (level[10] || level < 11'd512);

  always @(posedge clk) room <= ({1'b0, level} + {4'd0, cnt, 3'b000}) < 12'd1000 || level[10];

  always @(posedge clk)
    if (!reset_n) begin
      loaded <= 1'b0;
    end else begin
      if (take) begin
        blk  <= blk + 20'd1;
        nblk <= nblk - 10'd1;
        kf   <= 3'd0;
      end
      if (ld) begin
        loaded <= 1'b1;
        blk    <= ln_addr[23:4];
        kf     <= ln_addr[3:1];
        unb    <= ln_words == 12'd0;
        nblk   <= tot[12:3] + {9'd0, tot[2:0] != 3'd0};
        kl     <= tot[2:0] - 3'd1;
      end
    end

  // a new epoch at every frame reset: what is in flight then is dropped
  reg rst_d = 1'b1;
  always @(posedge clk) begin
    rst_d <= reset_n;
    if (rst_d && !reset_n) epoch <= !epoch;
  end

  // ---- tag and response FIFOs (8 deep; responses return in request order)
  reg [6:0]   tmem [0:7];        // {epoch, first, last}
  reg [127:0] rmem [0:7];
  reg [2:0]   twp = 3'd0, rwp = 3'd0, rp = 3'd0;
  always @(posedge clk) begin
    if (take) begin
      tmem[twp] <= {epoch, kf, last ? kl : 3'd7};
      twp       <= twp + 3'd1;
    end
    if (vvalid) begin
      rmem[rwp] <= vdata;
      rwp       <= rwp + 3'd1;
    end
    if (mem_rst) begin
      twp <= 3'd0;
      rwp <= 3'd0;
    end
  end

  // ---- delivery: the block's words first .. last, one a clock
  wire [6:0]   tag  = tmem[rp];
  wire [127:0] line = rmem[rp];
  wire         have = rwp != rp;
  reg          busy = 1'b0;
  reg  [2:0]   idx;
  wire         cur  = tag[6] == epoch && reset_n;
  wire         pop  = have && (busy ? idx == tag[2:0] : (!cur || tag[5:3] == tag[2:0]));

  always @(posedge clk) begin
    if (pop) begin
      rp   <= rp + 3'd1;
      busy <= 1'b0;
    end else if (have && !busy) begin
      busy <= 1'b1;
      idx  <= tag[5:3] + 3'd1;
    end else if (busy)
      idx  <= idx + 3'd1;
    cnt <= cnt + {3'd0, take} - {3'd0, pop};
    if (mem_rst) begin
      rp   <= 3'd0;
      busy <= 1'b0;
      cnt  <= 4'd0;
    end
  end

  wire [2:0] widx = busy ? idx : tag[5:3];
  assign we = have && cur;
  assign wd = line[{widx, 4'b0000} +: 16];
endmodule
