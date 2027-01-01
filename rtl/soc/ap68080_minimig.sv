//--------------------------------------------------------------------------//
// ap68080_minimig.sv - the AP68080 (lib/AP68080) on TG68K.vhd's 32-bit     //
// master port (TG68K.vhd generic ap080)                                    //
//                                                                          //
// The core's own bus unit speaks that port (mem_req level until the one-   //
// clock mem_ack, mem_burst beats for a line), so there is no bus bridge    //
// here, unlike ap68040_minimig.sv.  The core runs on clk_114 itself.       //
//                                                                          //
// Chipset writes (snoop_stb, snoop_addr: sdram_ctrl's registers, clk_114)  //
// go to the core as they come; it drops the cached code that they change.  //
//                                                                          //
// Not connected:                                                           //
//   mem_berr   no slave of this port reports one; undecoded space is       //
//              answered by TG68K.vhd                                       //
//   mem_cach   the port decides by address, not by this output             //
//   cacr_out, debug_fe  read by nothing in this design                     //
// rst_req, rst_ack: ap68080_reset, below.                                  //
// Interrupts are autovectors, without an acknowledge cycle on this port.   //
// The bus is not locked for TAS, CAS and CAS2: the port has no such signal.//
//--------------------------------------------------------------------------//
// This program is free software: you can redistribute it and/or modify     //
// it under the terms of the GNU General Public License version 2 as        //
// published by the Free Software Foundation.                               //
//--------------------------------------------------------------------------//
`default_nettype none
module ap68080_minimig (
	input  wire         clk,            // clk_114
	input  wire         nreset,
	input  wire         rst_req,        // before a reset: the dirty lines go out, and nothing runs any more
	output wire         rst_ack,

	// the regions the core may cache; TG68K.vhd's cz3_*/cz2_ena/cslow_cfg
	input  wire         z2ram_ena,
	input  wire   [4:0] z3ram_base0,
	input  wire         z3ram_ena0,
	input  wire  [15:0] z3ram_blk,
	input  wire   [7:0] z3ram_base2,
	input  wire         z3ram_ena2,
	input  wire         ichip_ena,
	input  wire         chip8m,         // code from chip RAM up to $7FFFFF may be cached: used only with AP080_CHIP8M defined (a core with that port)
	input  wire   [1:0] slow_cfg,
	input  wire         z3ram_rtg,

	// a chipset write to chip RAM: one clock, with its address
	input  wire         snoop_stb,
	input  wire  [31:0] snoop_addr,

	// the span unit's writes to memory (rtl/honig), for the data cache: used only with HONIG_COH defined (a core with EXT_WRITER)
	input  wire         ext_stb,
	input  wire         ext_busy,
	input  wire  [21:6] ext_addr,
	// the screen unit (EAGA), used only with EAGA_COH defined as well: a mode is on.  While its registers name a picture outside of the card, ext_busy is high too
	input  wire         ext_scr,
	// CORE_MAP defined as well: only stores into the blocks that these units use are write-through.  That write went into the card; the picture's length
	// in blocks of 64 KB, rounded up; ... is not that: it is being added up, is over 127, runs backwards, or the picture was not named by the CPU (rtl/eaga)
	input  wire         ext_card,
	input  wire   [6:0] scr_n,
	input  wire         scr_all,
	// NATTY_COH defined (a core with EXT_SOUND): a unit that asks before it reads these 64 bytes, a level until snd_ok
	input  wire         snd_req,
	input  wire  [31:6] snd_ln,
	output wire         snd_ok,

	// TG68K.vhd's m_* channel
	output wire         mem_req,
	output wire         mem_write,
	output wire         mem_instr,
	output wire   [1:0] mem_size,
	output wire         mem_line,
	output wire   [3:0] mem_blk,        // with a line read, all ones: the 64 bytes in one request.  CORE_LONG_LINE defined as 1 (a core with LONG_LINE), else 0
	output wire  [31:0] mem_addr,
	output wire  [31:0] mem_wdata,
	output wire   [2:0] mem_fc,
	// the dirty blocks of a line at once (the core's LINE_WB; CORE_LINE_WB defined, as 1 or 0, for a core that has it)
	output wire         mem_lreq,
	output wire         mem_wv,
	input  wire         mem_lroom,
	input  wire         mem_lno,
	input  wire         mem_ack,
	input  wire         mem_burst,
	input  wire  [31:0] mem_rdata,

	input  wire   [2:0] ipl_n,          // active low, as the pins are
	input  wire         irq_v20,        // a second level 4, by vector 20 (Natty, doc/natty.md); on clk, 0 without it.  Used only with AP080_V20 defined (a core with ipl_v20)
	output wire         nresetout,
	output wire  [31:0] vbr_out,
	output wire         cache_maint,
	output wire         debug_halted,
	output wire  [31:0] debug_pc
);

// ipl_n comes from the chipset's logic on dll_28: one register, so its route
// is not part of a path in the core.  irq_v20 shows while the chipset asks for
// less than level 4: its autovector comes first.  Level and vector change together.
logic [2:0] ipl_r;
`ifdef AP080_V20
logic       v20_r;
wire        v20 = irq_v20 && ipl_n[2];
always_ff @(posedge clk) begin v20_r <= v20; ipl_r <= v20 ? 3'b011 : ipl_n; end
`else
always_ff @(posedge clk) ipl_r <= ipl_n;
`endif

