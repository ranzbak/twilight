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
//   rst_req, rst_ack    a reset that writes the dirty lines of the data    //
//              cache first; until the reset logic uses them (the core's    //
//              task T040) a keyboard reset loses such lines                //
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

	// the regions the core may cache; TG68K.vhd's cz3_*/cz2_ena/cslow_cfg
	input  wire         z2ram_ena,
	input  wire   [4:0] z3ram_base0,
	input  wire         z3ram_ena0,
	input  wire  [15:0] z3ram_blk,
	input  wire   [7:0] z3ram_base2,
	input  wire         z3ram_ena2,
	input  wire         ichip_ena,
	input  wire   [1:0] slow_cfg,
	input  wire         z3ram_rtg,

	// a chipset write to chip RAM: one clock, with its address
	input  wire         snoop_stb,
	input  wire  [31:0] snoop_addr,

	// TG68K.vhd's m_* channel
	output wire         mem_req,
	output wire         mem_write,
	output wire         mem_instr,
	output wire   [1:0] mem_size,
	output wire         mem_line,
	output wire  [31:0] mem_addr,
	output wire  [31:0] mem_wdata,
	output wire   [2:0] mem_fc,
	input  wire         mem_ack,
	input  wire         mem_burst,
	input  wire  [31:0] mem_rdata,

	input  wire   [2:0] ipl_n,          // active low, as the pins are
	output wire         nresetout,
	output wire  [31:0] vbr_out,
	output wire         cache_maint,
	output wire         debug_halted,
	output wire  [31:0] debug_pc
);

// ipl_n comes from the chipset's logic on dll_28: one register, so its route
// is not part of a path in the core.
logic [2:0] ipl_r;
always_ff @(posedge clk) ipl_r <= ipl_n;

ap68080 core (
	.clk          (clk),
	.rst_n        (nreset),
	.rst_req      (1'b0),               // T040: a keyboard reset asks for the dirty lines first
	.rst_ack      (),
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
	.cacr_out     (),
	.vbr_out      (vbr_out),
	.nresetout    (nresetout),
	.cache_maint  (cache_maint),
	.debug_halted (debug_halted),
	.debug_pc     (debug_pc),
	.debug_fe     ()
);

endmodule
`default_nettype wire
