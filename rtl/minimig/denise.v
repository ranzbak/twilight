////////////////////////////////////////////////////////////////////////////////
//                                                                            //
// Copyright 2006, 2007 Dennis van Weeren                                     //
// Copyright 2008, Jakub Bednarski                                            //
// Copyright 2011-2015, Rok Krajnc                                            //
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
// This is Denise                                                             //
// This module  is a complete implementation of the Amiga OCS Denise chip     //
// It supports all OCS modes including HAM, EHB and interlaced video          //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////


module denise #(parameter CHIPSET_LUTRAM = 0) (   // 1: the data registers of bitplanes and sprites in LUT RAM
  input  wire           clk,            // 28MHz clock
  input  wire           clk7_en,        // 7MHz clock enable
  input  wire           c1 ,            // 35ns clock enable signals (for synchronization with clk)
  input  wire           c3,
  input  wire           cck,            // colour clock enable
  input  wire           reset,          // reset
  input  wire           strhor,         // horizontal strobe
  input  wire [  9-1:1] reg_address_in, // register adress inputs
  input  wire [ 16-1:0] data_in,        // bus data in
  input  wire [ 48-1:0] chip48,         // big chipram read
  output wire [ 16-1:0] data_out,       // bus data out
  input  wire           pl_we,          // EAGA: a colour of 24 bits for the table, whatever bank, LOCT and RDRAM say (eaga_tap.v)
  input  wire [ 32-1:0] pl,             // its number, red, green, blue
  input  wire           blank,          // blanking input
  output wire [  8-1:0] red,            // red componenent video out
  output wire [  8-1:0] green,          // green component video out
  output wire [  8-1:0] blue,           // blue component video out
  input  wire           a1k,            // control EHB chipset feature
  input  wire           ecs,            // enables ECS chipset features
  input  wire           aga,            // enables AGA features
  output wire           hires,          // hires
  output wire           shres_out       // superhires (ECS/AGA), for the HDMI CRT filter choice
);


// register names and adresses
parameter DIWSTRT  = 9'h08e;
parameter DIWSTOP  = 9'h090;
parameter DIWHIGH  = 9'h1e4;
parameter BPLCON0  = 9'h100;
parameter BPLCON2  = 9'h104;
parameter BPLCON3  = 9'h106;
parameter BPLCON4  = 9'h10c;
parameter DENISEID = 9'h07c;
parameter BPL1DAT  = 9'h110;
parameter COLORBASE = 9'h180;


// local signals
reg    [8:0] hpos;        // horizontal beamcounter
reg    [3:0] l_bpu;      // latched bitplane enable

reg    [8:0] hdiwstrt;      // horizontal display window start position
reg    [8:0] hdiwstop;      // horizontal display window stop position

wire  [8:1] bpldata_out;    // bitplane serial data out from shifters
wire  [8:1] bpldata;      // raw bitplane serial video data
wire  [7:0] sprdata;      // sprite serial video data
wire  [7:0] plfdata;      // playfield serial video data
wire  [2:1] nplayfield;    // playfield 1,2 valid data signals
wire  [7:0] nsprite;      // sprite 0-7 valid data signals
wire  sprsel;          // sprite select

wire  [23:0] ham_rgb;      // hold and modify mode RGB video data
reg    [7:0] clut_data;    // colour table colour select in
reg    window;          // window enable signal

wire  [15:0] deniseid_out;   // deniseid data_out
wire  [15:0] col_out;      // collision detection data_out
wire  [15:0] rgb_out;      // RGB data_out (rdram)

reg    display_ena;          // in OCS sprites are visible between first write to BPL1DAT and end of scanline

//--------------------------------------------------------------------------------------

// data out multiplexer
assign data_out = col_out | deniseid_out | rgb_out;

//--------------------------------------------------------------------------------------

// Denise horizontal counter counting range: $01-$E3 CCKs (2-455 lores pixels)
always @(posedge clk)
  if (clk7_en) begin
    if (strhor)
      hpos <= 9'd2;
    else
      hpos <= hpos + 9'd1;
  end

//--------------------------------------------------------------------------------------

// sprite display enable signal - sprites are visible after the first write to the BPL1DAT register in a scanline

// The picture opens one colour clock after that write (close-up photo of vAmigaTS brdcop, G04 L7).
// One that is still on its way when the line ends must not open the next line (AGA hires, FMODE 3, DDFSTOP $D8).
reg [1:0] bpl1_del;
reg blank_d;
always @(posedge clk)
  if (clk7_en)
    bpl1_del <= blank & !blank_d ? 2'b00 : {bpl1_del[0], reg_address_in[8:1]==BPL1DAT[8:1]};