// The core keeps its border in the image, through placing and routing too: then its own circuit can be taken out of the final
// checkpoint and compared with the RTL (tools/vivado/core_netlist.tcl, the core's syn/netlist_regress.sh NET=).
// PIPES: two instructions a clock; the core's own default is one.
`ifndef NATTY_COH
assign snd_ok = 1'b0;
`endif
`ifndef CORE_LONG_LINE
assign mem_blk = 4'd0;
`endif
`ifndef CORE_LINE_WB
assign mem_lreq = 1'b0;
assign mem_wv   = 1'b0;
`endif
(* dont_touch = "yes" *) ap68080 #(
`ifdef HONIG_COH
	.EXT_WRITER   (1),
`endif
`ifdef EAGA_COH
	.EXT_SCREEN   (1),
`endif
`ifdef CORE_MAP
	.EXT_MAP      (1),
`endif
`ifdef NATTY_COH
	.EXT_SOUND    (1),
`endif
`ifdef CORE_LONG_LINE
	.LONG_LINE    (`CORE_LONG_LINE),
`endif
`ifdef CORE_LINE_WB
	.LINE_WB      (`CORE_LINE_WB),
`endif
`ifdef CORE_STORE_B2B
	.STORE_B2B    (`CORE_STORE_B2B),
`endif
`ifdef CORE_LSW
	.LSW          (`CORE_LSW),           // 16: 8 and 16 bytes of the AMMX unit and the FPU in one step (T087)
`endif
`ifdef CORE_AMMX128
	.AMMX128      (`CORE_AMMX128),       // the 128-bit AMMX; needs CORE_LSW=16
`endif
`ifdef CORE_PAIR_V
	.PAIR_V       (`CORE_PAIR_V),        // an integer instruction beside an AMMX step; needs CORE_LSW=16
`endif
`ifdef AP080_FPU_BANK
	.FPU_BANK     (`AP080_FPU_BANK),     // FPU registers 8 to 31 and three operands, for maggie.library (a core with T082)
`endif
	.PIPES        (2)
) core (
`ifdef HONIG_COH
	.ext_stb      (ext_stb),
	.ext_busy     (ext_busy),
	.ext_addr     (ext_addr),
`endif
`ifdef EAGA_COH
	.ext_scr      (ext_scr),
`endif
`ifdef CORE_MAP
	.ext_card     (ext_card),
	.scr_n        (scr_n),
	.scr_all      (scr_all),
`endif
`ifdef NATTY_COH
	.snd_req      (snd_req),
	.snd_ln       (snd_ln),
	.snd_ok       (snd_ok),
`endif
`ifdef CORE_LONG_LINE
	.mem_blk      (mem_blk),
`endif
`ifdef CORE_LINE_WB
	.mem_lreq     (mem_lreq),
	.mem_wv       (mem_wv),
	.mem_lroom    (mem_lroom),
	.mem_lno      (mem_lno),
