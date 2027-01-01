// EAGA: the one pixel path for the RTG driver's screen and for programs written
// for Apollo's SAGA (plan/complete/eaga.md, S02): rows, fetch, FIFO, colour.
//
//   base      any Amiga address; taken at the frame start (the last clock with
//             reset_n low), with the DDR3 board it lies in (TG68K.vhd z3_ddr3_decode;
//             in_board, in_card say where, at once).  in_drv 1: it is a place in the card,
//             whatever bits 31:24 are.  One board a
//             picture: what runs on past a board's end shows the DDR3 behind it,
//             past the card's end the card's start (as rtl/rtg did).
//             CHIP = 1: in chip RAM too (in_card says so, S08).  What runs on past its
//             end shows what the SDRAM has there.
//             Elsewhere: nothing is read and black is 1.
//   fmt       Apollo's: 1 8 bit, 2 R5G6B5, 3 1R5G5B5, 4 R8G8B8, 5 A8R8G8B8, 6 YUV;
//             others black
//   dense     a pixel every clock.  With 32 bit that is as much as the DDR3 gives at
//             its best; beside the CPU, Honig and the blitter the FIFO runs dry
//             (sim/honig/mem, legs sxga32 and wxga32), so it is black
//   width     the row's length in units of unit + 1 bytes: pixels and their size,
//             or (driver) 16-bit words.  0: one endless row
//   step_own  1: step is the whole way from row to row (the driver's stride);
//             0: the bytes to skip after a row, signed (Apollo's modulo)
//   split     (driver) from this row on the picture is at sbase in the card; $FFF off
//   twice     each row is shown two times
//   reset_n   low for at least five clocks, once a picture; 20 after or before a picture in chip RAM
//   adv       once a pixel; the next pixel's colour is in rgb two clocks later
//   line_end  once after each shown row, 20 clocks or more before the next
//   aux_*     a second reader on the same port, for Natty (eaga_fetch)
//   c_*       chip RAM, by natty_mem (eaga_fetch)
`default_nettype none
module eaga_pixel #(
  parameter SIZE_LOG2 = 27,        // as honig_mem: z3ram3_size_log2, ddr3_extra_boards
  parameter EXTRA     = 3,
  parameter CHIP      = 0          // 1: pictures in chip RAM
) (
  input  wire         clk,
  input  wire         reset_n,
  // where the OS put the boards, and the RTG card
  input  wire [31:0]  z3_base,
  input  wire [3:0]   z3_ena,
  input  wire         card_ena,
  // the picture
  input  wire [31:0]  base,
  input  wire         in_drv,
  output wire         in_board,
  output wire         in_card,
  input  wire [2:0]   fmt,
  input  wire         dense,
  input  wire [11:0]  width,
  input  wire [1:0]   unit,
  input  wire         step_own,
  input  wire [15:0]  step,
  input  wire [11:0]  split,
  input  wire [23:0]  sbase,
  input  wire         twice,
  // ddr3_top vid_*
  output wire         vreq,
  output wire [31:0]  vaddr,
  input  wire         vaccept,
  input  wire         vvalid,
  input  wire [127:0] vdata,
  input  wire         mem_rst,
  output wire         low,
  input  wire         aux_req,
  input  wire [27:4]  aux_addr,
  output wire         aux_accept,
  output wire         aux_valid,
  input  wire         chip8m,      // $200000-$7FFFFF is chip RAM
  input  wire [23:21] prog_hi,     // of the program's address, whose picture base may not be yet: for in_card
  output wire         c_req,
  output wire [23:4]  c_addr,
  input  wire         c_fill,
  input  wire [15:0]  c_d,
  // display
  input  wire         adv,
  input  wire         line_end,
  output wire [23:0]  rgb,
  output reg          black = 1'b1
);
  // ---- Amiga address to DDR3 address, bits 27:24
  wire [3:0]  hit;
  wire [3:0]  hi [0:3];
  genvar g;
  generate for (g = 0; g < 4; g = g + 1) begin : g_board
    if (g <= EXTRA) begin : g_on
      localparam LK = SIZE_LOG2 - g;
      localparam [5:0] OFF = (6'd1 << (SIZE_LOG2 - 23)) - (6'd1 << (LK - 23));   // the boards before it, in 16 MB
      localparam [4:0] LOW = (5'd1 << (LK - 24)) - 5'd1;
      assign hit[g] = z3_ena[g] && ((base[31:24] ^ z3_base[8 * g +: 8]) & ~{3'd0, LOW}) == 8'd0;
      assign hi[g]  = OFF[3:0] | (base[27:24] & LOW[3:0]);
    end else begin : g_off
      assign hit[g] = 1'b0;
      assign hi[g]  = 4'd0;
    end
  end endgenerate
  assign      in_board = hit != 4'd0;
  wire        in_chip  = CHIP != 0 && {base[31:24], prog_hi[23]} == 9'd0 && (chip8m || prog_hi[22:21] == 2'd0);
  assign      in_card  = (!in_board && card_ena && base[31:30] == 2'b01 && base[26:24] == 3'b000) || in_chip;

  // In 32 bit the picture is taken one byte on, at its red: then a pixel is
  // three bytes in every true colour format.
  wire        f32 = fmt == 3'd5;
  reg         f32_r, show = 1'b0, card, chip;
  reg  [3:0]  top;
  reg  [23:0] low24;
  wire        board = in_board && !in_drv;
  always @(posedge clk) begin
    f32_r <= f32;
    if (!reset_n) begin
      top  <= hit[0] ? hi[0] : hit[1] ? hi[1] : hit[2] ? hi[2] : hi[3];     // (the card: eaga_fetch)
      low24 <= {base[23:1], base[0] | f32_r};
      card <= !board;
      chip <= in_chip && !in_drv;
      show <= (in_board || in_card || in_drv) && fmt != 3'd0 && fmt != 3'd7 && !(f32 && dense);
    end
    black <= !show;
  end

  reg         stream;
  always @(posedge clk) stream <= width == 12'd0;

  wire [27:0] ln_addr;
  wire [12:0] ln_bytes;
  wire        ln_valid, ln_next, we, line_free;
  wire [8:0]  waddr;
  wire [35:0] wd;
  wire [6:0]  wline;
  eaga_rows rows (
    .clk(clk), .reset_n(reset_n), .show(show),
    .base({top, low24}), .sbase({sbase[23:1], sbase[0] | f32_r}), .split(split),
    .width(width), .unit(unit), .step_own(step_own), .step_in(step), .twice(twice),
    .ln_addr(ln_addr), .ln_bytes(ln_bytes), .ln_valid(ln_valid), .ln_next(ln_next)
  );
  eaga_fetch #(.CHIP(CHIP)) fetch (
    .clk(clk), .reset_n(reset_n), .stream(stream), .fmt32(f32_r), .show(show), .card(card),
    .ln_addr(ln_addr), .ln_bytes(ln_bytes), .ln_valid(ln_valid), .ln_next(ln_next),
    .vreq(vreq), .vaddr(vaddr), .vaccept(vaccept), .vvalid(vvalid), .vdata(vdata), .mem_rst(mem_rst),
    .aux_req(aux_req), .aux_addr(aux_addr), .aux_accept(aux_accept), .aux_valid(aux_valid),
    .chip(chip), .c_req(c_req), .c_addr(c_addr), .c_fill(c_fill), .c_d(c_d),
    .we(we), .waddr(waddr), .wd(wd), .wline(wline), .line_free(line_free), .low(low)
  );
  eaga_unpack unpack (
    .clk(clk), .reset_n(reset_n), .stream(stream), .fmt(fmt),
    .we(we), .waddr(waddr), .wd(wd), .wline(wline), .line_free(line_free),
    .adv(adv), .line_end(line_end), .rgb(rgb)
  );
endmodule
`default_nettype wire