// AMR - the delayed blank signal was causing this to be cleared again after the first write to BPL1DAT had set it.
always @(posedge clk)
  if (clk7_en) begin
    blank_d<=blank;
    if (reset || (blank & !blank_d)) // rising edge of blank
      display_ena <= 0;
    else if (bpl1_del[1])
      display_ena <= 1;
  end

// BPLCON0 register
reg  [16-1:0] bplcon0;    // bplcon0 register
//wire          hires;      // hires (640*200/640*400 interlace) mode
wire [ 4-1:0] bpu;        // bit planes used
wire          ham;        // hold and modify mode
wire          dpf;        // double playfield mode
wire          color;      // color burst output signal
wire          gaud;       // genlock audio enable
wire          uhres;      // ultra-hires enables the UHRES pointers; needs bits in DMACON also
wire          shres;      // super-hires mode
wire          bypass;     // bypass color table; 8-bit wide data appears on r[7:0]
wire          lpen;       // light pen enable
wire          lace;       // interlace enable
wire          ersy;       // external resync
wire          ecsena;     // disables BRDRBLNK,BRDNTRAN,ZDCLKEN,BRDSPRT, and EXTBLKEN bits in BPLCON3

always @ (posedge clk) begin
  if (clk7_en) begin
    if (reset)
      bplcon0 <= #1 16'h0000;
    else if (reg_address_in[8:1] == BPLCON0[8:1])
      bplcon0[15:0] <= #1 data_in[15:0];
  end
end

assign hires    = bplcon0[15];
assign bpu      = {bplcon0[4] & aga, bplcon0[14:12]};
assign ham      = bplcon0[11];
assign dpf      = bplcon0[10];
assign color    = bplcon0[9];
assign gaud     = bplcon0[8];
assign uhres    = bplcon0[7];
assign shres    = bplcon0[6];
assign shres_out = shres & ecs;
assign bypass   = bplcon0[5];
assign lpen     = bplcon0[3];
assign lace     = bplcon0[2];
assign ersy     = bplcon0[1];
assign ecsena   = bplcon0[0];

// bpu is updated when bpl1dat register is written
always @ (posedge clk) begin
  if (clk7_en) begin
    if (reg_address_in[8:1]==BPL1DAT[8:1])
      if (aga)
        l_bpu <= #1 bpu;
      else
        l_bpu <= #1 bpu == 4'd7 ? 4'd6 : bpu; // Denise thinks this is EHB 6-plane mode
  end
end

// BPLCON2 register
reg  [16-1:0] bplcon2;    // bplcon2 register
wire          rdram;      // read the color table instead of writing to it
wire          killehb;    // disable ehb mode

always @(posedge clk) begin
  if (clk7_en) begin
    if (reset)
      bplcon2 <= 16'h0000;
    else if (reg_address_in[8:1]==BPLCON2[8:1])
      bplcon2[15:0] <= data_in[15:0];
  end
end

// BPLCON3 register
reg  [16-1:0] bplcon3;    // bplcon3 register
wire [ 3-1:0] bank;       // color bank select
wire [ 3-1:0] pf2of;      // bitplane color table offset when playfield 2 has priority in dpf mode
wire [ 2-1:0] spres;      // sprite resolution select
wire          brdrblnk;   // border blank enable; disabled when ECSENA is low
wire          brdntran;   // border area is non-transparent; disabled when ECSENA is low
wire          zdclken;    // zd pin ??
wire          brdsprt;    // enable srpites outside the display window; disabled when ECSENA is low
wire          extblken;   // causes blank output to be programmable; disabled when ECSENA is low
wire          loct;       // 12-bit color palette select