`endif
`ifdef AP080_CHIP8M
	.chip8m       (chip8m),
`endif
	.clk          (clk),
	.rst_n        (nreset),
	.rst_req      (rst_req),
	.rst_ack      (rst_ack),
	.mem_req      (mem_req),
	.mem_write    (mem_write),
	.mem_instr    (mem_instr),
	.mem_line     (mem_line),
	.mem_cach     (),
	.mem_size     (mem_size),
	.mem_addr     (mem_addr),
	.mem_wdata    (mem_wdata),
	.mem_fc       (mem_fc),
	.mem_ack      (mem_ack),
	.mem_burst    (mem_burst),
	.mem_berr     (1'b0),
	.mem_rdata    (mem_rdata),
	.z2ram_ena    (z2ram_ena),
	.z3ram_ena0   (z3ram_ena0),
	.z3ram_ena2   (z3ram_ena2),
	.z3ram_rtg    (z3ram_rtg),
	.ichip_ena    (ichip_ena),
	.z3ram_base0  (z3ram_base0),
	.z3ram_blk    (z3ram_blk),
	.z3ram_base2  (z3ram_base2),
	.slow_cfg     (slow_cfg),
	.snoop_stb    (snoop_stb),
	.snoop_addr   (snoop_addr),
	.ipl_n        (ipl_r),
`ifdef AP080_V20
	.ipl_v20      (v20_r),
`endif
	.cacr_out     (),
	.vbr_out      (vbr_out),
	.nresetout    (nresetout),
	.cache_maint  (cache_maint),
	.debug_halted (debug_halted),
	.debug_pc     (debug_pc),
	.debug_fe     ()
);

endmodule

//--------------------------------------------------------------------------//
// ap68080_reset - a reset takes no data with it.  The data cache holds     //
// lines of the Zorro boards that memory does not have yet, and that memory //
// survives a reset (reset-proof programs, the RAD disk).  So when the      //
// chipset's reset for the CPU falls, the core gets rst_req first, and the  //
// reset only when it has written them (rst_ack) or LIMIT is over.          //
//                                                                          //
// The chipset and the autoconfig chain are in reset by then (minimig.v).   //
// The lines need neither: the boards are on sdram_ctrl and ddr3_fastram,   //
// which get this module's reset, and minimig_virtual_top.v holds the       //
// boards' addresses while rst_req is high.                                 //
//                                                                          //
// The core stops between two instructions, so a chip bus cycle must end:   //
// the bridge ends one in reset too, but not when the firmware has taken    //
// the bus (cpuhlt).  From HURRY on, `hurry` ends every cycle.              //
//                                                                          //
// Nothing is written with ram_ok low (power-up, hard reset): the RAM       //
// controllers are in reset themselves.                                     //
//--------------------------------------------------------------------------//
module ap68080_reset #(
	parameter int LIMIT = 19,           // clk_114, log2: 4.6 ms (all 64 KB dirty: findings/ap68080/t040.md)
	parameter int HURRY = 14            // 0.14 ms; the longest chip bus cycle, a CIA's, takes 3 us
)(
	input  wire  clk,
	input  wire  ram_ok,
	input  wire  nreset_in,             // from the chipset, clk_28
	output logic nreset,
	output logic rst_req,
	input  wire  rst_ack,
	output logic hurry
);
logic [LIMIT:0] n;
initial begin nreset = 1'b0; rst_req = 1'b0; hurry = 1'b0; n = '0; end
always_ff @(posedge clk) begin
	n <= n + 1'b1;
	if (!ram_ok) begin nreset <= 1'b0; rst_req <= 1'b0; n <= '0; end
	else if (!nreset) begin
		rst_req <= 1'b0;                                    // (a clock later: nreset has a register behind it)
		if (n[5]) begin nreset <= nreset_in; n <= n; end    // 32 clocks at least; the core needs 16
	end
	else if (!rst_req) begin rst_req <= !nreset_in; n <= '0; end
	else if (rst_ack || n[LIMIT]) begin nreset <= 1'b0; n <= '0; end
	hurry <= rst_req && |n[LIMIT:HURRY];
end
endmodule
`default_nettype wire
