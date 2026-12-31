//--------------------------------------------------------------------------//
// chips.sv - our Paula, both CIAs, userio (joystick and pot registers) and //
// the beam counter, wired as in minimig.v, for UAE (chips.cpp, uae.patch). //
// One rising edge of clk is one 7 MHz clock.  A colour clock of UAE is the //
// half with cck = 1 (DMA and Copper write) and then the one with cck = 0   //
// (the CPU), as minimig_m68k_bridge gives the CPU its cycle after the DMA  //
// slot.  The floppy unit is a stub: the disk's interrupts come from UAE.   //
//--------------------------------------------------------------------------//
module chips(
	input  logic        clk, reset, cck, eclk,      // eclk: the CIA timers count in this clock (minimig.v's eclk[8])
	input  logic        ecs,
	input  logic  [8:1] rga,                        // register address bus, $FF when idle
	input  logic [15:0] din,
	output logic [15:0] dout,
	input  logic        sel_a, sel_b, rd, wr,       // the CIAs
	input  logic  [3:0] rs,
	input  logic  [7:0] cdin,
	output logic  [7:0] cdout_a, cdout_b,
	input  logic  [3:0] drv,                        // {_ready, _track0, _wprot, _change}
	input  logic        index, blit, dskblk, dsksyn, joy_fire,
	output logic  [2:0] ipl_n,
	output logic [14:0] intreq, intena,
	output logic  [3:0] dmal, dmas,
	output logic  [8:0] hpos, 
	output logic [10:0] vpos,
	output logic [31:0] smp,                        // the four channels' sample
	output logic [27:0] vol,
	output logic [15:0] left, right,
	output logic        tick_a, tick_b, vbl_o, txd
);
logic        _hsync, _vsync, sof, vbl_int, int2, int6, fire0, fire1, fire0_d, fire1_d;
logic [15:0] d_paula, d_user;
wire         strhor = hpos == 9'd13;                    // agnus.v, strhor_paula
assign dout = d_paula | d_user;
assign tick_a = _vsync, tick_b = _hsync, vbl_o = vbl_int;

agnus_beamcounter beam(.clk, .clk7_en(1'b1), .reset, .cck, .ntsc(1'b0), .aga(1'b0), .ecs, .a1k(1'b0), .data_in(din), .data_out(), .reg_address_in(rga),
	.hpos, .vpos, ._hsync, .hsyncpol(), ._vsync, .vsyncpol(), ._csync(), .blank(), .vbl(), .vblend(), .eol(), .eof(sof), .vbl_int, .htotal_out(),
	.harddis_out(), .varbeamen_out(), .rtg_ena(), .hblank_out());

