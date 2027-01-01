////////////////////////////////////////////////////////////////////////////////
//                                                                            //
// Copyright 2006, 2007 Dennis van Weeren                                     //
//                                                                            //
// This file is part of Minimig                                               //
//                                                                            //
// Minimig is free software; you can redistribute it and/or modify            //
// it under the terms of the GNU General Public License as published by       //
// the Free Software Foundation; either version 3 of the License, or          //
// (at your option) any later version.                                        //
//                                                                            //
// Minimig is distributed in the hope that it will be useful,                 //
// but WITHOUT ANY WARRANTY; without even the implied warranty of             //
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the              //
// GNU General Public License for more details.                               //
//                                                                            //
// You should have received a copy of the GNU General Public License          //
// along with this program.  If not, see <http://www.gnu.org/licenses/>.      //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////
//                                                                            //
// This is the bitplane parallel to serial converter & scroller               //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////


module denise_bitplane_shifter #(parameter CHIPSET_LUTRAM = 0)   // 1: BPLxDAT and the word being shown in LUT RAM (denise_word)
(
  input  wire           clk,      // 35ns pixel clock
  input  wire           clk7_en,  // 7MHz clock enable
  input  wire           c1,       // clock phase signals
  input  wire           c3,       // clock phase signals
  input  wire           load,     // load shift register signal
  input  wire           hires,    // high resolution select
  input  wire           shres,    // super high resolution select (takes priority over hires)
  input  wire [  2-1:0] fmode,    // AGA fetch mode
  input  wire           aga,      // AGA enabled
  input  wire [ 64-1:0] data_in,  // parallel load data input
  input  wire [  7-1:0] cnt,      // pixels shifted out since the load (64: empty)
  input  wire [  8-1:0] scroll,   // scrolling value
  input  wire           wr,       // for denise_word: BPLxDAT is written, with clk7_en
  input  wire [  2-1:0] part,     // ... which part of the word written last is on part_dat
  input  wire [ 16-1:0] part_dat,
  output wire           out       // shift register output
);


// local signals
reg  [ 6-1:0] fmode_mask;         // fetchmode mask
reg  [64-1:0] shadow;             // the word being shifted out
reg  [64-1:0] scroller;           // scroller shifter
reg           shift;              // shifter enable
reg  [ 6-1:0] select;             // shifter pixel select
wire          scroller_out;       // scroller output
reg  [ 8-1:0] sh_scroller;        // superhires scroller
reg  [ 3-1:0] sh_select;          // superhires scroller pixel select


// fetchmode mask
always @ (*) begin
  case(fmode[1:0])
    2'b00 : fmode_mask = 6'b00_1111;
    2'b01,
    2'b10 : fmode_mask = 6'b01_1111;
    2'b11 : fmode_mask = 6'b11_1111;
  endcase
end


// main shifter and scroller control
always @ (*) begin
  if (shres) begin
    // super hires mode
    shift = 1'b1; // shifter always enabled
    select[5:0] = scroll[5:0] & fmode_mask;
  end else if (hires) begin
    // hires mode
    shift = ~c1 ^ c3; // shifter enabled every other clock cycle
    select[5:0] = scroll[6:1] & fmode_mask;
  end else begin
    // lowres mode
    shift = ~c1 & ~c3; // shifter enabled once every 4 clock cycles
    select[5:0] = scroll[7:2] & fmode_mask;
  end
end


// CHIPSET_LUTRAM = 1: in place of shadow here and of BPLxDAT in denise_bitplanes, which nothing reads then (synthesis drops them)
wire word_out;
generate if (CHIPSET_LUTRAM != 0) begin : g_ram
  denise_word word
  (
    .clk(clk),
    .clk7_en(clk7_en),
    .wr(wr),
    .load(load && !c1 && !c3),
    .part(part),
    .data_in(part_dat),
    .cnt(cnt[5:0]),
    .out(word_out)
  );
end else begin : g_noram
  assign word_out = 1'b0;
end endgenerate


// main shifter: the loaded word stays put and cnt (denise_bitplanes, one for
// all planes) picks the pixel; a shift register needs a load multiplexer for
// each of its bits
wire shifter_out = !cnt[6] && (CHIPSET_LUTRAM != 0 ? word_out : shadow[~cnt[5:0]]);
always @ (posedge clk) begin
  if (load && !c1 && !c3) shadow <= data_in;
end


// main scroller
always @ (posedge clk) begin
  if (shift) begin
    // shift scroller data
    scroller[63:0] <= {scroller[62:0],shifter_out};
  end
end


// main scroller output
assign scroller_out = scroller[select];


// superhires scroller control
always @ (*) begin
  if (shres) begin
    sh_select = aga ? 3'b110 : 3'b011;
  end else if (hires) begin
    sh_select = {aga, scroll[0], 1'b1};
  end else begin
    sh_select = {aga, scroll[1:0]};
  end
end


// superhires scroller
always @ (posedge clk) begin
  sh_scroller[7:0] <= {sh_scroller[6:0], scroller_out};
end


// superhires scroller output
assign out = sh_scroller[sh_select];


endmodule


// A data register of 64 bits and the copy of it that is being shown: BPLxDAT, SPRxDATA
// or SPRxDATB.  load makes what was written last the one shown.  Both are in one small
// RAM and change places instead of being copied; a new word goes where none is shown.
// It is written in the four clocks after the clk7_en that had wr, 16 bits at a time
// (denise_word_bus), so it is complete at the next clk7_en, the first that can load it.
// wr and load only come with clk7_en, and clk7_en is at least four clocks apart.
module denise_word
(
  input  wire           clk,
  input  wire           clk7_en,
  input  wire           wr,       // a word is written
  input  wire           load,     // show the word written last (without one of this clock)
  input  wire [  2-1:0] part,     // denise_word_bus
  input  wire [ 16-1:0] data_in,
  input  wire [  6-1:0] cnt,      // pixel of the word shown, 0: bit 63
  output wire           out
);

(* ram_style = "distributed" *) reg [16-1:0] mem [0:7];
reg  last = 1'b0;                 // the half with the word written last
reg  show = 1'b0;                 // the half with the word shown
reg  we   = 1'b0;
wire show_next = load ? last : show;

always @ (posedge clk) begin
  if (clk7_en) begin
    we <= wr;
    if (wr) last <= !show_next;
  end
  show <= show_next;
  if (we) mem[{last, part}] <= data_in;
end

wire [16-1:0] q = mem[{show, cnt[5:4]}];
assign out = q[~cnt[3:0]];

endmodule


// The word on the bus at clk7_en, for the denise_words: bits 63-48 in the clock after it, and so on
module denise_word_bus
(
  input  wire           clk,
  input  wire           clk7_en,
  input  wire [ 64-1:0] data_in,
  output reg  [  2-1:0] part,
  output reg  [ 16-1:0] data_out
);

reg  [ 64-1:0] data;

always @ (posedge clk) begin
  part <= clk7_en ? 2'd0 : part + 2'd1;
  if (clk7_en) data <= data_in;
end

always @ (*)
  case (part)
    2'd0 : data_out = data[63:48];
    2'd1 : data_out = data[47:32];
    2'd2 : data_out = data[31:16];
    2'd3 : data_out = data[15:0];
  endcase

endmodule
