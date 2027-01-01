// this is the sprite parallel to serial converter
// clk is 7.09379 MHz (low resolution pixel clock)
// the sprdata assign circuitry is constructed differently from the hardware
// as described  in the amiga hardware reference manual
// this is to make sure that the horizontal start position of a sprite
// aligns with the bitplane/playfield start position


module denise_sprites_shifter #(parameter CHIPSET_LUTRAM = 0)   // 1: data registers and shown words in LUT RAM (denise_word)
(
  input   clk,          // 28MHz clock
  input clk7_en,
  input   reset,            // reset
  input  aen,          // address enable
  input  [1:0] address,         // register address input
  input  [8:0] hpos,        // horizontal beam counter
  input [15:0] fmode,
  input shift,
  input [48-1:0] chip48,
  input   [15:0] data_in,     // bus data in
  input  [1:0] part,          // for denise_word: which part of the 64 bits written last is on part_dat
  input  [15:0] part_dat,
  output  [1:0] sprdata,      // serialized sprite data out
  output  reg attach        // sprite is attached
);

// register names and adresses
parameter POS  = 2'b00;
parameter CTL  = 2'b01;
parameter DATA = 2'b10;
parameter DATB = 2'b11;

// local signals
reg    [63:0] datla;    // data register A
reg    [63:0] datlb;    // data register B
reg    [63:0] shadowa;   // the word being shifted out, A
reg    [63:0] shadowb;   // the word being shifted out, B
reg     [6:0] cnt = 7'd64; // pixels shifted out of it (64: empty)
reg    [8:0] hstart;    // horizontal start value
reg    armed;        // sprite "armed" signal
reg    load;        // load shift register signal
reg     [7:0] dly;     // the last four clocks of output

//--------------------------------------------------------------------------------------

// switch data according to fmode
reg  [64-1:0] spr_fmode_dat;

always @ (*) begin
  case(fmode[3:2])
    2'b00   : spr_fmode_dat = {data_in, 48'h000000000000};
    2'b11   : spr_fmode_dat = {data_in, chip48[47:0]};
    default : spr_fmode_dat = {data_in, chip48[47:32], 32'h00000000};
  endcase
end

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

// data register A
always @(posedge clk)
  if (clk7_en) begin
    if (aen && address==DATA)
      datla[63:0] <= spr_fmode_dat;
  end

// data register B
always @(posedge clk)
  if (clk7_en) begin
    if (aen && address==DATB)
      datlb[63:0] <= spr_fmode_dat;
  end

//--------------------------------------------------------------------------------------

// sprite shift register: the loaded words stay put and a count picks the
// pixel (a shift register needs a load multiplexer for each of its bits).
// They are taken one lores pixel before they are shown: a word that is written
// in that pixel is too late for this sprite (Hybris; vAmigaTS manual6, G04 L3)
always @(posedge clk)
  if (clk7_en && load) // load new data
  begin
    shadowa[63:0] <= datla[63:0];
    shadowb[63:0] <= datlb[63:0];
    cnt <= 7'd0;
  end
  else if (shift && !cnt[6])
    cnt <= cnt + 7'd1;

// CHIPSET_LUTRAM = 1: in place of datla, datlb, shadowa and shadowb, which nothing reads then (synthesis drops them)
wire   outa, outb;
generate if (CHIPSET_LUTRAM != 0) begin : g_ram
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
end else begin : g_noram
  assign outa = 1'b0, outb = 1'b0;
end endgenerate

// serialized output data, one lores pixel later: the sprite before this one may still be shifting
always @(posedge clk)
  dly <= {dly[5:0], cnt[6] ? 2'b00 : CHIPSET_LUTRAM != 0 ? {outb, outa} : {shadowb[~cnt[5:0]], shadowa[~cnt[5:0]]}};
assign sprdata[1:0] = dly[7:6];

//--------------------------------------------------------------------------------------

endmodule

