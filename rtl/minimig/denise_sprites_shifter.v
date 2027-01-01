// this is the sprite parallel to serial converter
// clk is 7.09379 MHz (low resolution pixel clock)
// the sprdata assign circuitry is constructed differently from the hardware
// as described  in the amiga hardware reference manual
// this is to make sure that the horizontal start position of a sprite
// aligns with the bitplane/playfield start position


module denise_sprites_shifter
(
  input   clk,          // 28MHz clock
  input clk7_en,
  input   reset,            // reset
  input  aen,          // address enable
  input  [1:0] address,         // register address input
  input  [8:0] hpos,        // horizontal beam counter
  input [15:0] fmode,
  input shift,
  input   [15:0] data_in,     // bus data in
  input  [1:0] part,          // which part of the 64 bits written last is on part_dat
  input  [15:0] part_dat,     // (denise_word)
  output  [1:0] sprdata,      // serialized sprite data out
  output  reg attach        // sprite is attached
);

// register names and adresses
parameter POS  = 2'b00;
parameter CTL  = 2'b01;
parameter DATA = 2'b10;
parameter DATB = 2'b11;

// local signals
reg     [6:0] cnt = 7'd64; // pixels shifted out of it (64: empty)
reg    [8:0] hstart;    // horizontal start value
reg    armed;        // sprite "armed" signal
reg    load;        // load shift register signal
reg     [7:0] dly;     // the last four clocks of output

//--------------------------------------------------------------------------------------

// generate armed signal
always @(posedge clk)
  if (clk7_en) begin
    if (reset) // reset disables sprite
      armed <= 0;
    else if (aen && address==CTL) // writing CTL register disables sprite
      armed <= 0;
    else if (aen && address==DATA) // writing data register A arms sprite
      armed <= 1;
  end

//--------------------------------------------------------------------------------------

// generate load signal
always @(posedge clk)
  if (clk7_en) begin
    load <= armed && (hpos[7:0] == hstart[7:0]) && (fmode[15] || (hpos[8] == hstart[8])) ? 1'b1 : 1'b0;
  end

//--------------------------------------------------------------------------------------

// POS register
always @(posedge clk)
  if (clk7_en) begin
    if (aen && address==POS)
      hstart[8:1] <= data_in[7:0];
  end

// CTL register
always @(posedge clk)
  if (clk7_en) begin
    if (aen && address==CTL)
      {attach,hstart[0]} <= {data_in[7],data_in[0]};
  end

// data registers A and B, and the words being shifted out
wire   outa, outb;

denise_word worda
(
  .clk(clk),
  .clk7_en(clk7_en),
  .wr(aen && address==DATA),
  .load(clk7_en && load),
  .part(part),
  .data_in(part_dat),
  .cnt(cnt[5:0]),
  .out(outa)
);

denise_word wordb
(
  .clk(clk),
  .clk7_en(clk7_en),
  .wr(aen && address==DATB),
  .load(clk7_en && load),
  .part(part),
  .data_in(part_dat),
  .cnt(cnt[5:0]),
  .out(outb)
);

//--------------------------------------------------------------------------------------

// sprite shift register: the loaded words stay put and a count picks the
// pixel (a shift register needs a load multiplexer for each of its bits).
// They are taken one lores pixel before they are shown: a word that is written
// in that pixel is too late for this sprite (Hybris; vAmigaTS manual6, G04 L3)
always @(posedge clk)
  if (clk7_en && load) // load new data
    cnt <= 7'd0;
  else if (shift && !cnt[6])
    cnt <= cnt + 7'd1;

// serialized output data, one lores pixel later: the sprite before this one may still be shifting
always @(posedge clk)
  dly <= {dly[5:0], cnt[6] ? 2'b00 : {outb, outa}};
assign sprdata[1:0] = dly[7:6];

//--------------------------------------------------------------------------------------

endmodule

