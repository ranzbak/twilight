// SDRAM chip-RAM coherency testbench
//
// Answers one question that NOTHING else in this project simulates: with the
// CPU and the chipset both hitting chip RAM through the REAL rtl/sdram/
// sdram_ctrl.v -- and so through its cpu_cache_new, its line buffer, its write
// buffer and its slot arbiter -- does either master ever read a value the
// other master did not write?
//
// Why it exists.  Turbo chip RAM puts chip RAM in SDRAM, where the CPU reaches
// it through cpu_cache_new and the chipset reaches it directly through slot 1.
// sim/ddr3_cpu drives ddr3_fastram with a behavioural stand-in for this
// controller and has no chipset master; sim/sdram_timing drives the real
// controller but only for read-path timing, one master at a time.  The region
// every hardware control points at -- see
// findings/ap68040/sdd-d3/d3-snoop-coherency.md -- is exactly the region
// neither of them covers.
//
// PORT OWNERSHIP.  Exactly one process drives each port, because two Verilog
// processes assigning the same reg is a race that looks like a DUT bug:
//
//   chip_seq   owns chipAddr/chipWR/chipRW/chip_dma/chipL/chipU
//   cpu_seq    owns cpuAddr/cpustate/cpuWR/cpuL/cpuU
//   main       owns neither: it asks the two sequencers through the small
//              request/done mailboxes below, and does the checking
//
// Each sequencer serves a request when it has one and otherwise generates
// background traffic, so the controller stays loaded the way a demo loads it.
//
// THE SEQUENCE.  Per round, two directions, each with an unambiguous expected
// value because the write is complete before the read is asked for:
//
//   C2P   chipset writes A, then the CPU must read the new value
//   P2C   CPU writes B, then the chipset must read the new value
//
// The four address windows are disjoint, so a failure is a coherency failure
// and never a scoreboard race.
//
// Corner: use FAST.  At the slow corner the read path itself is one word late
// (findings/constraints/sdram-sim-results.md) and every chipset read would
// fail for a reason that has nothing to do with coherency.
//
// Usage: ./run.sh [fast|slow] [sg6|sg7] [+rounds=N] [+nobg]
//
//   +nobg   background agents off.  VALIDATES THE BENCH: with no contention
//           both directions must pass.  If they do not, the bench's own
//           protocol is wrong and nothing it says about contention means
//           anything.  Run this first, always.

`timescale 1ps / 1ps
`define SOC_SIM
`ifndef WCOMB
`define WCOMB 1
`endif
`ifndef WAYS
`define WAYS 1
`endif
`ifndef BLIT
`define BLIT 1
`endif

module sdram_coherency_tb;

`ifdef FAST
  localparam integer DLY_CLK_PIN = 6999;
  localparam integer T_CO        = 200;
  localparam integer T_IN        = 493;
  localparam         CORNER      = "FAST";
`else
  localparam integer DLY_CLK_PIN = 1410;
  localparam integer T_CO        = 840;
  localparam integer T_IN        = 1512;
  localparam         CORNER      = "SLOW";
`endif

// ---------------------------------------------------------------- clocks
reg clk = 1'b0;
always begin #4407 clk = 1'b1; #4408 clk = 1'b0; end

reg pin_clk = 1'b0;
always @(clk) pin_clk <= #DLY_CLK_PIN clk;

localparam integer T_RDCLK = 551;          // fix-12 read capture clock
reg rdclk = 1'b0;
always @(clk) rdclk <= #T_RDCLK clk;

