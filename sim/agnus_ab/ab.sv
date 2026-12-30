//--------------------------------------------------------------------------//
// ab.sv - two copies of Agnus on the same inputs: ref_agnus is the one of  //
// the reference commit (run.sh renames it), agnus the one of the working   //
// tree.  Every output is compared; ab.cpp looks at bad after every clock.  //
// The taps (t_*) come from the reference copy, for the coverage.           //
//--------------------------------------------------------------------------//
module ab(
	input  logic        clk, clk7_en, cck, reset, aen, rd, hwr, lwr,
	input  logic [15:0] data_in,
	input  logic  [8:1] address_in,
	input  logic  [3:0] audio_dmal, audio_dmas,
	input  logic        disk_dmal, disk_dmas, bls, ntsc, a1k, ecs, aga, floppy_speed,
	input  logic        chip8m,              // the option of G02; only a G02 build has it
	output logic        bad, bad_width,
	output logic [127:0] ro, no,             // the outputs, packed: OUT in ab.cpp has the fields
	output logic [15:0] data_out,
	output logic [20:1] address_out,
	output logic  [8:1] reg_address_out,
	output logic        dbr, dbwe, strhor_paula, sof, sol, vbl_int, int3,
	// taps
	output logic  [8:0] t_hpos,
	output logic [10:0] t_vpos,
	output logic  [6:0] t_req, t_ack,        // {blt, cop, spr, bpl, aud, ref, dsk}: wants the slot, has the slot
	output logic [20:1] t_ptr,               // pointer after this cycle
	output logic [15:0] t_fmode, t_bltcon0, t_bltcon1, t_beamcon0, t_ir2,
	output logic  [4:0] t_plane, t_bltstate,
	output logic  [2:0] t_copstate,
	output logic  [1:0] t_res, t_chsel, t_ptrsel, t_blscnt,
	output logic [10:0] t_width,
	output logic [14:0] t_heightcnt,
	output logic [12:0] t_dmacon,
	output logic        t_mod, t_diwena, t_ddfrun, t_hardena, t_softena, t_lof, t_longline, t_ersy, t_lace, t_cdang, t_illegal, t_skip,
	output logic        t_beammatch, t_busblk, t_copen, t_bltbusy, t_bltdone, t_bltzero, t_first, t_last, t_enad, t_fci, t_firstpix,
	output logic        t_bscanodd, t_sprscan, t_strobe1, t_strobe2, t_vblend, t_eol
);
`define AGNUS_IN \
	.clk(clk), .clk7_en(clk7_en), .cck(cck), .reset(reset), .aen(aen), .rd(rd), .hwr(hwr), .lwr(lwr), .data_in(data_in), .address_in(address_in), \
	.audio_dmal(audio_dmal), .audio_dmas(audio_dmas), .disk_dmal(disk_dmal), .disk_dmas(disk_dmas), .bls(bls), .ntsc(ntsc), .a1k(a1k), .ecs(ecs), \
	.aga(aga), .floppy_speed(floppy_speed), .turbo(1'b0)      // turbo: minimig.v ties cpu_speed to 0, so it is 0 in every image

wire [15:0] r_do, n_do;
wire [20:1] r_ad;
wire  [8:1] r_ra, n_ra;
wire  [8:0] r_ht, n_ht;
wire        r_cc, r_br, r_we, r_hs, r_hp, r_vs, r_vp, r_cs, r_bl, r_sl, r_sf, r_vi, r_sd, r_sp, r_hd, r_vb, r_i3, r_rt, r_hb;
wire        n_cc, n_br, n_we, n_hs, n_hp, n_vs, n_vp, n_cs, n_bl, n_sl, n_sf, n_vi, n_sd, n_sp, n_hd, n_vb, n_i3, n_rt, n_hb;

ref_agnus r(`AGNUS_IN, .data_out(r_do), .address_out(r_ad), .reg_address_out(r_ra), .cpu_custom(r_cc), .dbr(r_br), .dbwe(r_we), ._hsync(r_hs),
	.hsyncpol(r_hp), ._vsync(r_vs), .vsyncpol(r_vp), ._csync(r_cs), .blank(r_bl), .sol(r_sl), .sof(r_sf), .vbl_int(r_vi), .strhor_denise(r_sd),
	.strhor_paula(r_sp), .htotal(r_ht), .harddis(r_hd), .varbeamen(r_vb), .int3(r_i3), .rtg_ena(r_rt), .hblank_out(r_hb));

