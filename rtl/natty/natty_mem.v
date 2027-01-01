// natty_mem: one line of 16 bytes for Natty (natty.v rd_*, f_*) from where its
// Amiga address lies.  Clock: clk_114.
//
//   Chip RAM, slow RAM   the SDRAM's sound port (sdram_ctrl aud*), shared with
//                        CD audio.  A reading there is a burst of eight words
//                        that says nothing of whose it is, so the port changes
//                        hands only at the end of a burst, or 32 clocks after
//                        its owner has stopped asking (CD audio switched off:
//                        what it asked last may still be answered).  With both
//                        waiting they take turns.  PIC = 1: EAGA's picture in
//                        chip RAM too (S08).  After each of its bursts the sound
//                        goes first, and before each: one line of it is the most
//                        that a sound waits longer.
//   Fast RAM in SDRAM    sdram_ctrl's rtg* port, free since the graphics card is
//                        in the DDR3: Zorro II RAM and the SDRAM Zorro III board
//   DDR3 = 1             the DDR3 fast RAM boards and the card, by EAGA's second
//                        reader (eaga_fetch aux_*)
//   nothing there        zeros
//
// The choice of the way stands in one place, "where it is" below.  The rtg port
// (slot 2 of the controller) must never open a bank that the chipset uses:
// bank 0, so Chip RAM always goes through the sound port (slot 1).  With 8 MB of
// Chip RAM (chip8m) it uses bank 1 as well: then all of the first 16 MB goes there.
//
// SDRAM addresses as TG68K.vhd makes them (ramaddr).  The sound port reaches
// the first 8 MB, which hold Chip RAM, slow RAM and Kickstart, and with chip8m 8 more.  DDR3 addresses
// as eaga_pixel and honig_mem make them.
`default_nettype none
module natty_mem #(
  parameter DDR3 = 0,
  parameter integer SIZE_LOG2 = 24,         // the DDR3 fast RAM boards, as eaga_pixel
  parameter integer EXTRA     = 0,
  parameter COH  = 0,                       // 1: ask the CPU's data cache before every reading of Fast RAM (snd_*)
  parameter PIC  = 0                        // 1: pic_* is connected
) (
  input  wire         clk,
  input  wire         reset_n,
  input  wire         chip8m,               // $200000-$7FFFFF is Chip RAM; changes only under reset
  // natty
  input  wire         rd_req,
  input  wire [31:4]  rd_addr,
  output wire         f_we,
  output reg  [2:0]   f_idx,
  output wire [15:0]  f_d,
  output wire         f_last,
  // CD audio, as it stood on the port itself
  input  wire         cd_req,
  input  wire [22:0]  cd_addr,
  output wire         cd_fill,
  // EAGA's picture in chip RAM (eaga_fetch c_*): the words are aud_d
  input  wire         pic_req,
  input  wire [23:4]  pic_addr,
  output wire         pic_fill,
  // sdram_ctrl aud*
  output wire         aud_req,
  output wire [23:0]  aud_addr,
  input  wire         aud_fill,
  input  wire [15:0]  aud_d,
  // sdram_ctrl rtg*, and the SDRAM Zorro III board
  output wire         sd_req,
  output wire [25:0]  sd_addr,
  input  wire         sd_fill,
  input  wire [15:0]  sd_d,
  input  wire [7:0]   sd_base,
  input  wire         sd_ena,
  // eaga_fetch aux_*, and the boards in the DDR3
  output wire         x_req,
  output wire [27:4]  x_addr,
  input  wire         x_accept,
  input  wire         x_valid,
  input  wire [127:0] x_data,
  input  wire [31:0]  z3_base,
  input  wire [3:0]   z3_ena,
  input  wire         card_ena,
  // the CPU's data cache (COH = 1): a level with the address of 64 bytes until snd_ok, which stays until the level has gone.  Then what
  // the CPU has stored there is out of the cache
  input  wire         hurry,                // natty
  output reg          snd_req,
  output reg  [31:6]  snd_ln,
  input  wire         snd_ok,
  // and it is in memory after a clock with wr_took and then one with wr_sent: 0 sdram_ctrl's, 1 ddr3_fastram's
  input  wire [1:0]   wr_took,
  input  wire [1:0]   wr_sent,
  output reg          wr_push               // a store that waits there for more of its line shall go now: else one that is repeated without a pause never goes
);
  // ---- where it is; known one clock after the request
  localparam [1:0] NONE = 2'd0, CHIP = 2'd1, SDR = 2'd2, DDR = 2'd3;
  wire [3:0]  hit;
  wire [3:0]  hi [0:3];                     // DDR3 address bits 27:24 in each board
  genvar g;
  generate for (g = 0; g < 4; g = g + 1) begin : g_board
    if (DDR3 != 0 && g <= EXTRA) begin : g_on
      localparam LK = SIZE_LOG2 - g;
      localparam [5:0] OFF = (6'd1 << (SIZE_LOG2 - 23)) - (6'd1 << (LK - 23));   // the boards before it, in 16 MB
      localparam [4:0] LOW = (5'd1 << (LK - 24)) - 5'd1;
      assign hit[g] = z3_ena[g] && ((rd_addr[31:24] ^ z3_base[8 * g +: 8]) & ~{3'd0, LOW}) == 8'd0;
      assign hi[g]  = OFF[3:0] | (rd_addr[27:24] & LOW[3:0]);
    end else begin : g_off
      assign hit[g] = 1'b0;
      assign hi[g]  = 4'd0;
    end
  end endgenerate
  wire        card = DDR3 != 0 && card_ena && rd_addr[31:30] == 2'b01 && rd_addr[26:24] == 3'b000;
  wire        low  = rd_addr[31:24] == 8'd0;
  wire        sz3  = sd_ena && rd_addr[31:24] == sd_base;
  wire        bank = rd_addr[23] ^ (rd_addr[22] | rd_addr[21]);
  reg         go = 1'b0;                    // rises a clock after rd_req, falls with it
  reg  [1:0]  at = NONE;
  reg  [3:0]  top;
  always @(posedge clk) begin
    go  <= rd_req && !f_last;
    at  <= hit != 4'd0 || card ? DDR : low && (!bank || chip8m) ? CHIP : low || sz3 ? SDR : NONE;
    top <= hit[0] ? hi[0] : hit[1] ? hi[1] : hit[2] ? hi[2] : hit[3] ? hi[3] : 4'hF;
  end

  // ---- the question (COH = 1).  A reading of Fast RAM waits for its answer, and for the stores that were on their way then.  The core
  // may be busy for long: when a sample is due soon (hurry), or after 4095 clocks (a channel's first line, for which there is no hurry),
  // Natty reads without an answer, perhaps old data.  The question stays until it is answered, only then comes the next
  reg         mineq = 1'b0;                 // this reading has asked
  reg  [1:0]  out   = 2'd0;                 // 0: the cache has answered, 1: wr_took has been
  reg         free  = 1'b0;                 // it may read
  reg  [11:0] held  = 12'd0;                // clocks that this reading has waited
  wire        may   = COH == 0 || free;
  initial     begin snd_req = 1'b0; wr_push = 1'b0; end
  always @(posedge clk) if (COH != 0) begin
    if (snd_ok) snd_req <= 1'b0;
    else if (go && at[1] && !mineq && !free && !snd_req) begin snd_req <= 1'b1; snd_ln <= rd_addr[31:6]; mineq <= 1'b1; end
    if (snd_ok && snd_req && mineq) out[0] <= 1'b1;
    if (out[0] && wr_took[at[0]]) out[1] <= 1'b1;
    wr_push <= out[0] && !free;
    held <= go && at[1] && !free ? held + 12'd1 : 12'd0;
    if (hurry || (&held) || (out[1] && wr_sent[at[0]])) free <= go && at[1];
    if (!go || f_last) begin mineq <= 1'b0; out <= 2'd0; free <= 1'b0; end
  end

  // ---- the sound port
  reg         mine = 1'b0;                  // Natty has it, or had it before the picture; 0: CD audio
  reg         pic_r = 1'b0;
  wire        pic  = PIC != 0 && pic_r;     // the picture has it
  reg  [2:0]  n    = 3'd0;                  // words of this burst
  reg  [4:0]  idle = 5'd0;
  wire        chip = go && at == CHIP;
  wire        ask  = pic ? pic_req : mine ? chip : cd_req;
  wire        want = mine ? cd_req : chip;
  wire        pic_hi = pic_addr[23] ^ (pic_addr[22] | pic_addr[21]);      // as bank
  assign aud_req  = ask;
  assign aud_addr = pic ? {pic_hi && chip8m, pic_addr[22:4], 4'd0} : mine ? {bank && chip8m, rd_addr[22:4], 4'd0} : {1'b0, cd_addr};
  assign cd_fill  = aud_fill && !mine && !pic;
  assign pic_fill = aud_fill && pic;
  always @(posedge clk) begin
    if (aud_fill) n <= n + 3'd1;
    else if (&idle) n <= 3'd0;              // (nothing under way: right again, whatever has been)
    idle <= ask || aud_fill ? 5'd0 : idle + {4'd0, !(&idle)};
    if (aud_fill ? n == 3'd7 : &idle && !ask) begin
      if (want) mine <= !mine;
      if (PIC != 0) pic_r <= pic ? !(cd_req || chip) : !want && pic_req;
    end
  end

  // ---- the rtg port
  assign sd_req  = go && at == SDR && may;
  assign sd_addr = {1'b0, !low, bank, rd_addr[22:4], 4'd0} & {26{sd_req}};

  // ---- the DDR3: a line at once.  Its data change on the falling edge, so nothing stands before this register
  reg         asked = 1'b0, got = 1'b0;
  reg  [127:0] line;
  assign x_req  = DDR3 != 0 && go && at == DDR && may && !asked;
  assign x_addr = {top, rd_addr[23:4]};
  always @(posedge clk) begin
    if (x_valid) line <= x_data;
    asked <= go && (asked || (x_req && x_accept));
    got   <= go && !f_last && (got || (asked && x_valid));
  end

  // ---- the answer
  assign f_we   = go && (at == NONE || (at == CHIP && aud_fill && mine && !pic) || (at == SDR && sd_fill) || (at == DDR && got));
  assign f_d    = at == CHIP ? aud_d : at == SDR ? sd_d : at == DDR && DDR3 != 0 ? line[{f_idx, 4'd0} +: 16] : 16'd0;
  assign f_last = f_we && f_idx == 3'd7;
  always @(posedge clk) begin
    if (f_we) f_idx <= f_idx + 3'd1;
    if (!reset_n) f_idx <= 3'd0;
  end
endmodule
`default_nettype wire
