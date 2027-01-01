// EAGA: the memory side of the scan-out, on the DDR3 island's stream port
// (vid_*, ddr3_sched p1; plan/complete/eaga.md, S02).
//
// Each row is read in whole 16-byte lines, and each line takes four words in
// the FIFO (eaga_unpack), so the FIFO's room is counted in lines: used = asked
// for and not yet read out.  Word 0 of a row's first line carries, beside the
// data, where in the line the row starts; word 3 of its last line the mark
// that ends the row.  The reader needs no count of its own.
//
// A line comes at most every fourth clock (the DDR3's burst), so one register
// holds it while it goes into the FIFO.  vdata changes on the falling edge:
// nothing may stand between it and that register.
//
// The tags say of each read under way whose it is, in the order asked.  The
// controller has at most 12 under way (4 queued, 8 issued), so 16 are enough.
// epoch: what was under way at a frame start is dropped.
//
// aux: a second reader (Natty, the audio unit): one line a request, answered
// by aux_valid with the data on vdata, whether a picture is on or not.  Hold
// aux_req and aux_addr until aux_accept; it goes before the picture.
//
// CHIP = 1, and chip at 1: the picture is in chip RAM (S08) and comes from the
// SDRAM's sound port by natty_mem, which goes behind everybody else.  A line is a
// burst of eight 16-bit words, one a clock, after a request (c_req, held with its
// address until the last word); two of them go into the FIFO as one.  The next line
// is asked for after the last word, so one is under way at most.  What is still
// under way at a frame start comes while reset_n is low (20 clocks) and is dropped.
`default_nettype none
module eaga_fetch #(
  parameter CHIP = 0
) (
  input  wire         clk,
  input  wire         reset_n,     // low: frame start
  input  wire         stream,      // the rows follow each other: one endless row
  input  wire         fmt32,
  input  wire         show,        // 0: no rows will come
  input  wire         card,        // the picture is in the RTG card, the DDR3's last 16 MB, and stays there
  // rows
  input  wire [27:0]  ln_addr,
  input  wire [12:0]  ln_bytes,
  input  wire         ln_valid,
  output wire         ln_next,
  // ddr3_top vid_*
  output wire         vreq,
  output wire [31:0]  vaddr,
  input  wire         vaccept,
  input  wire         vvalid,
  input  wire [127:0] vdata,
  input  wire         mem_rst,     // 1: the DDR3 controller is in reset and answers nothing it was asked before
  // the second reader
  input  wire         aux_req,
  input  wire [27:4]  aux_addr,
  output wire         aux_accept,
  output wire         aux_valid,
  // chip RAM; chip changes only while reset_n is low
  input  wire         chip,
  output wire         c_req,
  output wire [23:4]  c_addr,      // as the Amiga sees it
  input  wire         c_fill,
  input  wire [15:0]  c_d,
  // FIFO
  output reg          we = 1'b0,
  output wire [8:0]   waddr,
  output wire [35:0]  wd,          // {mark, word}
  output reg  [6:0]   wline = 7'd0,// lines complete in the FIFO, modulo 128
  input  wire         line_free,   // the reader has left a line
  output reg          low = 1'b0   // in a picture, a quarter or more empty: the blitter and Honig hold off
);
  // ---- requests
  reg  [27:4] blk;
  reg  [8:0]  n;                   // minus the lines still to ask for, less one
  reg  [3:0]  first;               // the row's first byte in its first line
  reg         loaded = 1'b0;
  reg  [6:0]  used = 7'd0;
  reg         room = 1'b0;
  reg         epoch = 1'b0;

  // lines of the row: (first + bytes + 15) / 16, written so that it is one adder.
  // In 32 bit the address is one on (eaga_pixel), the row's last byte is not.
  wire [3:0]  off  = {ln_addr[3:1], ln_addr[0] && !fmt32};
  wire [12:0] tot  = ln_bytes + {8'd0, off != 4'd0, off - 4'd1};
  wire        last = &n[8:1] && !stream;
  wire        want = loaded && room;
  wire        in_chip = CHIP != 0 && chip;
  reg  [2:0]  cn;                  // words of the chip RAM's line
  wire        take = in_chip ? c_fill && cn == 3'd7 : want && !aux_req && vaccept;

  assign ln_next    = !loaded && reset_n;
  assign vreq       = (want && !in_chip) || aux_req;
  assign c_req      = want && in_chip;
  assign c_addr     = blk[23:4];
  assign vaddr      = {4'd0, aux_req ? aux_addr : {blk[27:24] | {4{card}}, blk[23:4]}, 4'b0000};
  assign aux_accept = aux_req && vaccept;

  always @(posedge clk) begin
    if (!reset_n)     loaded <= 1'b0;
    else if (!loaded) loaded <= ln_valid;
    else if (take)    loaded <= !last;
    if (!loaded) first <= ln_addr[3:0];
    if (!loaded || take) begin
      blk <= (loaded ? blk : ln_addr[27:4]) + {23'd0, loaded};
      n   <= (loaded ? n : ~tot[12:4]) + {8'd0, loaded};
    end
    used <= reset_n ? used + {{6{line_free && !take}}, line_free != take} : 7'd0;
    room <= used[6:3] != 4'hF;     // two clocks late: 120 + 3 stays under 128
    low  <= reset_n && show && !in_chip && used[6:5] != 2'b11;   // under 96 of 124
  end

  reg rst_d = 1'b1;
  always @(posedge clk) begin
    rst_d <= reset_n;
    if (rst_d && !reset_n) epoch <= !epoch;
  end

  // ---- tags
  reg  [6:0] tmem [0:15];          // {aux, epoch, last line of its row, first}
  reg  [3:0] twp = 4'd0, trp = 4'd0;
  wire [6:0] tag = tmem[trp];
  always @(posedge clk) begin
    if (vreq && vaccept) begin
      tmem[twp] <= {aux_req, epoch, last, first};
      twp       <= twp + 4'd1;
    end
    if (vvalid) trp <= trp + 4'd1;
    if (mem_rst) begin
      twp <= 4'd0;
      trp <= 4'd0;
    end
  end
  assign aux_valid = vvalid && tag[6];

  // ---- into the FIFO
  reg  [127:0] hold;
  reg  [4:0]   mark;
  reg  [1:0]   wi = 2'd0;
  wire [31:0]  hw = hold[{wi, 5'b00000} +: 32];
  always @(posedge clk) begin
    if (vvalid) hold <= vdata;
    if (in_chip ? cn == 3'd0 : vvalid) mark <= in_chip ? {last, first} : tag[4:0];
    if (!reset_n)                                        we <= 1'b0;
    else if (in_chip)                                    we <= c_fill && cn[0];
    else if (vvalid && !tag[6] && tag[5] == epoch) we <= 1'b1;
    else if (wi == 2'd3)                                 we <= 1'b0;
    if (!reset_n) begin
      wi    <= 2'd0;
      wline <= 7'd0;
    end else if (we) begin
      wi <= wi + 2'd1;
      if (wi == 2'd3) wline <= wline + 7'd1;
    end
  end
  reg  [31:0]  cw;                 // the chip RAM's last two words
  always @(posedge clk) if (CHIP != 0) begin
    if (c_fill) cw <= {cw[15:0], c_d};
    cn <= reset_n ? cn + {2'd0, c_fill} : 3'd0;
  end
  assign waddr = {wline, wi};
  assign wd    = {mark[3:1], wi[1] ? mark[4] : mark[0], in_chip ? cw : {hw[15:0], hw[31:16]}};

`ifdef SOC_SIM
  always @(posedge clk) if (vvalid && we && wi != 2'd3 && !in_chip) $display("ERROR: eaga_fetch: a line before the last one was stored at %0t", $time);
  always @(posedge clk) if (c_fill && reset_n && in_chip && !loaded) $display("ERROR: eaga_fetch: a word from chip RAM that no row asked for at %0t", $time);
`endif
endmodule
`default_nettype wire
