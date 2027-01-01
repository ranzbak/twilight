/********************************************/
/* minimig_mist_top.v                       */
/* MiST Board Top File                      */
/*                                          */
/* 2012-2015, rok.krajnc@gmail.com          */
/********************************************/

// board type define
`define MINIMIG_VIRTUAL
//`define HOSTONLY

`include "minimig_defines.vh"

module minimig_virtual_top #(
    parameter hostonly=0,
    // OSD host CPU (rtl/host/host_bridge.vhd, the VexRiscv RV32IMC in
    // rtl/host/rv_hostcpu.v).  RISC-V debug: 0 none (production), 1 BSCANE2 tunnel (Xilinx only).
    parameter hostcpu_rvdebug = 0,
    parameter spimux = 0,
    parameter havertg = 1,
    parameter haveaudio = 1,
    parameter havec2p = 1,
    parameter havespirtc = 1,
    parameter havei2c = 1,
    parameter havevpos = 0,
    // 1: the SD card engine (findings/sdcard-engine/design.md): the card's
    // pins from rtl/host/sdcard_spi.v (registers at 0xFFFFFF00..2C through
    // cfide's ext_* port, interrupt on cfide irq_src(4), card detect
    // SD_CDET_N) and its Gayle block DMA (rtl/minimig/sdcard_gayle.v in
    // minimig.v).  0 (default): the card on cfide's SPI (sd_cs[1]) as
    // before, no new module; SD_CDET_N unused.  Only minimig_openaars_top
    // sets 1.  The firmware must be built for the engine (lock-step,
    // design.md 5.5).
    parameter SD_ENGINE = 0,
    parameter ram_64meg = 0,
    // Zorro-III fast RAM on the DDR3 island instead of the SDRAM.
    // findings/ddr3/design.md; the island itself lives in minimig_openaars_top.v.
    parameter haveddr3 = 1,
    parameter Z3RAM3_FORCE_OFF = 0, // diagnostic-only: force the 3rd ZIII board out of the autoconfig chain
    // Size of the 3rd ZIII board, log2 of its byte size: 24 = 16 MB .. 28 =
    // 256 MB (the DDR3 path's width).  The autoconfig ROM advertises the same
    // size (passed down as Z3RAM3_DDR3_LOG2).
    parameter z3ram3_size_log2 = 24,
    // 1: the RTG video memory is the 16 MB DDR3 window at $F000000
    // (findings/rtg-review/rtg-ddr3.md): the RTG card (board 1, $40000000)
    // goes to the DDR3, the scan-out and the blitter use the island's vid_*
    // and rtg_* ports, and the SDRAM Zorro III board is fast RAM, configured
    // last.  Needs haveddr3 and z3ram3_size_log2 <= 27.  0: RTG on the SDRAM
    // Zorro III board or Zorro II RAM, as before.
    parameter RTG_DDR3 = 0,
    // DDR3 fast RAM boards after the third ZIII board, each half the size of
    // the one before (TG68K.vhd z3_ddr3_decode): 0..3, needs haveddr3 and
    // z3ram3_size_log2 <= 27.  0: the one board.
    parameter ddr3_extra_boards = 0,
    parameter ap040_has_mmu = 1,
    parameter ap040_has_fpu = 1,
    parameter ap040_enable_cache = 1,
    parameter ap040_post_stores = 1,
    // 1: the pipelined core runs free of the bus wait (findings/unfreeze/plan.md)
    parameter ap040_free_core = 0,
    // the pipelined core's store buffer (findings/storebuf/plan.md; TG68K.vhd)
    parameter ap040_store_buf = 0,
    // store-to-load forwarding and the return-address stack (findings/catchup/plan.md)
    parameter ap040_fwd = 0,
    parameter ap040_ras = 0,
    parameter ap040_precise = 0,
    parameter ap040_misplit = 0,
    parameter ap040_sb_mmu = 0,
    parameter ap040_copyback = 0,
    parameter ap040_btb = 0,
    parameter ap040_ldx = 0,
    parameter ap040_btfn = 0,
    parameter ap040_dfp_mis = 0,
    parameter ap040_walloc = 0,
    parameter ap040_xc7 = 0,
    parameter ap040_post_chip = 0,
    parameter ap040_post_ci = 0,
    parameter ap040_cwf = 0,
    parameter ap040_faster = 0,
    parameter ap040_fast_dual = 1,
    parameter ap040_fast_dc1atc = 1,
    parameter ap040_fast_btic = 1,
    parameter ap040_fast_ichip = 1,
    parameter ap040_fast_ammx = 0,
    parameter ap080 = 0,
    parameter DDR3_L2 = 1,    // second-level cache on the DDR3 (ddr3_fastram L2)
    parameter DDR3_POST = 0,  // 1: the CPU's stores to the DDR3 are answered at once and combined (TG68K ddr_post, ddr3_fastram POST; needs ap080, DDR3_L2 = 0)
    parameter DDR3_LINE64 = 0, // 1: the CPU's 64-byte line is read with one request (TG68K ddr_line64, ddr3_fastram LINE64; needs ap080, DDR3_L2 = 0 and, for the core, CORE_LONG_LINE)
    parameter DDR3_LINEW = 0, // 1: the dirty blocks of a line go to the DDR3 in one job (TG68K ddr_linew, ddr3_fastram LINEW; needs ap080, DDR3_L2 = 0 and, for the core, CORE_LINE_WB = 1)
    parameter SDRAM_L2 = 1,   // the same on the SDRAM (cpu_cache_new WAYS); 0 keeps its line buffer and write combining
    parameter SDRAM_WCOMB = 1, // write combining there (WCOMB below); 0 needs RTG_DDR3 for the RTG blitter
    // 1: the Honig 3D span unit (rtl/honig, plan/honig/README.md), registers at $DFF250-$DFF28F, on the island's rtg_*
    // port together with rtg_blit2.  Needs ap080 and RTG_DDR3.
    parameter HONIG = 0,
    // 1: the A2065 network card (rtl/net/a2065.v, plan/complete/net-contract.md): registers and card RAM for the
    // firmware at 0xFFEE0000 (address bit 20 = 0), interrupt on cfide irq_src(5), its serial port on CTRL_RX / CTRL_TX
    parameter NET_A2065 = 0,
    // 1: the scan-out is EAGA's one pixel path (rtl/eaga, plan/complete/eaga.md), needs RTG_DDR3.  0: rtl/rtg's, as before.
    parameter EAGA = 0,
    // 1: the OSD can switch on 8 MB of chip RAM (plan/complete/chip8m.md); 0: 2 MB, as before
    parameter CHIP8M = 0,
    // 1: Denise's data registers and the keyboard's table in LUT RAM (minimig.v); 0: as before, for devices without LUT RAM
    parameter CHIPSET_LUTRAM = 0,
    // 1: the audio unit Natty (rtl/natty, doc/natty.md), compatible with Apollo's Arne.  Needs HONIG (the CPU's register port).
    parameter NATTY = 0,
    // 1: EAGA shows a program's picture from chip RAM too (plan/complete/in-progress/S08-chip-ram-pictures.md).  Needs EAGA and
    // NATTY, whose way to the SDRAM's sound port it shares.
    parameter EAGA_CHIP = 0,
    parameter cpu_clk_divide = 30,
    parameter integer sdram_clk_lead_x10 = 1215, // amiga_clk_xilinx.v
    // 1: an aligned longword to chip RAM is one chipset cycle, as on the AGA
    // machines' 32-bit chip bus (TG68K.vhd generic chip32; findings/chip32/plan.md)
    parameter chip32 = 1,
    // Bring-up only (tools/vivado/build_ap040.tcl): an ILA on the AP68040's
    // fault outputs, so an exception can be named instead of guessed at.
    parameter CPU040_DEBUG_ILA = 0,
    // Debug build only: instantiate ila_fastram (tools/vivado/build_ila.tcl
    // sets this generic to 1) on the CPU side of the DDR3 fast RAM, so a real
    // Workbench boot can be captured.  0 in every normal build, and then not
    // one flip-flop of it exists.
    parameter DDR3_FASTRAM_ILA = 0,
    // 1: the DDR3 island clock is phase-locked to CLK_114 (ddr3_top CLK114),
    // so ddr3_fastram talks to it directly; 0: through ddr3_cdc.
    parameter DDR3_CLK114 = 1)
(
    // clock inputs
    input wire            CLK_IN,
    output wire           CLK_114,
    output wire           CLK_28,
    output wire           PLL_LOCKED,
    input wire            RESET_N,

    // Button inputs
    input         MENU_BUTTON,
    input         RESET_BUTTON_N,   // the board's reset button, debounced, for the firmware

    // LED outputs
    output wire           LED_POWER, // LED green
    output wire           LED_DISK, // LED red

    // UART DEBUG
    output wire           CTRL_TX, // UART Transmitter
    input wire            CTRL_RX, // UART Receiver

    // UART AMIGA
    output wire           AMIGA_TX, // UART Transmitter
    input wire            AMIGA_RX, // UART Receiver
    input wire            AMIGA_CTS, // UART Clear to send
    output wire           AMIGA_RTS, // UART Request to send

    // VGA
    output wire           VGA_PIXEL, // high pulse for each new pixel
    output wire           VGA_SELCS, // Select CSYNC
    output wire           VGA_CS, // VGA C_SYNC
    output wire           VGA_HS, // VGA H_SYNC
    output wire           VGA_VS, // VGA V_SYNC
    output wire [  8-1:0] VGA_R, // VGA Red[5:0]
    output wire [  8-1:0] VGA_G, // VGA Green[5:0]
    output wire [  8-1:0] VGA_B, // VGA Blue[5:0]

    // RTG
    output wire           RTG_ENABLE, // True when RTG is enabled

    // HDMI CRT emulation (CLK_28 domain): OSD video config
    // {beam, bloom, mask, hr_filter, lr_filter, scanline} and Denise BPLCON0 HIRES / SHRES
    output wire [ 14-1:0] CRT_CFG,
    // OSD text layer write side (CLK_28 domain, userio_osd.v "OSD text layer")
    output wire [107-1:0] OSD_TXT,
    output wire           VID_HIRES,
    output wire           VID_SHRES,

    // SDRAM
    inout  wire [ 16-1:0] SDRAM_DQ, // SDRAM Data bus 16 Bits
    output wire [ 13-1:0] SDRAM_A, // SDRAM Address bus 13 Bits
    output wire           SDRAM_DQML, // SDRAM Low-byte Data Mask
    output wire           SDRAM_DQMH, // SDRAM High-byte Data Mask
    output wire           SDRAM_nWE, // SDRAM Write Enable
    output wire           SDRAM_nCAS, // SDRAM Column Address Strobe
    output wire           SDRAM_nRAS, // SDRAM Row Address Strobe
    output wire           SDRAM_nCS, // SDRAM Chip Select
    output wire [  2-1:0] SDRAM_BA, // SDRAM Bank Address
    output wire           SDRAM_CLK, // SDRAM Clock
    output wire           SDRAM_CKE, // SDRAM Clock Enable

    // MINIMIG specific
    output wire[15:0]     AUDIO_L, // sigma-delta DAC output left
    output wire[15:0]     AUDIO_R, // sigma-delta DAC output right

    // Keyboard / Mouse
    input                 PS2_DAT_I, // PS2 Keyboard Data
    input                 PS2_CLK_I, // PS2 Keyboard Clock
    input                 PS2_MDAT_I, // PS2 Mouse Data
    input                 PS2_MCLK_I, // PS2 Mouse Clock
    output                PS2_DAT_O, // PS2 Keyboard Data
    output                PS2_CLK_O, // PS2 Keyboard Clock
    output                PS2_MDAT_O, // PS2 Mouse Data
    output                PS2_MCLK_O, // PS2 Mouse Clock

    // Potential Amiga keyboard from docking station
    input                 AMIGA_RESET_N,
    input     [7:0]       AMIGA_KEY,
    input                 AMIGA_KEY_STB,
    input     [63:0]      C64_KEYS,
    // Joystick
    input       [  7-1:0] JOYA, // joystick port A
    input       [  7-1:0] JOYB, // joystick port B
    input       [  7-1:0] JOYC, // joystick port A
    input       [  7-1:0] JOYD, // joystick port B

`ifdef MINIMIG_I2C_BUS
    // I2C bus from the host CPU to pereferals on the board
    input                 SCL_I, // Clock in
    output                SCL_O, // Clock out
    output                SCL_T, // Clock tristate
    input                 SDA_I, // Clock in
    output                SDA_O, // Clock out
    output                SDA_T, // Clock tristate
    input                 I2C_INT, // the ADV7511's INT, readable by the host CPU
`endif

// `ifdef MINIMIG_RTC_BUS
    // RTC SPI
    input  wire           RTC_INT_N, // Interrupt from RTC
    output wire           RTC_SPI_CE, // SPI chip select
    output wire           RTC_SPI_CLK, // SPI clock
    output wire           RTC_SPI_CMD, // CMD or MOSI
    input  wire           RTC_SPI_DATA0, // DAT0 or MISO
    input  wire           RTC_CLKOUT, // PCF2123 programmable clock output
// `endif

`ifdef MINIMIG_VPOS
    // Video scaler positions: the PAL/NTSC picture's, the RTG screen's
    // (cfide pos_data_q 0x0fffff50 / pos_rtg_q 0x0fffff54), {vpos, hpos}
    output    [ 16-1:0]   VPOS_DATA,
    output    [ 16-1:0]   VPOS_RTG_DATA,
`endif

    // SPI
    input wire            SD_MISO, // inout
    output wire           SD_MOSI,
    output wire           SD_CLK,
    output wire           SD_CS,
    input wire            SD_ACK,
    input wire            SD_CDET_N, // card detect, low = inserted (SD_ENGINE = 1 only)

    output wire           RTC_CS,

    // HD and Floppy activity output
    output wire           floppy_fwr,
    output wire           floppy_frd,
    output wire           hd_fwr,
    output wire           hd_frd,

    // DDR3 island native 128-bit request port (clk_mem domain).  The island
    // (rtl/ddr3/ddr3_top.v) is instantiated one level up, in
    // minimig_openaars_top.v; only this handshake crosses between them.
    input wire            DDR3_CLK_MEM,     // island clk100
    input wire            DDR3_INIT_DONE,   // island controller init complete
    input wire  [ 17-1:0] DDR3_CAL,         // ddr3_top's {cal_again, cal_status}, for the firmware
    output wire           DDR3_REQ_VALID,
    output wire [ 16-1:0] DDR3_REQ_WR,      // byte enables; 0 = read
    output wire [ 32-1:0] DDR3_REQ_ADDR,
    output wire [128-1:0] DDR3_REQ_WDATA,
    input wire            DDR3_REQ_ACCEPT,
    input wire  [  2-1:0] DDR3_REQ_GO,      // DDR3_LINE64: ddr3_top req_go
    input wire            DDR3_RESP_VALID,
    input wire [128-1:0]  DDR3_RESP_RDATA,
    // RTG_DDR3: the island's RTG ports (ddr3_top vid_* / rtg_*, clk_ddr =
    // CLK_114 phase-locked); rtg_resp_rdata carries both ports' read data
    output wire           DDR3_VID_REQ_VALID,
    output wire [ 32-1:0] DDR3_VID_REQ_ADDR,
    input wire            DDR3_VID_REQ_ACCEPT,
    input wire            DDR3_VID_RESP_VALID,
    output wire           DDR3_RTG_REQ_VALID,
    output wire [ 16-1:0] DDR3_RTG_REQ_WR,
    output wire [ 32-1:0] DDR3_RTG_REQ_ADDR,
    output wire [128-1:0] DDR3_RTG_REQ_WDATA,
    input wire            DDR3_RTG_REQ_ACCEPT,
    input wire            DDR3_RTG_RESP_VALID,
    input wire            DDR3_RTG_RESP_RD,   // ... is a read's data, not a write's acknowledge
    input wire [128-1:0]  DDR3_RTG_RESP_RDATA
);


////////////////////////////////////////
// internal signals                   //
////////////////////////////////////////

// clock
wire           clk_sdram;
wire           clk7_en;
wire           clk7n_en;
wire           c1;
wire           c3;
wire           cck;
wire [ 10-1:0] eclk;

// reset
wire           pll_rst;
wire           sdctl_rst;
wire           rst_50;
wire           rst_minimig;

// ctrl
wire           rom_status;
wire           ram_status;
wire           reg_status;

