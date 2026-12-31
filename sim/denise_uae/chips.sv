//--------------------------------------------------------------------------//
// chips.sv - Agnus and Denise as minimig.v joins them, without CPU, Paula  //
// and SDRAM controller: chips.cpp is the memory and does the CPU's writes. //
//--------------------------------------------------------------------------//
module chips(
	input  logic        clk, clk7_en, c1, c3, cck, reset, aen, rd, wr, ecs, aga, a1k,
	input  logic [15:0] data_in,
	input  logic [47:0] chip48,
	input  logic  [8:1] address_in,
	output logic [15:0] agnus_out, denise_out,
	output logic [20:1] address_out,
	output logic  [8:1] reg_address,
	output logic        dbr, dbwe,
	output logic  [8:0] hpos,
	output logic [10:0] vpos,
	output logic  [6:0] who                  // as tap.sv: {blt, cop, spr, bpl, aud, ref, dsk}
);
wire       strhor, blank;
wire [7:0] r, g, b;
agnus AGNUS1(.clk(clk), .clk7_en(clk7_en), .cck(cck), .reset(reset), .aen(aen), .rd(rd), .hwr(wr), .lwr(wr), .data_in(data_in), .data_out(agnus_out), .address_in(address_in),
	.address_out(address_out), .reg_address_out(reg_address), .cpu_custom(), .dbr(dbr), .dbwe(dbwe), ._hsync(), .hsyncpol(), ._vsync(), .vsyncpol(), ._csync(), .blank(blank),
	.sol(), .sof(), .vbl_int(), .strhor_denise(strhor), .strhor_paula(), .htotal(), .harddis(), .varbeamen(), .int3(), .audio_dmal(4'd0), .audio_dmas(4'd0),
	.disk_dmal(1'b0), .disk_dmas(1'b0), .bls(1'b0), .ntsc(1'b0), .a1k(a1k), .ecs(ecs), .aga(aga), .floppy_speed(1'b0), .turbo(1'b0), .chip8m(1'b0), .rtg_ena(), .hblank_out());
denise DENISE1(.clk(clk), .clk7_en(clk7_en), .c1(c1), .c3(c3), .cck(cck), .reset(reset), .strhor(strhor), .reg_address_in(reg_address), .data_in(data_in), .chip48(chip48),
	.data_out(denise_out), .pl_we(1'b0), .pl(32'd0), .blank(blank), .red(r), .green(g), .blue(b), .a1k(a1k), .ecs(ecs), .aga(aga), .hires(), .shres_out());
pic pic_i(.clk(clk), .clk7_en(clk7_en), .strhor(strhor), .blank(blank), .hpos(DENISE1.hpos), .vpos(AGNUS1.vpos), .rgb({r, g, b}));
assign hpos = AGNUS1.hpos, vpos = AGNUS1.vpos;
assign who = {AGNUS1.ack_blt, AGNUS1.ack_cop, AGNUS1.ack_spr, AGNUS1.dma_bpl, AGNUS1.dma_aud, AGNUS1.dma_ref, AGNUS1.dma_dsk};
endmodule