// a write to the colours goes into both tables, denise_colortable's and denise_hamgenerator's.  A word of the 32: 0, the high nibbles of red, green and blue, 0, the low ones
wire  [ 8-1:0] clut_ra = {bank, reg_address_in[5:1]};
wire           clut_reg = reg_address_in[8:6] == COLORBASE[8:6];
wire  [ 8-1:0] clut_wa = pl_we ? pl[31:24] : clut_ra;
wire  [32-1:0] clut_wd = pl_we ? {4'd0, pl[23:20], pl[15:12], pl[7:4], 4'd0, pl[19:16], pl[11:8], pl[3:0]} : {2{4'd0, data_in[11:0]}};
wire           clut_we = (clut_reg && !rdram) || pl_we;      // RDRAM locks both tables, but not for pl
wire  [ 4-1:0] clut_be = loct && !pl_we ? 4'b0011 : 4'b1111;

// instantiate colour look up table
wire  [24-1:0] clut_rgb;    // colour table rgb data out
wire           ehb_en;      // ehb enable
wire  [24-1:0] rd_rgb;      // the colour register the CPU reads

assign rdram = bplcon2[8] & aga;
// The HAM table is a second copy of the colours: the CPU reads that one, so the picture stays
// whole while RDRAM is set (vAmigaTS rdram, G04 L6).  A HAM picture misses it
// for the time of the read, and then holds the wrong colour until its next one from the table.
wire           rdreg = clut_reg && rdram;
assign rgb_out = rdreg
                   ? {4'b0000, loct ? {rd_rgb[19:16], rd_rgb[11:8], rd_rgb[3:0]}
                                    : {rd_rgb[23:20], rd_rgb[15:12], rd_rgb[7:4]}}
                   : 16'h0000;
assign killehb = bplcon2[9] & ecs;


always @(posedge clk) begin
  if (clk7_en) begin
    if (reset)
      bplcon3 <= 16'h0c00;
    else if (reg_address_in[8:1] == BPLCON3[8:1])
      bplcon3[15:0] <= data_in[15:0];
  end
end

assign bank     = bplcon3[15:13] & {3{aga}};
assign pf2of    = bplcon3[12:10];
assign loct     = bplcon3[9] & aga;
assign spres    = bplcon3[7:6] & {2{aga}};
assign brdrblnk = bplcon3[5] & ecsena;
assign brdntran = bplcon3[4] & ecsena;
assign zdclken  = bplcon3[2] & ecsena;
assign brdsprt  = bplcon3[1] & ecsena;
assign extblken = bplcon3[0] & ecsena;

// BPLCON4 register
reg  [16-1:0] bplcon4;    // bplcon3 register
reg  [ 8-1:0] bplxor;     // color select xor value
reg  [ 4-1:0] esprm;      // even sprites 4 MSB color table address
reg  [ 4-1:0] osprm;      // odd sprites 4 MSB color table address

always @(posedge clk) begin
  if (clk7_en) begin
    if (reset)
      bplcon4 <= 16'h0011;
    else if (aga && (reg_address_in[8:1] == BPLCON4[8:1]))
      bplcon4[15:0] <= data_in[15:0];
  end
end

// BPLCON4 values are supposedly delayed for 1 lores pixel TODO check this!
always @ (posedge clk) begin
  if (clk7_en) begin
    if (reset) begin
      esprm    <= 4'd1;
      osprm    <= 4'd1;
    end else begin
      esprm    <= bplcon4[7:4];
      osprm    <= bplcon4[3:0];
    end
    // BPLAM (the colour-index XOR) only applies inside the active display.
    // Applied continuously it also recolours the border, which is what put a
    // block of white lines through the "Shade Cluster" part of Andromeda's
    // Nexus 7 (MiSTer b4787057, #182; findings/aga-chipset/mister-fixes.md 1.7).
    // So it is there exactly as long as display_ena, from its first dot on and
    // up to the last one of the window; outside the window colour 0 is shown
    // as it is (photos of vAmigaTS bplam1 to 9, G04 L8).
    bplxor <= display_ena || bpl1_del[1] ? bplcon4[15:8] : 8'd0;
  end
end


// DIWSTART and DIWSTOP registers (vertical and horizontal limits of display window)

// HDIWSTRT
always @(posedge clk)
  if (clk7_en) begin
    if (reg_address_in[8:1]==DIWSTRT[8:1])
      hdiwstrt[7:0] <= data_in[7:0];
  end

always @(posedge clk)
  if (clk7_en) begin
    if (reg_address_in[8:1]==DIWSTRT[8:1] || reg_address_in[8:1]==DIWSTOP[8:1]) // either ends DIWHIGH (G04 L5)
      hdiwstrt[8] <= 1'b0; // diwstop H9 = 0
    else if (reg_address_in[8:1]==DIWHIGH[8:1] && ecs)
      hdiwstrt[8] <= data_in[5];
  end

// HDIWSTOP
always @(posedge clk)
  if (clk7_en) begin
    if (reg_address_in[8:1]==DIWSTOP[8:1])
      hdiwstop[7:0] <= data_in[7:0];
  end

always @(posedge clk)
  if (clk7_en) begin
    if (reg_address_in[8:1]==DIWSTRT[8:1] || reg_address_in[8:1]==DIWSTOP[8:1])
      hdiwstop[8] <= 1'b1; // diwstop H8 = 1
    else if (reg_address_in[8:1]==DIWHIGH[8:1] && ecs)
      hdiwstop[8] <= data_in[13];
  end

assign deniseid_out = reg_address_in[8:1]==DENISEID[8:1] ? aga ? 16'h00f8 : ecs ? 16'hfffc : 16'hffff : 16'h0000;

//--------------------------------------------------------------------------------------

// generate window enable signal
// true when beamcounter satisfies horizontal diwstrt/diwstop limits
// AMR - reverse comparison so that areas where HDIWSTART==HDIWSTOP
// will be correctly blanked in brdrblnk mode.  (display_ena overrides this anyway)
always @(posedge clk)
  if (clk7_en) begin
    if (hpos[8:0]==hdiwstop[8:0])
      window <= 0;
    else if (hpos[8:0]==hdiwstrt[8:0])
      window <= 1;
  end

reg window_ena;
always @(posedge clk)
  if (clk7_en) begin
    window_ena <= window;
  end

//--------------------------------------------------------------------------------------

// instantiate bitplane module
denise_bitplanes #(.CHIPSET_LUTRAM(CHIPSET_LUTRAM)) bplm0
(
  .clk(clk),
  .clk7_en(clk7_en),
  .reset(reset),
  .c1(c1),
  .c3(c3),
  .aga(aga),
  .reg_address_in(reg_address_in),
  .data_in(data_in),
  .chip48(chip48),
  .hires(hires),
  .shres(shres & ecs),
  .hpos(hpos),
  .bpldata(bpldata_out)
);

// Masked with window_ena: bitplane data from OUTSIDE the display window must
// not reach the rest of Denise.  The HAM generator is what shows it, because
// it accumulates -- pixels scrolled off the left-hand edge modified the HAM
// colour before the window even opened, which is the wrong-colour "Hambarger"
// scene in Desire's Hamazing.  MiSTer 6fc0d5e1 (#206);
// findings/aga-chipset/mister-fixes.md 1.10.
//
// CAVEAT, specific to this fork: our `window' above is deliberately NOT
// MiSTer's -- AMR reversed the HDIWSTRT/HDIWSTOP comparison so that
// HDIWSTART==HDIWSTOP blanks correctly in brdrblnk mode.  This fix therefore
// couples the bitplane path to a signal whose edge cases we changed on
// purpose, so border-blank titles are the regression to watch.
assign bpldata[1] = window_ena && l_bpu > 0 ? bpldata_out[1] : 1'b0;
assign bpldata[2] = window_ena && l_bpu > 1 ? bpldata_out[2] : 1'b0;
assign bpldata[3] = window_ena && l_bpu > 2 ? bpldata_out[3] : 1'b0;
assign bpldata[4] = window_ena && l_bpu > 3 ? bpldata_out[4] : 1'b0;
assign bpldata[5] = window_ena && l_bpu > 4 ? bpldata_out[5] : 1'b0;
assign bpldata[6] = window_ena && l_bpu > 5 ? bpldata_out[6] : 1'b0;
assign bpldata[7] = window_ena && l_bpu > 6 ? bpldata_out[7] : 1'b0;
assign bpldata[8] = window_ena && l_bpu > 7 ? bpldata_out[8] : 1'b0;

// instantiate playfield module
denise_playfields plfm0
(
  .aga (aga),
  .bpldata(bpldata),
  .dblpf(dpf),
  .pf2of(pf2of),
  .bplcon2(bplcon2[6:0]),
  .nplayfield(nplayfield),
  .plfdata(plfdata)
);

// instantiate sprite module

wire [1:0] spres_d;
assign spres_d = (spres == 2'b00) ? shres ? 2'b10 : 2'b01 : spres;

denise_sprites #(.CHIPSET_LUTRAM(CHIPSET_LUTRAM)) sprm0
(
  .clk(clk),
  .clk7_en(clk7_en),
  .reset(reset),
  .c1(c1),
  .c3(c3),
  .aga(aga),
  .reg_address_in(reg_address_in),
  .hpos(hpos),
  .data_in(data_in),
  .chip48(chip48),
  .sprena(display_ena | brdsprt),
  .esprm(esprm),
  .osprm(osprm),
  .spres(spres_d),
  .nsprite(nsprite),
  .sprdata(sprdata)
);

// Playfield data from outside the display window must not win priority over a
// sprite legitimately drawn in the border (brdsprt) -- Essence's "Crazy Sexy
// Cool".  MiSTer 099c5a42 (#202); findings/aga-chipset/mister-fixes.md 1.11.
//
// In THIS tree the mask is already implied: nplayfield is a pure function of
// bpldata (denise_playfields only ORs the planes together), and bpldata is
// masked with the same window_ena a few lines above.  It is written out anyway
// to match the reference, so that a later change to the bpldata masking cannot
// quietly take this with it.
//
// A sprite is only behind the playfield that is seen at this dot: the hidden
// one of two playfields does not cover it (photo: vAmigaTS reenable1, G04 L1).
wire [2:1] nplayfield_masked = {nplayfield[2] & ( bplcon2[6] | ~nplayfield[1]),
                                nplayfield[1] & (~bplcon2[6] | ~nplayfield[2])} & {window_ena, window_ena};

// instantiate video priority logic module
denise_spritepriority spm0
(
  .bplcon2(bplcon2[5:0]),
  .nplayfield(nplayfield_masked),
  .nsprite(nsprite),
  .sprsel(sprsel)
);

assign ehb_en = !killehb && !a1k && !ham && !dpf && (l_bpu == 4'd6);

denise_colortable clut0
(
  .clk(clk),
  .clk7_en(clk7_en),
  .wr_adr(clut_wa),
  .wr_en(clut_we),
  .wr_dat(clut_wd),
  .wr_bs(clut_be),
  .select(clut_data),
  .bplxor(bplxor),
  .ehb_en(ehb_en),
  .rgb(clut_rgb) // rgb data is delayed by one clk28m clock cycle
);

// instantiate HAM (hold and modify) module
wire ham8 = ham && (l_bpu == 4'd8);
// a real A1200 shows no HAM with fewer than 6 planes or with two playfields (vAmigaTS invprio2 and 3, G04 L10)
wire ham_sel = ham && !(aga && (dpf || l_bpu < 4'd6));

denise_hamgenerator ham0
(
  .clk(clk),
  .clk7_en(clk7_en),
  .wr_adr(clut_wa),
  .wr_en(clut_we),
  .wr_dat(clut_wd),
  .wr_bs(clut_be),
  .cpu_adr(clut_ra),
  .select(bpldata),
  .bplxor(bplxor),
  .ham8(ham8),
  .rdreg(rdreg),
  .rdrgb(rd_rgb),
  .rgb(ham_rgb)
);

// instantiate collision detection module
denise_collision col0
(
  .clk(clk),
  .clk7_en(clk7_en),
  .reset(reset),
  .aga(aga),
  .reg_address_in(reg_address_in),
  .data_in(data_in),
  .data_out(col_out),
  .window(window_ena & display_ena), // not in the border, nor in a line without a picture
  .dblpf(dpf),
  .bpldata(bpldata),
  .nsprite(nsprite)
);


always @(*) begin
  if (brdsprt && sprsel) // select border sprites
    clut_data = sprdata;
  else if (!window_ena) // we are outside of the visible window region, display border colour
    clut_data = 8'b000000;
  else if (sprsel) // select sprites
    clut_data = sprdata;
  else // select playfield
    // OCS and ECS have 32 colours: without half-bright the sixth plane counts for nothing (vAmigaTS killehb2, G04 L16)
    clut_data = {plfdata[7:6], plfdata[5] & (aga | ehb_en), plfdata[4:0]} ^ bplxor;
end

reg window_del;
reg sprsel_del;

always @(posedge clk) begin
  window_del <= window_ena;
  sprsel_del <= sprsel;
end

// ham_rgb / clut_rgb multiplexer
wire  [24-1:0] out_rgb  = ham_sel && window_del && !sprsel_del ? ham_rgb : clut_rgb; //if no HAM mode, always select normal (table selected) rgb data

//--------------------------------------------------------------------------------------

wire t_blank;

assign t_blank = blank | ecs & ecsena & brdrblnk & (~window_del | ~display_ena);

// RGB video output
assign {red[7:0],green[7:0],blue[7:0]} = t_blank ? 24'h000000 : out_rgb;


endmodule