reg [3:0] c16 = 4'd0;
always @(posedge clk) c16 <= c16 + 4'd1;
wire clk7_en = (c16 < 4'd4);

// ---------------------------------------------------------------- DUT wires
reg          reset_in = 1'b0;
wire [12:0]  sdaddr;
wire [3:0]   sd_cs;
wire [1:0]   ba;
wire         sd_we, sd_ras, sd_cas;
wire [1:0]   dqm;
wire [15:0]  sdata_fpga;
wire         reset_out;

reg  [23:1]  chipAddr = 23'd0;
reg          chipL = 1'b1, chipU = 1'b1, chipL2 = 1'b1, chipU2 = 1'b1;
reg          chipRW = 1'b1, chip_dma = 1'b1;
reg  [15:0]  chipWR = 16'd0, chipWR2 = 16'd0;
wire [15:0]  chipRD;
wire [47:0]  chip48;

// The unit port (Stage E2 Task 3): cpu_req is a level, cpu_bs is
// {A hi, A lo, A+2 hi, A+2 lo}, cpu_wdat/cpu_rdat are {word A, word A+2}.
reg  [25:1]  cpuAddr  = 25'd0;        // word address of word A
reg  [ 2:0]  cpu_hi   = 3'd0;         // cpuAddr[25:23]: 0 = chip RAM (bank 0); R11 sets 3'b010 (bank 2)
reg          cpu_req  = 1'b0;
reg          cpu_we   = 1'b0;
reg          cpu_ir   = 1'b0;
reg  [ 3:0]  cpu_bs   = 4'b0000;
reg  [31:0]  cpu_wdat = 32'd0;
wire [31:0]  cpu_rdat;
wire         cpu_ack;

// (The +wrsync and -DCL_SNOOP fix switches went with those options in Stage
// E4a; the DUT is always what HEAD builds.)
// CACHE-INHIBIT AND CACHELINE-CLR, previously tied to zero here -- which meant
// the KICKSTART TURBO path was never simulated at all.
//
// On hardware `cache_inhibit <= sel_kickram` (rtl/soc/TG68K.vhd), and inside
// cpu_cache_new that signal kills cpu_cacheline_valid and drives the
// ci_inv_pend machinery -- a cache-inhibited HIT owes a row invalidate, and
// ci_inv_pend shares port B with store_inv_lost.  That is the same port-B
// contention upstream's a8a50ce is about, so leaving it at zero left the most
// interesting corner of this module untested.
//
// `cacheline_clr <= turbochipram XOR turbochip_d` pulses whenever Turbo chip
// RAM is toggled in the OSD -- which happened in every one of the hardware
// tests that corrupted -- and forces cpu_cacheline_dirty.  Also never
// simulated.
reg ci_now  = 1'b0;
reg clr_now = 1'b0;
reg crst_now = 1'b0;   // R11 F5: a CPU (cache) reset with a combined line open
// R8: the blitter (rtl/rtg/rtg_blit.v) on the bl_* port, through its SDRAM
// adapter with the built stripe (8): board offset o with o[8] = 0 and o below
// $200000 is SDRAM $1000000 + o, bank 2 -- the CPU's {cpu_hi = 3'b010, o[22:1]}.
reg          bl_we = 1'b0;
reg  [4:1]   bl_a = 4'd0;
reg  [15:0]  bl_d = 16'd0;
wire         bl_busy;
wire         bl_rd_req, bl_rd_ack, bl_rd_valid, bl_wr_req, bl_wr_ack, bl_fence, bl_fence_ok, bl_wr_idle;
wire [23:4]  blt_rd_ofs, blt_wr_ofs;
wire [25:4]  bl_rd_adr, bl_wr_adr;
wire [15:0]  bl_rd_dat, blt_wr_be, bl_wr_dqm;
wire [127:0] bl_wr_dat;
rtg_blit blt (
  .clk(clk), .reset_n(reset_in), .reg_we(bl_we), .a(bl_a), .d(bl_d), .busy(bl_busy), .status(),
  .rd_req(bl_rd_req), .rd_adr(blt_rd_ofs), .rd_ack(bl_rd_ack), .rd_valid(bl_rd_valid), .rd_dat(bl_rd_dat),
  .wr_req(bl_wr_req), .wr_adr(blt_wr_ofs), .wr_dat(bl_wr_dat), .wr_be(blt_wr_be), .wr_ack(bl_wr_ack),
  .fence(bl_fence), .fence_ok(bl_fence_ok), .wr_idle(bl_wr_idle)
);
rtg_blit_sdram #(.STRIPE(8)) blt_sd (
  .rd_ofs(blt_rd_ofs), .wr_ofs(blt_wr_ofs), .wr_be(blt_wr_be),
  .rd_adr(bl_rd_adr), .wr_adr(bl_wr_adr), .wr_dqm(bl_wr_dqm)
);
wire        snoop_stb;
wire [31:0] snoop_addr;
sdram_ctrl #(.WCOMB(`WCOMB), .BLIT(`BLIT), .WAYS(`WAYS)) dut (
  .sysclk(clk), .clk7_en(clk7_en), .reset_in(reset_in), .cache_rst(reset_in && !crst_now),
  .cache_inhibit(ci_now), .cacheline_clr(clr_now), .cpu_cache_ctrl(4'b0011), .reset_out(reset_out),
  .sdaddr(sdaddr), .sd_cs(sd_cs), .ba(ba), .sd_we(sd_we), .sd_ras(sd_ras), .sd_cas(sd_cas),
  .dqm(dqm), .sdata(sdata_fpga),
  .hostWR(32'd0), .hostAddr(22'd0), .hostce(1'b0), .hostwe(1'b0), .hostbytesel(4'b0000),
  .hostRD(), .hostena(),
  .chipAddr(chipAddr), .chipL(chipL), .chipU(chipU), .chipL2(chipL2), .chipU2(chipU2),
  .chipRW(chipRW), .chip_dma(chip_dma), .chipWR(chipWR), .chipWR2(chipWR2),
  .chipRD(chipRD), .chip48(chip48),
  .rtgAddr(26'd0), .rtgce(1'b0), .rtgfill(), .rtgRd(),
  .audAddr(24'd0), .audce(1'b0), .audfill(), .audRd(),
  .cpu_req(cpu_req), .cpu_we(cpu_we), .cpu_ir(cpu_ir), .cpu_wadr(cpuAddr),
  .cpu_bs(cpu_bs), .cpu_wdat(cpu_wdat), .cpu_rdat(cpu_rdat),
  .enaWRreg(), .ena7RDreg(), .ena7WRreg(), .cpu_ack(cpu_ack), .cpu_hit(),
  .bl_rd_req(bl_rd_req), .bl_rd_adr(bl_rd_adr), .bl_rd_ack(bl_rd_ack), .bl_rd_valid(bl_rd_valid),
  .bl_rd_dat(bl_rd_dat), .bl_wr_req(bl_wr_req), .bl_wr_adr(bl_wr_adr), .bl_wr_dat(bl_wr_dat),
  .bl_wr_dqm(bl_wr_dqm), .bl_wr_ack(bl_wr_ack), .bl_fence(bl_fence), .bl_fence_ok(bl_fence_ok),
  .bl_wr_idle(bl_wr_idle),
  .snoop_stb_out(snoop_stb), .snoop_addr_out(snoop_addr)
);

// ---------------------------------------------------------------- board / IOB delay model
wire [12:0] pin_addr;  assign #T_CO pin_addr = sdaddr;
wire [1:0]  pin_ba;    assign #T_CO pin_ba   = ba;
wire        pin_cs;    assign #T_CO pin_cs   = sd_cs[0];
wire        pin_ras;   assign #T_CO pin_ras  = sd_ras;
wire        pin_cas;   assign #T_CO pin_cas  = sd_cas;
wire        pin_we;    assign #T_CO pin_we   = sd_we;
wire [1:0]  pin_dqm;   assign #T_CO pin_dqm  = dqm;

wire        oe = !dut.sdata_oe_n[0];
reg         oe_d = 1'b0;      always @(oe)            oe_d     <= #T_CO oe;
reg  [15:0] dq_out_d;         always @(dut.sdata_out) dq_out_d <= #T_CO dut.sdata_out;
wire [15:0] dq_pin = oe_d ? dq_out_d : 16'bz;
reg  [15:0] dq_in_d = 16'bz;  always @(dq_pin)        dq_in_d  <= #T_IN dq_pin;
assign sdata_fpga = oe ? 16'bz : dq_in_d;

sdr16mx16 sdram (
  .Dq(dq_pin), .Addr(pin_addr), .Ba(pin_ba), .Clk(pin_clk), .Cke(1'b1),
  .Cs_n(pin_cs), .Ras_n(pin_ras), .Cas_n(pin_cas), .We_n(pin_we),
  .LDQM(pin_dqm[0]), .UDQM(pin_dqm[1])
);

// ---------------------------------------------------------------- address map
//
// Both masters must reach the same SDRAM cell.  The chipset's slot address is
// {2'b00, chipAddr, 1'b0} with ba = 0; the CPU's is {cpuAddr[25:1], 1'b0} with
// ba = cpuAddr[24:23].  So a CPU word address with [25:23] = 0 addresses the
// same cell as chipAddr[22:1] = cpuAddr[22:1], with chipAddr[23] = 0 as well.
//
// Indices are doubled everywhere below, so every address used is longword
// aligned: a chipset write puts chipWR at chipAddr and chipWR2 at chipAddr+1,
// and that pair is only well defined when chipAddr[1] is zero.
//
// Four disjoint windows, all bank 0, spaced far enough apart to land in
// different sixteen-byte lines and different cache sets.
localparam [22:1] W_C2P  = 22'h001000;   // chipset writes, CPU reads
localparam [22:1] W_P2C  = 22'h002000;   // CPU writes, chipset reads
localparam [22:1] W_CHIP = 22'h004000;   // chipset background load
localparam [22:1] W_CPU  = 22'h006000;   // CPU background load
localparam [22:1] W_CLB  = 22'h008000;   // C2P with the line buffer primed
localparam [22:1] W_WAY  = 22'h00a000;   // C2P with the 2-way cache primed
localparam [22:1] W_LW   = 22'h00c000;   // longword CPU writes
localparam [22:1] W_KICK = 22'h00e000;   // accessed CACHE-INHIBITED, as Kickstart is

// ---------------------------------------------------------------- scoreboard
integer errors   = 0;
integer checks   = 0;
integer c2p_err  = 0, c2p_chk = 0;
integer p2c_err  = 0, p2c_chk = 0;
integer p2c_late = 0, p2c_lost = 0;
integer bg_err   = 0, bg_chk  = 0;
integer clb_err  = 0, clb_chk = 0;   // C2P with the CPU's LINE BUFFER primed
integer way_err  = 0, way_chk = 0;   // C2P with the 2-way cache primed
integer lw_err   = 0, lw_chk  = 0;   // P2C by longword write
integer ci_err   = 0, ci_chk  = 0;   // cache-inhibited (Kickstart turbo) path
integer clr_err  = 0, clr_chk = 0;   // coherency across a cacheline_clr pulse
integer timeouts = 0;
integer sn_err   = 0, sn_chk  = 0;   // the snoop port for a CPU with its own cache
always @(posedge clk) if (snoop_stb === 1'b1) begin
  sn_chk = sn_chk + 1;
  if (snoop_addr !== {8'd0, chipAddr, 1'b0}) begin
    sn_err = sn_err + 1; errors = errors + 1;
  end
end

// What Turbo chip RAM is known to do (no image has it, minimig.v ties turbochipram to 0, and the chipset reaches no other memory that the CPU
// has through this port, slowcells.v): the CPU's write waits in the write buffer while the chipset reads, and comes later (P2C LATE); without the
// background load the line buffer keeps what the chipset has written over (C2P linebuf).  Counted apart; a value that never comes is an error.
// F5 without write combining, as in the image, is another one, and real: a CPU reset right behind a write drops it (cpu_cache_new.v, sdr_write_req).
integer known = 0, known5 = 0;
task expected;
  begin errors = errors - 1; known = known + 1; end
endtask
task lw_fail;                              // LATE or LOST, as for P2C below
  input [8*16:1] what; input [22:1] a; input [15:0] got; input [15:0] want;
  reg [15:0] again;
  begin
    lw_err = lw_err + 1;
    repeat (200) @(posedge clk);
    do_chip_read(a, again);
    fail(what, {a, 1'b0}, got, want);
    if (again === want) expected;
  end
endtask

task fail;
  input [8*16:1] what;
  input [25:0]   byte_a;
  input [15:0]   got;
  input [15:0]   want;
  begin
    errors = errors + 1;
    if (errors <= 40)
      $display("FAIL %0s addr %06h  got %04h  want %04h   at %t",
               what, byte_a, got, want, $time);
  end
endtask

// ---------------------------------------------------------------- mailboxes
// req: 0 idle, 1 write, 2 read.  The requester sets adr/val and req, then
// waits for done; the sequencer clears req when it has taken the request and
// raises done when the transfer is complete.
reg        c_req_wr = 1'b0, c_req_rd = 1'b0, c_done = 1'b0;
reg [22:1] c_adr;   reg [15:0] c_val, c_got;
reg        p_req_wr = 1'b0, p_req_rd = 1'b0, p_req_lw = 1'b0, p_req_rl = 1'b0, p_done = 1'b0;
reg [22:1] p_adr;   reg [15:0] p_val, p_val2, p_got, p_got2;

reg        seeded = 1'b0;
reg        run_bg = 1'b0;
integer    ROUNDS = 200;
integer    NOBG   = 0;

// ---------------------------------------------------------------- chipset sequencer
localparam [3:0] PH2 = 4'd2, PH12 = 4'd12, PH15 = 4'd15;

task wait_state;
  input [3:0] s;
  begin @(posedge clk); while (dut.sdram_state !== s) @(posedge clk); end
endtask

task chip_write;
  input [22:1] a;
  input [15:0] w0;
  begin
    wait_state(PH15);
    chipAddr = {1'b0, a}; chipWR = w0; chipWR2 = ~w0;
    chipRW = 1'b0; chip_dma = 1'b1;
    chipL = 1'b0; chipU = 1'b0; chipL2 = 1'b1; chipU2 = 1'b1;   // low word only
    wait_state(PH2);
    chipRW = 1'b1;
    wait_state(PH12);
  end
endtask

task chip_read;
  input  [22:1] a;
  output [15:0] d;
  begin
    wait_state(PH15);
    chipAddr = {1'b0, a}; chipRW = 1'b1; chip_dma = 1'b0;
    chipL = 1'b0; chipU = 1'b0;
    wait_state(PH2);
    chip_dma = 1'b1;
    wait_state(PH12);
    d = chipRD;
    wait_state(PH15);
  end
endtask

integer    ci;
integer    sseed = 32'h0BAD_F00D;
reg [15:0] bg_chip [0:63];
reg [15:0] cd;

initial begin : chip_seq
  wait (reset_out === 1'b1);
  forever begin
    if (c_req_wr) begin
      c_req_wr = 1'b0;
      chip_write(c_adr, c_val);
      c_done = 1'b1;
      while (c_done) @(posedge clk);
    end
    else if (c_req_rd) begin
      c_req_rd = 1'b0;
      chip_read(c_adr, cd);
      c_got  = cd;
      c_done = 1'b1;
      while (c_done) @(posedge clk);
    end
    else if (run_bg) begin
      // Duty-cycled, not back to back.  Chip RAM is bank 0 and a CPU access
      // there can only use slot 1 (cpu_slot2ok requires a non-zero bank), and
      // slot 1 goes to the chipset first -- so a chipset agent that never
      // pauses starves the CPU port completely and the bench livelocks.  Real
      // DMA has gaps: blanking, and the chipset does not claim every slot even
      // during display.  Pause a few rounds between writes.
      ci = {$random(sseed)} % 64;
      bg_chip[ci] = bg_chip[ci] + 16'h0100;
      chip_write(W_CHIP + 2*ci, bg_chip[ci]);
      repeat (16 * (1 + ({$random(sseed)} % 4))) @(posedge clk);
    end
    else @(posedge clk);
  end
end

// ---------------------------------------------------------------- CPU sequencer
// The port contract: cpuAddr stable one cycle before cpustate[2] falls
// (sdram_ctrl.v:226), then held until cpuena, then released.
// One unit: address and fields up, request high, wait for the level
// acknowledge, request low.  Every other task is built from this.
task cpu_unit;
  input         we;
  input         ir;
  input  [22:1] a;          // word address of word A
  input  [ 3:0] bs;
  input  [31:0] wdat;
  output [31:0] rdat;
  integer c;
  begin
    @(posedge clk); cpuAddr = {cpu_hi, a}; cpu_we = we; cpu_ir = ir;
                    cpu_bs = bs; cpu_wdat = wdat;
                    ci_now = (a[22:12] == W_KICK[22:12]);   // sel_kickram
    @(posedge clk); cpu_req = 1'b1;
    c = 0;
    @(posedge clk);
    while (cpu_ack !== 1'b1 && c < 4000) begin @(posedge clk); c = c + 1; end
    if (c >= 4000) begin
      timeouts = timeouts + 1;
      $display("TIMEOUT cpu_unit %0s %06h at %t", we ? "write" : "read", {a, 1'b0}, $time);
    end
    rdat = cpu_rdat;
    @(posedge clk); cpu_req = 1'b0; cpu_we = 1'b0; cpu_ir = 1'b0; cpu_bs = 4'b0000;
    @(posedge clk);
  end
endtask

reg [31:0] cu_rd;

task cpu_read;
  input  [22:1] a;
  output [15:0] d;
  begin
    cpu_unit(1'b0, 1'b0, a, 4'b1100, 32'd0, cu_rd);   // word A only
    d = cu_rd[31:16];
  end
endtask

task cpu_write;
  input [22:1] a;
  input [15:0] d;
  begin
    cpu_unit(1'b1, 1'b0, a, 4'b1100, {d, 16'd0}, cu_rd);
  end
endtask

// LONGWORD WRITE.  On the unit port this is simply a two-word unit: one
// request, both words, four byte selects.  The paired protocol it replaced
// (cpuLongword, CPU_SM_WAIT_LOWORD, CPU_SM_WRITE_32BIT -- acknowledge the
// first half at once and take the next bus cycle as its partner) is gone with
// the 16-bit port, and with it the class of failure where a core that cannot
// speak the pairing leaves the controller holding half a longword.
task cpu_write_lw;
  input [22:1] a;
  input [15:0] w_hi;   // the word AT a
  input [15:0] w_lo;   // the word at a+2
  begin
    cpu_unit(1'b1, 1'b0, a, 4'b1111, {w_hi, w_lo}, cu_rd);
  end
endtask

// ---------------------------------------------------------------- port sweep (Stage E2 Task 2)
// Every size (B, W, L) at every offset of one sixteen-byte line, split onto
// the 16-bit port exactly as lib/AP68040-pipelined/rtl/compat/ap040_bus16_adapter.v does it:
// a byte is one cycle (UDS for an even address, LDS for an odd one); a word is
// one cycle when even and byte + byte when odd; a longword is two word cycles
// when even and byte + word + byte when odd.  Stage E2 replaces this port with
// the unit port, and this same sweep -- with the unit split table in
// cpu_access -- must still pass.
//
// Each case writes a pattern unique to (size, offset, byte), reads it back
// with the same size, then reads the eight bytes around it one at a time
// against a golden copy of the window, so a write that lands in the wrong
// byte, the wrong word or the wrong line is caught as well as a bad read.
//
// +sweep runs it before the rounds; +sweepmut runs it with single-byte reads
// taking the wrong half of the word, and MUST fail.  Neither changes anything
// when absent.
localparam [22:1] W_SWP = 22'h010000;    // CPU only: no chipset traffic here
integer   swp_err  = 0, swp_chk = 0;
integer   SWEEP    = 0;
integer   SWEEPMUT = 0;
reg [7:0] swp_gold [0:63];              // the window's bytes as last written
reg       p_req_sw = 1'b0;               // mailbox: main asks cpu_seq to sweep
reg       p_req_ft = 1'b0;               // mailbox: main asks cpu_seq for the R11 fast-RAM checks
reg       p_req_bt = 1'b0;               // mailbox: main asks cpu_seq for the R8 blitter checks

// One word cycle with explicit byte selects (active low).
task cpu_write_bs;                       // one word, explicit byte selects
  input [22:1] a;
  input [15:0] d;
  input        u_n;
  input        l_n;
  begin
    cpu_unit(1'b1, 1'b0, a, {~u_n, ~l_n, 2'b00}, {d, 16'd0}, cu_rd);
  end
endtask

// A B/W/L access at a byte address, right-aligned data, split as the adapter
// splits it.  size: 0 byte, 1 word, 2 longword (AP040_SZ_*).
task cpu_access;
  input         we;
  input  [1:0]  size;
  input  [22:0] adr;
  input  [31:0] wdat;
  output [31:0] rdat;
  reg    [22:0] cur;
  reg    [2:0]  left;
  reg    [31:0] wsh;
  reg    [31:0] rsh;
  reg    [15:0] d;
  begin
    cur  = adr;
    left = (size == 2'd0) ? 3'd1 : (size == 2'd1) ? 3'd2 : 3'd4;
    wsh  = (size == 2'd0) ? {wdat[7:0], 24'd0} :
           (size == 2'd1) ? {wdat[15:0], 16'd0} : wdat;
    rsh  = 32'd0;
    // THE UNIT SPLIT TABLE (Stage E2, plan D3).  Take as much as fits in one
    // unit -- at most two consecutive words inside one 16-byte line -- and
    // repeat.  A longword at an even offset is ONE request; an odd-aligned one
    // becomes byte + word + byte, as the old adapter split it, except each
    // piece is now a unit instead of a 16-bit bus cycle.
    while (left != 3'd0) begin
      if (!cur[0] && left >= 3'd4 && cur[3:0] != 4'd14) begin
        // a longword at an even offset, inside the line: one two-word unit
        if (we) cpu_unit(1'b1, 1'b0, cur[22:1], 4'b1111, wsh, cu_rd);
        else begin
          cpu_unit(1'b0, 1'b0, cur[22:1], 4'b1111, 32'd0, cu_rd);
          rsh = cu_rd;
        end
        wsh  = 32'd0;
        cur  = cur + 23'd4;
        left = left - 3'd4;
      end else if (!cur[0] && left >= 3'd2) begin
        // a whole word at an even address: one one-word unit
        if (we) cpu_unit(1'b1, 1'b0, cur[22:1], 4'b1100, {wsh[31:16], 16'd0}, cu_rd);
        else begin
          cpu_unit(1'b0, 1'b0, cur[22:1], 4'b1100, 32'd0, cu_rd);
          rsh = {rsh[15:0], cu_rd[31:16]};
        end
        wsh  = {wsh[15:0], 16'd0};
        cur  = cur + 23'd2;
        left = left - 3'd2;
      end else begin
        // one byte: the high half of the word when even, the low half when odd
        if (we) cpu_unit(1'b1, 1'b0, cur[22:1],
                         cur[0] ? 4'b0100 : 4'b1000,
                         {wsh[31:24], wsh[31:24], 16'd0}, cu_rd);
        else begin
          cpu_unit(1'b0, 1'b0, cur[22:1], cur[0] ? 4'b0100 : 4'b1000, 32'd0, cu_rd);
          rsh = {rsh[23:0], (cur[0] ^ SWEEPMUT[0]) ? cu_rd[23:16] : cu_rd[31:24]};
        end
        wsh  = {wsh[23:0], 8'd0};
        cur  = cur + 23'd1;
        left = left - 3'd1;
      end
    end
    rdat = rsh;
  end
endtask

task port_sweep;
  integer    s, o, k, n, base;
  reg [31:0] pat, got, want;
  begin
    // seed all 64 bytes of the window so every neighbour read has an answer
    for (k = 0; k < 32; k = k + 1) begin
      cpu_write_bs(W_SWP + k, {8'h40 + k[7:0], 8'h80 + k[7:0]}, 1'b0, 1'b0);
      swp_gold[2*k]   = 8'h40 + k[7:0];
      swp_gold[2*k+1] = 8'h80 + k[7:0];
    end
    for (s = 0; s < 3; s = s + 1)
      for (o = 0; o < 16; o = o + 1) begin
        base = 16 + o;                       // offset o of the window's second line
        n    = (s == 0) ? 1 : (s == 1) ? 2 : 4;
        // byte k of the pattern is {size, k, offset}: unique per case and byte
        pat  = {s[1:0], 2'd0, o[3:0], s[1:0], 2'd1, o[3:0],
                s[1:0], 2'd2, o[3:0], s[1:0], 2'd3, o[3:0]};
        want = pat >> (8*(4-n));             // the first n bytes, right-aligned
        cpu_access(1'b1, s[1:0], {W_SWP, 1'b0} + base, want, got);
        for (k = 0; k < n; k = k + 1) swp_gold[base + k] = pat[31 - 8*k -: 8];
        cpu_access(1'b0, s[1:0], {W_SWP, 1'b0} + base, 32'd0, got);
        swp_chk = swp_chk + 1; checks = checks + 1;
        if (got !== want) begin
          swp_err = swp_err + 1;
          fail("SWEEP rdback", {W_SWP, 1'b0} + base, got[15:0], want[15:0]);
          if (errors <= 40) $display("      size %0d offset %0d: got %08h want %08h", s, o, got, want);
        end
        for (k = base - 2; k < base + 6; k = k + 1) begin
          cpu_access(1'b0, 2'd0, {W_SWP, 1'b0} + k, 32'd0, got);
          swp_chk = swp_chk + 1; checks = checks + 1;
          if (got[7:0] !== swp_gold[k]) begin
            swp_err = swp_err + 1;
            fail("SWEEP byte  ", {W_SWP, 1'b0} + k, {8'd0, got[7:0]}, {8'd0, swp_gold[k]});
            if (errors <= 40) $display("      after size %0d offset %0d", s, o);
          end
        end
      end
  end
endtask

// ---------------------------------------------------------------- R11: fast RAM
// CPU writes to SDRAM bank 2 (a Zorro III board) go through the combining
// buffer (findings/rtg-review/r11-write-combining.md).  Each case uses lines
// the CPU has never read, so the read after the write misses the line buffer
// and both ways and goes to the SDRAM, where only the combining order can
// make it right.  They run after the rounds, with the chipset background
// still on, so slot 1 is often taken and lines drain through slot 2 as well;
// the rounds' own counts are untouched.  +nofast skips them.
//   F1 word write, read it back
//   F2 a whole line by four longwords (MOVE16, a copyback push), read it back
//   F3 write line X, write line Y (closes X), read X
//   F4 one word, then nothing: in the SDRAM within F_BOUND clocks (timeout)
//   F5 one word, then a CPU reset (cache_rst): read back after it (flushed, not dropped)
//   F6 read a line, write a word and then a byte into it, read each back (the line buffer; MUT=keepline)
localparam [22:1] W_F = 22'h020000;
localparam integer F_N = 40;
localparam integer F_BOUND = 400;
integer f_err = 0, f_chk = 0;
reg [31:0] f_cu;

function [15:0] bd_bank2(input [22:1] a);
  bd_bank2 = sdram.Bank2[a[22:1]];
endfunction

task f_fail(input [8*16:1] what, input [22:1] a, input [15:0] got, input [15:0] want);
  begin
    f_err = f_err + 1;
    errors = errors + 1;
    if (f_err <= 20)
      $display("FAIL %0s addr %07h  got %04h  want %04h   at %t", what, {cpu_hi, a, 1'b0}, got, want, $time);
  end
endtask

task fast_tests;
  integer j, k, w;
  reg [22:1] a, b;
  reg [15:0] v, w0, w1;
  begin
    cpu_hi = 3'b010;
    for (j = 0; j < F_N; j = j + 1) begin
      // F1
      a = W_F + 64 * j;
      v = 16'h1100 + j;
      cpu_unit(1'b1, 1'b0, a, 4'b1100, {v, 16'd0}, f_cu);
      cpu_unit(1'b0, 1'b0, a, 4'b1100, 32'd0, f_cu);
      f_chk = f_chk + 1; checks = checks + 1;
      if (f_cu[31:16] !== v) f_fail("F1 write-read   ", a, f_cu[31:16], v);
      // F2
      b = W_F + 22'h4000 + 64 * j;
      v = 16'h2000 + 16'h10 * j;
      for (k = 0; k < 4; k = k + 1) begin
        w0 = v + 2 * k; w1 = w0 + 16'd1;
        cpu_unit(1'b1, 1'b0, b + 2 * k, 4'b1111, {w0, w1}, f_cu);
      end
      cpu_unit(1'b0, 1'b0, b + 5, 4'b1100, 32'd0, f_cu);
      f_chk = f_chk + 1; checks = checks + 1;
      if (f_cu[31:16] !== v + 16'd5) f_fail("F2 line word 5  ", b + 5, f_cu[31:16], v + 16'd5);
      cpu_unit(1'b0, 1'b0, b, 4'b1111, 32'd0, f_cu);
      f_chk = f_chk + 1; checks = checks + 1;
      if (f_cu !== {v, v + 16'd1}) f_fail("F2 line word 0  ", b, f_cu[31:16], v);
      // F3
      a = W_F + 22'h8000 + 64 * j;
      b = W_F + 22'hA000 + 64 * j;
      v = 16'h3300 + j;
      cpu_unit(1'b1, 1'b0, a + 3, 4'b0011, {16'd0, v}, f_cu);   // word a+4, as word B of a unit at a+3
      cpu_unit(1'b1, 1'b0, b, 4'b1100, {~v, 16'd0}, f_cu);
      cpu_unit(1'b0, 1'b0, a + 4, 4'b1100, 32'd0, f_cu);
      f_chk = f_chk + 1; checks = checks + 1;
      if (f_cu[31:16] !== v) f_fail("F3 closed line  ", a + 4, f_cu[31:16], v);
      // F4
      a = W_F + 22'hC000 + 64 * j;
      v = 16'h4400 + j;
      cpu_unit(1'b1, 1'b0, a, 4'b1100, {v, 16'd0}, f_cu);
      w = 0;
      while (bd_bank2(a) !== v && w < 4 * F_BOUND) begin @(posedge clk); w = w + 1; end
      f_chk = f_chk + 1; checks = checks + 1;
      if (w > F_BOUND) f_fail("F4 timeout      ", a, bd_bank2(a), v);
      // F5
      a = W_F + 22'hE000 + 64 * j;
      v = 16'h5500 + j;
      cpu_unit(1'b1, 1'b0, a, 4'b1100, {v, 16'd0}, f_cu);
      crst_now = 1'b1;
      repeat (4) @(posedge clk);
      crst_now = 1'b0;
      cpu_unit(1'b0, 1'b0, a, 4'b1100, 32'd0, f_cu);
      f_chk = f_chk + 1; checks = checks + 1;
      if (f_cu[31:16] !== v) begin
        f_fail("F5 cpu reset    ", a, f_cu[31:16], v);
        if (`WCOMB == 0 && f_cu[31:16] === 16'hxxxx) begin expected; known = known - 1; known5 = known5 + 1; end   // (the cell as it was)
      end
      // F6
      a = W_F + 22'h10000 + 64 * j;
      v = 16'h6600 + j;
      for (k = 0; k < 4; k = k + 1) cpu_unit(1'b1, 1'b0, a + 2 * k, 4'b1111, {~v, ~v}, f_cu);
      cpu_unit(1'b0, 1'b0, a, 4'b1111, 32'd0, f_cu);                       // the line is in the buffer now
      cpu_unit(1'b1, 1'b0, a + 2, 4'b1100, {v, 16'd0}, f_cu);
      cpu_unit(1'b0, 1'b0, a + 2, 4'b1111, 32'd0, f_cu);
      f_chk = f_chk + 1; checks = checks + 1;
      if (f_cu !== {v, ~v}) f_fail("F6 buffered line", a + 2, f_cu[31:16], v);
      cpu_unit(1'b1, 1'b0, a + 4, 4'b0100, {v, 16'd0}, f_cu);              // one byte, the line is in the buffer again
      cpu_unit(1'b0, 1'b0, a + 4, 4'b1100, 32'd0, f_cu);
      f_chk = f_chk + 1; checks = checks + 1;
      if (f_cu[31:16] !== {~v[15:8], v[7:0]}) f_fail("F6 buffered byte", a + 4, f_cu[31:16], {~v[15:8], v[7:0]});
    end
    cpu_hi = 3'b000;
  end
endtask

// ---------------------------------------------------------------- R8: the blitter
// The CPU's view of what the blitter wrote (r8-blitter.md, "Coherency").
// Lines in bank 2 the CPU has read, so the old data sits in cpu_cache_new:
//   B1 line buffer and ways primed with the line; a whole-line fill; read back
//   B2 ways primed, the line buffer moved to another line; a fill of bytes
//      3..12; every word read back (old bytes outside, new inside)
//   B3 the fence: a CPU write left in the open combining line, the blit
//      started a few clocks later (inside the 32-clock timeout), a fill over
//      it: the fill must win
//   B4 the fence for a copy: the CPU writes the source's line, the copy
//      starts at once: the destination must have the CPU's word
//   B5 copy then read: lines the CPU had read are the destination of a copy
// Mutants (run.sh MUT=): nosnoop (B2), noclr (B1), nofence (B3/B4) must fail.
localparam [23:0] B_O = 24'h030000;      // board offset; CPU word address {3'b010, o[22:1]}
localparam integer B_N = 12;
integer b_err = 0, b_chk = 0;
reg [31:0] b_cu;
task bl_reg(input [3:0] a, input [15:0] v);
  begin
    @(posedge clk); bl_a = a; bl_d = v; bl_we = 1'b1;
    repeat (3) @(posedge clk); bl_we = 1'b0;
    repeat (2) @(posedge clk);
  end
endtask
// the parameters of a blit (op 0 fill, 1 copy), all but CTRL
task bl_setup(input [23:0] dst, input [23:0] src, input [13:0] w, input [11:0] h, input [31:0] pat);
  begin
    bl_reg(4'h0, dst[23:16]); bl_reg(4'h1, dst[15:0]);
    bl_reg(4'h2, src[23:16]); bl_reg(4'h3, src[15:0]);
    bl_reg(4'h4, 16'd512);    bl_reg(4'h5, 16'd512);
    bl_reg(4'h6, w);          bl_reg(4'h7, h);
    bl_reg(4'h8, pat[31:16]); bl_reg(4'h9, pat[15:0]);
  end
endtask
task bl_go(input [2:0] ctrl);
  integer c;
  begin
    @(posedge clk); bl_a = 4'hA; bl_d = ctrl; bl_we = 1'b1;
    @(posedge clk); bl_we = 1'b0;
    repeat (4) @(posedge clk);
    c = 0;
    while (bl_busy !== 1'b0 && c < 20000) begin @(posedge clk); c = c + 1; end
    if (c >= 20000) begin timeouts = timeouts + 1; $display("TIMEOUT blit at %t", $time); end
  end
endtask
function [22:1] b_wa(input [23:0] o); b_wa = o[22:1]; endfunction
task b_check(input [8*16:1] what, input [23:0] o, input [15:0] want);
  begin
    cpu_unit(1'b0, 1'b0, b_wa(o), 4'b1100, 32'd0, b_cu);
    b_chk = b_chk + 1; checks = checks + 1;
    if (b_cu[31:16] !== want) begin
      b_err = b_err + 1; errors = errors + 1;
      if (b_err <= 20) $display("FAIL %0s board +%06h  got %04h  want %04h  (sdram %04h)  at %t", what, o, b_cu[31:16], want, sdram.Bank2[b_wa(o)], $time);
    end
  end
endtask
task blit_tests;
  integer j, k;
  reg [23:0] o, o2;
  reg [15:0] w;
  begin
    cpu_hi = 3'b010;
    for (j = 0; j < B_N; j = j + 1) begin
      // B1
      o = B_O + 512 * j;
      for (k = 0; k < 8; k = k + 1) sdram.Bank2[b_wa(o) + k] = 16'h0B00 + k;
      cpu_unit(1'b0, 1'b0, b_wa(o) + 5, 4'b1100, 32'd0, b_cu);
      cpu_unit(1'b0, 1'b0, b_wa(o), 4'b1100, 32'd0, b_cu);
      bl_setup(o, 0, 16, 1, {16'hB100 + j[15:0], 16'hB1FF - j[15:0]});   // j[15:0]: a bare integer makes each half 32 bits
      bl_go(3'd0);
      b_check("B1 line buffer  ", o,      16'hB100 + j);
      b_check("B1 way word 5   ", o + 10, 16'hB1FF - j);
      // B2
      o = B_O + 24'h10000 + 512 * j;
      o2 = B_O + 24'h20000 + 512 * j;
      for (k = 0; k < 8; k = k + 1) sdram.Bank2[b_wa(o) + k] = 16'h0C00 + k;
      cpu_unit(1'b0, 1'b0, b_wa(o), 4'b1100, 32'd0, b_cu);
      cpu_unit(1'b0, 1'b0, b_wa(o2), 4'b1100, 32'd0, b_cu);
      bl_setup(o + 3, 0, 10, 1, 32'hC2C2C2C2);
      bl_go(3'd0);
      for (k = 0; k < 8; k = k + 1) begin
        w = 16'h0C00 + k;
        if (2 * k >= 3 && 2 * k <= 12)     w[15:8] = 8'hC2;
        if (2 * k + 1 >= 3 && 2 * k + 1 <= 12) w[7:0] = 8'hC2;
        b_check("B2 way, edges   ", o + 2 * k, w);
      end
      // B3
      o = B_O + 24'h30000 + 512 * j;
      bl_setup(o, 0, 16, 1, 32'hB3B3B3B3);
      cpu_unit(1'b1, 1'b0, b_wa(o) + 2, 4'b1100, {16'h3333, 16'd0}, b_cu);
      bl_go(3'd0);
      b_check("B3 fence, fill  ", o + 4, 16'hB3B3);
      // B4
      o = B_O + 24'h40000 + 512 * j;            // source
      o2 = B_O + 24'h50000 + 512 * j;           // destination
      for (k = 0; k < 8; k = k + 1) sdram.Bank2[b_wa(o) + k] = 16'h0D00 + k;
      bl_setup(o2, o, 16, 1, 0);
      cpu_unit(1'b1, 1'b0, b_wa(o) + 3, 4'b1100, {16'h4444 + j[15:0], 16'd0}, b_cu);
      bl_go(3'd1);
      b_check("B4 fence, copy  ", o2 + 6, 16'h4444 + j);
      b_check("B4 copy word 0  ", o2,     16'h0D00);
      // B5
      o = B_O + 24'h60000 + 512 * j;
      o2 = B_O + 24'h70000 + 512 * j;
      for (k = 0; k < 8; k = k + 1) begin
        sdram.Bank2[b_wa(o) + k]  = 16'h0E00 + k;
        sdram.Bank2[b_wa(o2) + k] = 16'h0F00 + k;
      end
      cpu_unit(1'b0, 1'b0, b_wa(o2) + 7, 4'b1100, 32'd0, b_cu);
      bl_setup(o2 + 1, o + 1, 14, 1, 0);
      bl_go(3'd1);
      b_check("B5 copy, primed ", o2 + 14, 16'h0E07);
      b_check("B5 copy word 3  ", o2 + 6,  16'h0E03);
    end
    cpu_hi = 3'b000;
  end
endtask

integer    bi;
reg [22:1] ba_bg;   // the background address, kept so fail() can print it
integer    cseed = 32'h1234_5678;
reg [15:0] bg_cpu [0:63];
reg [15:0] pd;

initial begin : cpu_seq
  wait (reset_out === 1'b1);
  forever begin
    if (p_req_wr) begin
      p_req_wr = 1'b0;
      cpu_write(p_adr, p_val);
      p_done = 1'b1;
      while (p_done) @(posedge clk);
    end
    else if (p_req_bt) begin
      p_req_bt = 1'b0;
      blit_tests;
      p_done = 1'b1;
      while (p_done) @(posedge clk);
    end
    else if (p_req_ft) begin
      p_req_ft = 1'b0;
      fast_tests;
      p_done = 1'b1;
      while (p_done) @(posedge clk);
    end
    else if (p_req_sw) begin
      p_req_sw = 1'b0;
      port_sweep;
      p_done = 1'b1;
      while (p_done) @(posedge clk);
    end
    else if (p_req_lw) begin
      p_req_lw = 1'b0;
      cpu_write_lw(p_adr, p_val, p_val2);
      p_done = 1'b1;
      while (p_done) @(posedge clk);
    end
    else if (p_req_rd) begin
      p_req_rd = 1'b0;
      cpu_read(p_adr, pd);
      p_got  = pd;
      p_done = 1'b1;
      while (p_done) @(posedge clk);
    end
    else if (p_req_rl) begin
      // one TWO-WORD read unit (a longword at an even offset), word A in
      // p_got and word A+2 in p_got2
      p_req_rl = 1'b0;
      cpu_unit(1'b0, 1'b0, p_adr, 4'b1111, 32'd0, cu_rd);
      p_got  = cu_rd[31:16];
      p_got2 = cu_rd[15:0];
      p_done = 1'b1;
      while (p_done) @(posedge clk);
    end
    else if (run_bg) begin
      bi = {$random(cseed)} % 64;
      ba_bg = W_CPU + 2*bi;
      cpu_read(ba_bg, pd);
      bg_chk = bg_chk + 1; checks = checks + 1;
      if (pd !== bg_cpu[bi]) begin
        bg_err = bg_err + 1;
        fail("BG cpu-read", {ba_bg, 1'b0}, pd, bg_cpu[bi]);
      end
    end
    else @(posedge clk);
  end
end

// ---------------------------------------------------------------- request helpers
task do_chip_write; input [22:1] a; input [15:0] v;
  begin c_adr = a; c_val = v; c_req_wr = 1'b1;
        while (!c_done) @(posedge clk); c_done = 1'b0; end
endtask
task do_chip_read;  input [22:1] a; output [15:0] v;
  begin c_adr = a; c_req_rd = 1'b1;
        while (!c_done) @(posedge clk); v = c_got; c_done = 1'b0; end
endtask
task do_cpu_write;  input [22:1] a; input [15:0] v;
  begin p_adr = a; p_val = v; p_req_wr = 1'b1;
        while (!p_done) @(posedge clk); p_done = 1'b0; end
endtask
task do_cpu_write_lw; input [22:1] a; input [15:0] v1; input [15:0] v2;
  begin p_adr = a; p_val = v1; p_val2 = v2; p_req_lw = 1'b1;
        while (!p_done) @(posedge clk); p_done = 1'b0; end
endtask
task do_cpu_read_long; input [22:1] a; output [15:0] v1; output [15:0] v2;
  begin p_adr = a; p_req_rl = 1'b1;
        while (!p_done) @(posedge clk); v1 = p_got; v2 = p_got2; p_done = 1'b0; end
endtask
task do_cpu_read;   input [22:1] a; output [15:0] v;
  begin p_adr = a; p_req_rd = 1'b1;
        while (!p_done) @(posedge clk); v = p_got; p_done = 1'b0; end
endtask

// ---------------------------------------------------------------- main
integer i, j;
reg [15:0] rd;
reg [15:0] rd2;
reg [22:1] ta, tb, tw, tl, tl2, tk, tk2, tc;      // scratch word address, so {ta,1'b0} has a defined width

initial begin
  $timeformat(-9, 3, " ns", 10);
  if (!$value$plusargs("rounds=%d", ROUNDS)) ROUNDS = 200;
  if ($test$plusargs("nobg")) NOBG = 1;

  repeat (20) @(posedge clk);
  reset_in = 1'b1;
  @(posedge reset_out);
  $display("=== sdram_coherency [%0s] init at %t, %0d rounds, background %0s ===",
           CORNER, $time, ROUNDS, NOBG ? "OFF" : "ON");
  repeat (64) @(posedge clk);

  // Seed both background windows so a background read has a known answer.
  for (i = 0; i < 64; i = i + 1) begin
    bg_chip[i] = 16'hB000 + i;
    do_chip_write(W_CHIP + 2*i, bg_chip[i]);
  end
  for (i = 0; i < 64; i = i + 1) begin
    bg_cpu[i] = 16'hC000 + i;
    do_cpu_write(W_CPU + 2*i, bg_cpu[i]);
  end
  // Read one of each back with no contention at all: if this fails the bench
  // cannot address the memory and nothing below is meaningful.
  do_cpu_read(W_CPU + 2*5, rd);
  if (rd !== bg_cpu[5]) $display("SANITY cpu read-back FAILED: got %04h want %04h", rd, bg_cpu[5]);
  do_chip_read(W_CHIP + 2*7, rd);
  if (rd !== bg_chip[7]) $display("SANITY chip read-back FAILED: got %04h want %04h", rd, bg_chip[7]);
  $display("=== windows seeded at %t ===", $time);

  // Stage E2 Task 2: the port sweep, before any background traffic starts.
  if ($test$plusargs("sweep"))    SWEEP = 1;
  if ($test$plusargs("sweepmut")) begin SWEEP = 1; SWEEPMUT = 1; end
  if (SWEEP) begin
    p_req_sw = 1'b1;
    while (!p_done) @(posedge clk);
    p_done = 1'b0;
    $display("  port sweep%0s: %0d checked, %0d failed   (at %t)",
             SWEEPMUT ? " (MUTANT: byte reads take the wrong half)" : "",
             swp_chk, swp_err, $time);
  end

  seeded = 1'b1;
  run_bg = NOBG ? 1'b0 : 1'b1;

  for (j = 0; j < ROUNDS; j = j + 1) begin
    // ---- C2P: the chipset writes, then the CPU must see it ----
    ta = W_C2P + 2*j;
    do_chip_write(ta, 16'hD000 + j);
    do_cpu_read  (ta, rd);
    c2p_chk = c2p_chk + 1; checks = checks + 1;
    if (rd !== (16'hD000 + j)) begin
      c2p_err = c2p_err + 1;
      fail("C2P cpu-read", {ta, 1'b0}, rd, 16'hD000 + j);
    end

    // ---- C2P with the CPU's LINE BUFFER PRIMED ----
    // The plain C2P round above reads an address the CPU has never touched, so
    // cpu_cache_new's sixteen-byte line buffer never holds it and an unsnooped
    // buffer cannot show.  Prime it first, THEN let the chipset write, then
    // read again: this is the shape a chunky-to-planar demo actually has.
    tb = W_CLB + 2*j;
    do_chip_write(tb, 16'h5000 + j);       // known starting value
    do_cpu_read  (tb, rd);                 // prime: the line is now in the buffer
    do_chip_write(tb, 16'hF000 + j);       // the chipset moves it behind the CPU
    do_cpu_read  (tb, rd);
    clb_chk = clb_chk + 1; checks = checks + 1;
    if (rd !== (16'hF000 + j)) begin
      clb_err = clb_err + 1;
      fail("C2P linebuf ", {tb, 1'b0}, rd, 16'hF000 + j);
      if (NOBG && rd === 16'h5000 + j) expected;
    end

    // ---- C2P with the TWO-WAY CACHE primed ----
    // Same, but the line buffer is displaced by a read of a different line
    // first, so the hit that must be coherent comes out of the tag RAM ways
    // rather than the buffer.  Those ARE snooped -- this is the control that
    // says whether the buffer is the only unsnooped structure.
    tw = W_WAY + 2*j;
    do_chip_write(tw, 16'h6000 + j);
    do_cpu_read  (tw, rd);                 // into the buffer and the ways
    do_cpu_read  (W_CPU + 2*((j+7) % 64), rd);   // displace the buffer
    do_chip_write(tw, 16'h7000 + j);
    do_cpu_read  (tw, rd);
    way_chk = way_chk + 1; checks = checks + 1;
    if (rd !== (16'h7000 + j)) begin
      way_err = way_err + 1;
      fail("C2P way     ", {tw, 1'b0}, rd, 16'h7000 + j);
    end

    // ---- P2C by LONGWORD: both halves must reach the chipset ----
    tl = W_LW + 4*j;
    do_cpu_write_lw(tl, 16'h8000 + j, 16'h9000 + j);
    do_chip_read   (tl,   rd);
    lw_chk = lw_chk + 1; checks = checks + 1;
    if (rd !== (16'h8000 + j)) begin
      lw_fail("P2C lw hi   ", tl, rd, 16'h8000 + j);
    end
    tl2 = tl + 1'b1;
    do_chip_read   (tl2, rd);
    lw_chk = lw_chk + 1; checks = checks + 1;
    if (rd !== (16'h9000 + j)) begin
      lw_fail("P2C lw lo   ", tl2, rd, 16'h9000 + j);
    end

    // ---- CACHE-INHIBITED read, the Kickstart turbo shape ----
    // A cache-inhibited read must bypass the cache AND kill any line resident
    // for that row (ci_inv_pend).  Prime the line cacheable first so there IS
    // something to kill, then let the chipset move memory underneath, then
    // read it cache-inhibited: the answer must come from memory, not the line.
    tk = W_KICK + 2*j;
    do_chip_write(tk, 16'hA000 + j);
    do_cpu_read  (tk, rd);                 // ci_now is asserted for this window
    do_chip_write(tk, 16'hB000 + j);
    do_cpu_read  (tk, rd);
    ci_chk = ci_chk + 1; checks = checks + 1;
    if (rd !== (16'hB000 + j)) begin
      ci_err = ci_err + 1;
      fail("CI kick read", {tk, 1'b0}, rd, 16'hB000 + j);
    end
    // ... and as a TWO-WORD unit, which is how the AP68040 fetches a longword
    // out of Kickstart.  Found on hardware (E2 Task 4b-2, stage_ap040_e2t4b):
    // the cache-inhibited fill path acknowledged only a one-word unit, so a
    // two-word one never completed and the CPU stalled at $F801FA with
    // cpu_req high.  Its own window of pairs, clear of tk.
    // +nocilong skips it, to compare the other categories against runs made
    // before it existed (it adds accesses, which moves their timing).
    if (!$test$plusargs("nocilong")) begin
    tk2 = W_KICK + 22'd64 + 2*j;
    do_chip_write(tk2,        16'hE000 + j);
    do_chip_write(tk2 + 22'd1, 16'hE100 + j);
    do_cpu_read_long(tk2, rd, rd2);
    ci_chk = ci_chk + 1; checks = checks + 1;
    if (rd !== (16'hE000 + j) || rd2 !== (16'hE100 + j)) begin
      ci_err = ci_err + 1;
      fail("CI kick long", {tk2, 1'b0}, {rd, rd2} >> 16, 16'hE000 + j);
    end
    end

    // ---- coherency across a cacheline_clr pulse ----
    // cacheline_clr fires whenever Turbo chip RAM is toggled, which happened
    // in every hardware test that corrupted.  Prime a line, pulse it, and the
    // next read must still return what memory holds.
    tc = W_CLB + 2*j + 1;
    do_chip_write(tc, 16'hC000 + j);
    do_cpu_read  (tc, rd);                 // line now resident
    @(posedge clk); clr_now = 1'b1;
    @(posedge clk); clr_now = 1'b0;
    do_chip_write(tc, 16'hD000 + j);
    do_cpu_read  (tc, rd);
    clr_chk = clr_chk + 1; checks = checks + 1;
    if (rd !== (16'hD000 + j)) begin
      clr_err = clr_err + 1;
      fail("CLR line rd ", {tc, 1'b0}, rd, 16'hD000 + j);
    end

    // ---- P2C: the CPU writes, then the chipset must see it ----
    ta = W_P2C + 2*j;
    do_cpu_write (ta, 16'hE000 + j);
    do_chip_read (ta, rd);
    p2c_chk = p2c_chk + 1; checks = checks + 1;
    if (rd !== (16'hE000 + j)) begin
      // LATE or LOST?  Wait a few SDRAM rounds and look again.  A value that
      // turns up on the retry was merely still in the controller's write
      // buffer when the chipset read it -- the posted-write hazard.  One that
      // never turns up was dropped, which is a different bug entirely.
      repeat (200) @(posedge clk);
      do_chip_read(ta, rd2);
      p2c_err = p2c_err + 1;
      if (rd2 === (16'hE000 + j)) begin
        p2c_late = p2c_late + 1;
        fail("P2C LATE    ", {ta, 1'b0}, rd, 16'hE000 + j);
        expected;
      end else begin
        p2c_lost = p2c_lost + 1;
        fail("P2C LOST    ", {ta, 1'b0}, rd2, 16'hE000 + j);
      end
    end
  end

  if (!$test$plusargs("nofast")) begin
    p_req_ft = 1'b1;
    while (!p_done) @(posedge clk);
    p_done = 1'b0;
  end

  if (`BLIT && !$test$plusargs("noblit")) begin
    p_req_bt = 1'b1;
    while (!p_done) @(posedge clk);
    p_done = 1'b0;
  end

  run_bg = 1'b0;
  repeat (400) @(posedge clk);
  $display("");
  $display("=== RESULT [%0s] background %0s ===", CORNER, NOBG ? "OFF" : "ON");
  $display("  checks                            %0d", checks);
  $display("  C2P (chipset write -> CPU read)   %0d checked, %0d FAILED", c2p_chk, c2p_err);
  $display("  P2C (CPU write -> chipset read)   %0d checked, %0d FAILED  (%0d late, %0d lost)", p2c_chk, p2c_err, p2c_late, p2c_lost);
  $display("  C2P line buffer primed            %0d checked, %0d FAILED", clb_chk, clb_err);
  $display("  C2P two-way cache primed          %0d checked, %0d FAILED", way_chk, way_err);
  $display("  P2C longword write                %0d checked, %0d FAILED", lw_chk, lw_err);
  $display("  cache-inhibited (Kickstart) read   %0d checked, %0d FAILED", ci_chk, ci_err);
  $display("  read across a cacheline_clr pulse  %0d checked, %0d FAILED", clr_chk, clr_err);
  $display("  background CPU reads              %0d checked, %0d FAILED", bg_chk, bg_err);
  $display("  R11 fast RAM, WCOMB=%0d (F1-F6)     %0d checked, %0d FAILED", `WCOMB, f_chk, f_err);
  $display("  R8 blitter -> CPU (B1-B5)          %0d checked, %0d FAILED", b_chk, b_err);
  $display("  snoop port, chipset writes        %0d checked, %0d FAILED", sn_chk, sn_err);
  if (sn_chk == 0) errors = errors + 1;
  $display("  port timeouts                     %0d", timeouts);
  if (errors == 0 && timeouts == 0) $display("=== PASS (%0d expected failures of Turbo chip RAM, %0d writes lost at a CPU reset, F5) ===", known, known5);
  else                              $display("=== FAIL: %0d errors, %0d timeouts ===", errors, timeouts);
  $finish;
end

// ---------------------------------------------------------------- watchdog
initial begin
  #4_000_000_000;                          // 4 ms of simulated time
  $display("=== WATCHDOG: bench did not finish ===");
  $display("  checks %0d errors %0d timeouts %0d", checks, errors, timeouts);
  $finish;
end

endmodule