// tg68
wire           tg68_rst;
// tg68_rst (active low) comes from the OSD's cpurst on dll_28 and fans out to ~1300 clk_114
// flops (CPU wrapper, both caches).  One clk_114 stage makes that fan-out a timed single-cycle
// path; dll_28 and clk_114 are phase-aligned MMCM siblings, so no synchroniser is needed.
reg            tg68_rst_114 = 1'b0;
wire           cpu_rst;         // tg68_rst; for the AP68080 only once its dirty lines are written (g_rst080)
wire           cpu_rst_req, cpu_rst_ack, cpu_rst_hurry;
always @(posedge CLK_114) tg68_rst_114 <= cpu_rst;
wire [ 16-1:0] tg68_dat_in;
wire [ 16-1:0] tg68_dat_in2;
wire [ 16-1:0] tg68_dat_out;
wire [ 16-1:0] tg68_dat_out2;
wire [ 32-1:0] tg68_adr;
wire [  3-1:0] tg68_IPL;
wire           tg68_dtack;
wire           tg68_as;
wire           tg68_uds;
wire           tg68_lds;
wire           tg68_uds2;
wire           tg68_lds2;
wire           tg68_rw;
wire           tg68_ena7RD;
wire           tg68_ena7WR;
wire           tg68_ena28;
wire [  4-1:0] cpu_config;
wire [5:0]     board_configured;
// A31-A24 the OS assigned to the third ZIII RAM board (the DDR3 board when
// haveddr3); minimig latches it during autoconfig, TG68K decodes against it.
wire [7:0]     z3ram3_base;
wire [7:0]     z3ram2_base;    // RTG_DDR3: the SDRAM Zorro III board's base
wire [23:0]    z3ram3x_base;   // ddr3_extra_boards: their bases ...
wire [2:0]     z3ram3x_cfg;    // ... and configured bits
wire           fr_wr_idle;     // ddr3_fastram: no CPU write pending there
wire           tg68_ddr_wr_pend;   // TG68K: a store that the CPU has been told is done, and ddr3_fastram does not have (DDR3_POST)
wire           ddr3_wr_idle = fr_wr_idle && !tg68_ddr_wr_pend;     // the fence of Honig and Natty, whose starts the CPU waits for
// The RTG blitter's fence.  The CPU goes on beside it, and with DDR3_POST a stream of its stores has no pause: so the blitter waits only
// for the stores before its start.  They leave TG68K (blt_past[0]), ddr3_fastram's write buffer ([1]), and its combine buffer and
// write state ([2]) one after the other; each of these is empty for a clock now and then, all three together perhaps never.
// blt_fence: the blitter runs (rtg_blit2) or waits for them (rtg_blit)
wire           ddr3_wr_took, ddr3_wr_sent, blt_fence;
reg  [2:0]     blt_past = 3'd0;
wire           blt_out = blt_past[0] || !tg68_ddr_wr_pend;
always @(posedge CLK_114)
    blt_past <= blt_fence ? blt_past | {blt_past[1] && ddr3_wr_sent, blt_out && ddr3_wr_took, blt_out} : 3'd0;
wire           blt_wr_idle = DDR3_POST != 0 ? blt_past[2] : ddr3_wr_idle;
wire           blt_wr_push = DDR3_POST != 0 && blt_fence && !blt_past[2];
wire           sdr_wr_took, sdr_wr_sent, wr_push;   // Natty's fence, with ddr3_wr_took and ddr3_wr_sent (natty_mem.v)
wire [ 47-1:0] cpu_boards;     // the fast RAM boards as the CPU sees them (below; up here for g_honig)
// The first ZIII board (SDRAM) is offered as RTG video memory (OSD System,
// "SDRAM Z3 board"); minimig_autoconfig.v, TG68K.vhd.
wire           z3ram_rtg;
wire           chip8m;         // $200000-$7FFFFF is chip RAM (minimig.v)
// Chipset DMA write snoop out of sdram_ctrl, into a CPU that has its own data
// cache.  Unused by the TG68K.
wire           snoop_stb;
wire [31:0]    snoop_addr;
// AP68040 fault observation (zero with the TG68K); see the ILA below.
wire [31:0]    dbg_pc;
wire [31:0]    dbg_fault_addr;
wire [15:0]    dbg_ir;
wire [15:0]    dbg_sr;
wire [7:0]     dbg_exc_vec;
wire [3:0]     dbg_flags;
// Chip-RAM acknowledge phase histogram; see TG68K.vhd's dbg_phist and probe8.
wire [383:0]   dbg_phist;
// Stage E0 RTG diagnosis; see TG68K.vhd's dbg_rtg and probe9/10.
wire [31:0]    dbg_rtg;
wire           turbochipram;
wire           ichip_ok;
wire           turbokick;
wire           fastchip;
wire [1:0]     slow_config;
wire           aga;
wire           cache_inhibit;
wire           cacheline_clr;
// The unit port (Stage E2), TG68K <-> sdram_ctrl; see rtl/sdram/cpu_cache_new.v
wire           tg68_ram_req;
wire           tg68_ram_we;
wire           tg68_ram_ir;
wire [ 26-1:1] tg68_ram_wadr;
wire [  4-1:0] tg68_ram_bs;
wire [ 32-1:0] tg68_ram_wdat;
wire [ 32-1:0] tg68_ram_rdat;
wire           tg68_ram_ack;
wire           tg68_ram_hit;   // line-buffer hit: skips the placement gate
// The same port, TG68K <-> ddr3_fastram (Zorro-III fast RAM on the DDR3)
wire           tg68_ddr_req;
wire           tg68_ddr_we;
wire           tg68_ddr_ir;
wire [ 28-1:1] tg68_ddr_wadr;
wire [  4-1:0] tg68_ddr_bs;
wire [ 32-1:0] tg68_ddr_wdat;
wire [ 32-1:0] tg68_ddr_rdat;
wire           tg68_ddr_ack;
wire           tg68_ddr_hit;
wire           tg68_ddr_line_req;   // the line port (TG68K ddr_burst)
wire           tg68_ddr_line_ack;
wire           tg68_ddr_line_beat;  // DDR3_LINE64: in place of line_ack
wire           tg68_ddr_lw_req, tg68_ddr_lw_v, tg68_ddr_lw_room, tg68_ddr_lw_on;   // DDR3_LINEW: ddr3_fastram's lw_*
wire [  4-1:0] tg68_ddr_line_blk;   // DDR3_LINE64: /= 0 all 64 bytes
wire [128-1:0] tg68_ddr_line_rdat;
wire           tg68_ddrready;
// The Akiko register cycle the host serves (cfide's amiga_* inputs)
wire [  9-1:1] tg68_host_addr;
wire [ 16-1:0] tg68_host_d;
wire           tg68_host_wr;
// DDR3 fast RAM debug taps (clk_114 domain), driven by ddr3_fastram and probed
// by ila_fastram when DDR3_FASTRAM_ILA = 1.  Declared unconditionally so the
// port map below is the same in both builds; with the ILA off nothing reads
// them and synthesis prunes the lot.
wire [  2-1:0] ddr3_dbg_bstate;
wire           ddr3_dbg_cdc_ready;
wire           ddr3_dbg_cdc_req;
wire           ddr3_dbg_cdc_done;
wire           ddr3_dbg_req_rd;
wire [ 16-1:0] ddr3_dbg_req_be;
wire [ 32-1:0] ddr3_dbg_req_addr;
wire [128-1:0] ddr3_dbg_req_wdata;
wire           ddr3_dbg_req_tgl;
wire [128-1:0] ddr3_dbg_resp_rdata;
wire           ddr3_dbg_ack_tgl;
wire           ddr3_dbg_sdr_read_req;
wire           ddr3_dbg_sdr_read_ack;
wire [ 16-1:0] ddr3_dbg_sdr_dat_r;
wire           ddr3_dbg_sdr_write_req;
wire           ddr3_dbg_sdr_write_ack;
wire [ 26-1:1] ddr3_dbg_sdr_adr;
wire [ 32-1:0] ddr3_dbg_sdr_dat_w;
wire [  4-1:0] ddr3_dbg_sdr_dqm_w;
wire           tg68_nrst_out;
//wire           tg68_cdma;
wire [  4-1:0] tg68_CACR_out;
wire [ 32-1:0] tg68_VBR_out;
wire           tg68_ovr;

// minimig
wire           led;
wire [ 16-1:0] ram_data; // sram data bus
wire [ 16-1:0] ram_data2; // sram data bus 2nd word
wire [ 16-1:0] ramdata_in; // sram data bus in
wire [ 48-1:0] chip48; // big chip read
wire [ 24-1:1] ram_address; // sram address bus
wire           _ram_bhe; // sram upper byte select
wire           _ram_ble; // sram lower byte select
wire           _ram_bhe2; // sram upper byte select 2nd word
wire           _ram_ble2; // sram lower byte select 2nd word
wire           _ram_we; // sram write enable
wire           _ram_oe; // sram output enable
wire           _15khz; // scandoubler disable
wire           sdo; // SPI data output
wire           vs;
wire           hs;
wire           cs;
wire [  8-1:0] red;
wire [  8-1:0] green;
wire [  8-1:0] blue;
reg            cs_reg;
reg            vs_reg;
reg            hs_reg;
wire           hsyncpol;
wire           vsyncpol;
reg  [  8-1:0] red_reg;
reg  [  8-1:0] green_reg;
reg  [  8-1:0] blue_reg;

// sdram
wire           reset_out;
wire [  4-1:0] sdram_cs;
wire [  2-1:0] sdram_dqm;
wire [  2-1:0] sdram_ba;

// mist
wire           user_io_sdo;
wire           minimig_sdo;
wire [  16-1:0] joya;
wire [  16-1:0] joyb;
wire [  16-1:0] joyc;
wire [  16-1:0] joyd;
//wire [  8-1:0] kbd_mouse_data;
//wire           kbd_mouse_strobe;
//wire           kms_level;
//wire [  2-1:0] kbd_mouse_type;
//wire [  3-1:0] mouse_buttons;

// Audio
wire [15:0] aud_amiga_left;
wire [15:0] aud_amiga_right; // sigma-delta DAC output right

// UART
wire minimig_rxd;
wire minimig_txd;
wire debug_rxd;
wire debug_txd;

// Realtime clock
wire [63:0] rtc;

////////////////////////////////////////
// toplevel assignments               //
////////////////////////////////////////

// SDRAM
assign SDRAM_CKE        = 1'b1;
assign SDRAM_CLK        = clk_sdram;
assign SDRAM_nCS        = sdram_cs[0];
assign SDRAM_DQML       = sdram_dqm[0];
assign SDRAM_DQMH       = sdram_dqm[1];
assign SDRAM_BA         = sdram_ba;

// reset
assign pll_rst          = 1'b0;
assign sdctl_rst        = PLL_LOCKED & RESET_N;
// The DDR3 controller gets this reset too (minimig_openaars_top), and the CPU's reset not: whoever counts
// answers still to come clears its count with this one, and only with it.
// Known limit: the controller also resets when its own PLL loses its lock (ddr3_top.v, arst_w), and neither ddr3_rst nor
// the users' ddr_ready follows that: ports can stay dead or give wrong lines until the next hard reset.  The DRAM's contents are lost then anyway.
reg ddr3_rst = 1'b1;
always @(posedge CLK_114) ddr3_rst <= !sdctl_rst;
reg [17:0] ddr3_cal_q;                  // (clk_28 reads it; it stands still from the first milliseconds on)
always @(posedge CLK_114) ddr3_cal_q <= {haveddr3 != 0, DDR3_CAL};

// RTG support...

wire rtg_ena; // RTG screen on/off
wire rtg_ena_mm; // RTG screen on/off
wire rtg_clut; // Are we in high-colour or 8-bit CLUT mode?
wire rtg_16bit; // Is high-colour mode 15- or 16-bit?
reg [3:0] rtg_pixelctr; // Counter, compared against rtg_pixelwidth
wire [3:0] rtg_pixelwidth; // Number of clocks per fetch - 1
wire [7:0] rtg_clut_idx; // The currently selected colour in indexed mode
wire rtg_pixel; // Strobe the next pixel from the FIFO

wire hblank_out;
wire vblank_out;
reg rtg_vblank;
wire rtg_blank;
reg rtg_blank_d;
reg rtg_blank_d2;
reg rtg_blank_d3;
reg [6:0] rtg_vbcounter; // Vvbco counter
wire [6:0] rtg_vbend; // Size of VBlank area


wire [7:0] rtg_r; // 16-bit mode RGB data
wire [7:0] rtg_g;
wire [7:0] rtg_b;
reg rtg_clut_in_sel; // Select first or second byte of 16-bit word as CLUT index
reg rtg_clut_in_sel_d;
wire rtg_ext; // Extend the active area by one clock.
wire [7:0] rtg_clut_r; // RGB data from CLUT
wire [7:0] rtg_clut_g;
wire [7:0] rtg_clut_b;


// R9: the RTG card's own raster (rtl/rtg/rtg_crtc.v; design note
// findings/rtg-review/r9-crtc.md).  While the driver has it on (crtc_on)
// the RTG picture's blanking, syncs and frame start are its, and the chipset
// keeps its PAL / NTSC raster; else they are the AGA beam counter's under
// BEAMCON0 DUAL, as before (the fallback: minimig.card NOCRTC, or this
// switch 0, which leaves the block out and makes the driver fall back).
localparam RTG_CRTC = 1;
wire        rtg_crtc_we;    // akiko.vhd: $B80160-$B8017F written
wire [15:0] rtg_crtc_q;     // ... and read
wire        crtc_on, crtc_disp, crtc_hs, crtc_vs, crtc_hblank, crtc_vblank, crtc_fstart, crtc_irq;
// EAGA (S03, rtl/eaga/eaga_raster.v): one raster for the driver and for Apollo's screen sizes.  What a program for Apollo's
// screen wrote, and who is shown, comes from its registers (S05, rtl/eaga/eaga_prog.v, g_eaga_prog below).
wire [4:0]  eaga_size;      // 1 to 21: its picture is to be shown, 0: not
wire [31:0] eaga_base;      // its address, taken where eaga_take falls
wire [15:0] eaga_modulo;    // bytes to skip after a row, signed
wire [2:0]  eaga_fmt;       // Apollo's format, 1 to 6; else black, and in the driver's raster 0: the driver's format
wire        eaga_moving;    // 1: one of these has just changed
wire        eaga_use;       // 1: eaga_base is the picture's address, 0: the driver's is
wire        eaga_in_board, eaga_in_card;   // where eaga_base lies
wire [23:1] eaga_start;     // the driver's
// ... and what S05 needs of the raster
wire [4:0]  eaga_cur;       // the size shown, 0: the driver's picture or the chipset's
wire        eaga_take;      // 1 from a picture's start until a line before its first (the driver's raster: for its line 0): address,
                            // modulo and format may change.  All three and the size must stand still in its last two clocks and one more
