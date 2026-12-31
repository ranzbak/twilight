//--------------------------------------------------------------------------//
// ab.sv - two copies of Agnus on the same inputs: ref_agnus is the one of  //
// the reference commit (run.sh renames it), agnus the one of the working   //
// tree.  Every output is compared; ab.cpp looks at bad after every clock.  //
// The taps (t_*) come from the reference copy, for the coverage.           //
//--------------------------------------------------------------------------//
module ab #(parameter EAGA = 1)(
	input  logic        clk, clk7_en, cck, reset, aen, rd, hwr, lwr,
	input  logic [15:0] data_in,
	input  logic  [8:1] address_in,
	input  logic  [3:0] audio_dmal, audio_dmas,
	input  logic        disk_dmal, disk_dmas, bls, ntsc, a1k, ecs, aga, floppy_speed,
	input  logic        chip8m,              // the option of G02; only a G02 build has it
	output logic        bad, bad_width,
	output logic  [5:0] g03_hit,             // where a repair of G03 makes a difference (below)
	output logic [25:0] hi_up, hi_down,      // pointers seen to go over a 2 MB border by stepping (P below)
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
	output logic        t_third, t_left, t_far, t_write, t_saga,       // S09: the third word of a MOVE has its turn; a word for $DFF200 and above, written; bit 4 counts
	output logic [15:0] t_to,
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

// ---- G03: repairs, each one as a rule of its own beside the reference --------------------------------------------------------------------------
// run.sh puts the rule in the reference at one place, so the reference with the rules has to be the new copy, on every clock.  Written another way than in rtl/minimig.

