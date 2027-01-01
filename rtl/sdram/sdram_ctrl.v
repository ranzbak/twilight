`timescale 1ns / 1ns
//////////////////////////////////////////////////////////////////////////////
//////////////////////////////////////////////////////////////////////////////
//                                                                          //
// Copyright (c) 2009/2011 Tobias Gubener                                   //
// Subdesign fAMpIGA by TobiFlex                                            //
//                                                                          //
// This source file is free software: you can redistribute it and/or modify //
// it under the terms of the GNU General Public License as published        //
// by the Free Software Foundation, either version 3 of the License, or     //
// (at your option) any later version.                                      //
//                                                                          //
// This source file is distributed in the hope that it will be useful,      //
// but WITHOUT ANY WARRANTY; without even the implied warranty of           //
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the            //
// GNU General Public License for more details.                             //
//                                                                          //
// You should have received a copy of the GNU General Public License        //
// along with this program.  If not, see <http://www.gnu.org/licenses/>.    //
//                                                                          //
//////////////////////////////////////////////////////////////////////////////
//////////////////////////////////////////////////////////////////////////////


module sdram_ctrl #(
    // R11 write combining (findings/rtg-review/r11-write-combining.md): CPU
    // writes to SDRAM banks 1-3 are combined into 16-byte lines and written
    // up to a whole line per slot.  0 = the controller as before.
    parameter WCOMB = 1,
    // R8 blitter line port (findings/rtg-review/r8-blitter.md): reads in the
    // lowest-priority place of both slots, writes through the R11 drain
    // buffer, cache snoop for its writes.  Needs WCOMB.  0 = the bl_* port is
    // ignored and the controller is the one without it.
    parameter BLIT = 0,
    // 0: cpu_cache_new without its storage (see there)
    parameter WAYS = 1
) (
    // system
    input  wire           sysclk,
    input  wire           clk7_en,
    input  wire           reset_in,
    input  wire           cache_rst,
    input  wire           cache_inhibit,
    input  wire           cacheline_clr,
    input  wire [  4-1:0] cpu_cache_ctrl,
    output wire           reset_out,
    // Chipset DMA write snoop, brought out for a CPU with its own data cache
    // (the AP68040's cache_snoop_*).  These are the same signals this module
    // already feeds to its internal cpu_cache_new, in the same clock domain;
    // nothing here changes for a CPU that does not use them.
    output wire           snoop_stb_out,
    output wire [ 32-1:0] snoop_addr_out,
    // sdram
    (* IOB="FORCE" *)
    output reg  [ 13-1:0] sdaddr,
    (* IOB="FORCE" *)
    output wire [  4-1:0] sd_cs,
    (* IOB="FORCE" *)
    output reg  [  2-1:0] ba,
    (* IOB="FORCE" *)
    output wire           sd_we,
    (* IOB="FORCE" *)
    output wire           sd_ras,
    (* IOB="FORCE" *)
    output wire           sd_cas,
    (* IOB="FORCE" *)
    output reg  [  2-1:0] dqm,
    // (* IOB="FORCE" *)
    inout       [ 16-1:0] sdata,
    // host
    input  wire [ 32-1:0] hostWR,
    input  wire [ 24-1:2] hostAddr,
    input  wire           hostce,
    input  wire           hostwe,
    input  wire [ 4-1:0 ] hostbytesel,
    output wire [ 16-1:0] hostRD,
    output wire           hostena,
    // chip
    input  wire    [23:1] chipAddr,
    input  wire           chipL,
    input  wire           chipU,
    input  wire           chipL2,
    input  wire           chipU2,
    input  wire           chipRW,
    input  wire           chip_dma,
    input  wire [ 16-1:0] chipWR,
    input  wire [ 16-1:0] chipWR2,
    output reg  [ 16-1:0] chipRD,
    output wire [ 48-1:0] chip48,
    // RTG
    input wire     [25:0] rtgAddr,
    input wire            rtgce,
    output wire           rtgfill,
    output wire    [15:0] rtgRd,
    // Audio
    input wire     [23:0] audAddr,   // bank 0, or 1: chip RAM above 2 MB (chip8m)
    input wire            audce,
    output wire           audfill,
    output wire    [15:0] audRd,
    // cpu -- the unit port (Stage E2 Task 3): at most two consecutive words
    // inside one 16-byte line, one byte select per byte.  See cpu_cache_new.v.
    input  wire           cpu_req,
    input  wire           cpu_we,
    input  wire           cpu_ir,
    input  wire    [25:1] cpu_wadr,
    input  wire [  4-1:0] cpu_bs,
    input  wire [ 32-1:0] cpu_wdat,
    output wire [ 32-1:0] cpu_rdat,
    output reg            enaWRreg,
    output reg            ena7RDreg,
    output reg            ena7WRreg,
    output wire           cpu_ack,
    output wire           cpu_hit,
    // R8 blitter (BLIT), through rtl/rtg/rtg_blit_sdram.v: SDRAM line addresses
    input  wire           bl_rd_req,      // bl_rd_adr stable while high, and the clock before
    input  wire [25:4]    bl_rd_adr,
    output reg            bl_rd_ack,      // pulse: slot taken
    output wire           bl_rd_valid,    // 8 words, word 0 first
    output wire [15:0]    bl_rd_dat,
    input  wire           bl_wr_req,
    input  wire [25:4]    bl_wr_adr,
    input  wire [127:0]   bl_wr_dat,      // word k at [16k+15:16k]
    input  wire [15:0]    bl_wr_dqm,      // word k {U,L} at [2k+1:2k], active low
    output reg            bl_wr_ack = 1'b0, // pulse: in the drain buffer
    input  wire           bl_fence,       // the blit starts: earlier CPU writes first
    output wire           bl_fence_ok,
    output wire           bl_wr_idle,     // every blitter line written, caches updated
    // Natty's fence, as ddr3_fastram's: a clock with wr_took, then one with wr_sent: the CPU's earlier writes to banks 1-3 come before a new read
    output wire           wr_took,        // no line open in cpu_cache_new, or it leaves now
    output wire           wr_sent,        // the drain buffer is empty
    input  wire           wr_push         // the open line shall leave now, whatever still comes for it
);


//// parameters ////

// Refresh interval; 60ms
// With 13 bit row address we need to visit 8192 rows every 60ms
// So 136534 refreshes per second.
// The SDRAM controller completes each round at 7.09MHz
// so refresh must happen at least every 51 rounds.

localparam REFRESHSCHEDULE = 'd51-1;

localparam [2:0]
REFRESH = 0,
CHIP = 1,
CPU_READCACHE = 2,
CPU_WRITECACHE = 3,
HOST = 4,
RTG = 5,
AUDIO = 6,
IDLE = 7;

localparam [3:0]
ph0 = 0,
ph1 = 1,
ph2 = 2,
ph3 = 3,
ph4 = 4,
ph5 = 5,
ph6 = 6,
ph7 = 7,
ph8 = 8,
ph9 = 9,
ph10 = 10,
ph11 = 11,
ph12 = 12,
ph13 = 13,
ph14 = 14,
ph15 = 15;

// all possible commands
localparam CMD_INHIBIT         = 4'b1111;
localparam CMD_NOP             = 4'b0111;
localparam CMD_ACTIVE          = 4'b0011;
localparam CMD_READ            = 4'b0101;
localparam CMD_WRITE           = 4'b0100;
localparam CMD_BURST_TERMINATE = 4'b0110;
localparam CMD_PRECHARGE       = 4'b0010;
localparam CMD_AUTO_REFRESH    = 4'b0001;
localparam CMD_LOAD_MODE       = 4'b0000;

//// local signals ////
reg  [ 4-1:0] initstate;
reg  [ 2-1:0] slot1_dqm;
reg  [ 2-1:0] slot1_dqm2;
reg  [ 2-1:0] slot2_dqm;
reg  [ 2-1:0] slot2_dqm2;
reg           init_done;
reg  [26-1:0] slot1_addr;
reg  [26-1:0] slot2_addr;
// The DQ pins' three registers sit in each pin's IOB (Xilinx; other tools ignore IOB):
// read capture, write data and output enable.  A fabric flop's pad delay changes with
// placement, an IOB flop's does not.  The enable is one active-low copy per pin (the
// IOB T flop drives one OBUFT, without an inverter); keep stops synthesis merging them.
(* IOB = "TRUE" *)
reg  [16-1:0] sdata_reg;
(* IOB = "TRUE" *)
reg  [16-1:0] sdata_out;
(* IOB = "TRUE", keep = "true" *)
reg  [16-1:0] sdata_oe_n = 16'hFFFF;
reg  [26-1:2] zmAddr;
wire          ccache_fill;
wire          ccachehit;
//reg  [ 8-1:0] hostslot_cnt;
reg  [ 8-1:0] reset_cnt;
reg           reset;
reg           reset_sdstate;
reg           clk7_enD;
reg  [ 9-1:0] refreshcnt;
reg           refresh_pending;
reg  [ 4-1:0] sdram_state;
reg           at_ph1;         // sdram_state == ph1, as a register of its own
reg           snoop_act;
// Brought out for a CPU with its own data cache; cpu_cache_new takes the low
// 26 bits of the same address.
//
// REGISTERED on the way out, unlike the copy cpu_cache_new gets.  chipAddr is
// combinational from the CPU address, and a CPU with its own cache is on the
// far side of the die: taking the tap raw made a path from the wrapper's
// address register, out through minimig, through here and back into the
// AP68040's cache tag RAM -- 14 logic levels and every one of the 18 setup
// failures in the first AP040 build (-0.436 ns).  A snoop invalidate arriving
// one cycle later is harmless: the CPU only advances on clkena, once every
// four cycles.  cpu_cache_new keeps the unregistered pair it has always had,
// so nothing changes for the TG68K.
reg           snoop_stb_r;
reg  [32-1:0] snoop_addr_r;
always @ (posedge sysclk) begin
    snoop_stb_r  <= #1 snoop_act;
    snoop_addr_r <= #1 {6'd0, slot1_addr};
end
assign snoop_stb_out  = snoop_stb_r;
// slot1_addr is where this round writes: {chipAddr[22:1], 1'b0}, taken at ph0 and held
// past ph3, where snoop_act is looked at.  From a register, so that Agnus's
// address logic is not in this path as well (-0.57 ns with the AP68080).
assign snoop_addr_out = snoop_addr_r;
// writebuffer
reg           slot1_write;
reg           slot2_write;
reg  [ 3-1:0] slot1_type = IDLE;
reg  [ 3-1:0] slot2_type = IDLE;
reg  [ 2-1:0] slot1_bank;
reg  [ 2-1:0] slot2_bank;
wire          cache_req;
wire          readcache_fill;
reg           cache_fill_1;
reg           cache_fill_2;
reg  [16-1:0] chip48_1;
reg  [16-1:0] chip48_2;
reg  [16-1:0] chip48_3;
wire          writebuffer_req;
wire [26-1:1] writebufferAddr;
wire [16-1:0] writebufferWR;
reg  [16-1:0] writebufferWR_reg;
wire [ 2-1:0] writebuffer_dqm;
wire [16-1:0] writebufferWR2;
reg  [16-1:0] writebufferWR2_reg;
wire [ 2-1:0] writebuffer_dqm2;
reg           writebuffer_hold;
// R11: combined line from cpu_cache_new, and the drain buffer that writes it
wire          wc_req;
wire [26-1:4] wc_adr;
wire [128-1:0] wc_dat;
wire [ 16-1:0] wc_dqm;
reg           wc_ack;
reg           slot1_line;     // this slot writes the drain buffer (until the next allocation)
reg           slot2_line;
reg           slot1_dr;       // ... and still has free cycles and words to write
reg           slot2_dr;
// The drain buffer: one line {address, 8 words, dqm per word}, from
// cpu_cache_new's combining buffer (R8: from anything that makes lines).  It
// is written in slot 1 or slot 2, as many words as the slot's free command
// and DQ cycles allow (the table at the end of this file), skipping words
// with no byte enabled, auto precharge on the slot's last word.  A line that
// does not fit keeps its request and takes another slot.
reg           dr_pend;        // words left to write
reg           dr_req;         // dr_pend, but rising a clock later: the registered
                              // bank checks have seen dr_adr before the arbiter does
reg  [26-1:4] dr_adr;
reg  [16-1:0] dr_d [0:7];
reg  [ 2-1:0] dr_m [0:7];     // dqm per word, 1 = byte not written
reg  [ 8-1:0] dr_left;        // words not yet written
reg  [ 3-1:0] dr_sel;         // the lowest of them
reg           dr_multi;       // more than one left
reg           dr_few;         // four or fewer left: fits a slot 2
reg  [16-1:0] dr_word;        // dr_d[dr_sel], registered for the DQ IOB flops
reg  [ 2-1:0] dr_wm;          // dr_m[dr_sel]
// R8: the blitter (r8-blitter.md)
wire          wc_open;        // cpu_cache_new's combining line holds bytes
reg           slot1_blt;      // this slot reads for the blitter (bl_rd_valid)
reg           slot2_blt;
reg           snp_pend = 1'b0; // a blitter line's cache snoop is still to run
reg           snp_run = 1'b0;  // ... and runs in this round's ph5..ph13
reg           snp_act = 1'b0;  // one beat: ph5, ph7, ph9, ph11
reg           bl_clr = 1'b0;   // a blitter line: the line buffer goes
reg           dr_order = 1'b0; // the drain holds a line the blitter must not read past
reg           bl_rq_d = 1'b0;
wire [3:0]    snp_ph = sdram_state - 4'd6;
wire [1:0]    snp_i = snp_ph[2:1];                    // beat (longword) 0..3
wire          snp_sel = BLIT != 0 && snp_run;

// Registered CPU address.  With the unit port the request is a level held
// until the acknowledge, so this is simply one cycle behind cpu_req rising.
reg  [26-1:1] cpuAddr_r;

reg     [3:0] sd_cmd; // current command sent to sd ram

// drive control signals according to current command
assign sd_cs  = {3'b111, sd_cmd[3]};
assign sd_ras = sd_cmd[2];
assign sd_cas = sd_cmd[1];
assign sd_we  = sd_cmd[0];

////////////////////////////////////////
// misc signals
////////////////////////////////////////

always @(posedge sysclk) cpuAddr_r <= cpu_wadr;

////////////////////////////////////////
// reset
////////////////////////////////////////

always @(posedge sysclk) begin
    if(!reset_in) begin
        reset_cnt       <= #1 8'b00000000;
        reset           <= #1 1'b0;
        reset_sdstate   <= #1 1'b0;
    end else begin
        if(reset_cnt == 8'b00101010) begin
            reset_sdstate <= #1 1'b1;
        end
        if(reset_cnt == 8'b10101010) begin
            if(sdram_state == ph15) begin
                reset       <= #1 1'b1;
            end
        end else begin
            reset_cnt     <= #1 reset_cnt + 8'd1;
            reset         <= #1 1'b0;
        end
    end
end

assign reset_out = init_done;


// RTG access

assign rtgRd=sdata_reg;
assign rtgfill=slot2_type==RTG ? cache_fill_2 : 1'b0;
assign audRd=sdata_reg;
assign audfill=slot1_type==AUDIO ? cache_fill_1 : 1'b0;

////////////////////////////////////////
// host access
////////////////////////////////////////

assign hostRD = sdata_reg;
assign hostena=slot1_type==HOST ? cache_fill_1 : 1'b0;

// map host processor's address space to 0x680000
always @ (*) begin
    zmAddr = {3'b000, ~hostAddr[22], ~hostAddr[21], hostAddr[20], ~hostAddr[19], hostAddr[18:2]};
end

////////////////////////////////////////
// cpu cache
////////////////////////////////////////

//// cpu cache ////
cpu_cache_new #(.WCOMB(WCOMB), .WAYS(WAYS)) cpu_cache (
    .clk              (sysclk), // clock
    .rst              (!reset || !cache_rst), // cache reset
    .cache_en         (1'b1), // cache enable
    .cpu_cache_ctrl   (cpu_cache_ctrl), // CPU cache control
    .cache_inhibit    (cache_inhibit), // cache inhibit
    .cacheline_clr    (cacheline_clr || bl_clr),
    .cpu_req          (cpu_req),
    .cpu_we           (cpu_we),
    .cpu_ir           (cpu_ir),
    .cpu_wadr         (cpu_wadr),
    .cpu_bs           (cpu_bs),
    .cpu_wdat         (cpu_wdat),
    .cpu_rdat         (cpu_rdat),
    .cpu_ack          (ccachehit),
  .cpu_hit          (cpu_hit),
    .sdr_dat_r        (sdata_reg), // sdram read data
    .sdr_read_req     (cache_req), // sdram read request from cache
    .sdr_read_ack     (readcache_fill), // sdram read acknowledge to cache
    .sdr_adr          (writebufferAddr),
    .sdr_dat_w        ({writebufferWR2, writebufferWR}),
    .sdr_dqm_w        ({writebuffer_dqm2, writebuffer_dqm}),
    .sdr_write_req    (writebuffer_req),
    .sdr_write_ack    (writebuffer_hold),
    .wc_rst           (!reset),
    .wc_req           (wc_req),
    .wc_adr           (wc_adr),
    .wc_dat           (wc_dat),
    .wc_dqm           (wc_dqm),
    .wc_ack           (wc_ack),
    .wc_open          (wc_open),
    .wc_push          (wr_push),
    // snoop: the chipset's writes (ph3/ph4), and R8's blitter lines (four
    // longword beats act ph6/8/10/12, SNOOP ph7..ph13, from the drain buffer;
    // snp_sel a register, on from ph5: the tag RAM read for an act in cycle T
    // takes snoop_adr of T-1, and ph4 is the chip snoop's own SNOOP cycle)
    .snoop_act        (snoop_act || snp_act), // snoop act (write only - just update existing data in cache)
    .snoop_adr        (snp_sel ? {dr_adr, snp_i, 2'b00} : {1'b0, chipAddr, 1'b0}), // snoop address (chip: unregistered, as before)
    .snoop_dat_w      (snp_sel ? {dr_d[{snp_i, 1'b1}], dr_d[{snp_i, 1'b0}]} : {chipWR2, chipWR}), // snoop write data
    .snoop_bs         (snp_sel ? ~{dr_m[{snp_i, 1'b1}], dr_m[{snp_i, 1'b0}]} : {!chipU2, !chipL2, !chipU, !chipL})
);

assign cpu_ack = ccachehit;
assign bl_rd_valid = BLIT != 0 && ((slot1_blt && cache_fill_1) || (slot2_blt && cache_fill_2));
assign bl_rd_dat   = sdata_reg;
assign readcache_fill = (cache_fill_1 && slot1_type == CPU_READCACHE) || (cache_fill_2 && slot2_type == CPU_READCACHE);

//// chip line read ////
always @ (posedge sysclk) begin
    if(slot1_type == CHIP) begin
        case(sdram_state)
            ph9  : chipRD   <= #1 sdata_reg;
            ph10 : chip48_1 <= #1 sdata_reg;
            ph11 : chip48_2 <= #1 sdata_reg;
            ph12 : chip48_3 <= #1 sdata_reg;
            default: ;
        endcase
    end
end

assign chip48 = {chip48_1, chip48_2, chip48_3};



////////////////////////////////////////
// SDRAM control
////////////////////////////////////////

//// clock mangling ////
always @ (posedge sysclk) begin
    clk7_enD <= clk7_en;
end

//// read data reg ////
always @ (posedge sysclk) begin
    sdata_reg <= #1 sdata;
end

//// write / read control ////
// The phase list itself lives in rtl/sdram/cpu_enable_cadence.v -- ONE source,
// shared with sim/ddr3_cpu, which does not compile this module and used to
// hand-copy the cadence (and got it wrong).  That module is combinational and
// gives the NEXT value of each enable from the current phase; the registers
// below are exactly where they always were, so the timing is unchanged.
wire cadence_ena_cpu;
wire cadence_ena7rd;
wire cadence_ena7wr;

cpu_enable_cadence cadence (
    .phase   (sdram_state    ),   // LATENCY=3
    .ena_cpu (cadence_ena_cpu),
    .ena7rd  (cadence_ena7rd ),
    .ena7wr  (cadence_ena7wr )
);

always @ (posedge sysclk) begin
    if(!reset_sdstate) begin
        enaWRreg      <= #1 1'b0;
        ena7RDreg     <= #1 1'b0;
        ena7WRreg     <= #1 1'b0;
    end else begin
        enaWRreg      <= #1 cadence_ena_cpu;
        ena7RDreg     <= #1 cadence_ena7rd;
        ena7WRreg     <= #1 cadence_ena7wr;
    end
end


//// init counter ////
always @ (posedge sysclk) begin
    if(!reset) begin
        initstate <= #1 {4{1'b0}};
        init_done <= #1 1'b0;
    end else begin
        case(sdram_state) // LATENCY=3
            ph15 : begin
                if(initstate != 4'b 1111) begin
                    initstate <= #1 initstate + 4'd1;
                end else begin
                    init_done <= #1 1'b1;
                end
            end
            default : begin
            end
        endcase
    end
end


//// sdram state ////
always @ (posedge sysclk) begin
    at_ph1 <= #1 (clk7_enD & ~clk7_en) || sdram_state == ph0;
    if(clk7_enD & ~clk7_en) begin
        sdram_state   <= #1 ph1;
    end else begin
        case(sdram_state) // LATENCY=3
            ph0     : sdram_state <= #1 ph1;
            ph1     : sdram_state <= #1 ph2;
            ph2     : sdram_state <= #1 ph3;
            ph3     : sdram_state <= #1 ph4;
            ph4     : sdram_state <= #1 ph5;
            ph5     : sdram_state <= #1 ph6;
            ph6     : sdram_state <= #1 ph7;
            ph7     : sdram_state <= #1 ph8;
            ph8     : sdram_state <= #1 ph9;
            ph9     : sdram_state <= #1 ph10;
            ph10    : sdram_state <= #1 ph11;
            ph11    : sdram_state <= #1 ph12;
            ph12    : sdram_state <= #1 ph13;
            ph13    : sdram_state <= #1 ph14;
            ph14    : sdram_state <= #1 ph15;
            default : sdram_state <= #1 ph0;
        endcase
    end
end


reg zatn;
reg cpu_reservertg;
reg cpu_slot1ok;
reg cpu_slot2ok;
wire cpu_drbank = WCOMB != 0 && (
       (dr_pend && dr_adr[24:23] == cpuAddr_r[24:23])
    || (wc_req  && wc_adr[24:23] == cpuAddr_r[24:23]));
wire bl_drbank = WCOMB != 0 && (
       (dr_pend && dr_adr[24:23] == bl_rd_adr[24:23])
    || (wc_req  && wc_adr[24:23] == bl_rd_adr[24:23]));
reg wb_reservertg;
reg wb_slot1ok;
reg wb_slot2ok;
reg rtg_slot2ok;
// The bank of the write checks: the waiting write's, and while none waits that of the address at the CPU's port, which is there a clock before its request.
// A write first seen in ph1 or ph9 was judged by the bank of the write before (C02, sim/sdram_bank).  With WCOMB the write buffer holds bank 0 only.
wire [1:0] wb_bank = writebuffer_req || WCOMB != 0 ? writebufferAddr[24:23] : cpuAddr_r[24:23];
// The scan-out's bank against slot 1's at ph9 itself, not a clock before: the
// last fill word of the previous burst (ph8) advances rtgAddr, and when that
// crosses into the other bank (the R4 stripe, or a 2 MB boundary) a stale
// check let slot 2 activate the bank slot 1 still had open (sim/rtg_vram).
wire rtg_slot2bank_ok = slot1_type == IDLE || slot1_bank != rtgAddr[24:23];
reg dr_reservertg;
reg dr_slot1ok;
reg dr_slot2ok;
reg bl_reservertg;
reg bl_slot1ok;
reg bl_slot2ok;
reg aud_slot1req;

always @(posedge sysclk) begin

    cpu_reservertg <= rtgce && cpuAddr_r[24:23]==rtgAddr[24:23] ? 1'b1 : 1'b0;
    // R11: no read of a bank with a combined line still to write (it may be the
    // line the read waited for; slot 2 can leave a line to slot 1, sim F2)
    cpu_slot1ok <= !zatn && !cpu_drbank && (slot2_type == IDLE || slot2_bank != cpuAddr_r[24:23]) ? 1'b1 : 1'b0;
    cpu_slot2ok <= !refresh_pending && !cpu_drbank && (|cpuAddr_r[24:23] // Reserve bank 0 for slot 1
        && (slot1_type == IDLE || slot1_bank != cpuAddr_r[24:23])) ? 1'b1 : 1'b0;

    wb_reservertg <= rtgce && wb_bank==rtgAddr[24:23] ? 1'b1 : 1'b0;
    wb_slot1ok <= !zatn && (slot2_type == IDLE || slot2_bank != wb_bank) ? 1'b1 : 1'b0;
    wb_slot2ok <= !refresh_pending && (|wb_bank // Reserve bank 0 for slot 1
        && (slot1_type == IDLE || slot1_bank != wb_bank)) ? 1'b1 : 1'b0;

    dr_reservertg <= rtgce && dr_adr[24:23]==rtgAddr[24:23] ? 1'b1 : 1'b0;
    dr_slot1ok <= !zatn && (slot2_type == IDLE || slot2_bank != dr_adr[24:23]) ? 1'b1 : 1'b0;
    // Slot 2 writes at most 4 words, and once it has the bank the next slot 1
    // cannot: a line would then drain 4 words a round for good.  So slot 2
    // takes a line only when slot 1 is busy this round, or when it fits.
    dr_slot2ok <= !refresh_pending && (|dr_adr[24:23]
        && (slot1_type == IDLE ? dr_few : slot1_bank != dr_adr[24:23])) ? 1'b1 : 1'b0;

    // R8 blitter reads: the CPU read's checks on the blitter's address (the
    // request is taken a clock after it rises, so these have seen it)
    bl_reservertg <= rtgce && bl_rd_adr[24:23]==rtgAddr[24:23] ? 1'b1 : 1'b0;
    // and R11's guard: no read of a bank with a combined line still to write
    // (dr_order covers the blitter's own lines and the fenced CPU line; this
    // covers a CPU line combined after the blit started)
    bl_slot1ok <= !bl_drbank && (slot2_type == IDLE || slot2_bank != bl_rd_adr[24:23]) ? 1'b1 : 1'b0;
    bl_slot2ok <= !refresh_pending && !bl_drbank && (|bl_rd_adr[24:23]
        && (slot1_type == IDLE || slot1_bank != bl_rd_adr[24:23])) ? 1'b1 : 1'b0;

    rtg_slot2ok <= !refresh_pending;   // and rtg_slot2bank_ok, at ph9

    //  zatn <= !(|hostslot_cnt) && hostce && (slot2_type==IDLE || slot2_bank!=2'b00);
    // Don't bother throttling the host CPU - it's already lowest priority.
    zatn <= hostce && (slot2_type==IDLE || slot2_bank!=2'b00);
    aud_slot1req <= slot1_type!=AUDIO && audce && !zatn && (slot2_type==IDLE || slot2_bank!={1'b0, audAddr[23]});
end

//// R11 drain buffer ////
// Free command and DQ cycles for a line write (pins = the cycle after the
// state named here; the full table is in the design note):
//   slot 1 (ACT ph2): ph4* ph5 ph6 ph7 if the previous slot 2 is not a read
//                     (its data is on ph0..ph7), ph8 ph10 ph11 always, ph12 if
//                     this round's slot 2 is not a read (its READ is on ph13).
//                     * not for the last word: a WRA on ph5 would start the
//                     precharge before tRAS.  Last WRA on ph13: the next ACT of
//                     the bank (ph18) is 44 ns later, tWR + tRP is 35-39 ns.
//   slot 2 (ACT ph10): ph15 if this round's slot 1 is not a read (its data runs
//                     to ph15), ph0 ph2 ph3 of the next round (ph2 is slot 1's
//                     ACT/REFRESH, ph5 its READ).  Last WRA on ph4: slot 2's
//                     next ACT (ph10) is 53 ns later.
wire slot1_rd = slot1_type != IDLE && slot1_type != REFRESH && !slot1_write;
wire slot2_rd = slot2_type != IDLE && !slot2_write;
wire dr_s1 = slot1_dr && (
       (sdram_state == ph4 && !slot2_rd && dr_multi)
    || ((sdram_state == ph5 || sdram_state == ph6 || sdram_state == ph7) && !slot2_rd)
    ||  sdram_state == ph8 || sdram_state == ph10 || sdram_state == ph11
    || (sdram_state == ph12 && !slot2_rd));
wire dr_s1_fin = sdram_state == ph12 || (sdram_state == ph11 && slot2_rd);
wire dr_s2 = slot2_dr && (
       (sdram_state == ph15 && !slot1_rd)
    ||  sdram_state == ph0 || sdram_state == ph2 || sdram_state == ph3);
wire dr_s2_fin = sdram_state == ph3;
wire dr_issue = dr_s1 || dr_s2;
// auto precharge: the line's last word, or the slot's last free cycle
wire dr_last = !dr_multi || (dr_s1 && dr_s1_fin) || (dr_s2 && dr_s2_fin);

// Two producers (R8): cpu_cache_new's combined line first, then the
// blitter's; neither while the last blitter line's cache snoop is pending
// (it reads dr_d and dr_m).
wire       dr_free = !dr_pend && !wc_ack && !bl_wr_ack && !(BLIT != 0 && snp_pend);
wire       wc_ld   = WCOMB != 0 && wc_req && dr_free;
wire       bl_ld   = BLIT != 0 && WCOMB != 0 && bl_wr_req && !wc_req && dr_free;
wire       dr_load = wc_ld || bl_ld;
wire       ld_cpu  = BLIT == 0 || wc_req;
wire [25:4]  ld_adr = ld_cpu ? wc_adr : bl_wr_adr;
wire [127:0] ld_dat = ld_cpu ? wc_dat : bl_wr_dat;
wire [15:0]  ld_dqm = ld_cpu ? wc_dqm : bl_wr_dqm;
wire [7:0] dr_newleft;
genvar dri;
generate for (dri = 0; dri < 8; dri = dri + 1) begin : g_dr
    assign dr_newleft[dri] = !(&ld_dqm[2*dri+1:2*dri]);
    always @(posedge sysclk) if (dr_load) begin
        dr_d[dri] <= #1 ld_dat[16*dri+15:16*dri];
        dr_m[dri] <= #1 ld_dqm[2*dri+1:2*dri];
    end
end endgenerate

function [2:0] lsb8(input [7:0] v);
    lsb8 = v[0] ? 3'd0 : v[1] ? 3'd1 : v[2] ? 3'd2 : v[3] ? 3'd3 :
           v[4] ? 3'd4 : v[5] ? 3'd5 : v[6] ? 3'd6 : 3'd7;
endfunction

wire [7:0] dr_left_nx = dr_issue ? dr_left & ~(8'd1 << dr_sel) : dr_left;
wire [7:0] dr_nx = dr_load ? dr_newleft : dr_left_nx;

always @(posedge sysclk) begin
    wc_ack      <= #1 wc_ld;
    bl_wr_ack   <= #1 bl_ld;
    if (dr_load) dr_adr <= #1 ld_adr;
    dr_left     <= #1 dr_nx;
    dr_sel      <= #1 lsb8(dr_nx);
    dr_multi    <= #1 |(dr_nx & (dr_nx - 8'd1));
    dr_few      <= #1 ({1'b0, dr_nx[0]} + dr_nx[1] + dr_nx[2] + dr_nx[3] + dr_nx[4] + dr_nx[5] + dr_nx[6] + dr_nx[7]) <= 4'd4;
    // (stale for the clock after a load, when no slot can have the line yet)
    dr_word     <= #1 dr_d[lsb8(dr_nx)];
    dr_wm       <= #1 dr_m[lsb8(dr_nx)];
    if (!reset) begin
        dr_pend <= #1 1'b0;
        dr_req  <= #1 1'b0;
    end else begin
        dr_pend <= #1 dr_load ? |dr_newleft : (dr_issue && !dr_multi) ? 1'b0 : dr_pend;
        dr_req  <= #1 (dr_issue && !dr_multi) ? 1'b0 : dr_pend;
    end
end

//// R8 blitter: ordering and cache snoop ////
// The fence: the line open in cpu_cache_new when the blit starts (if any) is
// older than the blit; it is done when there is none, or as it is loaded.
// dr_order marks a drain line the blitter's reads must not pass: its own, or
// the CPU's from the fence.  A blitter line is then written into the ways of
// cpu_cache_new that hold it, through the chip snoop port, four longword
// beats in ph6..ph13 (the chip snoop is ph3/ph4); the line buffer is cleared.
assign bl_fence_ok = !wc_open || wc_ld;
assign bl_wr_idle  = !dr_order && !snp_pend;
assign wr_took     = WCOMB != 0 ? !wc_open || wc_ld : !writebuffer_req || writebuffer_hold;
assign wr_sent     = WCOMB == 0 || !dr_pend;
wire   bl_rq       = BLIT != 0 && bl_rd_req && bl_rq_d && !dr_order;
always @(posedge sysclk) begin
    bl_rq_d <= #1 BLIT != 0 && bl_rd_req;
    bl_clr  <= #1 bl_ld;
    if (!reset || BLIT == 0) begin
        dr_order <= #1 1'b0;
        snp_pend <= #1 1'b0;
        snp_run  <= #1 1'b0;
        snp_act  <= #1 1'b0;
    end else begin
        if (bl_ld || (bl_fence && (wc_ld || dr_pend))) dr_order <= #1 1'b1;
        else if (!dr_pend)                              dr_order <= #1 1'b0;
        if (bl_ld) snp_pend <= #1 1'b1;
        else if (snp_run && sdram_state == ph13) snp_pend <= #1 1'b0;
        if (sdram_state == ph4) snp_run <= #1 snp_pend;
        else if (sdram_state == ph13) snp_run <= #1 1'b0;
        snp_act <= #1 snp_run && (sdram_state == ph5 || sdram_state == ph7
                                  || sdram_state == ph9 || sdram_state == ph11);
    end
end

//// sdram control ////
// Address bits will be allocated as follows:
// 24 downto 23: bank
// 22 downto 10: row
// 9 downto 1: column

// The chipset's request comes late: Agnus's whole bus decision is in front of it, in the two clocks before the end of
// ph1.  So ph1 chooses between all others as if there were none, and chip_slot at the end of this block overrides
// that; what a loser must not do (chip_rq) is guarded in the branches.  Nothing reads the chipset's inputs before ph1.
wire chip_rq   = !chip_dma || !chipRW;
wire chip_slot = at_ph1 && init_done && chip_rq;

genvar sdi;
generate for (sdi = 0; sdi < 16; sdi = sdi + 1) begin : g_sdata
    assign sdata[sdi] = sdata_oe_n[sdi] ? 1'bz : sdata_out[sdi];
end endgenerate

always @ (posedge sysclk) begin
    if(!reset) begin
        refresh_pending           <= #1 1'b0;
        slot1_type                <= #1 IDLE;
        slot2_type                <= #1 IDLE;
        slot1_line                <= #1 1'b0;
        slot2_line                <= #1 1'b0;
        slot1_dr                  <= #1 1'b0;
        slot2_dr                  <= #1 1'b0;
        slot1_blt                 <= #1 1'b0;
        slot2_blt                 <= #1 1'b0;
        writebuffer_hold          <= #1 1'b0; // a write that had its slot never comes now: the CPU could not write again (C03)
        slot2_write               <= #1 1'b0; // (slot 1's goes in ph1)
        refreshcnt                <= #1 REFRESHSCHEDULE;
    end
    sdata_oe_n                  <= #1 16'hFFFF;
    sd_cmd                      <= #1 CMD_INHIBIT;
    sdaddr                      <= #1 13'b0;
    ba                          <= #1 2'b00;
    dqm                         <= #1 2'b00;
    cache_fill_1                <= #1 1'b0;
    cache_fill_2                <= #1 1'b0;
    snoop_act                   <= #1 1'b0;
    bl_rd_ack                   <= #1 1'b0;
    if(!init_done) begin
        if(sdram_state == ph1) begin
            case(initstate)
                4'b0010 : begin // PRECHARGE
                    sdaddr[10]          <= #1 1'b1; // all banks
                    sd_cmd              <= #1 CMD_PRECHARGE;
                end
                4'b0011,
                4'b0100,
                4'b0101,
                4'b0110,
                4'b0111,
                4'b1000,
                4'b1001,
                4'b1010,
                4'b1011,
                4'b1100 : begin // AUTOREFRESH
                    sd_cmd              <= #1 CMD_AUTO_REFRESH;
                end
                4'b1101 : begin // LOAD MODE REGISTER
                    sd_cmd              <= #1 CMD_LOAD_MODE;
                    //sdaddr              <= #1 13'b0001000100010; // BURST=4 LATENCY=2
                    //sdaddr              <= #1 13'b0001000110010; // BURST=4 LATENCY=3
                    //sdaddr              <= #1 13'b0001000110000; // noBURST LATENCY=3
                    sdaddr              <= #1 13'b0001000110011; // BURST=8 LATENCY=3, no write bursts
                end
                default : begin
                    // NOP
                end
            endcase
        end
    end else begin
        // Time slot control
        case(sdram_state)
            ph0 : begin
                cache_fill_2          <= #1 1'b1; // slot 2
                if(slot2_write && !slot2_line) begin // Write cycle
                    sdaddr[12:3]        <= #1 {1'b0, 1'b0, 1'b0, slot2_addr[25], slot2_addr[9:4]}; // Can't auto-precharge, since we need to interrupt the burst
                    sdaddr[2:0]         <= #1 slot2_addr[3:1];
                    sdata_out           <= #1 writebufferWR_reg;
                    sdata_oe_n          <= #1 16'h0000;
                    ba                  <= #1 slot2_bank;
                    sd_cmd              <= #1 CMD_WRITE;
                    dqm                 <= #1 slot2_dqm;
                    writebuffer_hold    <= #1 1'b0; // indicate to WriteBuffer that it's safe to accept the next write
                end

                // Evaluate refresh counter in ph0 so that the refresh can be actioned the same
                // round as it's deemed necessary.  The chipset and RTG can still potentially hold
                // off the refresh for two more rounds, so we start counting again immediately,
                // instead of waiting for the refresh to be actioned.
                if(~|refreshcnt) begin
                    refresh_pending     <= #1 1'b1;
                    refreshcnt          <= #1 REFRESHSCHEDULE;
                end else begin
                    refreshcnt          <= #1 refreshcnt - 9'd1;
                end
            end

            ph1 : begin
                cache_fill_2          <= #1 1'b1; // slot 2
                slot1_write           <= #1 1'b0;
                slot1_line            <= #1 1'b0;
                slot1_blt             <= #1 1'b0;
                slot1_type            <= #1 IDLE;
                //              if(|hostslot_cnt) begin
                //                  hostslot_cnt        <= #1 hostslot_cnt - 8'd1;
                //              end
                // the chipset has first priority: chip_slot, at the end of this block
                // (this includes anything on the "motherboard" - chip RAM, slow RAM and Kickstart, turbo modes notwithstanding)
                // next in line is refresh
                // (a refresh cycle blocks both access slots)
                if(refresh_pending && slot2_type == IDLE) begin
                    sd_cmd              <= #1 CMD_AUTO_REFRESH;
                    slot1_type          <= #1 REFRESH;
                    if(!chip_rq) refresh_pending <= #1 1'b0;
                end
                // the Amiga CPU gets next bite of the cherry, unless the OSD CPU has been cycle-starved
                // request from write buffer
                else if(writebuffer_req && wb_slot1ok && !wb_reservertg) begin
                    // We only yield to the OSD CPU if it's both cycle-starved and ready to go.
                    slot1_type          <= #1 CPU_WRITECACHE;
                    sdaddr              <= #1 writebufferAddr[22:10];
                    ba                  <= #1 writebufferAddr[24:23];
                    slot1_bank          <= #1 writebufferAddr[24:23];
                    slot1_dqm           <= #1 writebuffer_dqm;
                    slot1_dqm2          <= #1 writebuffer_dqm2;
                    sd_cmd              <= #1 CMD_ACTIVE;
                    slot1_addr          <= #1 {writebufferAddr[25:1], 1'b0};
                    slot1_write         <= #1 1'b1;
                    if(!chip_rq) begin
                        writebufferWR_reg  <= #1 writebufferWR;
                        writebufferWR2_reg <= #1 writebufferWR2;
                        writebuffer_hold   <= #1 1'b1; // let the write buffer know we're about to write
                    end
                end
                // a combined line (R11), before the CPU's read: for the same bank the
                // conditions are the read's, so a line is written before it is read
                else if(dr_req && dr_slot1ok && !dr_reservertg) begin
                    slot1_type          <= #1 CPU_WRITECACHE;
                    sdaddr              <= #1 dr_adr[22:10];
                    ba                  <= #1 dr_adr[24:23];
                    slot1_bank          <= #1 dr_adr[24:23];
                    sd_cmd              <= #1 CMD_ACTIVE;
                    slot1_addr          <= #1 {dr_adr, 4'b0000};
                    slot1_write         <= #1 1'b1;
                    slot1_line          <= #1 !chip_rq;
                    if(!chip_rq) slot1_dr <= #1 1'b1;
                end
                // request from read cache
                else if(cache_req && cpu_slot1ok && !cpu_reservertg) begin
                    // we only yield to the OSD CPU if it's both cycle-starved and ready to go
                    slot1_type          <= #1 CPU_READCACHE;
                    sdaddr              <= #1 cpuAddr_r[22:10];
                    ba                  <= #1 cpuAddr_r[24:23];
                    slot1_bank          <= #1 cpuAddr_r[24:23];
                    slot1_dqm           <= #1 2'b00;
                    sd_cmd              <= #1 CMD_ACTIVE;
                    slot1_addr          <= #1 {cpuAddr_r[25:1], 1'b0};
                end
                else if(aud_slot1req) begin
                    slot1_type          <= #1 AUDIO;
                    sdaddr              <= #1 audAddr[22:10];
                    ba                  <= #1 {1'b0, audAddr[23]};
                    slot1_bank          <= #1 {1'b0, audAddr[23]};
                    slot1_dqm           <= #1 2'b00;
                    slot1_dqm2          <= #1 2'b00;
                    sd_cmd              <= #1 CMD_ACTIVE;
                    slot1_addr          <= #1 {3'b000, audAddr[22:0]};
                end
                else if(zatn) begin
                    //                  hostslot_cnt        <= #1 8'b00001111;
                    slot1_type          <= #1 HOST;
                    sdaddr              <= #1 zmAddr[22:10];
                    ba                  <= #1 2'b00;
                    // Always bank zero for SPI host CPU
                    slot1_bank          <= #1 2'b00;
                    slot1_dqm           <= #1 {!hostbytesel[0],!hostbytesel[1]};
                    slot1_dqm2          <= #1 {!hostbytesel[2],!hostbytesel[3]};
                    sd_cmd              <= #1 CMD_ACTIVE;
                    slot1_addr          <= #1 {zmAddr,2'b00};
                    slot1_write         <= #1 hostwe;
                end
                // R8 blitter read, last: a read nobody else takes (type
                // CPU_WRITECACHE with slot1_write low; slot1_blt routes the data)
                else if(bl_rq && bl_slot1ok && !bl_reservertg) begin
                    slot1_type          <= #1 CPU_WRITECACHE;
                    sdaddr              <= #1 bl_rd_adr[22:10];
                    ba                  <= #1 bl_rd_adr[24:23];
                    slot1_bank          <= #1 bl_rd_adr[24:23];
                    slot1_dqm           <= #1 2'b00;
                    sd_cmd              <= #1 CMD_ACTIVE;
                    slot1_addr          <= #1 {bl_rd_adr, 4'b0000};
                    slot1_blt           <= #1 !chip_rq;
                    bl_rd_ack           <= #1 !chip_rq;
                end
            end

            ph2 : begin
                if(slot1_type == CHIP && slot1_write) snoop_act <= #1 1'b1;

                if(slot2_write && !slot2_line) begin // Write cycle (2nd word)
                    sdaddr[12:3]        <= #1 {1'b0, 1'b0, 1'b1, slot2_addr[25], slot2_addr[9:4]}; // auto-precharge
                    sdaddr[2:0]         <= #1 slot2_addr[3:1] + 1'd1;
                    sdata_out           <= #1 writebufferWR2_reg;
                    sdata_oe_n          <= #1 16'h0000;
                    ba                  <= #1 slot2_bank;
                    dqm                 <= #1 slot2_dqm2;
                    sd_cmd              <= #1 CMD_WRITE;
                end
                // slot 2
                cache_fill_2                <= #1 1'b1;
            end

            ph3 : begin
                // slot 2
                cache_fill_2                <= #1 1'b1;
            end

            ph4 : begin
                cache_fill_2                <= #1 1'b1;
                if(slot1_type!=IDLE && slot1_type!=REFRESH && !slot1_write) begin // Read cycle
                    ba                  <= #1 slot1_bank;
                    sd_cmd              <= #1 CMD_READ;
                    sdaddr              <= #1 {1'b0, 1'b0, 1'b1, slot1_addr[25], slot1_addr[9:1]}; // AUTO PRECHARGE
                end
            end

            ph5 : begin
                cache_fill_2                <= #1 1'b1;
            end

            ph6 : begin
                cache_fill_2                <= #1 1'b1;
            end

            ph7 : begin
                cache_fill_2                <= #1 1'b1;
            end

            ph8 : begin
                if(slot1_write && !slot1_line) begin // Write cycle
                    sdaddr[12:3]        <= #1 {1'b0, 1'b0, 1'b0, slot1_addr[25], slot1_addr[9:4]}; // Can't auto-precharge, since we need to interrupt the burst
                    sdaddr[2:0]         <= #1 slot1_addr[3:1];
                    ba                  <= #1 slot1_bank;
                    dqm                 <= #1 slot1_dqm;
                    sd_cmd              <= #1 CMD_WRITE;
                    case (slot1_type)
                        CHIP:           sdata_out <= #1 chipWR;
                        CPU_WRITECACHE: sdata_out <= #1 writebufferWR_reg;
                        default :       sdata_out <= #1 hostWR[31:16];
                    endcase
                    sdata_oe_n          <= #1 16'h0000;
                    writebuffer_hold    <= #1 1'b0; // indicate to WriteBuffer that it's safe to accept the next write
                end
                cache_fill_1          <= #1 1'b1;
            end

            ph9 : begin
                cache_fill_1          <= #1 1'b1;

                // Access slot 2, RAS
                slot2_type            <= #1 IDLE;
                slot2_write           <= #1 1'b0;
                slot2_line            <= #1 1'b0;
                slot2_blt             <= #1 1'b0;

                if(rtgce && rtg_slot2ok && rtg_slot2bank_ok) begin
                    slot2_type        <= #1 RTG;
                    sdaddr            <= #1 rtgAddr[22:10];
                    ba                <= #1 rtgAddr[24:23];
                    slot2_bank        <= #1 rtgAddr[24:23];
                    slot2_dqm         <= #1 2'b11;
                    sd_cmd            <= #1 CMD_ACTIVE;
                    slot2_addr        <= #1 rtgAddr[25:0];
                end
                // (with WCOMB the write buffer holds bank 0 only, which slot 2 never takes)
                else if(writebuffer_req && wb_slot2ok && WCOMB == 0) begin
                    // We only yield to the OSD CPU if it's both cycle-starved and ready to go.
                    slot2_type        <= #1 CPU_WRITECACHE;
                    sdaddr            <= #1 writebufferAddr[22:10];
                    ba                <= #1 writebufferAddr[24:23];
                    slot2_bank        <= #1 writebufferAddr[24:23];
                    slot2_dqm         <= #1 writebuffer_dqm;
                    slot2_dqm2        <= #1 writebuffer_dqm2;
                    sd_cmd            <= #1 CMD_ACTIVE;
                    slot2_addr        <= #1 {writebufferAddr[25:1], 1'b0};
                    slot2_write       <= #1 1'b1;
                    writebufferWR_reg <= #1 writebufferWR;
                    writebufferWR2_reg <= #1 writebufferWR2;
                    writebuffer_hold  <= #1 1'b1; // let the write buffer know we're about to write
                end
                else if(dr_req && dr_slot2ok) begin
                    slot2_type        <= #1 CPU_WRITECACHE;
                    sdaddr            <= #1 dr_adr[22:10];
                    ba                <= #1 dr_adr[24:23];
                    slot2_bank        <= #1 dr_adr[24:23];
                    sd_cmd            <= #1 CMD_ACTIVE;
                    slot2_addr        <= #1 {dr_adr, 4'b0000};
                    slot2_write       <= #1 1'b1;
                    slot2_line        <= #1 1'b1;
                    slot2_dr          <= #1 1'b1;
                end
                // request from read cache
                else if(cache_req && cpu_slot2ok) begin
                    slot2_type        <= #1 CPU_READCACHE;
                    sdaddr            <= #1 cpuAddr_r[22:10];
                    ba                <= #1 cpuAddr_r[24:23];
                    slot2_bank        <= #1 cpuAddr_r[24:23];
                    slot2_dqm         <= #1 2'b00;
                    slot2_addr        <= #1 {cpuAddr_r[25:1], 1'b0};
                    sd_cmd            <= #1 CMD_ACTIVE;
                end
                // R8 blitter read, last (as in slot 1)
                else if(bl_rq && bl_slot2ok) begin
                    slot2_type        <= #1 CPU_WRITECACHE;
                    sdaddr            <= #1 bl_rd_adr[22:10];
                    ba                <= #1 bl_rd_adr[24:23];
                    slot2_bank        <= #1 bl_rd_adr[24:23];
                    slot2_dqm         <= #1 2'b00;
                    slot2_addr        <= #1 {bl_rd_adr, 4'b0000};
                    sd_cmd            <= #1 CMD_ACTIVE;
                    slot2_blt         <= #1 1'b1;
                    bl_rd_ack         <= #1 1'b1;
                end

            end

            ph10 : begin
                if(slot1_write && !slot1_line) begin // Write cycle (2nd word)
                    sdaddr[12:3]    <= #1 {1'b0, 1'b0, 1'b1, slot1_addr[25], slot1_addr[9:4]}; // auto-precharge
                    sdaddr[2:0]     <= #1 slot1_addr[3:1] + 1'd1;
                    ba              <= #1 slot1_bank;
                    case (slot1_type)
                        CHIP:           sdata_out <= #1 chipWR2;
                        CPU_WRITECACHE: sdata_out <= #1 writebufferWR2_reg;
                        default :       sdata_out <= #1 hostWR[15:0];
                    endcase
                    sdata_oe_n          <= #1 16'h0000;
                    sd_cmd              <= #1 CMD_WRITE;
                    dqm                 <= #1 slot1_dqm2;
                end
                cache_fill_1          <= #1 1'b1;
            end

            ph11 : begin
                cache_fill_1          <= #1 1'b1;
            end

            // slot 2 CAS
            ph12 : begin
                cache_fill_1          <= #1 1'b1;
                if (slot2_type!=IDLE && !slot2_write) begin // Read cycle
                    sdaddr              <= #1 {1'b0, 1'b0, 1'b1, slot2_addr[25], slot2_addr[9:1]}; // AUTO PRECHARGE
                    ba                  <= #1 slot2_bank;
                    sd_cmd              <= #1 CMD_READ;
                end
            end

            ph13 : begin
                cache_fill_1          <= #1 1'b1;
            end

            ph14 : begin
                cache_fill_1          <= #1 1'b1;
            end

            ph15 : begin
                cache_fill_1          <= #1 1'b1;
            end

            default : begin
            end

        endcase

        // R11: one word of the drain buffer.  dr_s1/dr_s2 only name cycles in
        // which no other command and no other data is on the bus.
        if(dr_issue) begin
            sd_cmd              <= #1 CMD_WRITE;
            ba                  <= #1 dr_adr[24:23];
            sdaddr              <= #1 {2'b00, dr_last, dr_adr[25], dr_adr[9:4], dr_sel};
            sdata_out           <= #1 dr_word;
            sdata_oe_n          <= #1 16'h0000;
            dqm                 <= #1 dr_wm;
        end
        if((dr_issue && !dr_multi) || sdram_state == ph12) slot1_dr <= #1 1'b0;
        if((dr_issue && !dr_multi) || sdram_state == ph3)  slot2_dr <= #1 1'b0;
    end

    // ph1, the chipset's slot: last, so that its address and request pass one choice
    if(chip_slot) begin
        slot1_type              <= #1 CHIP;
        sdaddr                  <= #1 chipAddr[22:10];
        ba                      <= #1 {1'b0, chipAddr[23]}; // bank zero, so we can interleave Fast RAM access; chip RAM above 2 MB: bank 1, which nobody else uses then
        sd_cmd                  <= #1 CMD_ACTIVE;
        slot1_bank              <= #1 {1'b0, chipAddr[23]};
        slot1_dqm               <= #1 {chipU,chipL};
        slot1_dqm2              <= #1 {chipU2,chipL2};
        slot1_addr              <= #1 {3'b000, chipAddr[22:1], 1'b0}; // without the bank: the Amiga's address, for the snoop
        slot1_write             <= #1 !chipRW;
    end
end

    //// Access slots ////

    // We have two slots which can operate concurrently as long as they're accessing
    // different banks. A refresh cycle on slot 1 finishes quickly enough that it need
    // not block slot 2.

    // The read burst size is 8-words, write burst is single. Writing the 2nd word is
    // done by issuing a second write command.

    //        Slot 1 read         Slot 1 write           Slot 2 read         Slot 2 write
    //
    // ph0  read7                                                          CAS (1st word)
    // ph1  Slot alloc, RAS (both R & W)                read0
    // ph2                                              read1              CAS (2nd word)
    // ph3                                              read2
    // ph4   CAS, auto p/c                              read3
    // ph5                                              read4
    // ph6                                              read5
    // ph7                                              read6
    // ph8                       CAS (1st word)         read7
    // ph9   read0                                      Slot alloc, RAS (both R & W)
    // ph10  read1               CAS (2nd word)
    // ph11  read2
    // ph12  read3                                      CAS, auto p/c
    // ph13  read4
    // ph14  read5
    // ph15  read6


endmodule