wire [11:0] eaga_line;      // the raster's line, 0 = the blank's first ($DFF204)
wire [11:0] eaga_vt, eaga_va;   // its last line and last blank line
wire [15:1] eaga_stride;    // the driver's bytes from line to line
wire [3:0]  eaga_pw;
wire [11:0] eaga_width;
wire        eaga_twice;
wire        eaga_app = EAGA != 0 && eaga_cur != 5'd0;   // Apollo's raster is on
// modulo and format stand still while a picture is shown, as its address does in the pixel path (rtg_blank_d2: a
// palette picture's last pixel is still on its way as eaga_take rises).  A size written in the blank comes a picture later than
// the rest, that picture is black (format 0, from eaga_prog)
reg  [15:0] eaga_mod_q;
reg  [2:0]  eaga_fmt_q = 3'd0;
reg         eaga_use_q = 1'b0;
// a picture begins only when they have stood still for some clocks: with all of a write or with nothing of it
// (writes without a pause: after 16 clocks it begins all the same, black)
reg         eaga_wait = 1'b0;
reg  [4:0]  eaga_late = 5'd0;
wire        eaga_cutoff = &eaga_late[3:1];
// (and as the RTG picture is switched on, in the middle of the raster: what is on their way until then belongs to a program that has ended)
reg  [3:0]  eaga_ena = 4'd0;
wire        eaga_first = EAGA != 0 && !eaga_ena[3];
wire        eaga_open = eaga_take || eaga_first || (eaga_wait && !eaga_late[4] && (eaga_moving || eaga_cutoff));
always @(posedge CLK_114) if (EAGA != 0) begin
    eaga_ena  <= rtg_ena ? {eaga_ena[2:0], 1'b1} : 4'd0;
    eaga_wait <= eaga_open;
    eaga_late <= eaga_open && !eaga_take && !eaga_first ? eaga_late + 5'd1 : 5'd0;
end
always @(posedge CLK_114) if (EAGA != 0 && (eaga_first || (eaga_open && rtg_blank_d2))) {eaga_mod_q, eaga_fmt_q, eaga_use_q} <= {eaga_modulo, eaga_cutoff ? 3'd7 : eaga_fmt, eaga_use};
// the picture's format is a program's; in the driver's raster too (size 0, RiVA).
// shortcut: there no more bytes a pixel than the driver's screen has, whose bytes a row are read; count pixels once a program needs more
wire        eaga_own = eaga_app || eaga_fmt_q != 3'd0;
wire        rtg_pal  = eaga_own ? eaga_fmt_q == 3'd1 : rtg_clut;   // the colour goes through the palette
generate
if (EAGA != 0) begin : g_raster
    wire raster_n;
    eaga_raster myraster
    (
        .clk(CLK_114),
        .reset_n(tg68_rst_114),
        .we(rtg_crtc_we & havertg),
        .a(tg68_host_addr[4:1]),
        .d(tg68_host_d),
        .q(rtg_crtc_q),
        .size(eaga_size),
        .vbl(vblank_out),
        .cur(eaga_cur),
        .pw(eaga_pw),
        .width(eaga_width),
        .twice(eaga_twice),
        .line(eaga_line),
        .vt(eaga_vt),
        .va(eaga_va),
        .on(crtc_on),
        .disp(crtc_disp),
        .hs(crtc_hs),
        .vs(crtc_vs),
        .hblank(crtc_hblank),
        .vblank(crtc_vblank),
        .frame_n(raster_n),
        .irq(crtc_irq)
    );
    assign eaga_take   = !raster_n;
    assign crtc_fstart = 1'b0;
end else if (RTG_CRTC) begin : g_crtc
    rtg_crtc mycrtc
    (
        .clk(CLK_114),
        .reset_n(tg68_rst_114),
        .we(rtg_crtc_we & havertg),
        .a(tg68_host_addr[4:1]),
        .d(tg68_host_d),
        .q(rtg_crtc_q),
        .on(crtc_on),
        .disp(crtc_disp),
        .hs(crtc_hs),
        .vs(crtc_vs),
        .hblank(crtc_hblank),
        .vblank(crtc_vblank),
        .fstart(crtc_fstart),
        .irq(crtc_irq)
    );
end else begin : g_nocrtc
    assign rtg_crtc_q = 16'h8320;   // no C7 signature: the driver keeps DUAL
    assign {crtc_on, crtc_hs, crtc_vs, crtc_hblank, crtc_vblank, crtc_fstart, crtc_irq} = 7'd0;
    assign crtc_disp = 1'b1;
end
if (EAGA == 0) begin : g_noraster
    assign eaga_cur   = 5'd0;
    assign eaga_take  = 1'b0;
    assign eaga_line  = 12'd0;
    assign {eaga_vt, eaga_va} = 24'd0;
    assign eaga_pw    = 4'd0;
    assign eaga_width = 12'd0;
    assign eaga_twice = 1'b0;
end
endgenerate
// the RTG picture's vertical blank, from whichever raster drives it
wire rtg_vbl = crtc_on ? crtc_vblank : rtg_vblank;
// The R10 fetch restarts held through the CRTC's line 0, not on the one-clock
// crtc_fstart: rtg_fetch_sdram counts a burst's words, a burst in flight
// must end inside the reset.
reg crtc_l0 = 1'b0, crtc_hb_d = 1'b0;
always @(posedge CLK_114) begin
    crtc_hb_d <= crtc_hblank;
    if (crtc_fstart)                    crtc_l0 <= 1'b1;
    else if (crtc_hblank && !crtc_hb_d) crtc_l0 <= 1'b0;   // line 1 starts
end
// EAGA: an Apollo picture's address is taken late, a line before the picture
wire rtg_frame_n = (crtc_on ? !(crtc_fstart || crtc_l0 || eaga_open) : !vblank_out) & rtg_ena & !eaga_first;

// clocks a pixel - 1, and the driver's palette modes with two pixels a fetch
wire [3:0] rtg_pw   = eaga_app ? eaga_pw : rtg_pixelwidth;
wire       rtg_half = rtg_clut && !eaga_app;

// RTG data fetch strobe
assign rtg_pixel=(rtg_ena && (!rtg_blank || (!rtg_blank_d && rtg_ext && !eaga_app)) &&
        rtg_pixelctr==rtg_pw) ? 1'b1 : 1'b0;

// R10 / R12 (findings/rtg-review/r10-r12-stride-format.md): 1 = the scan-out
// is rtg_linegen + rtg_fetch_sdram + rtg_fifo (stride, word-exact start,
// split line, per-line restart); 0 = VideoStream as before.  RTG_32BIT (needs
// RTG_STRIDE): A8R8G8B8, two words per pixel, the first read one clock
// before the pixel strobe.
localparam RTG_STRIDE = 1;
localparam RTG_32BIT  = 1;
wire rtg_fmt32;
wire [2:0]  rtg_spr_we; // akiko.vhd: sprite registers / image write / RTG registers (rtg_linegen)
wire rtg_32  = RTG_32BIT && RTG_STRIDE && rtg_fmt32;
wire rtg_pre = rtg_ena && !rtg_blank && rtg_pixelctr + 4'd1 == rtg_pw;
wire [23:0] rtg_rgb32;
// the end of a displayed line, one clock after the extend clock's strobe
wire rtg_line_end = rtg_blank_d && !rtg_blank_d2 && !rtg_vbl;

wire rtg_clut_pixel;
assign rtg_clut_pixel = rtg_clut_in_sel & !rtg_clut_in_sel_d; // Detect rising edge;
reg rtg_pixel_d;

reg [2:0] vga_strobe_ctr;
wire vga_strobe;
assign vga_strobe = vga_strobe_ctr==3'b000 ? 1'b1 : 1'b0;

// The pixel strobe for the scaler (and the dither module).  The 256-colour modes' colour comes one clock
// later (akiko.vhd's palette register), their strobe with it.
reg rtg_clut_stb;
always @(posedge CLK_114) rtg_clut_stb <= rtg_pixel_d | (rtg_clut_pixel && (rtg_half || !eaga_own));
assign VGA_PIXEL=rtg_ena ? (rtg_pal ? rtg_clut_stb : rtg_pixel_d) : vga_strobe;

assign rtg_blank = crtc_on ? crtc_vblank | crtc_hblank : rtg_vblank | hblank_out;

always @(posedge CLK_114) begin
    rtg_pixel_d<=rtg_pixel;
    vga_strobe_ctr<=_15khz ? {vga_strobe_ctr[2:1],1'b0}+3'b010 : vga_strobe_ctr+3'b001;

    // Delayed copies of signals
    rtg_blank_d<=rtg_blank;
    rtg_blank_d2<=rtg_blank_d;
    rtg_clut_in_sel_d<=rtg_clut_in_sel;

    // Alternate colour index at twice the fetch clock.
    if(rtg_pixelctr=={1'b0,rtg_pw[3:1]})
        rtg_clut_in_sel<=1'b1;

    // Increment the fetch clock, reset during blank.
    if(rtg_blank || rtg_pixel) begin
        rtg_pixelctr<=3'b0;
        rtg_clut_in_sel<=1'b0;
    end
    else begin
        rtg_pixelctr<=rtg_pixelctr+1;
    end
end

always @(posedge CLK_28) begin
    // Handle vblank manually, since the OS makes it awkward to use the chipset for this.
    cs_reg    <= #1 cs;
    vs_reg    <= #1 vs;
    hs_reg    <= #1 hs;
    if(vblank_out) begin
        rtg_vblank<=1'b1;
        rtg_vbcounter<=5'b0;
    end
    else if(rtg_vbcounter==rtg_vbend) begin
        rtg_vblank<=1'b0;
    end
    else if(hs & !hs_reg) begin
        rtg_vbcounter<=rtg_vbcounter+1;
    end
end

wire [25:4] rtg_baseaddr;
wire [25:0] rtg_addr;
wire [15:0] rtg_dat;

// EAGA: the pixel path's colour (8 bit: the palette index in its red), and black in place of a picture it cannot show
wire [23:0] eaga_rgb;
wire        eaga_black;

assign rtg_clut_idx = EAGA != 0 ? eaga_rgb[23:16] : rtg_clut_in_sel_d ? rtg_dat[7:0] : rtg_dat[15:8];
assign rtg_r=EAGA != 0 ? eaga_rgb[23:16] : rtg_32 ? rtg_rgb32[23:16] : rtg_16bit ? {rtg_dat[15:11],rtg_dat[15:13]} : {rtg_dat[14:10],rtg_dat[14:12]};
assign rtg_g=EAGA != 0 ? eaga_rgb[15:8] : rtg_32 ? rtg_rgb32[15:8] : rtg_16bit ? {rtg_dat[10:5],rtg_dat[10:9]} : {rtg_dat[9:5],rtg_dat[9:7]};
assign rtg_b=EAGA != 0 ? eaga_rgb[7:0] : rtg_32 ? rtg_rgb32[7:0] : {rtg_dat[4:0],rtg_dat[4:2]};

wire rtg_ramreq;
wire [15:0] rtg_fromram;
wire rtg_fill;

// Replicate the CPU's address mangling (TG68K.vhd ramaddr), including the
// first ZIII board's bank stripe: in that board ($1000000 in the SDRAM) bit
// RTG_STRIPE and the bank bit 23 change places (TG68K.vhd z3ram_stripe).
// The scan-out sweeps the two banks in turn and the CPU gets slot 1 for the
// other one (findings/rtg-review/report.md R4, sim/rtg_vram).  0 = off.
// Bit 8 (256-byte stripes): best in sim/rtg_vram at 1280x720 16-bit, CPU
// writes 58.6% of the rounds (bits 10/12/14/16: 56.0/52.9/51.1/53.6%, no
// stripe 14.9%), no underrun.  Below 64 bytes the stripe_model underruns.
localparam RTG_STRIPE = RTG_DDR3 ? 0 : 8;   // (RTG_DDR3: the SDRAM board is plain fast RAM)
wire [25:0] rtg_addr_mangled;
wire        rtg_bank   = rtg_addr[23]^(rtg_addr[22]|rtg_addr[21]);
wire        rtg_stripe = RTG_STRIPE != 0 && rtg_addr[25:24] == 2'b01;
assign rtg_addr_mangled[25:24]=rtg_addr[25:24];
assign rtg_addr_mangled[23]=rtg_stripe ? rtg_addr[RTG_STRIPE] : rtg_bank;
assign rtg_addr_mangled[22:0]=rtg_stripe ? (rtg_addr[22:0] & ~(23'd1 << RTG_STRIPE)) | ({22'd0, rtg_bank} << RTG_STRIPE)
                                         : rtg_addr[22:0];

// NATTY's readers of fast RAM: the SDRAM's RTG port, and with EAGA its second reader of the DDR3
wire        nt_sd_req;
wire [25:0] nt_sd_addr;
wire        nt_x_req, nt_x_accept, nt_x_valid;
wire [27:4] nt_x_addr;
// EAGA_CHIP: EAGA's picture in chip RAM, by natty_mem
wire        pic_req, pic_fill;
wire [23:4] pic_addr;

// RTG_DDR3: the scan-out FIFO is low, the blitter holds off (rtg_fetch_ddr3)
wire        rtg_vid_low;
wire [15:0] aud_fromram;      // here, above g_eaga: Vivado makes a net of its own in that block of a name used before its declaration, without a driver
generate if (EAGA != 0 && !(RTG_DDR3 && havertg)) begin : g_eaga_error
    EAGA_needs_RTG_DDR3_and_havertg stop_here ();
end else if (EAGA != 0) begin : g_eaga
wire [23:1] e_start, e_sbase;
wire [15:1] e_stride;
wire [11:0] e_words, e_split;
eaga_regs myregs
(
    .clk(CLK_114),
    .reset_n(tg68_rst_114),
    .we(rtg_spr_we[2]),
    .a(tg68_host_addr[7:1]),
    .d(tg68_host_d),
    .start(e_start),
    .sbase(e_sbase),
    .stride(e_stride),
    .words(e_words),
    .split(e_split),
    .fmt32(rtg_fmt32)
);
assign eaga_start = e_start;
assign eaga_stride = e_stride;
// the boards as TG68K.vhd's z3_ddr3_decode gets them, as for the Honig unit below
reg  [31:0] e_z3_base = 32'd0;
reg  [3:0]  e_z3_ena  = 4'd0;
reg         e_card    = 1'b0;
always @(posedge CLK_114) begin
    e_z3_base <= {cpu_boards[0 +: 24], cpu_boards[32 +: 8]};
    e_z3_ena  <= {cpu_boards[40 +: 3], cpu_boards[46]};
    e_card    <= cpu_boards[44];
end
// every pixel is a step here; the old path's 8-bit pixels were halves of a word, the first one half way
wire e_adv = rtg_pixel | (rtg_half & rtg_ena & !rtg_blank & rtg_pixelctr == {1'b0,rtg_pw[3:1]});
eaga_pixel #(.SIZE_LOG2(z3ram3_size_log2), .EXTRA(ddr3_extra_boards), .CHIP(EAGA_CHIP)) mypixel
(
    .clk(CLK_114),
    .reset_n(rtg_frame_n),
    // The driver's picture is in the card, whatever the boards are
    .z3_base(e_z3_base),
    .z3_ena(e_z3_ena),
    .card_ena(e_card),
    .base({eaga_base[31:24], eaga_use ? eaga_base[23:0] : {e_start, 1'b0}}),
    .in_drv(!eaga_use),
    .in_board(eaga_in_board),
    .in_card(eaga_in_card),
    .fmt(eaga_own ? eaga_fmt_q : rtg_clut ? 3'd1 : rtg_fmt32 ? 3'd5 : rtg_16bit ? 3'd2 : 3'd3),
    .dense(rtg_pw == 4'd0),
    .width(eaga_app ? eaga_width : e_words),
    .unit(!eaga_app ? 2'd1 : eaga_fmt_q == 3'd1 ? 2'd0 : eaga_fmt_q == 3'd4 ? 2'd2 : eaga_fmt_q == 3'd5 ? 2'd3 : 2'd1),
    .step_own(!eaga_app),
    .twice(eaga_twice && eaga_app),
    .step(eaga_app ? eaga_mod_q : {e_stride, 1'b0}),
    .split(eaga_app || eaga_use_q ? 12'hfff : e_split),
    .sbase({e_sbase, 1'b0}),
    .vreq(DDR3_VID_REQ_VALID),
    .vaddr(DDR3_VID_REQ_ADDR),
    .vaccept(DDR3_VID_REQ_ACCEPT),
    .vvalid(DDR3_VID_RESP_VALID),
    .vdata(DDR3_RTG_RESP_RDATA),
    .mem_rst(ddr3_rst),
    .low(rtg_vid_low),
    .aux_req(nt_x_req),
    .aux_addr(nt_x_addr),
    .aux_accept(nt_x_accept),
    .aux_valid(nt_x_valid),
    .chip8m(chip8m),
    .prog_hi(eaga_base[23:21]),
    .c_req(pic_req),
    .c_addr(pic_addr),
    .c_fill(pic_fill),
    .c_d(aud_fromram),
    .adv(e_adv),
    .line_end(rtg_line_end),
    .rgb(eaga_rgb),
    .black(eaga_black)
);
assign rtg_addr   = 26'd0;
assign rtg_ramreq = 1'b0;
assign rtg_dat    = 16'd0;
assign rtg_rgb32  = 24'd0;
end else if (RTG_STRIDE) begin : rtg_fetch
wire [25:1] ln_addr;
wire [11:0] ln_words;
wire        ln_next, f_we;
wire [15:0] f_wd;
wire [10:0] f_level;
rtg_linegen mylg
(
    .clk(CLK_114),
    .reg_rst_n(tg68_rst_114),   // low = reset (as rtg_sprite's reset_n)
    .reset_n(rtg_frame_n),
    .we(rtg_spr_we[2]),
    .a(tg68_host_addr[7:1]),
    .d(tg68_host_d),
    .fmt32(rtg_fmt32),
    .ln_addr(ln_addr),
    .ln_words(ln_words),
    .ln_next(ln_next)
);
if (RTG_DDR3) begin : g_fetch_ddr3
rtg_fetch_ddr3 #(.BASE(4'hF)) myfetch
(
    .clk(CLK_114),
    .reset_n(rtg_frame_n),
    .enable(rtg_ena),
    .ln_addr(ln_addr),
    .ln_words(ln_words),
    .ln_next(ln_next),
    .vreq(DDR3_VID_REQ_VALID),
    .vaddr(DDR3_VID_REQ_ADDR),
    .vaccept(DDR3_VID_REQ_ACCEPT),
    .vvalid(DDR3_VID_RESP_VALID & havertg),
    .vdata(DDR3_RTG_RESP_RDATA),
    .mem_rst(ddr3_rst),
    .we(f_we),
    .wd(f_wd),
    .level(f_level),
    .low(rtg_vid_low)
);
assign rtg_addr   = 26'd0;
assign rtg_ramreq = 1'b0;
end else begin : g_fetch_sdram
rtg_fetch_sdram myfetch
(
    .clk(CLK_114),
    .reset_n(rtg_frame_n),
    .enable(rtg_ena),
    .ln_addr(ln_addr),
    .ln_words(ln_words),
    .ln_next(ln_next),
    .a(rtg_addr),
    .req(rtg_ramreq),
    .d(rtg_fromram),
    .fill(rtg_fill & havertg),
    .we(f_we),
    .wd(f_wd),
    .level(f_level)
);
assign DDR3_VID_REQ_VALID = 1'b0;
assign DDR3_VID_REQ_ADDR  = 32'd0;
assign rtg_vid_low        = 1'b0;
end
rtg_fifo myfifo
(
    .clk(CLK_114),
    .reset_n(rtg_frame_n),
    .we(f_we),
    .wd(f_wd),
    .level(f_level),
    .words(ln_words),
    .line_end(rtg_line_end),
    .rdreq(rtg_pixel & havertg),
    .pre(rtg_pre & havertg),
    .fmt32(rtg_32),
    .q(rtg_dat),
    .rgb32(rtg_rgb32)
);
end else begin : rtg_vs
assign DDR3_VID_REQ_VALID = 1'b0;   // (RTG_DDR3 needs RTG_STRIDE)
assign DDR3_VID_REQ_ADDR  = 32'd0;
assign rtg_vid_low        = 1'b0;
assign rtg_fmt32 = 1'b0;
assign rtg_rgb32 = 24'd0;
VideoStream myvs
(
    .clk(CLK_114),
    .reset_n((crtc_on ? !crtc_fstart : !vblank_out) & rtg_ena),
    .enable(rtg_ena),
    .baseaddr({rtg_baseaddr[24:4],4'b0}),
    // SDRAM interface
    .a(rtg_addr),
    .req(rtg_ramreq),
    .d(rtg_fromram),
    .fill(rtg_fill & havertg),
    // Display interface
    .rdreq(rtg_pixel & havertg),
    .q(rtg_dat)
);
end
if (EAGA == 0) begin : g_noeaga
assign nt_x_accept = 1'b0;
assign nt_x_valid  = 1'b0;
assign pic_req     = 1'b0;
assign pic_addr    = 20'd0;
assign eaga_rgb   = 24'd0;
assign eaga_black = 1'b0;
assign eaga_start = 23'd0;
assign eaga_stride = 15'd0;
assign {eaga_in_board, eaga_in_card} = 2'b00;
end
endgenerate

// The RTG mouse sprite (R7), aligned with the picture's colour below.
wire        spr_on;
wire        spr_half;       // EAGA: ... half transparent
wire [23:0] spr_rgb;

wire [1:0]  eg_spr_we;      // TG68K.vhd (eaga): Apollo's old pointer, its colours and its image
wire        eg_ptr_we, eg_ptr_y;
wire [13:0] eg_ptr_d;
wire        eg_np_we, eg_np_win;   // ... Apollo's new pointer: a word on the unit's port (assigned below its wires)
wire [10:1] eg_np_a;
wire [15:0] eg_np_d;
wire        eaga_hn_tgl, eaga_pt_hit;     // the Copper's words, and: it is one for the pointers
wire [5:1]  eaga_t_a;
wire [15:0] eaga_t_d;
rtg_sprite #(.EAGA(EAGA)) myspr
(
    .clk(CLK_114),
    .reset_n(tg68_rst_114),
    .reg_we(rtg_spr_we[0]),
    .img_we(rtg_spr_we[1]),
    .a(tg68_host_addr[7:1]),
    .d(tg68_host_d),
    .col_we(eg_spr_we[0]),
    .pimg_we(eg_spr_we[1]),
    .pos_we(eg_ptr_we),
    .pos_y(eg_ptr_y),
    .pos_d(eg_ptr_d),
    .app(eaga_app),
    .rep(eaga_app && eaga_twice && eaga_line[0]),      // (the first of a row's two lines has an odd number)
    .np_we(eg_np_we),
    .np_win(eg_np_win),
    .np_a(eg_np_a),
    .np_d(eg_np_d),
    .x_tgl(eaga_hn_tgl), .x_hit(eaga_pt_hit), .x_a(eaga_t_a), .x_d(eaga_t_d),
    .pix_adv(rtg_pixel_d | (rtg_clut_pixel & rtg_half)),
    .blank(rtg_blank),
    .vblank(rtg_vbl),
    .clut(rtg_pal),
    .on(spr_on),
    .half(spr_half),
    .rgb(spr_rgb)
);

// R11 write combining (findings/rtg-review/r11-write-combining.md): CPU writes
// to SDRAM banks 1-3 (Zorro II RAM, the SDRAM Zorro III board = RTG memory)
// go to the SDRAM as 16-byte lines.  0 = the controller as before (board A/B).
// With RTG_DDR3 it still speeds up Zorro II RAM and the SDRAM board (fast
// RAM); 0 there gives its LUTs back (findings/rtg-review/rtg-ddr3.md).
localparam WCOMB = SDRAM_WCOMB;

// The RTG blitter (R8, findings/rtg-review/r8-blitter.md): fill and copy in
// the video memory, through sdram_ctrl's bl_* port (rtg_blit_sdram.v maps
// it onto the SDRAM Zorro III board, with the same RTG_STRIPE).  Needs WCOMB.
// 0 = not built: akiko's window then reads 0, and the driver stays software.
localparam BLIT = 1;
// RTG_DDR3: 1 = rtg_blit2 (findings/rtg-review/blit-engine2.md), the engine
// straight on the island's rtg_* port; 0 = rtg_blit + rtg_blit_ddr3 as before.
localparam BLIT2 = 1;
wire         rtg_blt_we;    // akiko.vhd: blitter registers, $B801C0-$B801DF
wire [15:0]  rtg_blt_q;
wire         rtg_blt_we32;  // TG68K.vhd: the long-word window $B80800-$B808FF (rtg_blt_fast)
wire [5:0]   rtg_blt_a32;
wire [31:0]  rtg_blt_d32;
wire         bl_rd_req, bl_rd_ack, bl_rd_valid, bl_wr_req, bl_wr_ack;
// sdram_ctrl's side of the line port (RTG_DDR3: rtg_blit_ddr3's instead)
wire         sd_bl_rd_ack, sd_bl_rd_valid, sd_bl_wr_ack, sd_bl_fence_ok, sd_bl_wr_idle;
wire [15:0]  sd_bl_rd_dat;
wire         bl_fence, bl_fence_ok, bl_wr_idle;
wire [23:4]  blt_rd_ofs, blt_wr_ofs;
wire [25:4]  bl_rd_adr, bl_wr_adr;
wire [15:0]  bl_rd_dat, blt_wr_be, bl_wr_dqm;
wire [127:0] bl_wr_dat;
// HONIG: the unit's register port (TG68K.vhd honig_port)
wire         mg_we, mg_long, mg_reg_busy, mg_busy;
wire [5:1]   mg_a;
wire [31:0]  mg_d;
wire [15:0]  mg_q;
// NATTY: its part of that port, its channels 0-3 beside Paula, its sound, its place on the SDRAM's sound port
wire         nt_we, nt_busy, nt_inten, nt_irq;
wire [10:6]  nt_a;
wire [15:0]  nt_q;
wire [3:0]   nt_new, nt_set, nt_clr, nt_req, nt_end;
wire signed [19:0] nt_left, nt_right;
wire         snd_req, snd_ok;                // NATTY_COH: its question to the CPU's data cache before it reads Fast RAM
wire [31:6]  snd_ln;
wire         chipset_reset;
// a write of it that the DDR3 controller has taken, a clock late; ext_busy stays until the last one is out
reg          mg_ext_stb = 1'b0, mg_ext_busy = 1'b0, mg_ext_card = 1'b0;    // (.._card: into the card's memory)
reg  [21:6]  mg_ext_addr = 16'd0;
// the Copper's words for the unit, and: it has written since the unit was idle.  The core cannot know which memory they name, so until the unit is
// idle it drops no line for it (a changed one of another address could be among them) and writes everything through, as for a picture of the Copper's
wire         eaga_hn_hit;                // (their toggle eaga_hn_tgl is declared at the pointer)
wire [1:0]   eaga_nt_hit;               // ... and for Natty
wire [7:6]   eaga_nt_a;
reg          mg_cop = 1'b0;
// EAGA's screen, for the same cache (EAGA_COH, plan/complete/in-progress/S04-cache.md): a mode or a P96 screen is on; its registers
// name a picture outside of the card.  Both as written, by the CPU or by the Copper, not as shown
wire         eaga_scr, eaga_hold;
// CORE_MAP: the length of that picture in blocks of 64 KB, rounded up; eaga_all: it does not count (eaga.md section 4)
wire  [6:0]  eaga_n;
wire         eaga_all;
// EAGA: the programs' registers, on the unit's port and off the Copper's
wire         eg_we, eg_hold;
wire [6:1]   eg_ra;
wire [15:0]  eg_q;
wire         eaga_t_tgl;
wire         eaga_pal_tgl;
wire [31:0]  eaga_pal;
assign       eg_np_a = {nt_a, mg_a};
assign       eg_np_d = mg_d[15:0];
generate if (EAGA != 0) begin : g_eaga_prog
reg          prog_n = 1'b0;             // the chipset's reset takes a program's mode as well: the CPU's RESET instruction too, as Natty's
always @(posedge CLK_114) prog_n <= tg68_rst_114 && !chipset_reset;
eaga_prog myprog
(
    .clk(CLK_114),
    .reset_n(tg68_rst_114), .prog_n(prog_n),
    .p_we(eg_we), .p_a(mg_a), .p_d(mg_d[15:0]), .p_ra(eg_ra), .p_hold(eg_hold), .q(eg_q),
    .t_tgl(eaga_t_tgl), .t_a(eaga_t_a), .t_d(eaga_t_d),
    .we(rtg_spr_we[2]), .a(tg68_host_addr[7:1]), .d(tg68_host_d), .start(eaga_start), .clut(rtg_clut), .f16(rtg_16bit), .fmt32(rtg_fmt32), .ena_mm(rtg_ena_mm),
    .cur(eaga_cur), .line(eaga_line), .vt(eaga_vt), .va(eaga_va), .width(eaga_width), .stride(eaga_stride), .in_board(eaga_in_board), .in_card(eaga_in_card),
    .addr(eaga_base), .use_addr(eaga_use), .size(eaga_size), .fmt(eaga_fmt), .modulo(eaga_modulo), .moving(eaga_moving),
    .scr(eaga_scr), .hold(eaga_hold), .n(eaga_n), .all(eaga_all),
    .ptr_we(eg_ptr_we), .ptr_y(eg_ptr_y), .ptr_d(eg_ptr_d)
);
end else begin : g_no_eaga_prog
assign eg_q        = 16'd0;
assign eaga_size   = 5'd0;
assign eaga_base   = 32'd0;
assign eaga_modulo = 16'd0;
assign eaga_fmt    = 3'd0;
assign eaga_use    = 1'b0;
assign eaga_moving = 1'b0;
assign {eaga_scr, eaga_hold} = 2'b00;
assign {eaga_n, eaga_all} = {7'd0, 1'b1};
assign {eg_ptr_we, eg_ptr_y, eg_ptr_d} = 16'd0;
end endgenerate
generate
if (BLIT != 0 && BLIT2 != 0 && RTG_DDR3 && havertg) begin : g_blit2
    // (sdram_ctrl's bl_* port is tied off below: its BLIT is 0)
    wire         b2_req_valid, b2_req_accept, b2_resp_valid;
    wire [15:0]  b2_req_wr;
    wire [31:0]  b2_req_addr;
    wire [127:0] b2_req_wdata, b2_resp_rdata;
    rtg_blit2 #(.BASE(4'hF)) myblit2 (
        .clk(CLK_114), .reset_n(tg68_rst_114),
        .reg_we(rtg_blt_we), .a(tg68_host_addr[4:1]), .d(tg68_host_d),
        .reg_we32(rtg_blt_we32), .a32(rtg_blt_a32), .d32(rtg_blt_d32),
        .busy(blt_fence), .status(rtg_blt_q),
        .cpu_wr_idle(blt_wr_idle), .hold(rtg_vid_low),
        .req_valid(b2_req_valid), .req_wr(b2_req_wr), .req_addr(b2_req_addr),
        .req_wdata(b2_req_wdata), .req_accept(b2_req_accept),
        .resp_valid(b2_resp_valid), .resp_rdata(b2_resp_rdata), .mem_rst(ddr3_rst)
    );
    if (HONIG != 0) begin : g_honig
    // the boards as TG68K.vhd's z3_ddr3_decode gets them; a register: they come from clk_28 logic and never change under a job
    reg  [31:0]  mg_base = 32'd0;
    reg  [3:0]   mg_ena  = 4'd0;
    reg          mg_rtg  = 1'b0;
    wire         mg_x_we;
    always @(posedge CLK_114) begin
        mg_base <= {cpu_boards[0 +: 24], cpu_boards[32 +: 8]};
        mg_ena  <= {cpu_boards[40 +: 3], cpu_boards[46]};
        mg_rtg  <= cpu_boards[44];
    end
    always @(posedge CLK_114) begin     // (the RTG blitter's writes too while a job runs: harmless)
        mg_cop      <= mg_x_we || (mg_cop && mg_busy);
        mg_ext_stb  <= mg_busy && !mg_cop && DDR3_RTG_REQ_VALID && DDR3_RTG_REQ_ACCEPT && DDR3_RTG_REQ_WR != 16'd0;
        mg_ext_busy <= mg_busy;
        mg_ext_addr <= DDR3_RTG_REQ_ADDR[21:6];
        mg_ext_card <= DDR3_RTG_REQ_ADDR[27:24] == 4'hF;                    // (rtg_blit2's BASE)
    end
    honig #(.SIZE_LOG2(z3ram3_size_log2), .EXTRA(ddr3_extra_boards)) myhonig (
        .clk(CLK_114), .reset_n(tg68_rst_114),
        .reg_we(mg_we), .reg_long(mg_long), .reg_a(mg_a), .reg_d(mg_d), .reg_busy(mg_reg_busy), .reg_q(mg_q), .busy(mg_busy),
        .x_tgl(eaga_hn_tgl), .x_hit(eaga_hn_hit), .x_a(eaga_t_a), .x_d(eaga_t_d), .x_we(mg_x_we),
        .z3_base(mg_base), .z3_ena(mg_ena), .rtg_ena(mg_rtg), .hold(rtg_vid_low),
        .b_req_valid(b2_req_valid), .b_req_wr(b2_req_wr), .b_req_addr(b2_req_addr), .b_req_wdata(b2_req_wdata),
        .b_req_accept(b2_req_accept), .b_resp_valid(b2_resp_valid), .b_resp_rdata(b2_resp_rdata),
        .req_valid(DDR3_RTG_REQ_VALID), .req_wr(DDR3_RTG_REQ_WR), .req_addr(DDR3_RTG_REQ_ADDR), .req_wdata(DDR3_RTG_REQ_WDATA),
        .req_accept(DDR3_RTG_REQ_ACCEPT), .resp_valid(DDR3_RTG_RESP_VALID), .resp_rd(DDR3_RTG_RESP_RD), .resp_rdata(DDR3_RTG_RESP_RDATA), .mem_rst(ddr3_rst)
    );
    end else begin : g_nohonig
    assign DDR3_RTG_REQ_VALID = b2_req_valid;
    assign DDR3_RTG_REQ_WR    = b2_req_wr;
    assign DDR3_RTG_REQ_ADDR  = b2_req_addr;
    assign DDR3_RTG_REQ_WDATA = b2_req_wdata;
    assign b2_req_accept = DDR3_RTG_REQ_ACCEPT;
    assign b2_resp_valid = DDR3_RTG_RESP_VALID;
    assign b2_resp_rdata = DDR3_RTG_RESP_RDATA;
    end
    assign bl_rd_req = 1'b0;
    assign bl_wr_req = 1'b0;
    assign bl_fence  = 1'b0;
    assign bl_rd_adr = 22'd0;
    assign bl_wr_adr = 22'd0;
    assign bl_wr_dat = 128'd0;
    assign bl_wr_dqm = 16'hFFFF;
end else if (BLIT != 0 && (WCOMB != 0 || RTG_DDR3) && havertg) begin : g_blit
    assign blt_fence = bl_fence;
    rtg_blit myblit (
        .clk(CLK_114), .reset_n(tg68_rst_114),
        .reg_we(rtg_blt_we), .a(tg68_host_addr[4:1]), .d(tg68_host_d),
        .busy(), .status(rtg_blt_q),
        .rd_req(bl_rd_req), .rd_adr(blt_rd_ofs), .rd_ack(bl_rd_ack),
        .rd_valid(bl_rd_valid), .rd_dat(bl_rd_dat),
        .wr_req(bl_wr_req), .wr_adr(blt_wr_ofs), .wr_dat(bl_wr_dat), .wr_be(blt_wr_be),
        .wr_ack(bl_wr_ack),
        .fence(bl_fence), .fence_ok(bl_fence_ok), .wr_idle(bl_wr_idle)
    );
    if (RTG_DDR3) begin : g_blit_ddr3
    // (sdram_ctrl's bl_* port is tied off below: its BLIT is 0)
    rtg_blit_ddr3 #(.BASE(4'hF)) myblit_ddr3 (
        .clk(CLK_114),
        .rd_req(bl_rd_req), .rd_adr(blt_rd_ofs), .rd_ack(bl_rd_ack), .rd_valid(bl_rd_valid), .rd_dat(bl_rd_dat),
        .wr_req(bl_wr_req), .wr_adr(blt_wr_ofs), .wr_dat(bl_wr_dat), .wr_be(blt_wr_be), .wr_ack(bl_wr_ack),
        .fence(bl_fence), .fence_ok(bl_fence_ok), .wr_idle(bl_wr_idle), .cpu_wr_idle(blt_wr_idle),
        .hold(rtg_vid_low),
        .req_valid(DDR3_RTG_REQ_VALID), .req_wr(DDR3_RTG_REQ_WR), .req_addr(DDR3_RTG_REQ_ADDR),
        .req_wdata(DDR3_RTG_REQ_WDATA), .req_accept(DDR3_RTG_REQ_ACCEPT),
        .resp_valid(DDR3_RTG_RESP_VALID), .resp_rdata(DDR3_RTG_RESP_RDATA), .mem_rst(ddr3_rst)
    );
    assign bl_rd_adr = 22'd0;
    assign bl_wr_adr = 22'd0;
    assign bl_wr_dqm = 16'hFFFF;
    end else begin : g_blit_sdram
    rtg_blit_sdram #(.STRIPE(RTG_STRIPE)) myblit_sdram (
        .rd_ofs(blt_rd_ofs), .wr_ofs(blt_wr_ofs), .wr_be(blt_wr_be),
        .rd_adr(bl_rd_adr), .wr_adr(bl_wr_adr), .wr_dqm(bl_wr_dqm)
    );
    assign DDR3_RTG_REQ_VALID = 1'b0;
    assign DDR3_RTG_REQ_WR    = 16'd0;
    assign DDR3_RTG_REQ_ADDR  = 32'd0;
    assign DDR3_RTG_REQ_WDATA = 128'd0;
    assign bl_rd_ack   = sd_bl_rd_ack;
    assign bl_rd_valid = sd_bl_rd_valid;
    assign bl_rd_dat   = sd_bl_rd_dat;
    assign bl_wr_ack   = sd_bl_wr_ack;
    assign bl_fence_ok = sd_bl_fence_ok;
    assign bl_wr_idle  = sd_bl_wr_idle;
    end
end else begin : g_noblit
    assign blt_fence = 1'b0;
    assign DDR3_RTG_REQ_VALID = 1'b0;
    assign DDR3_RTG_REQ_WR    = 16'd0;
    assign DDR3_RTG_REQ_ADDR  = 32'd0;
    assign DDR3_RTG_REQ_WDATA = 128'd0;
    assign bl_rd_ack   = sd_bl_rd_ack;
    assign bl_rd_valid = sd_bl_rd_valid;
    assign bl_rd_dat   = sd_bl_rd_dat;
    assign bl_wr_ack   = sd_bl_wr_ack;
    assign bl_fence_ok = sd_bl_fence_ok;
    assign bl_wr_idle  = sd_bl_wr_idle;
    assign rtg_blt_q = 16'd0;
    assign bl_rd_req = 1'b0;
    assign bl_wr_req = 1'b0;
    assign bl_fence  = 1'b0;
    assign bl_rd_adr = 22'd0;
    assign bl_wr_adr = 22'd0;
    assign bl_wr_dat = 128'd0;
    assign bl_wr_dqm = 16'hFFFF;
end
if (HONIG == 0) begin : g_nomg
    assign mg_reg_busy = 1'b0;
    assign mg_busy     = 1'b0;
    assign mg_q        = 16'd0;
end else if (!(BLIT != 0 && BLIT2 != 0 && RTG_DDR3 && havertg && haveddr3 && ap080 != 0)) begin : g_mg_error
    HONIG_needs_RTG_DDR3_BLIT2_havertg_and_ap080 stop_here ();
end
endgenerate

// RTG on: its picture, black in its blanking and while SetDisplay has it
// off (under DUAL Agnus blanks the chipset there, so it was black already)
// (EAGA: an Apollo picture's colour is there a clock earlier, unless it goes through the palette)
wire rtg_show = !(eaga_app && !rtg_pal ? rtg_blank_d : rtg_blank_d2) && crtc_disp && !eaga_black;
// The pointer over the picture.  EAGA: Apollo's new one may be half transparent, the mean of it and the picture; one adder a colour
// for that and for the other two cases, (a + a) / 2
wire [23:0] rtg_pic = rtg_pal ? {rtg_clut_r, rtg_clut_g, rtg_clut_b} : {rtg_r, rtg_g, rtg_b};
wire [23:0] rtg_top = spr_on ? spr_rgb : rtg_pic;
wire [23:0] rtg_und = spr_half ? rtg_pic : rtg_top;
wire [8:0]  mean_r = rtg_top[23:16] + rtg_und[23:16], mean_g = rtg_top[15:8] + rtg_und[15:8], mean_b = rtg_top[7:0] + rtg_und[7:0];
wire [23:0] rtg_out = EAGA != 0 ? {mean_r[8:1], mean_g[8:1], mean_b[8:1]} : rtg_top;
always @ (posedge CLK_114) begin
    red_reg   <= #1 rtg_ena ? !rtg_show ? 8'd0 : rtg_out[23:16] : red;
    green_reg <= #1 rtg_ena ? !rtg_show ? 8'd0 : rtg_out[15:8]  : green;
    blue_reg  <= #1 rtg_ena ? !rtg_show ? 8'd0 : rtg_out[7:0]   : blue;
end


// The picture out: the registers above, unchanged.  (The bitmap OSD's mix
// was here, combinational on these outputs -- osd_window ? {osd_r,
// red_reg[7:2]} : red_reg -- and went with the bitmap OSD in OSD redesign
// Phase 6, so VGA_R/G/B keep their one register stage, red_reg & co., from
// VGA_PIXEL's domain: the RTG 1:1 path's strobe tap RTG_STB_LAT is the same.
// The OSD is the 720p text layer in the HDMI chain, written through OSD_TXT.)
assign VGA_CS           = cs_reg;
// the scaler's input mux (pal_to_ddr takes !VGA_HS / !VGA_VS): the RTG
// raster's syncs while it drives the picture, else the chipset's
assign VGA_VS           = crtc_on ? !crtc_vs : vsyncpol ^ vs_reg;
assign VGA_HS           = crtc_on ? !crtc_hs : hsyncpol ^ hs_reg;
assign VGA_R[7:0]       = red_reg[7:0];
assign VGA_G[7:0]       = green_reg[7:0];
assign VGA_B[7:0]       = blue_reg[7:0];



// Audio for CD images
wire aud_int;
reg [15:0] aud_left;
reg [15:0] aud_right; // sigma-delta DAC output right

reg aud_tick;
reg aud_tick_d;
reg aud_next;

wire [24:0] aud_addr;
wire [15:0] aud_sample;

wire aud_ramreq;
wire aud_fill;
wire aud_ena_host;
wire aud_ena_cpu;
wire aud_clear;

wire [23:0] aud_ramaddr;
wire [22:0] cd_ramaddr;          // CD audio's side of that port; Natty is the other
wire cd_ramreq;
wire cd_fill;
assign cd_ramaddr[15:0]=aud_addr;
assign cd_ramaddr[22:16]=7'b1101111; // 0x6f0000 in SDRAM, 0x040000 to host, 0xec0000 to Amiga

reg [9:0] aud_ctr;
always @(posedge CLK_28) begin
    aud_ctr<=aud_ctr+1;
    if (aud_ctr==10'd642) begin
        aud_tick<=1'b1;
        aud_ctr<=10'b0;
    end
    else
        aud_tick<=1'b0;
end

//  tick:   0 0 1 1 1 1 0 0
//  tick_d: 0 0 0 1 1 1 1 0
// tick^tick_d  1 0 0 0 1 0
always @(posedge CLK_114) begin
    aud_tick_d<=aud_tick;
    aud_next<=aud_tick ^ aud_tick_d;
    if (aud_tick_d==1)
        aud_left<={aud_sample[7:0],aud_sample[15:8]};
    else
        aud_right<={aud_sample[7:0],aud_sample[15:8]};
end

//assign AUDIO_L={aud_left[7:0],aud_left[15:9]};
//assign AUDIO_R={aud_right[7:0],aud_right[15:9]};

// We can use the same type of FIFO as we use for video.
VideoStream myaudiostream
(
    .clk(CLK_114),
    .reset_n(aud_ena_host | aud_ena_cpu), // !aud_clear),
    .enable(aud_ena_host | aud_ena_cpu),
    .baseaddr(25'b0),
    // SDRAM interface
    .a(aud_addr),
    .req(cd_ramreq),
    .d(aud_fromram),
    .fill(cd_fill & haveaudio),
    // Display interface
    .rdreq(aud_next & haveaudio),
    .q(aud_sample)
);


//// amiga clocks ////
// The AP68040's own clock: clk_114 / 3 = 37.8125 MHz off the same MMCM, phase
// aligned with it.  Used by nothing but the CPU island inside the wrapper.
wire CLK_38;

amiga_clk #(.CPU_CLK_DIVIDE(cpu_clk_divide), .SDRAM_CLK_LEAD_X10(sdram_clk_lead_x10)) amiga_clk (
    .rst          (1'b0             ), // async reset input
    .clk_in       (CLK_IN           ), // input clock     ( 50.000000MHz)
    .clk_114      (CLK_114          ), // output clock c0 (114.750000MHz)
    .clk_sdram    (clk_sdram        ), // output clock c2 (114.750000MHz, -146.25 deg)
    .clk_28       (CLK_28           ), // output clock c1 ( 28.687500MHz)
    .clk_38       (CLK_38           ), // output clock c3 ( 37.812500MHz, CPU island)
    .clk7_en      (clk7_en          ), // output clock 7 enable (on 28MHz clock domain)
    .clk7n_en     (clk7n_en         ), // 7MHz negedge output clock enable (on 28MHz clock domain)
    .c1           (c1               ), // clk28m clock domain signal synchronous with clk signal
    .c3           (c3               ), // clk28m clock domain signal synchronous with clk signal delayed by 90 degrees
    .cck          (cck              ), // colour clock output (3.54 MHz)
    .eclk         (eclk             ), // 0.709379 MHz clock enable output (clk domain pulse)
    .locked       (PLL_LOCKED       ), // pll locked output
    .ntsc         (                 )
);

wire amigahost_req;
wire amigahost_ack;
wire [15:0] amigahost_q;

// The CPU's reset, and the fast RAM boards as the CPU sees them.  AP68080: ap68080_reset lets it write its dirty
// lines first; the autoconfig chain forgets the boards at once, so they are held here meanwhile (rst_req rises
// three CLK_114 before the chain's registers can change).
wire [47-1:0] boards = {board_configured[3:0], z3ram3x_cfg, z3ram3_base, z3ram2_base, z3ram3x_base};
generate if (ap080 != 0) begin : g_rst080
reg  [47-1:0] held = 47'd0;
always @(posedge CLK_114) if (!cpu_rst_req) held <= boards;
assign cpu_boards = held;
ap68080_reset rst080 (
    .clk      (CLK_114       ),
    .ram_ok   (sdctl_rst     ),
    .nreset_in(tg68_rst      ),
    .nreset   (cpu_rst       ),
    .rst_req  (cpu_rst_req   ),
    .rst_ack  (cpu_rst_ack   ),
    .hurry    (cpu_rst_hurry )
);
end else begin : g_rst
assign cpu_boards    = boards;
assign cpu_rst       = tg68_rst;
assign cpu_rst_req   = 1'b0;
assign cpu_rst_hurry = 1'b0;
end endgenerate

//// TG68K main CPU ////
`ifdef HOSTONLY

assign tg68_nrst_out=1'b1;
assign tg68_ram_req  = 1'b0;
assign tg68_ram_we   = 1'b0;
assign tg68_ram_ir   = 1'b0;
assign tg68_ram_wadr = 25'd0;
assign tg68_ram_bs   = 4'd0;
assign tg68_ram_wdat = 32'd0;
assign tg68_ddr_req  = 1'b0;
assign tg68_ddr_we   = 1'b0;
assign tg68_ddr_ir   = 1'b0;
assign tg68_ddr_line_req = 1'b0;
assign tg68_ddr_line_blk = 4'd0;
assign tg68_ddr_wr_pend  = 1'b0;
assign tg68_ddr_lw_req   = 1'b0;
assign tg68_ddr_lw_v     = 1'b0;
assign tg68_ddr_wadr = 27'd0;
assign tg68_ddr_bs   = 4'd0;
assign tg68_ddr_wdat = 32'd0;
assign tg68_host_addr = 8'd0;
assign tg68_host_d    = 16'd0;
assign tg68_host_wr   = 1'b0;
assign rtg_spr_we     = 3'b000;
assign rtg_blt_we     = 1'b0;
assign rtg_blt_we32   = 1'b0;
assign rtg_blt_a32    = 6'd0;
assign rtg_blt_d32    = 32'd0;
assign rtg_crtc_we    = 1'b0;
assign mg_we          = 1'b0;
assign nt_we          = 1'b0;
assign nt_a           = 5'd0;
assign mg_long        = 1'b0;
assign mg_a           = 5'd0;
assign mg_d           = 32'd0;
`else

TG68K #(
    .havertg(havertg ? "true" : "false"),
    .haveaudio(haveaudio ? "true" : "false"),
    .havec2p(havec2p ? "true" : "false"),
    .haveddr3(haveddr3 ? "true" : "false"),
    .z3ram3_size_log2(z3ram3_size_log2),
    .z3ram_stripe (RTG_STRIPE       ),
    .rtg_ddr3     (RTG_DDR3         ),
    .ddr3_extra_boards(haveddr3 ? ddr3_extra_boards : 0),
    .ddr_post     (DDR3_POST        ),
    .ddr_line64   (DDR3_LINE64      ),
    .ddr_linew    (DDR3_LINEW       ),
    .ap040_has_mmu(ap040_has_mmu),
    .ap040_has_fpu(ap040_has_fpu),
    .ap040_enable_cache(ap040_enable_cache),
    .ap040_post_stores(ap040_post_stores),
    .ap040_free_core(ap040_free_core),
    .ap040_store_buf(ap040_store_buf),
    .ap040_fwd(ap040_fwd),
    .ap040_ras(ap040_ras),
    .ap040_precise(ap040_precise),
    .ap040_misplit(ap040_misplit),
    .ap040_sb_mmu(ap040_sb_mmu),
    .ap040_copyback(ap040_copyback),
    .ap040_btb(ap040_btb),
    .ap040_ldx(ap040_ldx),
    .ap040_btfn(ap040_btfn),
    .ap040_dfp_mis(ap040_dfp_mis),
    .ap040_walloc(ap040_walloc),
    .ap040_xc7(ap040_xc7),
    .ap040_post_chip(ap040_post_chip),
    .ap040_post_ci(ap040_post_ci),
    .ap040_cwf(ap040_cwf),
    .ap040_faster(ap040_faster),
    .ap040_fast_dual(ap040_fast_dual),
    .ap040_fast_dc1atc(ap040_fast_dc1atc),
    .ap040_fast_btic(ap040_fast_btic),
    .ap040_fast_ichip(ap040_fast_ichip),
    .ap040_fast_ammx(ap040_fast_ammx),
    .ap080(ap080),
    // The island's clock RATIO, which the phase marker needs; the MMCM
    // divider is clk_114's (10) times it.
    .cpu_clk_ratio(cpu_clk_divide/10),
    .chip32(chip32),
    .honig(HONIG),
    .eaga(EAGA),
    .natty(NATTY)
) tg68k (
    .clk          (CLK_114          ),
    .clk_cpu      (CLK_38           ),
    .reset        (tg68_rst_114     ),
    .rst_req      (cpu_rst_req      ),
    .rst_ack      (cpu_rst_ack      ),
    .clkena_in    (tg68_ena28       ),
    .IPL          (tg68_IPL         ),
    .dtack        (tg68_dtack & ~cpu_rst_hurry),
    .vpa          (1'b1             ),
    .ein          (1'b1             ),
    .addr         (tg68_adr         ),
    .data_read    (tg68_dat_in      ),
    .data_read2   (tg68_dat_in2     ),
    .data_write   (tg68_dat_out     ),
    .data_write2  (tg68_dat_out2    ),
    .as           (tg68_as          ),
    .uds          (tg68_uds         ),
    .lds          (tg68_lds         ),
    .uds2         (tg68_uds2        ),
    .lds2         (tg68_lds2        ),
    .rw           (tg68_rw          ),
    .vma          (                 ),
    .wrd          (                 ),
    .ena7RDreg    (tg68_ena7RD      ),
    .ena7WRreg    (tg68_ena7WR      ),
    .ram_req      (tg68_ram_req     ),
    .ram_we       (tg68_ram_we      ),
    .ram_ir       (tg68_ram_ir      ),
    .ram_wadr     (tg68_ram_wadr    ),
    .ram_bs       (tg68_ram_bs      ),
    .ram_wdat     (tg68_ram_wdat    ),
    .ram_rdat     (tg68_ram_rdat    ),
    .ram_ack      (tg68_ram_ack     ),
    .ram_hit      (tg68_ram_hit     ),
    .ddr_req      (tg68_ddr_req     ),
    .ddr_we       (tg68_ddr_we      ),
    .ddr_ir       (tg68_ddr_ir      ),
    .ddr_wadr     (tg68_ddr_wadr    ),
    .ddr_bs       (tg68_ddr_bs      ),
    .ddr_wdat     (tg68_ddr_wdat    ),
    .ddr_rdat     (tg68_ddr_rdat    ),
    .ddr_ack      (tg68_ddr_ack     ),
    .ddr_hit      (tg68_ddr_hit     ),
    .ddr_line_req (tg68_ddr_line_req),
    .ddr_wr_pend  (tg68_ddr_wr_pend ),
    .ddr_line_blk (tg68_ddr_line_blk),
    .ddr_lw_req   (tg68_ddr_lw_req  ),
    .ddr_lw_v     (tg68_ddr_lw_v    ),
    .ddr_lw_room  (tg68_ddr_lw_room ),
    .ddr_lw_on    (tg68_ddr_lw_on   ),
    .ddr_line_ack (DDR3_LINE64 != 0 ? tg68_ddr_line_beat : tg68_ddr_line_ack),
    .ddr_line_rdat(tg68_ddr_line_rdat),
    .ddr_ready    (tg68_ddrready    ),
    .turbochipram (turbochipram     ),
    .turbokick    (turbokick        ),
    .fastchip     (fastchip         ),
    .ichip_ok     (ichip_ok         ),
    .slow_config  (slow_config      ),
    .aga          (aga              ),
    .cache_inhibit(cache_inhibit    ),
    .cacheline_clr(cacheline_clr    ),
    .ziiram_active(cpu_boards[43]   ),
    .ziiiram_active(cpu_boards[44]  ),
    .ziiiram2_active(cpu_boards[45] ),
    .ziiiram3_active(cpu_boards[46] ),
    .z3ram_rtg    (z3ram_rtg        ), // board 1 is the RTG video memory: write-through
    .chip8m       (chip8m           ), // not held like the boards: a held Zorro II board goes before it
    .z3ram3_base  (cpu_boards[32 +: 8]),
    .z3ram2_base  (cpu_boards[24 +: 8]),
    .z3ram3x_base (cpu_boards[ 0 +: 24]),
    .ziiiram3x_active(cpu_boards[40 +: 3]),
    .snoop_stb    (snoop_stb        ), // chipset DMA write snoop, for the
    .snoop_addr   (snoop_addr       ), // AP68040's data cache
    .dbg_pc       (dbg_pc           ),
    .dbg_fault_addr(dbg_fault_addr  ),
    .dbg_ir       (dbg_ir           ),
    .dbg_sr       (dbg_sr           ),
    .dbg_exc_vec  (dbg_exc_vec      ),
    .dbg_flags    (dbg_flags        ),
    .dbg_phist    (dbg_phist        ),
    .dbg_rtg      (dbg_rtg          ),
    //  .fastramcfg   ({&memcfg[5:4],memcfg[5:4]}),
    .eth_en       (1'b1), // TODO
    .sel_eth      (),
    .frometh      (16'd0),
    .ethready     (1'b0),
    .nResetOut    (tg68_nrst_out    ),
    .skipFetch    (                 ),
    .CACR_out     (tg68_CACR_out    ),
    .VBR_out      (tg68_VBR_out     ),
    // RTG signals
    .rtg_addr(rtg_baseaddr),
    .rtg_vbend(rtg_vbend),
    .rtg_ext(rtg_ext),
    .rtg_pixelclock(rtg_pixelwidth),
    .rtg_clut(rtg_clut),
    .rtg_16bit(rtg_16bit),
    .rtg_clut_idx(rtg_clut_idx),
    .rtg_clut_r(rtg_clut_r),
    .rtg_clut_g(rtg_clut_g),
    .rtg_clut_b(rtg_clut_b),
    .rtg_spr_we(rtg_spr_we),
    .rtg_blt_we(rtg_blt_we),
    .rtg_blt_q(rtg_blt_q),
    .rtg_blt_we32(rtg_blt_we32),
    .rtg_blt_a32(rtg_blt_a32),
    .rtg_blt_d32(rtg_blt_d32),
    .rtg_crtc_we(rtg_crtc_we),
    .rtg_crtc_q(rtg_crtc_q),
    .mg_we(mg_we),
    .mg_long(mg_long),
    .mg_a(mg_a),
    .mg_d(mg_d),
    .mg_reg_busy(mg_reg_busy),
    .mg_q(mg_q),
    .mg_busy(mg_busy),
    .nt_we(nt_we),
    .nt_a(nt_a),
    .nt_busy(nt_busy),
    .nt_q(nt_q),
    .nt_irq(nt_irq),
    .mg_wr_idle(ddr3_wr_idle),
    .mg_ext_stb(mg_ext_stb),
    .mg_ext_busy(mg_ext_busy | eaga_hold),
    .mg_ext_addr(mg_ext_addr),
    .eaga_scr(eaga_scr),
    .mg_ext_card(mg_ext_card),
    .eaga_n({eaga_n[6:1], mg_cop | (eaga_all ? eaga_hold : eaga_n[0])}),    // (if it does not count: is it a picture that keeps mg_ext_busy high, or a job?)
    .eaga_all(eaga_all | mg_cop),
    .eaga_pal_tgl(eaga_pal_tgl),
    .eaga_pal(eaga_pal),
    .snd_req(snd_req),
    .snd_ln(snd_ln),
    .snd_ok(snd_ok),
    .eg_we(eg_we),
    .eg_ra(eg_ra),
    .eg_hold(eg_hold),
    .eg_q(eg_q),
    .eg_spr_we(eg_spr_we),
    .eg_np_we(eg_np_we),
    .eg_np_win(eg_np_win),
    .audio_buf(aud_addr[15]),
    .audio_ena(aud_ena_cpu),
    .audio_int(aud_int),
    // Amiga to host signals
    .host_req(amigahost_req),
    .host_ack(amigahost_ack),
    .host_q(amigahost_q),
    .host_addr(tg68_host_addr),
    .host_d(tg68_host_d),
    .host_wr(tg68_host_wr)
);

`endif

wire [ 32-1:0] hostRD;
wire [ 32-1:0] hostWR;
wire [ 32-1:2] hostaddr;
wire [  3-1:0] hostState;
wire [3:0]     hostbytesel;
wire  [ 16-1:0] host_ramdata;
wire           host_ramack;
wire           host_ramreq;
wire  [ 16-1:0] host_hwdata;
wire           host_hwack;
wire           host_hwreq;
wire           host_we;
wire           hostreq;
wire           hostack;
wire           hostce;


//sdram sdram (
sdram_ctrl #(.WCOMB(WCOMB), .BLIT(BLIT != 0 && WCOMB != 0 && havertg && !RTG_DDR3), .WAYS(SDRAM_L2)) sdram (
    .cache_rst    (tg68_rst_114     ),
    .cache_inhibit(cache_inhibit    ),
    .cacheline_clr(cacheline_clr    ),
    .cpu_cache_ctrl (tg68_CACR_out    ),
    .snoop_stb_out  (snoop_stb        ),
    .snoop_addr_out (snoop_addr       ),

    // Interface to SDRam
    .sdata        (SDRAM_DQ         ),
    .sdaddr       (SDRAM_A[12:0]    ),
    .dqm          (sdram_dqm        ),
    .sd_cs        (sdram_cs         ),
    .ba           (sdram_ba         ),
    .sd_we        (SDRAM_nWE        ),
    .sd_ras       (SDRAM_nRAS       ),
    .sd_cas       (SDRAM_nCAS       ),
    .sysclk       (CLK_114          ),
    .reset_in     (sdctl_rst        ),

    // Host CPU
    .hostWR       (hostWR           ),
    .hostAddr     (hostaddr         ),
    .hostwe       (host_we           ),
    .hostce       (host_ramreq      ),
    .hostbytesel  (hostbytesel      ),
    .hostRD       (host_ramdata     ),
    .hostena      (host_ramack      ),

    // Amiga CPU
    .cpu_req      (tg68_ram_req     ),
    .cpu_we       (tg68_ram_we      ),
    .cpu_ir       (tg68_ram_ir      ),
    .cpu_wadr     (tg68_ram_wadr    ),
    .cpu_bs       (tg68_ram_bs      ),
    .cpu_wdat     (tg68_ram_wdat    ),
    .cpu_rdat     (tg68_ram_rdat    ),
    .cpu_ack      (tg68_ram_ack     ),
    .cpu_hit      (tg68_ram_hit     ),

    // R8 blitter
    .bl_rd_req    (bl_rd_req & !RTG_DDR3),
    .bl_rd_adr    (bl_rd_adr        ),
    .bl_rd_ack    (sd_bl_rd_ack     ),
    .bl_rd_valid  (sd_bl_rd_valid   ),
    .bl_rd_dat    (sd_bl_rd_dat     ),
    .bl_wr_req    (bl_wr_req & !RTG_DDR3),
    .bl_wr_adr    (bl_wr_adr        ),
    .bl_wr_dat    (bl_wr_dat        ),
    .bl_wr_dqm    (bl_wr_dqm        ),
    .bl_wr_ack    (sd_bl_wr_ack     ),
    .bl_fence     (bl_fence & !RTG_DDR3),
    .bl_fence_ok  (sd_bl_fence_ok   ),
    .bl_wr_idle   (sd_bl_wr_idle    ),
    .wr_took      (sdr_wr_took      ),
    .wr_sent      (sdr_wr_sent      ),
    .wr_push      (wr_push          ),

    // Amiga chip ram
    //  .cpu_dma      (tg68_cdma        ),
    .chipWR       (ram_data         ),
    .chipWR2      (tg68_dat_out2    ),
    .chipAddr     (ram_address      ),
    .chipU        (_ram_bhe         ),
    .chipL        (_ram_ble         ),
    .chipU2       (_ram_bhe2        ),
    .chipL2       (_ram_ble2        ),
    .chipRW       (_ram_we          ),
    .chip_dma     (_ram_oe          ),
    .clk7_en      (clk7_en          ),
    .chipRD       (ramdata_in       ),
    .chip48       (chip48           ),

    // RTG memory
    .rtgAddr      (rtg_addr_mangled | nt_sd_addr),
    .rtgce        (rtg_ramreq | nt_sd_req),   // (RTG_DDR3 without NATTY: 0, the RTG slot prunes)
    .rtgfill      (rtg_fill         ),
    .rtgRd        (rtg_fromram      ),

    // Audio memory
    .audAddr      (aud_ramaddr      ),
    .audce        (aud_ramreq       ),
    .audfill      (aud_fill         ),
    .audRd        (aud_fromram      ),

    .reset_out    (reset_out        ),
    .enaWRreg     (tg68_ena28       ),
    .ena7RDreg    (tg68_ena7RD      ),
    .ena7WRreg    (tg68_ena7WR      )
);


////////////////////////////////////////
// Zorro-III fast RAM on the DDR3     //
////////////////////////////////////////
// Same front end as the SDRAM path (rtl/sdram/cpu_cache_new.v) with a DDR3
// backend; see rtl/ddr3/ddr3_fastram.v.  The unit port is TG68K's second
// one, driven by its own ap040_ram_seq with the board-3 offset as address.
generate
if (haveddr3) begin : g_ddr3_fastram

ddr3_fastram #(.SYNC(DDR3_CLK114), .L2(DDR3_L2), .POST(DDR3_POST), .LINE64(DDR3_LINE64), .LINEW(DDR3_LINEW), .RTG_WIN(RTG_DDR3 ? 4'hF : 4'h0)) ddr3_fastram_i (
    .sysclk         (CLK_114          ),
    .reset_in       (sdctl_rst        ),
    .cache_rst      (tg68_rst_114     ),
    .cacheline_clr  (cacheline_clr    ),
    .cpu_cache_ctrl (tg68_CACR_out    ),
    .ddr_ready      (tg68_ddrready    ),
    .wr_idle        (fr_wr_idle       ),
    .wr_took        (ddr3_wr_took     ),
    .wr_sent        (ddr3_wr_sent     ),
    .wr_push        (wr_push || blt_wr_push),
    .rtg_wr         (DDR3_RTG_REQ_VALID && DDR3_RTG_REQ_ACCEPT && DDR3_RTG_REQ_WR != 16'd0),

    // Amiga CPU
    .cpu_req        (tg68_ddr_req     ),
    .cpu_we         (tg68_ddr_we      ),
    .cpu_ir         (tg68_ddr_ir      ),
    .cpu_wadr       (tg68_ddr_wadr    ),
    .cpu_bs         (tg68_ddr_bs      ),
    .cpu_wdat       (tg68_ddr_wdat    ),
    .cpu_rdat       (tg68_ddr_rdat    ),
    .cpu_ack        (tg68_ddr_ack     ),
    .cpu_hit        (tg68_ddr_hit     ),
    .line_req       (tg68_ddr_line_req),
    .line_ack       (tg68_ddr_line_ack),
    .line_rdat      (tg68_ddr_line_rdat),
    .line_all       (tg68_ddr_line_blk[0]),
    .line_go        (DDR3_REQ_GO      ),
    .line_beat      (tg68_ddr_line_beat),
    .lw_req         (tg68_ddr_lw_req  ),
    .lw_v           (tg68_ddr_lw_v    ),
    .lw_room        (tg68_ddr_lw_room ),
    .lw_on          (tg68_ddr_lw_on   ),

    // DDR3 island, clk100 domain (113.4375 MHz locked to CLK_114 with DDR3_CLK114)
    .clk_mem        (DDR3_CLK_MEM     ),
    .init_done      (DDR3_INIT_DONE   ),
    .req_valid      (DDR3_REQ_VALID   ),
    .req_wr         (DDR3_REQ_WR      ),
    .req_addr       (DDR3_REQ_ADDR    ),
    .req_wdata      (DDR3_REQ_WDATA   ),
    .req_accept     (DDR3_REQ_ACCEPT  ),
    .resp_valid     (DDR3_RESP_VALID  ),
    .resp_rdata     (DDR3_RESP_RDATA  ),

    // clk_114-side debug taps, see ila_fastram below
    .dbg_bstate       (ddr3_dbg_bstate       ),
    .dbg_cdc_ready    (ddr3_dbg_cdc_ready    ),
    .dbg_cdc_req      (ddr3_dbg_cdc_req      ),
    .dbg_cdc_done     (ddr3_dbg_cdc_done     ),
    .dbg_req_rd       (ddr3_dbg_req_rd       ),
    .dbg_req_be       (ddr3_dbg_req_be       ),
    .dbg_req_addr     (ddr3_dbg_req_addr     ),
    .dbg_req_wdata    (ddr3_dbg_req_wdata    ),
    .dbg_req_tgl      (ddr3_dbg_req_tgl      ),
    .dbg_resp_rdata   (ddr3_dbg_resp_rdata   ),
    .dbg_ack_tgl      (ddr3_dbg_ack_tgl      ),
    .dbg_sdr_read_req (ddr3_dbg_sdr_read_req ),
    .dbg_sdr_read_ack (ddr3_dbg_sdr_read_ack ),
    .dbg_sdr_dat_r    (ddr3_dbg_sdr_dat_r    ),
    .dbg_sdr_write_req(ddr3_dbg_sdr_write_req),
    .dbg_sdr_write_ack(ddr3_dbg_sdr_write_ack),
    .dbg_sdr_adr      (ddr3_dbg_sdr_adr      ),
    .dbg_sdr_dat_w    (ddr3_dbg_sdr_dat_w    ),
    .dbg_sdr_dqm_w    (ddr3_dbg_sdr_dqm_w    )
);

end
else begin : g_no_ddr3_fastram

assign tg68_ddr_rdat  = 32'd0;
assign tg68_ddr_ack   = 1'b0;
assign tg68_ddr_hit   = 1'b0;
assign tg68_ddr_line_ack  = 1'b0;
assign tg68_ddr_line_rdat = 128'd0;
assign tg68_ddr_line_beat = 1'b0;
assign tg68_ddrready  = 1'b0;
assign fr_wr_idle     = 1'b1;
assign ddr3_wr_took   = 1'b1;
assign ddr3_wr_sent   = 1'b1;
assign DDR3_REQ_VALID = 1'b0;
assign DDR3_REQ_WR    = 16'h0000;
assign DDR3_REQ_ADDR  = 32'h00000000;
assign DDR3_REQ_WDATA = 128'd0;

end
endgenerate


////////////////////////////////////////
// DDR3 fast RAM ILA (debug builds)   //
////////////////////////////////////////
// tools/vivado/build_ila.tcl creates ila_fastram (depth 8192, storage
// qualification on) and sets the sources_1 generic DDR3_FASTRAM_ILA=1; every
// other build leaves the parameter at 0 and this block does not exist.
//
// Everything probed is a register in the CLK_114 domain -- the CPU port of
// ddr3_fastram and the clk_114 side of its CDC (ddr3_cdc.v exports the
// SYNCHRONISED ack toggle, never the island's own register).  So the ILA adds
// no clock-domain crossing of its own, which is the point: it must not
// perturb the thing it is measuring.
//
// Probe WIDTHS are the IP's (build_ila.tcl); since Stage E2 the first seven
// carry the unit port:
// probe0  cpu_wadr[25:1]       probe12 dbg_resp_rdata[127:0]
// probe1  {req,we,ir,bs[3:0]}  probe13 dbg_ack_tgl
// probe2  cpu_bs[1:0] != 0     probe14 dbg_bstate[1:0]
//         (probe1 is net ddr_ila_st, probe2 ddr_ila_two)
// probe3  cpu_ir               probe15 dbg_sdr_read_req
// probe4  cpu_wdat[31:16]      probe16 dbg_sdr_read_ack
// probe5  cpu_rdat[31:16]      probe17 dbg_sdr_dat_r[15:0]
// probe6  cpu_ack              probe18 dbg_sdr_write_req
// probe7  ddr_ready            probe19 dbg_sdr_write_ack
// probe8  dbg_req_rd           probe20 dbg_sdr_adr[25:1]
// probe9  dbg_req_be[15:0]     probe21 dbg_sdr_dat_w[31:0]
// probe10 dbg_req_addr[31:0]   probe22 dbg_sdr_dqm_w[3:0]
// probe11 dbg_req_wdata[127:0] probe23 {cdc_ready,cdc_req,cdc_done,req_tgl}
// AP68040 capture: the chipset bus with its data, plus where the CPU is.
//
// The first version of this ILA probed dbg_fault_addr and exc_vec, on the
// theory that a yellow Kickstart screen meant an exception before the trap
// handlers existed.  It does not: the 040 reaches Exec with no exception at
// all and spins in AllocMem, unable to allocate a 6 kB supervisor stack after
// a 1540-byte allocation has just succeeded (Kickstart 46.143 $F8068E-$F806A0,
// see findings/ap68040/plan-v2-with-ddr3.md).  Addresses alone cannot say
// whether the memory region is genuinely small or the free list is corrupt --
// both spin here, and telling them apart needs the MemChunk mc_Bytes the
// allocator reads back.  So the fault ports give up their probes to the
// chipset read and write data.
//
// With Turbo off every chip RAM access is a 7 MHz chipset cycle, roughly 140 ns
// against this 8.8 ns clock, so an unqualified 1024-sample window covers about
// 64 bus cycles.  Hence 4096 deep and storage qualification: capture on
// !tg68_as and the window holds 4096 real transfers instead of mostly idle.
generate
if (CPU040_DEBUG_ILA) begin : g_cpu040_ila
  // as/rw/uds/lds are active low; grouped so one probe carries the cycle type.
  wire [3:0] bus_ctl = {tg68_as, tg68_rw, tg68_uds, tg68_lds};
  // The unit ports' handshakes (Stage E2), as ONE named net so the capture
  // scripts can find the probe by name (a concatenation in the port map
  // takes whatever net name synthesis leaves).  Bit 0 is "the CPU is using a
  // bus": either RAM request, or the chipset's address strobe -- what the old
  // cpustate[1:0] /= "01" trigger meant.
  wire [6:0] tg68_ram_hs = {tg68_ram_req, tg68_ram_we, tg68_ram_ir, tg68_ram_ack,
                            tg68_ddr_req, tg68_ddr_ack,
                            tg68_ram_req | tg68_ddr_req | ~tg68_as};
  ila_cpu040 ila_cpu040_i (
    .clk    (CLK_114),
    .probe0 (dbg_pc),          // 32
    .probe1 (tg68_adr),        // 32 chipset bus address
    .probe2 (tg68_dat_in),     // 16 read data  -- mc_Next / mc_Bytes land here
    .probe3 (tg68_dat_out),    // 16 write data
    .probe4 (bus_ctl),         // 4  {as, rw, uds, lds}, all active low
    .probe5 (dbg_flags),       // 4  {fault, in_exc, halted, busy}
    .probe6 (dbg_ir),          // 16 opcode, one instruction behind dbg_pc
    .probe7 (tg68_ram_hs),     // 7  {ram req,we,ir,ack, ddr req,ack, busy} (E2)
    .probe8 (dbg_phist),       // 384 chip-RAM acknowledge phase histogram
    .probe9 (dbg_rtg),         // 32  {akiko_req, akiko_wr, state, cpuaddr[11:0], akiko_d}
    // (board bring-up 2026-09-23, black-screen investigation) probe10 is
    // repurposed from the RTG group to the signals that say whether the CPU
    // is even allowed to run: its reset from the host CPU/minimig side, its clock
    // enable, the SDRAM controller's reset_out (which is what releases the
    // host CPU) and DDR3's init_done.  Same width, so the ILA IP is unchanged.
    //   [28]=tg68_rst  [27]=tg68_nrst_out  [26]=reset_out  [25]=DDR3_INIT_DONE
    //   [24]=tg68_ena28 [23]=tg68_dtack     [22]=rtg_ena    [21:0]=rtg_baseaddr
    .probe10({tg68_rst, tg68_nrst_out, reset_out, DDR3_INIT_DONE, tg68_ena28,
              tg68_dtack, rtg_ena, rtg_baseaddr}) // 29
  );
end
endgenerate

generate
if (haveddr3 && DDR3_FASTRAM_ILA) begin : g_ddr3_fastram_ila

wire [4-1:0] ddr3_dbg_cdc_state = {ddr3_dbg_cdc_ready, ddr3_dbg_cdc_req,
                                   ddr3_dbg_cdc_done,  ddr3_dbg_req_tgl};
// Named for the same reason as tg68_ram_hs: the capture script finds probes by
// net name.
wire [7-1:0] ddr_ila_st  = {tg68_ddr_req, tg68_ddr_we, tg68_ddr_ir, tg68_ddr_bs};
wire         ddr_ila_two = |tg68_ddr_bs[1:0];

ila_fastram ila_fastram_i (
    .clk     (CLK_114                ),
    .probe0  (tg68_ddr_wadr[25:1]    ), // the ILA probe is 25 bits
    .probe1  (ddr_ila_st             ),
    .probe2  (ddr_ila_two            ),
    .probe3  (tg68_ddr_ir            ),
    .probe4  (tg68_ddr_wdat[31:16]   ),
    .probe5  (tg68_ddr_rdat[31:16]   ),
    .probe6  (tg68_ddr_ack           ),
    .probe7  (tg68_ddrready          ),
    .probe8  (ddr3_dbg_req_rd        ),
    .probe9  (ddr3_dbg_req_be        ),
    .probe10 (ddr3_dbg_req_addr      ),
    .probe11 (ddr3_dbg_req_wdata     ),
    .probe12 (ddr3_dbg_resp_rdata    ),
    .probe13 (ddr3_dbg_ack_tgl       ),
    .probe14 (ddr3_dbg_bstate        ),
    .probe15 (ddr3_dbg_sdr_read_req  ),
    .probe16 (ddr3_dbg_sdr_read_ack  ),
    .probe17 (ddr3_dbg_sdr_dat_r     ),
    .probe18 (ddr3_dbg_sdr_write_req ),
    .probe19 (ddr3_dbg_sdr_write_ack ),
    .probe20 (ddr3_dbg_sdr_adr       ),
    .probe21 (ddr3_dbg_sdr_dat_w     ),
    .probe22 (ddr3_dbg_sdr_dqm_w     ),
    .probe23 (ddr3_dbg_cdc_state     )
);

end
endgenerate


// multiplex spi_do, drive it from user_io if that's selected, drive
// it from minimig if it's selected and leave it open else (also
// to be able to monitor sd card data directly)

wire [8-1 : 0] SPI_CS;
wire SPI_DO;
wire SPI_DI;
wire SPI_SCK;
wire SPI_SS;
wire SPI_SS2;
wire SPI_SS3;
wire SPI_SS4;
wire CONF_DATA0;

//assign SPI_DO = (CONF_DATA0 == 1'b0)?user_io_sdo:
//    (((SPI_SS2 == 1'b0)|| (SPI_SS3 == 1'b0))?minimig_sdo:1'bZ);

// The SD card: cfide's SPI (sd_cs[1]) or, SD_ENGINE = 1, the SD card engine
// (sdcard_spi below; the card is then on no cfide select)
wire        sdc_wstb, sdc_rstb, sdc_irq;   // cfide ext_* <-> sdcard_spi
wire [5:2]  sdc_addr;
wire [15:0] sdc_d, sdc_q;
wire        sdc_g_req, sdc_g_dir, sdc_g_port, sdc_g_ack, sdc_g_err;
wire        sdc_g_wvalid, sdc_g_wnext, sdc_g_rvalid;
wire [9:0]  sdc_g_words;
wire [15:0] sdc_g_wdata, sdc_g_rdata;
wire        sd_dimm;                       // cfide's card MISO
wire        sd_direct_sdi;                 // paula_floppy's direct-mode card MISO

generate
if (SD_ENGINE != 0) begin : g_sdc
wire sdc_sck, sdc_cs_n, sdc_mosi;
sdcard_spi sdc_spi (
    .clk(CLK_114),
    .reset(~reset_out),
    .reg_wstb(sdc_wstb), .reg_rstb(sdc_rstb), .reg_addr(sdc_addr),
    .reg_d(sdc_d), .reg_q(sdc_q),
    .irq(sdc_irq),
    .sd_sck(sdc_sck), .sd_cs_n(sdc_cs_n), .sd_mosi(sdc_mosi), .sd_miso(SD_MISO),
    .sd_cd_n(SD_CDET_N),
    .g_req(sdc_g_req), .g_dir(sdc_g_dir), .g_port(sdc_g_port), .g_words(sdc_g_words),
    .g_ack(sdc_g_ack), .g_err(sdc_g_err),
    .g_wdata(sdc_g_wdata), .g_wvalid(sdc_g_wvalid), .g_wnext(sdc_g_wnext),
    .g_rdata(sdc_g_rdata), .g_rvalid(sdc_g_rvalid)
);
assign SD_CLK = sdc_sck;
assign SD_CS = sdc_cs_n;
assign SD_MOSI = sdc_mosi;
assign sd_dimm = 1'b1;
assign sd_direct_sdi = 1'b1;
end else begin : g_nosdc
assign SD_CLK = SPI_SCK;
assign SD_CS = SPI_CS[1];
assign SD_MOSI = SPI_DI;
assign sd_dimm = SD_MISO;
assign sd_direct_sdi = SD_MISO;
assign sdc_q = 16'h0000;
assign sdc_irq = 1'b0;
assign sdc_g_req = 1'b0;
assign sdc_g_dir = 1'b0;
assign sdc_g_port = 1'b0;
assign sdc_g_words = 10'd0;
assign sdc_g_wdata = 16'h0000;
assign sdc_g_wvalid = 1'b0;
end
endgenerate

assign SPI_SS4 = SPI_CS[6];
assign SPI_SS3 = SPI_CS[5];
assign SPI_SS2 = SPI_CS[4];
assign RTC_CS = SPI_CS[7];

// Keyboard-related signals

wire  [7:0] c64_translated_key;
wire  c64_translated_key_stb;
reg [7:0] kbd_mouse_data;
wire  kbd_reset_n;
reg kbd_mouse_stb;
reg kbd_mouse_stb_r;
reg clk7_en_d;

assign kbd_reset_n = AMIGA_RESET_N;

always @(posedge CLK_114) begin
    clk7_en_d<=clk7_en;
    if(clk7_en && !clk7_en_d) begin // Detect rising edge of clk7_en which is on clk28
        kbd_mouse_stb<=kbd_mouse_stb_r;
        kbd_mouse_stb_r<=1'b0;
    end
    if(c64_translated_key_stb || AMIGA_KEY_STB) begin
        // kbd_mouse_data <= c64_translated_key_stb ? c64_translated_key : AMIGA_KEY;
        kbd_mouse_data <= AMIGA_KEY;
        kbd_mouse_stb_r<=1'b1;
    end
end


//// minimig top ////
// userio_osd's OSD reply sequence (CLK_28 domain) -> cfide's HOST_REQ register.
// No synchroniser: CLK_28 and CLK_114 (cfide's sysclk) are outputs of the one
// MMCM in amiga_clk; cfide compares it in clk_28 and copies it in sysclk only
// while it is static (cfide.vhd; findings/osd-riscv/phase4.md).
wire [1:0] osd_rx_seq;

// The A2065's window on the OSD CPU's register bus: address bit 23 = 1 and bit 20 = 0.  cfide decodes bits 23 and 7:4 only,
// so with the card it does not see these accesses, not even their address (some of its registers do not look at req).
wire        net_ack, net_irq, net_txd, net_txd_ena;
wire [15:0] net_q;
wire        cfide_ack, cfide_txd;
wire [15:0] cfide_q;
wire        net_sel     = (NET_A2065 != 0) && hostaddr[23] && !hostaddr[20];
assign      host_hwack  = cfide_ack | net_ack;
assign      host_hwdata = net_sel ? net_q : cfide_q;
assign      CTRL_TX     = net_txd_ena ? net_txd : cfide_txd;

`ifdef HOSTONLY
assign net_ack=1'b0;       // no minimig: no network card
assign net_irq=1'b0;
assign net_txd=1'b1;
assign net_txd_ena=1'b0;
assign net_q=16'h0000;
assign SPI_DO=1'b1;
assign osd_rx_seq=2'b00;   // no OSD
assign OSD_TXT=107'd0;     // no OSD text layer writes
assign _ram_oe=1'b1;
assign _ram_we=1'b1;
assign sdc_g_ack=1'b0;     // no minimig: no Gayle side of the SD card engine
assign sdc_g_err=1'b0;
assign sdc_g_wnext=1'b0;
assign sdc_g_rdata=16'h0000;
assign sdc_g_rvalid=1'b0;
`else

// What the OSD tells the firmware about this build.  Bit 0 AP68040 fitted,
// bit 1 AP68040 selectable (a dual-core build -- stage E, not this one),
// bit 2 FPU, bit 3 MMU.  Derived from the same parameters that pick the
// kernel, so the RTL is the authority and the firmware only reports it.
// Bit 5 says the XADC die-temperature register is decoded, so the firmware can
// show it; on a build without it the OSD leaves that line blank rather than
// reading whatever else answers that address.  (Bit 4 is the OSD's own, added
// in userio_osd.v, which is what knows whether the key queue is there.)
localparam [7:0] CORE_CAPS = { 2'b00,
                               1'b1,
                               1'b0,
                               (ap040_has_mmu != 0) ? 1'b1 : 1'b0,
                               (ap040_has_fpu != 0) ? 1'b1 : 1'b0,
                               1'b0,
                               1'b1 };

// FPGA die temperature.  Runs on CLK_114, the clock cfide uses, so the reading
// reaches the host register without a clock crossing.
wire [11:0] xadc_temp_raw;
fpga_temp fpga_temp_inst (
    .clk(CLK_114),
    .reset(~reset_out),
    .temp_raw(xadc_temp_raw)
);

minimig #(
    .NTSC(1'b0),
    .NATTY(NATTY),
    .CORE_CAPS(CORE_CAPS),
    // The third Zorro-III board is offered either way now: SDRAM scraps
    // (2/4 MB) without the DDR3, the DDR3 fast RAM board (16 MB) with it.
    // Both are decoded against the base the OS assigns, so neither adds
    // memory that is not there -- which is what forced this board off before
    // (findings/ddr3/z3ram3-on-ddr3-plan.md, supersedes design.md D8).
    .Z3RAM3(Z3RAM3_FORCE_OFF ? 1'b0 : 1'b1),
    .Z3RAM3_DDR3(haveddr3 ? 1'b1 : 1'b0),
    .Z3RAM3_DDR3_LOG2(z3ram3_size_log2),
    .RTG_DDR3(RTG_DDR3 ? 1'b1 : 1'b0),
    .Z3RAM3_EXTRA(haveddr3 ? ddr3_extra_boards : 0),
    .NET_A2065(NET_A2065 != 0 ? 1'b1 : 1'b0),
    .CHIP8M(CHIP8M != 0 ? 1'b1 : 1'b0),
    .CHIPSET_LUTRAM(CHIPSET_LUTRAM),
    .EAGA(EAGA != 0 ? 1'b1 : 1'b0),
    // the SD card engine's Gayle side; clk_114 / clk_28 = 4 (amiga_clk)
    .SD_ENGINE(SD_ENGINE != 0 ? 1'b1 : 1'b0),
    .SD_CLK_RATIO(4)
) minimig (
    //m68k pins
    .cpu_address  (tg68_adr[23:1]   ), // M68K address bus
    .cpu_data     (tg68_dat_in      ), // M68K data bus
    .cpu_data2    (tg68_dat_in2     ), // M68K data bus 2nd word
    .cpudata_in   (tg68_dat_out     ), // M68K data in
    ._cpu_ipl     (tg68_IPL         ), // M68K interrupt request
    ._cpu_as      (tg68_as          ), // M68K address strobe
    ._cpu_uds     (tg68_uds         ), // M68K upper data strobe
    ._cpu_lds     (tg68_lds         ), // M68K lower data strobe
    ._cpu_uds2    (tg68_uds2        ), // M68K upper data strobe 2nd word
    ._cpu_lds2    (tg68_lds2        ), // M68K lower data strobe 2nd word
    .cpu_r_w      (tg68_rw          ), // M68K read / write
    ._cpu_dtack   (tg68_dtack       ), // M68K data acknowledge
    ._cpu_reset   (tg68_rst         ), // M68K reset
    ._cpu_reset_in(tg68_nrst_out    ), // M68K reset out
    .cpu_vbr      (tg68_VBR_out     ), // M68K VBR
    .ovr          (tg68_ovr         ), // NMI override address decoding
    //sram pins
    .ram_data     (ram_data         ), // SRAM data bus
    .ramdata_in   (ramdata_in       ), // SRAM data bus in
    .ram_address  (ram_address      ), // SRAM address bus
    ._ram_bhe     (_ram_bhe         ), // SRAM upper byte select
    ._ram_ble     (_ram_ble         ), // SRAM lower byte select
    ._ram_bhe2    (_ram_bhe2        ), // SRAM upper byte select 2nd word
    ._ram_ble2    (_ram_ble2        ), // SRAM lower byte select 2nd word
    ._ram_we      (_ram_we          ), // SRAM write enable
    ._ram_oe      (_ram_oe          ), // SRAM output enable
    .chip48       (chip48           ), // big chipram read
    //system  pins
    .rst_ext      (!RESET_N         ), // reset from ctrl block
    .rst_out      (chipset_reset    ), // minimig reset status
    .clk          (CLK_28           ), // output clock c1 ( 28.687500MHz)
    .clk7_en      (clk7_en          ), // 7MHz clock enable
    .clk7n_en     (clk7n_en         ), // 7MHz negedge clock enable
    .c1           (c1               ), // clk28m clock domain signal synchronous with clk signal
    .c3           (c3               ), // clk28m clock domain signal synchronous with clk signal delayed by 90 degrees
    .cck          (cck              ), // colour clock output (3.54 MHz)
    .natty_new    (nt_new           ),
    .natty_set    (nt_set           ),
    .natty_clr    (nt_clr           ),
    .natty_req    (nt_req           ),
    .natty_end    (nt_end           ),
    .natty_inten  (nt_inten         ),
    .eclk         (eclk             ), // 0.709379 MHz clock enable output (clk domain pulse)
    //rs232 pins
    .rxd          (AMIGA_RX         ), // RS232 receive
    .txd          (AMIGA_TX         ), // RS232 send
    .cts          (AMIGA_CTS        ), // RS232 clear to send
    .rts          (AMIGA_RTS        ), // RS232 request to send
    //I/O
    ._joy1        (JOYA             ), // joystick 1 [fire7:fire,up,down,left,right] (default mouse port)
    ._joy2        (JOYB             ), // joystick 2 [fire7:fire,up,down,left,right] (default joystick port)
    ._joy3        (JOYC             ), // joystick 3 [fire7:fire,up,down,left,right]
    ._joy4        (JOYD             ), // joystick 4 [fire7:fire,up,down,left,right]
    .mouse_btn1   (1'b1             ), // mouse button 1
    .mouse_btn2   (1'b1             ), // mouse button 2
    //  .mouse_btn    (mouse_buttons    ),  // mouse buttons
    .mouse0_btn   (3'b000           ),
    .mouse1_btn   (3'b000           ),
    .kbd_reset_n  (kbd_reset_n),
    .kbd_mouse_data (kbd_mouse_data ), // mouse direction data, keycodes
    //  .kbd_mouse_type (kbd_mouse_type ),  // type of data
    .kbd_mouse_strobe (kbd_mouse_stb), // kbd/mouse data strobe
    .kms_level    (1'b0             ), // kms_level        ),
    ._15khz       (_15khz           ), // scandoubler disable
    .rtc          (rtc              ), // real-time clock
    .pwr_led      (LED_POWER        ), // power led
    .disk_led     (LED_DISK         ), // power led
    .msdat_i      (PS2_MDAT_I       ), // PS2 mouse data
    .msclk_i      (PS2_MCLK_I       ), // PS2 mouse clk
    .kbddat_i     (PS2_DAT_I        ), // PS2 keyboard data
    .kbdclk_i     (PS2_CLK_I        ), // PS2 keyboard clk
    .msdat_o      (PS2_MDAT_O       ), // PS2 mouse data
    .msclk_o      (PS2_MCLK_O       ), // PS2 mouse clk
    .kbddat_o     (PS2_DAT_O        ), // PS2 keyboard data
    .kbdclk_o     (PS2_CLK_O        ), // PS2 keyboard clk
    //host controller interface (SPI)
    ._scs         ( {SPI_SS4,SPI_SS3,SPI_SS2}  ), // SPI chip select spi_chipselect(6 downto 4),
    .direct_sdi   (sd_direct_sdi    ), // SD Card direct in  SPI_SDO
    .sdi          (SPI_DI           ), // SPI data input
    .sdo          (SPI_DO           ), // SPI data output
    .sck          (SPI_SCK          ), // SPI clock
    .osd_rx_seq   (osd_rx_seq       ), // OSD reply sequence -> cfide HOST_REQ
    .osd_txt      (OSD_TXT          ), // OSD text layer write side -> pal_to_ddr
    //video
    .selcsync     (VGA_SELCS        ), // composite sync
    ._csync       (cs               ), // horizontal sync
    ._hsync       (hs               ), // horizontal sync
    .hsyncpol     (hsyncpol         ),
    ._vsync       (vs               ), // vertical sync
    .vsyncpol     (vsyncpol         ),
    .red          (red              ), // red
    .green        (green            ), // green
    .blue         (blue             ), // blue
    //audio
    .left         (                 ), // audio bitstream left
    .right        (                 ), // audio bitstream right
    .ldata        (aud_amiga_left   ), // left DAC data
    .rdata        (aud_amiga_right  ), // right DAC data
    //user i/o
    .cpu_config   (cpu_config       ), // CPU config
    .board_configured(board_configured),
    .z3ram3_base  (z3ram3_base      ), // -> TG68K, which decodes board 3 against it
    .z3ram2_base  (z3ram2_base      ), // -> TG68K: RTG_DDR3, the SDRAM board
    .z3ram3x_base (z3ram3x_base     ), // -> TG68K: the extra DDR3 boards
    .z3ram3x_cfg  (z3ram3x_cfg      ),
    .z3ram_rtg    (z3ram_rtg        ), // -> TG68K: board 1 is RTG memory
    .chip8m       (chip8m           ),
    .turbochipram (turbochipram     ), // turbo chipRAM
    .ichip_ok     (ichip_ok         ), // chip code may be cached (TG68K ap040_fast_ichip)
    .turbokick    (turbokick        ), // turbo kickstart
    .fastchip     (fastchip         ), // Chip slots Fast (findings/fastslot)
    .slow_config  (slow_config      ),
    .aga          (aga              ),
    .init_b       (                 ), // vertical sync for MCU (sync OSD update)
    .fifo_full    (                 ),
    // RTC SPI
    .rtc_int_n    (RTC_INT_N        ), //
    .rtc_spi_ce   (RTC_SPI_CE       ), //
    .rtc_spi_clk  (RTC_SPI_CLK      ), //
    .rtc_spi_cmd  (RTC_SPI_CMD      ), //
    .rtc_spi_data0(RTC_SPI_DATA0    ),
    .rtc_clkout   (RTC_CLKOUT       ),
    // fifo / track display
    .trackdisp    (                 ), // floppy track number
    .secdisp      (                 ), // sector
    .floppy_fwr   (floppy_fwr       ), // floppy fifo writing
    .floppy_frd   (floppy_frd       ), // floppy fifo reading
    .hd_fwr       (hd_fwr           ), // hd fifo writing
    .hd_frd       (hd_frd           ), // hd fifo reading
    .hblank_out   (hblank_out       ),
    .vblank_out   (vblank_out       ),
    .crt_cfg      (CRT_CFG          ), // HDMI CRT emulation: OSD video config
    .vid_hires    (VID_HIRES        ), // HDMI CRT emulation: Denise HIRES
    .vid_shres    (VID_SHRES        ), // HDMI CRT emulation: Denise SHRES
    .rtg_ena      (rtg_ena_mm       ),
    .eaga_tgl     (eaga_t_tgl       ),
    .eaga_a       (eaga_t_a         ),
    .eaga_d       (eaga_t_d         ),
    .eaga_pal_tgl (eaga_pal_tgl     ),
    .eaga_pal     (eaga_pal         ),
    .eaga_hn_tgl  (eaga_hn_tgl      ),
    .eaga_hn_hit  (eaga_hn_hit      ),
    .eaga_nt_hit  (eaga_nt_hit      ),
    .eaga_nt_a    (eaga_nt_a        ),
    .eaga_pt_hit  (eaga_pt_hit      ),
    .ddr3_cal     (ddr3_cal_q       ),
    .rtg_crtc_on  (crtc_on          ), // RTG on by its own raster: the OSD's status bit too
    .eaga_scr     (eaga_scr         ), // EAGA: the overlay windows' registers are kept from the chipset
    .ext_int2     (crtc_irq         ), // the RTG raster's vertical blank (R9)
    .ext_int6     (aud_int          ),
    .ram_64meg    (ram_64meg        ),
    // SD card engine Gayle DMA (SD_ENGINE = 1; ignored otherwise)
    .clk_114      (CLK_114          ),
    .sdc_g_req    (sdc_g_req        ),
    .sdc_g_dir    (sdc_g_dir        ),
    .sdc_g_port   (sdc_g_port       ),
    .sdc_g_words  (sdc_g_words      ),
    .sdc_g_ack    (sdc_g_ack        ),
    .sdc_g_err    (sdc_g_err        ),
    .sdc_g_wdata  (sdc_g_wdata      ),
    .sdc_g_wvalid (sdc_g_wvalid     ),
    .sdc_g_wnext  (sdc_g_wnext      ),
    .sdc_g_rdata  (sdc_g_rdata      ),
    .sdc_g_rvalid (sdc_g_rvalid     ),
    // A2065 network card (NET_A2065 = 1; ignored otherwise)
    .net_rst_n    (reset_out        ),
    .net_req      (host_hwreq & net_sel),
    .net_wr       (host_we          ),
    .net_addr     (hostaddr[16:2]   ),
    .net_d        (hostWR[15:0]     ),
    .net_q        (net_q            ),
    .net_ack      (net_ack          ),
    .net_irq      (net_irq          ),
    .net_rxd      (CTRL_RX          ),
    .net_txd      (net_txd          ),
    .net_txd_ena  (net_txd_ena      )
);

assign rtg_ena = havertg && (rtg_ena_mm || crtc_on);
assign RTG_ENABLE = rtg_ena;

`endif

wire host_interrupt;

host_bridge #(
    .rv_debug(hostcpu_rvdebug ? 1'b1 : 1'b0)
) hostcpu
(
    .clk(CLK_114),
    .nReset(reset_out), // (nReset)
    .addr(hostaddr), // Address bus (addr)
    .q(hostWR), // Data out (hostWR)
    .sel(hostbytesel), // Byte select ah (0, 0, nUDS, nLDS)
    .wr(host_we), // Write enable ah (data_write)

    // To CFIDE Floppy hardware emulation
    .hw_d(host_hwdata), // Hardware data in (hostData switched via cfide)
    .hw_req(host_hwreq), // Hardware request (hw_select <= cpu_addr(23))
    .hw_ack(host_hwack), // Hardware acknowledge (clkena_in)

    // To SDRAM
    .ram_d(host_ramdata), // ram in from SDRAM  (hostData)
    .ram_req(host_ramreq), // Ram request (To SDRAM when ram request)
    .ram_ack(host_ramack), // Ram acknowledge (clkena_in)

    .interrupt(host_interrupt)
);


cfide #(
    .spimux(spimux ? 1'b1 : 1'b0),
    .havespirtc(havespirtc ? 1'b1 : 1'b0),
    .havei2c(havei2c ? 1'b1 : 1'b0),
    .havevpos(havevpos ? 1'b1 : 1'b0)
) mycfide (
    .sysclk(CLK_114),
    .n_reset(reset_out),

    // Top nibble is a MARKER, not data.  The firmware prints this word as hex
    // beside the temperature, and -273 C -- what the transfer function gives
    // for a raw value of zero -- is also what a failed address decode looks
    // like, because cfide answers an unrecognised address with platformdata,
    // another small number.  With the marker the next reading says which:
    //   Axxx  the decode works; xxx is the XADC's own value (A000 = XADC dead)
    //   other the decode is wrong and this is not our register at all
    // The firmware masks to the low 12 bits for the conversion, so the marker
    // does not disturb the temperature.
    .xadc_temp({4'hA, xadc_temp_raw}),

    .addr({hostaddr[31:24], hostaddr[23] & ~net_sel, hostaddr[22:2]}),
    .d(hostWR[15:0]),
    .req(host_hwreq & ~net_sel),
    .wr(host_we),
    .ack(cfide_ack),
    .q(cfide_q),

    .sd_di(SPI_DO),
    .sd_cs(SPI_CS),
    .sd_clk(SPI_SCK),
    .sd_do(SPI_DI),
    .sd_dimm(sd_dimm),
    .sd_ack(SD_ACK),

    .debugTxD(cfide_txd),
    .debugRxD(CTRL_RX),
    .menu_button(MENU_BUTTON),
    .reset_button(RESET_BUTTON_N),
    .scandoubler(_15khz),

    .audio_ena(aud_ena_host),
    .audio_clear(aud_clear),
    .audio_buf(aud_addr[15]),
    .audio_amiga(aud_ena_cpu),
    .vbl_int(vblank_out),
    .interrupt(host_interrupt),
    .irq_src({10'd0, net_irq, sdc_irq}),   // 4: the SD card engine, 5: the network card (0 without them)

    .amiga_addr(tg68_host_addr),
    .amiga_d(tg68_host_d),
    .amiga_q(amigahost_q),
    .amiga_req(amigahost_req),
    .amiga_wr(tg68_host_wr),
    .amiga_ack(amigahost_ack),

    .rtc_q(rtc),
// .c64_keys(C64_KEYS),
// .amiga_key(c64_translated_key),
// .amiga_key_stb(c64_translated_key_stb),

`ifdef MINIMIG_I2C_BUS
    // I2C interface
    .scl_i(SCL_I),
    .scl_o(SCL_O),
    .scl_t(SCL_T),
    .sda_i(SDA_I),
    .sda_o(SDA_O),
    .sda_t(SDA_T),
    .i2c_ext_int(I2C_INT),
`endif

`ifdef MINIMIG_VPOS
    // Video v and h offset
    .pos_data_q(VPOS_DATA),
    .pos_rtg_q(VPOS_RTG_DATA),
`endif

    .osd_rx_seq(osd_rx_seq),   // HOST_REQ OSD_RDY (OSD reply-ready handshake)
    // 0xFFFFFF00..2C: the SD card engine's registers (reads 0 without it)
    .ext_wstb(sdc_wstb),
    .ext_rstb(sdc_rstb),
    .ext_addr(sdc_addr),
    .ext_d(sdc_d),
    .ext_q(sdc_q),
    .clk_28(CLK_28),
    .tick_in(aud_tick)
);

generate if (EAGA_CHIP != 0 && (EAGA == 0 || NATTY == 0)) begin : g_eaga_chip_error
    EAGA_CHIP_needs_EAGA_and_NATTY stop_here ();
end endgenerate
generate if (NATTY == 0) begin : g_audiomix
AudioMix myaudiomix
(
    .clk(CLK_28),
    .reset_n(reset_out),
    .audio_in_l1(aud_amiga_left),
    .audio_in_l2(aud_left),
    .audio_in_r1(aud_amiga_right),
    .audio_in_r2(aud_right),
    .audio_l(AUDIO_L),
    .audio_r(AUDIO_R)
);
assign cd_fill     = aud_fill;
assign aud_ramreq  = cd_ramreq;
assign aud_ramaddr = {1'b0, cd_ramaddr};
assign nt_busy     = 1'b0;
assign nt_q        = 16'd0;
assign nt_new      = 4'd0;
assign nt_req      = 4'd0;
assign nt_end      = 4'd0;
assign nt_irq      = 1'b0;
assign nt_sd_req   = 1'b0;
assign nt_sd_addr  = 26'd0;
assign nt_x_req    = 1'b0;
assign nt_x_addr   = 24'd0;
assign pic_fill    = 1'b0;
assign snd_req     = 1'b0;
assign snd_ln      = 26'd0;
assign wr_push     = 1'b0;
end else if (HONIG == 0) begin : g_natty_error
    NATTY_needs_HONIG stop_here ();
end else begin : g_natty
wire         rd_req, f_we, f_last, hurry;
wire [31:4]  rd_addr;
wire [2:0]   f_idx;
wire [15:0]  f_d;
`ifdef NATTY_COH
localparam   NT_COH = 1;
`else
localparam   NT_COH = 0;
`endif
reg          nt_reset_n = 1'b0;
reg  [31:0]  z3_base = 32'd0;           // the boards, as g_honig has them
reg  [3:0]   z3_ena  = 4'd0;
reg  [7:0]   sd_base = 8'd0;
reg          sd_ena  = 1'b0, card_ena = 1'b0;
always @(posedge CLK_114) begin
    nt_reset_n <= !chipset_reset;       // the chipset's reset: the CPU's RESET instruction too
    z3_base    <= {cpu_boards[0 +: 24], cpu_boards[32 +: 8]};
    z3_ena     <= {cpu_boards[40 +: 3], cpu_boards[46]};
    card_ena   <= cpu_boards[44];
    sd_base    <= cpu_boards[24 +: 8];
    sd_ena     <= cpu_boards[45];
end
natty mynatty (
    .clk(CLK_114), .reset_n(nt_reset_n), .we(nt_we), .lng(mg_long), .a({nt_a, mg_a}), .d(mg_d), .busy(nt_busy), .q(nt_q),
    .x_tgl(eaga_hn_tgl), .x_hit(eaga_nt_hit), .x_a({eaga_nt_a, eaga_t_a}), .x_d(eaga_t_d), .x_hi(eaga_pal[31:16]),
    .c_set(nt_set), .c_clr(nt_clr), .c_new(nt_new), .c_req(nt_req), .c_end(nt_end), .inten(nt_inten),
    .irq(nt_irq),           // to the core: level 4 by vector 20 (doc/natty.md)
    .rd_req(rd_req), .rd_addr(rd_addr), .hurry(hurry), .f_we(f_we), .f_idx(f_idx), .f_d(f_d), .f_last(f_last),
    .left(nt_left), .right(nt_right));
// DDR3_POST: the store that TG68K still had at the cache's answer has gone once since then.  Not "TG68K has none and wr_took" in one
// clock: under stores without a pause these two may miss each other for ever (sim/natty/post.sh)
reg          nt_gone = 1'b0;
always @(posedge CLK_114) nt_gone <= !snd_req && !snd_ok && (nt_gone || !tg68_ddr_wr_pend);
natty_mem #(.DDR3(EAGA), .SIZE_LOG2(z3ram3_size_log2), .EXTRA(ddr3_extra_boards), .COH(NT_COH), .PIC(EAGA_CHIP)) mynatty_mem (
    .clk(CLK_114), .reset_n(nt_reset_n), .chip8m(chip8m), .rd_req(rd_req), .rd_addr(rd_addr), .f_we(f_we), .f_idx(f_idx), .f_d(f_d), .f_last(f_last),
    .cd_req(cd_ramreq), .cd_addr(cd_ramaddr), .cd_fill(cd_fill),
    .pic_req(pic_req), .pic_addr(pic_addr), .pic_fill(pic_fill),
    .aud_req(aud_ramreq), .aud_addr(aud_ramaddr), .aud_fill(aud_fill), .aud_d(aud_fromram),
    .sd_req(nt_sd_req), .sd_addr(nt_sd_addr), .sd_fill(rtg_fill), .sd_d(rtg_fromram), .sd_base(sd_base), .sd_ena(sd_ena),
    .x_req(nt_x_req), .x_addr(nt_x_addr), .x_accept(nt_x_accept), .x_valid(nt_x_valid), .x_data(DDR3_RTG_RESP_RDATA),
    .z3_base(z3_base), .z3_ena(z3_ena), .card_ena(card_ena),
    .hurry(hurry), .snd_req(snd_req), .snd_ln(snd_ln), .snd_ok(snd_ok), .wr_took({ddr3_wr_took && (nt_gone || DDR3_POST == 0), sdr_wr_took}), .wr_sent({ddr3_wr_sent, sdr_wr_sent}), .wr_push(wr_push));
natty_mix mynatty_mix (
    .clk(CLK_28), .l1(aud_amiga_left), .l2(aud_left), .r1(aud_amiga_right), .r2(aud_right), .l3(nt_left), .r3(nt_right),
    .audio_l(AUDIO_L), .audio_r(AUDIO_R));
end endgenerate


endmodule