paula paula1(.clk, .clk7_en(1'b1), .clk7n_en(1'b1), .cck, .reset, .reg_address_in(rga), .data_in(din), .data_out(d_paula), .txd, .rxd(1'b1), .ntsc(1'b0), .sof,
	.strhor, .vblint(vbl_int), .int2, .int3(blit), .int6, ._ipl(ipl_n), .audio_dmal(dmal), .audio_dmas(dmas), .disk_dmal(), .disk_dmas(), ._step(1'b1), .direc(1'b1),
	._sel(4'hF), .side(1'b1), ._motor(1'b1), ._track0(), ._change(), ._ready(), ._wprot(), .index(), .disk_led(), ._scs(1'b1), .sdi(1'b1), .sdo(), .sck(1'b1),
	.left(), .right(), .ldata(left), .rdata(right), .floppy_drives(2'b00), .direct_scs(1'b0), .direct_sdi(1'b1), .hdd_cmd_req(1'b0), .hdd_dat_req(1'b0),
	.hdd_addr(), .hdd_data_out(), .hdd_data_in(16'd0), .hdd_wr(), .hdd_status_wr(), .hdd_data_wr(), .hdd_data_rd(), .hdd_port(), .hdd_xfer_wr(), .hdd_regs_rd(),
	.trackdisp(), .secdisp(), .floppy_fwr(), .floppy_frd(), .filter(1'b0));
assign intreq = paula1.pi1.intreq, intena = paula1.pi1.intena;
assign smp = {paula1.ad1.sample3, paula1.ad1.sample2, paula1.ad1.sample1, paula1.ad1.sample0};
assign vol = {paula1.ad1.vol3, paula1.ad1.vol2, paula1.ad1.vol1, paula1.ad1.vol0};

userio user1(.clk, .reset, .clk7_en(1'b1), .clk7n_en(1'b1), .sof, .rtg_ena(1'b0), .reg_address_in(rga), .data_in(din), .data_out(d_user), .ps2mdat_i(1'b1), .ps2mclk_i(1'b1),
	.ps2mdat_o(), .ps2mclk_o(), ._fire0(fire0), ._fire1(fire1), ._fire0_dat(fire0_d), ._fire1_dat(fire1_d), ._joy1(16'hFFFF), ._joy2({11'h7FF, ~joy_fire, 4'hF}), .aflock(1'b0),
	.mouse0_btn(3'd0), .mouse1_btn(3'd0), .mouse_idx(1'b0), ._lmb(1'b1), ._rmb(1'b1), .mou_emu(6'd0), .kbd_mouse_strobe(1'b0), .kms_level(1'b0), .kbd_mouse_type(2'd0),
	.kbd_mouse_data(8'd0), .osd_ctrl(8'hFF), .keyboard_disabled(), ._scs(1'b1), .sdi(1'b1), .sdo(), .sck(1'b1), .osd_rx_seq(), .osd_txt(), .memory_config(), .z3ram_rtg(),
	.chipset_config(), .floppy_config(), .scanline(), .dither(), .crt_fx(), .hdmi_geo(), .ide_config0(), .ide_config1(), .cpu_config(), .usrrst(), .cpurst(), .cpuhlt(),
	.fifo_full(), .host_cs(), .host_adr(), .host_we(), .host_bs(), .host_wdat(), .host_rdat(16'd0), .host_ack(1'b0));

ciaa ciaa1(.clk, .clk7_en(1'b1), .clk7n_en(1'b1), .aen(sel_a), .rd, .wr, .reset, .rs, .data_in(cdin), .data_out(cdout_a), .tick(_vsync), .eclk, .cnt_in(1'b1), .irq(int2),
	.porta_in({fire1, fire0, drv}), .porta_out(pa), .portb_in(8'hFF), .key_strobe(1'b0), .key_data(8'd0), .keyack());
logic [3:0] pa;
assign {fire1_d, fire0_d} = pa[3:2];
ciab ciab1(.clk, .clk7_en(1'b1), .aen(sel_b), .rd, .wr, .reset, .rs, .data_in(cdin), .data_out(cdout_b), .tick(_hsync), .eclk, .cnt_in(1'b1), .irq(int6), .flag(index),
	.porta_in({1'b0, 1'b0, 1'b0, 1'b1, 1'b1, 1'b1}), .porta_out(), .portb_out());
endmodule

// The disk's interrupts come from UAE's drives
module paula_floppy(input logic clk, clk7_en, clk7n_en, reset, ntsc, sof, enable, input logic [8:1] reg_address_in, input logic [15:0] data_in, output logic [15:0] data_out,
	output logic dmal, dmas, input logic _step, direc, input logic [3:0] _sel, input logic side, _motor, output logic _track0, _change, _ready, _wprot, index, blckint, syncint,
	input logic wordsync, _scs, sdi, output logic sdo, input logic sck, output logic disk_led, input logic [1:0] floppy_drives, input logic direct_scs, direct_sdi,
	hdd_cmd_req, hdd_dat_req, output logic [2:0] hdd_addr, output logic [15:0] hdd_data_out, input logic [15:0] hdd_data_in,
	output logic hdd_wr, hdd_status_wr, hdd_data_wr, hdd_data_rd, hdd_port, hdd_xfer_wr, hdd_regs_rd, output logic [7:0] trackdisp, output logic [13:0] secdisp,
	output logic floppy_fwr, floppy_frd);
assign {data_out, dmal, dmas, _track0, _change, _ready, _wprot, index, sdo, disk_led, hdd_addr, hdd_data_out, hdd_wr, hdd_status_wr, hdd_data_wr, hdd_data_rd, hdd_port, hdd_xfer_wr,
	hdd_regs_rd, trackdisp, secdisp, floppy_fwr, floppy_frd} = '0;
assign blckint = chips.dskblk, syncint = chips.dsksyn;
endmodule

module audiofilter(input wire clk, filter_ena, input wire signed [15:0] audio_in_left, audio_in_right, output wire signed [15:0] audio_out_left, audio_out_right);
assign audio_out_left = audio_in_left, audio_out_right = audio_in_right;
endmodule

// not looked at, and half of the work of the simulation
module paula_audio_sigmadelta(input logic clk, clk7_en, input logic [14:0] ldatasum, rdatasum, output logic left, right);
assign left = 0, right = 0;
endmodule
