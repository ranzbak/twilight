// Minimig autoconfig logic

module minimig_autoconfig #(
	parameter TOCCATA_SND = 1'b0, // Toccata sound card enabled?
	// Third Zorro-III RAM board.  With this 0 the chain skips straight from
	// the ZIII board(s) to the Toccata card or to the NULL terminator, using
	// the same acdevice values the 0x44 handler already uses -- no new
	// mechanism.  A board that is autoconfigured but has no memory behind it
	// would corrupt the OS free list, so this is 0 whenever nothing answers
	// at that board's address.
	parameter Z3RAM3 = 1'b1,
	// The third ZIII board is the DDR3 fast RAM board (16 MB) rather than the
	// "leftover SDRAM" board (2/4 MB).  Changes what the ROM advertises and
	// stops the first ZIII board's handler rewriting the size nibble.  The
	// base address the OS assigns is latched either way and published as
	// z3ram3_base, because the decode in TG68K.vhd has to follow the OS
	// rather than guess -- guessing is what broke this board before
	// (findings/ddr3/z3ram3-on-ddr3-plan.md, supersedes design.md D8).
	parameter Z3RAM3_DDR3 = 1'b0,
	parameter Z3RAM3_DDR3_LOG2 = 24, // the DDR3 board's size (Autoconfig_ROM)
	// The RTG video memory is on the DDR3 (findings/rtg-review/rtg-ddr3.md):
	// the first ZIII board is always the RTG card (z3ram_rtg must be 1), and
	// the SDRAM Zorro III board is offered as plain fast RAM LAST, after the
	// DDR3 board (the OS allocates from boards in the order they were
	// configured), in board 2's place (board 2 itself is for 64 MB SDRAM
	// platforms, ram_64meg must be 0).  Its base is latched as z3ram2_base.
	parameter RTG_DDR3 = 1'b0,
	// More DDR3 boards after the third ZIII board (Z3RAM3_DDR3 only), each
	// half the size of the one before, all at acdevice 011 (ddr_idx counts
	// them): product $11, manufacturer $1399, serials 5..7.  0..3; with
	// Z3RAM3_DDR3_LOG2 = 27, 3 gives 128+64+32+16 MB.  TG68K.vhd
	// (z3_ddr3_decode) decodes them against z3ram3x_base.
	parameter Z3RAM3_EXTRA = 0,
	// The A2065 network card (rtl/net/a2065.v), Zorro II, last in the chain, at
	// acdevice 100.  Its ROM nibbles come from the card (net_rom), as the serial
	// number is the MAC address; the Zorro III Ethernet entry at 'h100 of the
	// ROM, which no build ever offered, stays unread.
	// It must not get a base in $EC0000-$EFFFFF: TG68K.vhd (sel_audio) sends that to
	// the SDRAM.  With the Toccata the only Zorro II I/O boards, they get $E90000 and $EA0000.
	parameter NET_A2065 = 1'b0
) (
	input clk,
	input clk7_en,
	input reset,
	input [8:1] address_in, //cpu address bus input
	output [15:0] data_out,
	input [15:0] data_in,
	input   rd,                 //cpu read
	input   hwr,                //cpu high write
	input   lwr,                //cpu low write
	input sel,
	input [1:0] slowram_config,
	input   [1:0] fastram_config,
	// Offer ONLY the third Zorro-III board (the DDR3 fast RAM) to the OS:
	// skip the Zorro-II board and Zorro-III boards 1 and 2 entirely, so every
	// fast-RAM access the OS makes lands on the DDR3.  It exists to measure
	// that path on its own -- with the other boards in the chain the OS
	// allocates from whichever it likes and a benchmark says nothing about
	// which memory answered.  Only meaningful with Z3RAM3 = 1.
	input         ddr3_only,
	// The first Zorro-III board (16 MB of SDRAM) is the RTG card's video
	// memory: it is offered with its own product ID (0x12) and without the
	// add-to-memory-list flag, so the OS configures it but never allocates
	// from it, and minimig.card finds it with FindConfigDev.  Its place in
	// the chain, its base and its decode stay what they are; with ddr3_only
	// it is still offered (the DDR3 board then follows it).
	input         z3ram_rtg,
	// 8 MB of chip RAM lies at $200000-$7FFFFF: no Zorro II RAM board, the chain begins with the one after it
	input         chip8m,
	input m68020,
	input ram_64meg,
	output reg [5:0] board_configured,
	output reg [5:0] board_shutup,
	output wire [7:0] toccata_base_addr, // Base address for the cards
	input       [3:0] net_rom,           // NET_A2065: the card's ROM at address_in[6:1]
	output reg  [7:0] net_base_addr,     // ... and its base, A23-A16, valid with board_configured[5]
	// A31-A24 of the base the OS assigned to the third ZIII RAM board, valid
	// once board_configured[3] is set.  TG68K.vhd decodes that board against
	// this instead of assuming an address.
	output wire [7:0] z3ram3_base,
	output wire [7:0] z3ram2_base,   // A31-A24 of board 2 (RTG_DDR3: the SDRAM board)
	// Z3RAM3_EXTRA: A31-A24 of extra DDR3 board k (1..3) at [8k-1:8k-8], and
	// its configured bit at [k-1]
	output reg [23:0] z3ram3x_base,
	output reg  [2:0] z3ram3x_cfg,
	output reg autoconfig_done
);

