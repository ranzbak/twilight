//--------------------------------------------------------------------------//
// ab.sv - one Agnus, and behind it the Denise of today and the one of an    //
// older commit (o_*, run.sh) on the same bus.  ab.cpp makes the scenes and  //
// asks of each differing dot which repair of G06 explains it.               //
//--------------------------------------------------------------------------//
module ab(
	input  logic        clk, clk7_en, c1, c3, cck, reset, aen, rd, wr, ecs, aga, a1k,
	input  logic [15:0] data_in,
	input  logic [47:0] chip48,
	input  logic  [8:1] address_in,
	output logic [15:0] agnus_out, q, oq,
	output logic [20:1] address_out,
	output logic  [8:1] reg_address,
	output logic        dbr, dbwe, blank,
	output logic  [8:0] hpos, dhpos,
	output logic [10:0] vpos,
	output logic [23:0] rgb, orgb,
	output logic        den, oden, win, sprsel, osprsel,
	output logic  [7:0] nspr, onspr, bpl, bplraw, sprdata, osprdata,
	output logic  [3:0] bpu,
	output logic [15:0] con0, con2, con3, con4,
	output logic        rdreg,
	output logic  [7:0] att,
	output logic [14:0] clx, oclx,
	output logic  [7:0] sload,
	output logic        dma_bpl,
	output logic  [7:0] bxor, obxor, idx, oidx,
	output logic        hs, ohs, owin
);
wire strhor;
agnus AGNUS1(.clk(clk), .clk7_en(clk7_en), .cck(cck), .reset(reset), .aen(aen), .rd(rd), .hwr(wr), .lwr(wr), .data_in(data_in), .data_out(agnus_out), .address_in(address_in),
	.address_out(address_out), .reg_address_out(reg_address), .cpu_custom(), .dbr(dbr), .dbwe(dbwe), ._hsync(), .hsyncpol(), ._vsync(), .vsyncpol(), ._csync(), .blank(blank),
	.sol(), .sof(), .vbl_int(), .strhor_denise(strhor), .strhor_paula(), .htotal(), .harddis(), .varbeamen(), .int3(), .audio_dmal(4'd0), .audio_dmas(4'd0),
	.disk_dmal(1'b0), .disk_dmas(1'b0), .bls(1'b0), .ntsc(1'b0), .a1k(a1k), .ecs(ecs), .aga(aga), .floppy_speed(1'b0), .turbo(1'b0), .chip8m(1'b0), .rtg_ena(), .hblank_out());
denise N(.clk(clk), .clk7_en(clk7_en), .c1(c1), .c3(c3), .cck(cck), .reset(reset), .strhor(strhor), .reg_address_in(reg_address), .data_in(data_in), .chip48(chip48),
	.data_out(q), .pl_we(1'b0), .pl(32'd0), .blank(blank), .red(rgb[23:16]), .green(rgb[15:8]), .blue(rgb[7:0]), .a1k(a1k), .ecs(ecs), .aga(aga), .hires(), .shres_out());
o_denise O(.clk(clk), .clk7_en(clk7_en), .c1(c1), .c3(c3), .cck(cck), .reset(reset), .strhor(strhor), .reg_address_in(reg_address), .data_in(data_in), .chip48(chip48),
	.data_out(oq), .blank(blank), .red(orgb[23:16]), .green(orgb[15:8]), .blue(orgb[7:0]), .a1k(a1k), .ecs(ecs), .aga(aga), .hires(), .shres_out());
assign hpos = AGNUS1.hpos, vpos = AGNUS1.vpos, dhpos = N.hpos, den = N.display_ena, oden = O.display_ena, win = N.window_ena;
assign nspr = N.nsprite, onspr = O.nsprite, bpl = N.bpldata, bplraw = N.bpldata_out, bpu = N.l_bpu, sprsel = N.sprsel, osprsel = O.sprsel;
assign sprdata = N.sprdata, osprdata = O.sprdata, clx = N.col0.clxdat, oclx = O.col0.clxdat;
assign con0 = N.bplcon0, con2 = N.bplcon2, con3 = N.bplcon3, con4 = N.bplcon4, rdreg = N.rdreg;
assign owin = O.window_ena;
assign bxor = N.bplxor, obxor = O.bplxor, idx = N.clut_data, oidx = O.clut_data, hs = N.ham_sel, ohs = O.ham_sel;
assign dma_bpl = AGNUS1.dma_bpl;
assign att = {N.sprm0.sps7.attach, N.sprm0.sps6.attach, N.sprm0.sps5.attach, N.sprm0.sps4.attach, N.sprm0.sps3.attach, N.sprm0.sps2.attach, N.sprm0.sps1.attach, N.sprm0.sps0.attach};
assign sload = {N.sprm0.sps7.load, N.sprm0.sps6.load, N.sprm0.sps5.load, N.sprm0.sps4.load, N.sprm0.sps3.load, N.sprm0.sps2.load, N.sprm0.sps1.load, N.sprm0.sps0.load};
endmodule
