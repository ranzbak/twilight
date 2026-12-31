// natty_paula: channels 0-3 of Natty are Paula's voices with a second set of
// registers (doc/natty.md).  This stands on Paula's register inputs; Paula and
// Agnus themselves are not changed.
//
//   sel   which set a voice was written through last: $DFF4nx (1) or
//         $DFF0A0-0DF.  It counts when DMACON starts the voice: then either
//         Natty plays it, and Paula does not see that bit, or Paula does,
//         and Natty lets go of it.
//   INTREQ bits 7-10 are Paula's.  Natty's requests go in as a write to INTREQ
//         in a cycle in which the register bus holds nothing for Paula: from
//         $0E0 up (bit planes, sprites, colours, idle) there is none of hers.
//   once  Agnus keeps the DMA bit of a voice that has played once; DMACONR
//         shows it as 0 until the bit is written again.
`default_nettype none
module natty_paula (
  input  wire         clk,         // clk_28
  input  wire         clk7_en,
  input  wire         reset,
  // the register bus, and what Paula gets
  input  wire [8:1]   ra,
  input  wire [15:0]  d,
  output wire [8:1]   p_ra,
  output wire [15:0]  p_d,
  output wire [3:0]   gone,        // DMACONR: these bits read 0
  output reg          inten = 1'b0,
  // Natty, on clk_114
  input  wire         clk_114,
  input  wire [3:0]   c_new,       // a write through $DFF4nx
  output reg  [3:0]   c_set,
  output reg  [3:0]   c_clr,
  input  wire [3:0]   c_req,
  input  wire [3:0]   c_end
);
  reg  [3:0]  sel = 4'd0, old = 4'd0, on = 4'd0, ended = 4'd0;
  reg         dmaen = 1'b0;
  wire        w_dma  = {ra, 1'b0} == 9'h096;
  wire        w_ena  = {ra, 1'b0} == 9'h09A;
  // $0A0-$0DF, a program's writes.  Not AUDxDAT: that is what the Agnus writes while the voice plays; a program that
  // writes it plays by hand, without a start, and Paula gets that write whatever sel says
  wire        w_aud  = ra[8:7] == 2'b01 && ra[6] != ra[5] && ra[3:1] != 3'd5;
  wire [3:0]  voice  = {ra[6:4] == 3'd5, ra[6:4] == 3'd4, ra[6:4] == 3'd3, ra[6:4] == 3'd2};

  // ---- requests and ends come over from clk_114, and are taken back when they have got there
  reg  [3:0]  rq = 4'd0, en = 4'd0;            // clk_114
  reg  [3:0]  rq28 = 4'd0, rq_ok = 4'd0, en_ok = 4'd0;
  wire        free = ra[8] || &ra[7:5];
  wire        put  = free && |rq28;

  assign p_ra   = put ? 8'h4E : ra;            // $09C
  assign p_d    = put ? {5'b10000, rq28, 7'd0} : w_dma && d[15] ? {d[15:4], d[3:0] & ~sel} : d;
  assign gone   = ended;

  always @(posedge clk) begin
    en_ok <= en;
    on    <= on & ~en_ok;
    ended <= ended | en_ok;
    if (clk7_en) begin
      old   <= w_aud ? voice : 4'd0;
      rq_ok <= put ? rq28 : 4'd0;
      rq28  <= put ? 4'd0 : rq;
      if (w_dma) begin
        if (d[9]) dmaen <= d[15];
        on    <= d[15] ? (on & ~en_ok & ~d[3:0]) | (d[3:0] & sel) : on & ~d[3:0];
        ended <= (ended | en_ok) & ~d[3:0];
      end
      if (w_ena && d[14]) inten <= d[15];
    end
    if (reset) begin on <= 4'd0; ended <= 4'd0; old <= 4'd0; dmaen <= 1'b0; inten <= 1'b0; rq28 <= 4'd0; end
  end

  reg  [3:0]  was = 4'd0, old_q = 4'd0;
  wire [3:0]  play = on & {4{dmaen}};
  always @(posedge clk_114) begin
    old_q <= old;                              // (once: a write to $DFF4nx may follow closely)
    sel   <= (sel & ~(old & ~old_q)) | c_new;
    rq    <= (rq & ~rq_ok) | c_req;
    en    <= (en & ~en_ok) | c_end;
    was   <= play;
    c_set <= play & ~was;
    c_clr <= was & ~play;
    if (reset) begin sel <= 4'd0; rq <= 4'd0; en <= 4'd0; end
  end
endmodule
`default_nettype wire