// IO base for cards
reg [7:0] board_base_addr [0:4];
assign toccata_base_addr = board_base_addr[4];
assign z3ram3_base       = board_base_addr[3];
assign z3ram2_base       = board_base_addr[2];

reg [2:0] acdevice;
// A Zorro III PIC that configures in the Zorro II configuration block is given
// its base address with *two* writes (Zorro III spec 8.2, register 44/48):
// register 44 takes A31-A24 and register 48 takes A23-A16, and the ordering
// table lists 44 first.  This block acts on the 44 write, so the 48 write that
// follows arrives after acdevice has already moved on and would be taken as the
// configuration of the *next* device -- with TOCCATA_SND and Z3RAM3 = 0 that
// next device is the Toccata card, which was then silently configured at base
// $00 and never offered to the OS at all.  No real board can be configured
// before the OS has read its ROM, so a base-address write at 48 that arrives
// with no configuration-space read in between is always such a leftover.
reg z3_base_wr;
// What follows the third ZIII RAM board in the chain: the Toccata card if it is
// enabled, otherwise the NULL device that terminates autoconfig.  Also used
// directly when Z3RAM3 = 0 and that board is skipped altogether.
wire [2:0] ac_last = (NET_A2065 == 1'b1) ? 3'b100 : 3'b111;
wire [2:0] ac_after_z3ram3 = (TOCCATA_SND == 1'b1) ? 3'b101 : ac_last;

// The device the chain moves to once the OS is done with the current one --
// whether that is because the board was configured (register 44/48) or because
// it was told to shut up (register 4C).  Kept in one place so the two paths
// cannot drift apart.
function [2:0] ac_next;
	input [2:0] dev;
	begin
		case(dev)
			3'b000  : ac_next = (&fastram_config & m68020) ? 3'b001 : 3'b111; // ZII RAM -> ZIII RAM
			// RTG_DDR3: RTG card -> DDR3 board -> SDRAM board (not with ddr3_only)
			3'b001  : ac_next = RTG_DDR3 ? (Z3RAM3 ? 3'b011 : ddr3_only ? ac_after_z3ram3 : 3'b010)
			                  : ddr3_only ? (Z3RAM3 ? 3'b011 : ac_after_z3ram3)
			                              : (ram_64meg ? 3'b010 : (Z3RAM3 ? 3'b011 : ac_after_z3ram3));
			3'b010  : ac_next = (Z3RAM3 && !RTG_DDR3) ? 3'b011 : ac_after_z3ram3;
			3'b011  : ac_next = (RTG_DDR3 && !ddr3_only) ? 3'b010 : ac_after_z3ram3;
			3'b100  : ac_next = 3'b111; // ETH
			3'b101  : ac_next = ac_last; // Toccata
			default : ac_next = 3'b111; // unused / NULL: stay on the terminator
		endcase
	end
endfunction
reg [3:0] ramsize;
// which DDR3 board acdevice 011 is offering (0 = the third ZIII board itself)
localparam [1:0] XB = Z3RAM3_DDR3 ? Z3RAM3_EXTRA : 0;
reg [1:0] ddr_idx;
wire ddr_more = acdevice == 3'b011 && ddr_idx != XB;  // another DDR3 board follows
wire [8:0] roma_rd;
reg [8:0] roma_wr;
wire [3:0] rom_q;
reg rom_we;

assign roma_rd[5:0] = address_in[6:1];
// (the RTG variant of the first ZIII board is a ROM entry of its own, at the
// unused device index 110)
// RTG_DDR3: board 2 is the SDRAM board, offered with the first ZIII board's
// fast RAM entry
assign roma_rd[8:6] = (acdevice == 3'b001 && z3ram_rtg) ? 3'b110 :
                      (acdevice == 3'b010 && RTG_DDR3)  ? 3'b001 : acdevice;
// the extra DDR3 boards are board 3's ROM image with their own size code
// (register 00) and serial (register 24, complemented)
wire       ddr_x = acdevice == 3'b011 && ddr_idx != 2'd0;
wire [3:0] rom_x = ddr_x && roma_rd[5:0] == 6'h01 ? Z3RAM3_DDR3_LOG2 - 24 - ddr_idx :
                   ddr_x && roma_rd[5:0] == 6'h13 ? ~(4'd4 + ddr_idx) : rom_q;
wire [3:0] rom_n = (NET_A2065 && acdevice == 3'b100) ? net_rom : rom_x;
assign data_out = sel ? {rom_n,12'hfff} : 16'h0000;

Autoconfig_ROM #(
	.Z3RAM3_DDR3(Z3RAM3_DDR3),
	.Z3RAM3_DDR3_LOG2(Z3RAM3_DDR3_LOG2)
) acrom
(
	.clk(clk),
	.a_read(roma_rd),
	.a_write(roma_wr),  // We only write to change the size of the ZII RAM board
	.we(rom_we),
	.d(ramsize),
	.q(rom_q)
);

reg init;

integer loop;
always @(posedge clk)
begin
	rom_we<=1'b0;

	if(reset) begin
		init<=1'b1;
		board_configured<=6'b000000;
		board_shutup<=6'b000000;
		net_base_addr<=8'h00;
		acdevice<=3'b000;
		roma_wr<=9'h001;
		ramsize<=4'b1111; // disabled
		autoconfig_done<=1'b0;
		z3_base_wr<=1'b0;
		ddr_idx<=2'd0;
		z3ram3x_base<=24'h0;
		z3ram3x_cfg<=3'b000;

		// board_base_addr is [0:4]; entry 4 is the Toccata base that gary.v
		// compares against A23-A16, so it has to be cleared too.
		for (loop = 0; loop < 5; loop = loop + 1) begin
			board_base_addr[loop] <= 8'h00;
		end
	end else begin



		if(init)
		begin
			case(fastram_config)
				2'b00 : ramsize <= 4'b1111;  // don't care, disabled
				2'b01 : ramsize <= 4'b0110; // 2 Meg
				2'b10 : ramsize <= 4'b0111; // 4 Meg
				2'b11   : ramsize <= 4'b0000;  // 8 Meg
			endcase
			roma_wr[8:0] <= 9'h001; // Write address for modifying size of ZII RAM.
			rom_we<=1'b1;

			// Either 1st board (ZII fast RAM) or null board if RAM is disabled.
			// With ddr3_only the chain starts at the third ZIII board instead,
			// so the ZII board and ZIII boards 1 and 2 are never offered and
			// their board_configured bits stay clear -- which is what gates
			// their address decodes in TG68K.vhd.
			if (ddr3_only && Z3RAM3)
				acdevice <= z3ram_rtg ? 3'b001 : 3'b011;
			else if (chip8m)
				acdevice <= ac_next(3'b000);
			else
				acdevice <= |fastram_config ? 3'b000 : 3'b111;
			init<=1'b0;
		end
		else
		begin
			if(clk7_en && sel)
				autoconfig_done <= (acdevice==3'b111) ? 1'b1 : 1'b0;

			// Any read of the configuration space means the OS has moved on
			// to the next board, so the next 48 write is that board's own.
			if(clk7_en && sel && !(lwr|hwr))
				z3_base_wr <= 1'b0;

			if(clk7_en && sel && (lwr|hwr))
			begin
				case({address_in,1'b0})
					9'h048 : if(!z3_base_wr) begin  // Zorro II configures at 48
						case(acdevice)
							3'b000 : begin // ZII RAM
								board_configured[0] <= 1'b1;
								acdevice<=ac_next(acdevice); // ZIII RAM next, or the NULL device
							end
							3'b101: begin // Toccata sound card
								board_configured[4] <= 1'b1;
								acdevice<=ac_next(acdevice); // the network card, or the NULL device to terminate the chain
								board_base_addr[4] <= data_in[7:0]; // Store Toccata base address
							end
							3'b100 : if (NET_A2065) begin // A2065 network card
								board_configured[5] <= 1'b1;
								acdevice <= ac_next(acdevice);
								net_base_addr <= data_in[15:8]; // the even address' byte lane
							end
							default :
								;
						endcase
					end
					9'h044 : begin // Zorro III configures at 44 if in ZIII space, should be 48 in ZII space but seems to configure twice?
						case(acdevice)
							3'b001 : begin // ZIII RAM
								board_configured[1] <= 1'b1;
								z3_base_wr <= 1'b1;
								// The third ZIII board's logical size follows the
								// leftover SDRAM actually available.  When that board
								// is the DDR3 one its size is fixed in the ROM (16 MB,
								// see Autoconfig_ROM), so leave the nibble alone --
								// rewriting it here would offer 16 MB of DDR3 with a
								// 2 or 4 MB logical size.
								if (!Z3RAM3_DDR3) begin
									roma_wr[8:6] <= 3'b011; // Third ZIII entry
									roma_wr[5:0] <= 6'h05;  // Write address for modifying size of 2nd ZIII RAM.
									ramsize <= |slowram_config ? 4'b1000 : 4'b0111; // 2 meg or 4 meg
									rom_we<=1'b1;
								end
								// skip straight to 3'b011 on 32 meg platforms
								acdevice<=ac_next(acdevice);
//                              acdevice<=3'b011; // Ethernet after ZIII RAM
							end
							3'b010 : begin // ZIII RAM 2 - 2nd 32 meg on 64 meg platforms (RTG_DDR3: the SDRAM board)
								board_configured[2] <= 1'b1;
								z3_base_wr <= 1'b1;
								board_base_addr[2] <= data_in[15:8];
								acdevice<=ac_next(acdevice);
							end
							3'b011 : begin // ZIII RAM 3 - leftover SDRAM, or the DDR3 board(s).
								z3_base_wr <= 1'b1;
								// Latch the base the OS picked.  A Zorro III PIC
								// configuring in the Zorro II configuration block takes
								// A31-A24 from register 44 (ZIII spec 8.2), which is the
								// upper data byte; a 68k byte write to the even address
								// $44 drives the same byte there too.  TG68K.vhd decodes
								// this board against this value, so the OS is followed
								// rather than second-guessed.
								if (ddr_idx == 2'd0) begin
									board_configured[3] <= 1'b1;
									board_base_addr[3] <= data_in[15:8];
								end else begin
									z3ram3x_cfg[ddr_idx - 2'd1] <= 1'b1;
									z3ram3x_base[8*ddr_idx - 1 -: 8] <= data_in[15:8];
								end
								if (ddr_more) ddr_idx <= ddr_idx + 2'd1;
								else          acdevice<=ac_next(acdevice);
							end
							3'b100 : if (!NET_A2065) begin // ETH (the A2065 is Zorro II: register 48)
								board_configured[3] <= 1'b1;
								z3_base_wr <= 1'b1;
								acdevice<=3'b111; // NULL device to terminate the chain
							end
							default:
								;
						endcase
					end
					9'h04c : begin // Zorro II / III shut up register (ec_Shutup, spec 8.2)
						// A board that is told to shut up has to stop answering
						// in the configuration space just as a configured one
						// does, and the chain has to move on to the next board.
						// Without the advance the OS keeps being offered the
						// same board forever and autoconfig never terminates --
						// the ZII RAM board and the Toccata both advertise
						// NOSHUTUP clear, so the OS is allowed to do this.
						case(acdevice)
							3'b000: board_shutup[0] <= 1'b1; // ZII RAM
							3'b001: board_shutup[1] <= 1'b1; // ZIII RAM
							3'b010: board_shutup[2] <= 1'b1; // ZIII RAM 2
							3'b011: board_shutup[3] <= 1'b1; // ZIII RAM 3
							3'b100: if (NET_A2065) board_shutup[5] <= 1'b1; // A2065
							        else board_shutup[3] <= 1'b1; // ETH (shares bit 3 with the 44 handler)
							3'b101: board_shutup[4] <= 1'b1; // Toccata sound card
							default:
								;
						endcase
						// Same successor the 44/48 handlers would have picked.
						if (ddr_more) ddr_idx <= ddr_idx + 2'd1;
						else          acdevice<=ac_next(acdevice);
					end
				endcase
			end
		end
	end
end


endmodule