// G02 widens address_out to [22:1] and adds an option input.  With the option off bits 22 and 21 must be 0; with it on they are free.
`ifdef G02
wire [22:1] n_ad;
wire        hi_bad = !chip8m && n_ad[22:21] != 2'b00;
`else
wire [20:1] n_ad;
wire        hi_bad = 1'b0;
`endif
assign bad_width = $bits(n.address_out) != $bits(n_ad);     // a port of another width would be cut or filled up in silence
`ifndef G02_PORT
 `define G02_PORT
`endif
agnus n(`AGNUS_IN `G02_PORT, .data_out(n_do), .address_out(n_ad), .reg_address_out(n_ra), .cpu_custom(n_cc), .dbr(n_br), .dbwe(n_we), ._hsync(n_hs),
	.hsyncpol(n_hp), ._vsync(n_vs), .vsyncpol(n_vp), ._csync(n_cs), .blank(n_bl), .sol(n_sl), .sof(n_sf), .vbl_int(n_vi), .strhor_denise(n_sd),
	.strhor_paula(n_sp), .htotal(n_ht), .harddis(n_hd), .varbeamen(n_vb), .int3(n_i3), .rtg_ena(n_rt), .hblank_out(n_hb));

always_comb begin
	ro = 128'({r_do, 2'b00, r_ad, r_ra, r_ht, r_cc, r_br, r_we, r_hs, r_hp, r_vs, r_vp, r_cs, r_bl, r_sl, r_sf, r_vi, r_sd, r_sp, r_hd, r_vb, r_i3, r_rt, r_hb});
	no = 128'({n_do, 22'(n_ad), n_ra, n_ht, n_cc, n_br, n_we, n_hs, n_hp, n_vs, n_vp, n_cs, n_bl, n_sl, n_sf, n_vi, n_sd, n_sp, n_hd, n_vb, n_i3, n_rt, n_hb});
	bad = hi_bad || {n_do, n_ad[20:1], n_ra, n_ht, no[18:0]} != {r_do, r_ad, r_ra, r_ht, ro[18:0]};
end
assign data_out = r_do, address_out = r_ad, reg_address_out = r_ra, dbr = r_br, dbwe = r_we, strhor_paula = r_sp, sof = r_sf, sol = r_sl;
assign vbl_int = r_vi, int3 = r_i3;

assign t_hpos = r.hpos, t_vpos = r.vpos;
assign t_req = {r.bl1.dma_req && r.blten && cck, r.dma_cop, r.dma_spr, r.dma_bpl, r.dma_aud, r.dma_ref, r.dma_dsk};
assign t_ack = {r.ack_blt, r.ack_cop, r.ack_spr, r.dma_bpl && !r.dma_dsk && !r.dma_ref && !r.dma_aud, r.dma_aud && !r.dma_dsk && !r.dma_ref, r.dma_ref && !r.dma_dsk, r.dma_dsk};
assign t_ptr = r.dma_dsk ? r.dsk1.address_outnew : r.dma_aud ? r.aud1.audptout + 20'd1 : r.dma_bpl ? r.bpd1.newpt : r.ack_spr ? r.spr1.newptr :
               r.ack_blt ? r.bl1.address_generator_1.newptr : r.address_out + 20'd1;
assign t_fmode = r.bpd1.fmode, t_bltcon0 = r.bl1.bltcon0, t_bltcon1 = r.bl1.bltcon1, t_beamcon0 = r.bc1.beamcon0_reg, t_ir2 = r.cp1.ir2;
assign t_plane = r.bpd1.plane, t_bltstate = r.bl1.blt_state, t_copstate = r.cp1.copper_state;
assign t_res = {r.bpd1.shres, r.bpd1.hires}, t_chsel = r.bl1.chsel, t_ptrsel = r.bl1.ptrsel, t_blscnt = r.bls_cnt;
assign t_width = r.bl1.width, t_heightcnt = r.bl1.height_cnt, t_dmacon = r.dmacon;
assign t_mod = r.bpd1.mod, t_diwena = r.bpd1.vdiwena, t_ddfrun = r.bpd1.ddfrun, t_hardena = r.bpd1.hardena, t_softena = r.bpd1.softena;
assign t_lof = r.bc1.long_frame, t_longline = r.bc1.long_line, t_ersy = r.bc1.ersy, t_lace = r.bc1.lace;
assign t_cdang = r.cp1.cdang, t_illegal = r.cp1.illegalreg, t_skip = r.cp1.skip_flag, t_beammatch = r.cp1.beam_match, t_busblk = r.cp1.bus_blk;
assign t_copen = r.cp1.enable;
assign t_bltbusy = r.blit_busy, t_bltdone = r.bl1.done, t_bltzero = r.blit_zero, t_first = r.bl1.first_word, t_last = r.bl1.last_word;
assign t_enad = r.bl1.enad, t_fci = r.bl1.fci, t_firstpix = r.bl1.first_pixel;
assign t_bscanodd = r.bpd1.vdiwstrt[0] ^ r.bpd1.vpos[0], t_sprscan = r.spr1.dmastate && !r.spr1.sprdmastate;
assign t_strobe1 = r.cp1.strobe1, t_strobe2 = r.cp1.strobe2, t_vblend = r.vblend, t_eol = r.bc1.end_of_line;
endmodule