// D1: more bitplanes than the mode has slots for are not fetched at all, and 8 is the most there is
wire [1:0] d1_fm = r.bpd1.fmode[1:0];
wire [3:0] d1_max = r.bpd1.shres ? (d1_fm == 2'd0 ? 4'd2 : d1_fm == 2'd3 ? 4'd8 : 4'd4) : r.bpd1.hires && d1_fm == 2'd0 ? 4'd4 : 4'd8;
wire       d1_none = r.bpd1.bplcon0_delayed[3:0] > d1_max;
assign g03_hit[1:0] = {2{r.bpd1.ddfrun && r.bpd1.dmaena_delayed[1] && r.hpos[0] && r.bpd1.plane < {1'b0, r.bpd1.bpu} && d1_none}} & {r.bpd1.shres, !r.bpd1.shres};

// D4: channel B is shifted once, when BLTBDAT is written, with the shift of that moment; the line texture is there only while a line is drawn
logic        d4_wr = 1'b0;
logic [15:0] d4_b = '0;                  // what the minterms get as B
wire  [15:0] d4_new = r.bl1.bltbdat, d4_old = r.bl1.bltbold;
wire  [15:0] d4_s = r.bl1.bltcon1[1:0] == 2'b10 ? 16'(({d4_new, d4_old} << r.bl1.bltcon1[15:12]) >> 16) : 16'({d4_old, d4_new} >> r.bl1.bltcon1[15:12]);
always_ff @(posedge clk) if (clk7_en) begin
	d4_wr <= {r_ra, 1'b0} == 9'h072;
	if (r.bl1.blt_state inside {r.bl1.BLT_L1, r.bl1.BLT_L2, r.bl1.BLT_L3, r.bl1.BLT_L4}) d4_b <= {16{d4_s[0]}};
	else if (d4_wr) d4_b <= d4_s;
end
// it counts in the cycle in which D or BZERO is made; bit 3: LINE had been set without a line being drawn (Contraz "Domination")
logic d4_line = 1'b0;
always_ff @(posedge clk) if (clk7_en) d4_line <= !d4_wr && (d4_line || r.bl1.line && !r.bl1.blt_state[4]);
assign g03_hit[3:2] = {2{r.bl1.store_result && d4_b != r.bl1.bltbhold}} & {d4_line, !d4_line};

// L5 of G04 (WinUAE's rule, custom.cpp calcdiw): the upper bits of the vertical window are those of DIWHIGH as long as DIWHIGH was the last of the three registers
// to be written; after DIWSTRT or DIWSTOP they are 0, and V8 of the stop is the opposite of V7
logic        l5_on = 1'b1;                       // (nothing written yet: all zeros, in both copies)
logic [15:0] l5_dh = '0;
always_ff @(posedge clk) if (clk7_en) case ({r_ra, 1'b0})
	9'h08E, 9'h090: l5_on <= 1'b0;
	9'h1E4: if (ecs) begin l5_on <= 1'b1; l5_dh <= data_in; end
	default: ;
endcase
wire  [10:8] l5_strt = l5_on ? l5_dh[2:0] : 3'd0, l5_stop = l5_on ? l5_dh[10:8] : {2'd0, ~r.bpd1.vdiwstop[7]};

// D5, D6 (ECS, AGA): d5_want is set by DDFSTRT, cleared by DDFSTOP, and stays over the end of the line; d5_go is the fetch.  A start while a stopped fetch still
// runs sets d5_want only, unless two colour clocks or more would be free between its first slot and that fetch: then it is a fetch of its own.  (One free colour clock comes only
// from an odd line length or a moved beam; WinUAE 5.1 is nearer to "lost" there.)
// The rule counts the slots itself and does not look at the DDF state of either copy: a first version asked "does it still run", as rtl/minimig did, and missed starts lost there
logic d5_want = 1'b0, d5_go = 1'b0, d5_twice = 1'b0;
wire  d5_ena = r.bpd1.ecs ? d5_go : r.bpd1.softena;
wire  d5_start = r.bpd1.soft_start && !r.bpd1.ddfstrt_sel, d5_open = r.bpd1.hardena || r.bpd1.harddis;
logic       d5_run = 1'b0, d5_last = 1'b0;                               // slots run; in the last unit
logic [1:0] d5_way = '0;                                                 // d5_ena on its way to the slots
logic [4:0] d5_n = '0;                                                   // number of this slot
wire  [4:0] d5_len = !r.bpd1.shres && !r.bpd1.hires ? (d1_fm == 2'd3 ? 5'd31 : d1_fm != 2'd0 ? 5'd15 : 5'd7) : !r.bpd1.shres && d1_fm == 2'd3 ? 5'd15 : 5'd7;
wire        d5_8th = (d5_n & d5_len) == 5'd7;                            // the fetch can end behind this slot
wire  [4:0] d5_togo = !d5_run ? 5'd0 : !d5_last ? 5'd8 : 5'd7 - 5'(d5_n[2:0]);   // slots still to come after this one (8: 8 or more), FMODE 0
localparam logic [4:0] D5_FIRST = 5'd4;                                  // from the match of DDFSTRT to its first slot
always_ff @(posedge clk) if (clk7_en && r.hpos[0]) begin
	automatic logic want = d5_start || (d5_want && !r.bpd1.soft_stop);
	d5_want <= want;
	case ({d5_open, d5_go, d5_start, r.bpd1.soft_stop}) inside
		4'b0???: d5_go <= want;                                                  // before $18 and after $D8
		4'b11?1: d5_go <= 1'b0;                                                  // a stop, also in the same place as a start
		4'b101?: if (D5_FIRST > d5_togo + 5'd2 || d1_fm != 2'd0) d5_go <= 1'b1;
		default: ;
	endcase
	if (d5_start) d5_twice <= r.bpd1.soft_stop;                              // for the counting only
	d5_way <= {d5_way[0], d5_open && d5_ena};
	d5_n   <= d5_run ? d5_n + 5'd1 : '0;
	if (d5_way[1] && r.bpd1.vdiwena && r.bpd1.dmaena_delayed[0] && !r.hpos[1]) d5_run <= 1'b1;
	else if (d5_8th && (d5_last || !r.bpd1.vdiwena)) d5_run <= 1'b0;
	if (d5_8th && d5_last) d5_last <= 1'b0; else if (d5_n[2:0] == 3'd7 && !d5_way[1]) d5_last <= 1'b1;
end
assign g03_hit[5:4] = {2{d5_open && r.hpos[0] && d5_ena != r.bpd1.softena}} & {!d5_twice, d5_twice};

// ---- S09: FMODE bit 4 gives the Copper the registers to $7FE, and MOVEs of three words ---------------------------------------------------------
// For the slots and the pointer the third word is one more first word of an instruction (FETCH1), so the reference takes it as that: only what the bus shows and where
// it goes on is put in.  s09_to: where the word of this slot goes.  Above $1FE the register bus must rest, and far_we, far_a say it instead
// s09_late: the CPU has written COPINS between the two slots of a long.  The new Copper then takes that address as it is (it counts up right after the first slot)
logic        s09_on = 1'b0, s09_third = 1'b0, s09_left = 1'b0, s09_late = 1'b0;           // the bit counts; a third word is to come; it belongs to a MOVE left out by SKIP
wire  [15:0] s09_ir = r.cp1.ir2;
wire         s09_move  = r.cp1.copper_state == r.cp1.FETCH2 && !s09_ir[0];
wire         s09_write = s09_third ? r.cp1.copper_state == r.cp1.FETCH1 && !s09_left : s09_move && !r.cp1.skip_flag;
wire  [15:0] s09_to    = (s09_ir & (s09_on || s09_third ? 16'h7FFE : 16'h01FE)) + (s09_third && !s09_late ? 16'd2 : 16'd0);
wire         s09_far   = s09_to > 16'h01FE;
wire         s09_we    = s09_write && s09_far && r.cp1.dma_ack && s09_to < 16'h0800 && !(s09_late && s09_ir[15]);
wire         n_fw;
wire  [10:1] n_fa;
always_ff @(posedge clk) if (clk7_en) begin
	if (reset) s09_on <= 1'b0; else if ({r_ra, 1'b0} == 9'h1FC) s09_on <= EAGA != 0 && aga && (data_in & 16'h3FF0) == 16'h0010;
	if (r.cp1.dma_ack) begin s09_third <= s09_move && !r.cp1.illegalreg && s09_on && s09_ir[15]; s09_left <= r.cp1.skip_flag; end
	if (r.cp1.copper_state == r.cp1.RESET) s09_third <= 1'b0;
	s09_late <= s09_third && (s09_late || r_ra == 8'h46);
end
wire         s09_bad = n_fw != s09_we || n_fw && (n_fa != s09_to[10:1] || n_ra != 8'hFF || !n_br || n_we);
assign t_third = s09_third && r.cp1.copper_state == r.cp1.FETCH1, t_left = s09_left, t_far = s09_far, t_write = s09_write && r.cp1.dma_ack, t_saga = s09_on, t_to = s09_to;

// G02 widens address_out to [22:1] and adds an option input.  The reference has no bits 22 and 21, so they are checked by a rule: a pointer gets them from
// the word written to its high register, and when it steps, it steps by as much as its lower 20 bits do in the reference (always less than 1 MB).
`ifdef G02
wire [22:1] n_ad;
logic [22:1] P [26], Pq [26];                 // the pointers of the new copy, now and before the last clk7_en: disk, audio 0-3, bitplanes 1-8, sprites 0-7, Copper, blitter
logic [20:1] R [26], Rq [26];                 // the same of the reference
logic [25:0] wr, wrq = '0, nostep;            // the high register is written; the pointer does not step
logic  [6:5] hd [26], hq [26], audh [4], cop1h, cop2h;     // bits 22-21 to be loaded; the high words that wait in a register
always_comb begin
	P[0] = n.dsk1.address_out; R[0] = r.dsk1.address_out; P[21] = n.cp1.address_out; R[21] = r.cp1.address_out;
	for (int i = 0; i < 4; i++) begin
		P[1 + i] = n.aud1.audpt[i];                                                             R[1 + i] = r.aud1.audpt[i];
		P[22 + i] = {n.bl1.address_generator_1.bltpth[i], n.bl1.address_generator_1.bltptl[i]}; R[22 + i] = {r.bl1.address_generator_1.bltpth[i], r.bl1.address_generator_1.bltptl[i]};
	end
	for (int i = 0; i < 8; i++) begin
		P[5 + i]  = {n.bpd1.bplpth[i], n.bpd1.bplptl[i]}; R[5 + i]  = {r.bpd1.bplpth[i], r.bpd1.bplptl[i]};
		P[13 + i] = {n.spr1.sprpth[i], n.spr1.sprptl[i]}; R[13 + i] = {r.spr1.sprpth[i], r.spr1.sprptl[i]};
	end
	nostep = {{4{!r.bl1.address_generator_1.enaptr}}, 1'b1, {8{!r.spr1.ackdma}}, {8{!r.bpd1.dma}}, 4'hF, !r.dsk1.dma};
	wr = '0;
	for (int i = 0; i < 26; i++) hd[i] = data_in[6:5];
	case ({r_ra, 1'b0}) inside
		9'h020:                         wr[0] = 1'b1;
		[9'h0E0:9'h0FF]:                wr[5 + r_ra[4:2]] = !r_ra[1];
		[9'h120:9'h13F]:                wr[13 + r_ra[4:2]] = !r_ra[1];
		9'h048, 9'h04C, 9'h050, 9'h054: wr[22 + {r_ra[4], r_ra[2]}] = 1'b1;
		default: ;
	endcase
	wr &= nostep;
	if (r.aud1.dmal && r.aud1.dmas) begin wr[1 + r.aud1.channel] = 1'b1; hd[1 + r.aud1.channel] = audh[r.aud1.channel]; end
	if (r.cp1.dma_ack && r.cp1.copper_state == r.cp1.RESET && (r.cp1.strobe1 || r.cp1.strobe2)) begin wr[21] = 1'b1; hd[21] = r.cp1.strobe1 ? cop1h : cop2h; end
end
initial begin for (int i = 0; i < 26; i++) begin Pq[i] = '0; Rq[i] = '0; hq[i] = '0; end for (int i = 0; i < 4; i++) audh[i] = '0; cop1h = '0; cop2h = '0; end
always_ff @(posedge clk) if (clk7_en) begin
	Pq <= P; Rq <= R; wrq <= wr; hq <= hd;
	if (r_ra[8:4] inside {5'h0A, 5'h0B, 5'h0C, 5'h0D} && r_ra[3:1] == 3'd0) audh[{!r_ra[5], r_ra[4]}] <= data_in[6:5];
	if (reset) cop1h <= '0; else if ({r_ra, 1'b0} == 9'h080) cop1h <= data_in[6:5];
	if (reset) cop2h <= '0; else if ({r_ra, 1'b0} == 9'h084) cop2h <= data_in[6:5];
end
logic [25:0] ptr_bad, up, down;
logic [22:1] want, step [26];
always_comb begin
	for (int i = 0; i < 26; i++) begin
		automatic logic [20:1] d = R[i] - Rq[i];
		step[i]    = Pq[i] + {{2{d[20]}}, d};
		ptr_bad[i] = P[i][22:21] != (wrq[i] ? hq[i] : step[i][22:21]);
		up[i]      = !wrq[i] && !d[20] && P[i][22:21] != Pq[i][22:21];
		down[i]    = !wrq[i] &&  d[20] && P[i][22:21] != Pq[i][22:21];
	end
	want = t_ack[0] ? P[0] : t_ack[2] ? P[1 + r.aud1.channel] : t_ack[3] ? P[5 + r.bpd1.plane[2:0]] : t_ack[4] ? P[13 + r.spr1.sprite] : t_ack[5] ? P[21] :
	       t_ack[6] ? P[22 + r.bl1.address_generator_1.bltptr_sel] : '0;
end
initial begin hi_up = '0; hi_down = '0; end
always_ff @(posedge clk) begin hi_up <= hi_up | up; hi_down <= hi_down | down; end
wire        hi_bad = ptr_bad != '0 || n_ad[22:21] != (want[22:21] & {2{chip8m}});
`else
assign hi_up = '1, hi_down = '1;
wire [20:1] n_ad;
wire        hi_bad = 1'b0;
`endif
assign bad_width = $bits(n.address_out) != $bits(n_ad);     // a port of another width would be cut or filled up in silence
`ifndef G02_PORT
 `define G02_PORT
`endif
agnus #(.EAGA(EAGA)) n(`AGNUS_IN `G02_PORT, .far_we(n_fw), .far_a(n_fa), .data_out(n_do), .address_out(n_ad), .reg_address_out(n_ra), .cpu_custom(n_cc), .dbr(n_br), .dbwe(n_we), ._hsync(n_hs),
	.hsyncpol(n_hp), ._vsync(n_vs), .vsyncpol(n_vp), ._csync(n_cs), .blank(n_bl), .sol(n_sl), .sof(n_sf), .vbl_int(n_vi), .strhor_denise(n_sd),
	.strhor_paula(n_sp), .htotal(n_ht), .harddis(n_hd), .varbeamen(n_vb), .int3(n_i3), .rtg_ena(n_rt), .hblank_out(n_hb));

always_comb begin
	ro = 128'({r_do, 2'b00, r_ad, r_ra, r_ht, r_cc, r_br, r_we, r_hs, r_hp, r_vs, r_vp, r_cs, r_bl, r_sl, r_sf, r_vi, r_sd, r_sp, r_hd, r_vb, r_i3, r_rt, r_hb});
	no = 128'({n_do, 22'(n_ad), n_ra, n_ht, n_cc, n_br, n_we, n_hs, n_hp, n_vs, n_vp, n_cs, n_bl, n_sl, n_sf, n_vi, n_sd, n_sp, n_hd, n_vb, n_i3, n_rt, n_hb});
	bad = hi_bad || s09_bad || {n_do, n_ad[20:1], n_ra, n_ht, no[18:0]} != {r_do, r_ad, r_ra, r_ht, ro[18:0]};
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
