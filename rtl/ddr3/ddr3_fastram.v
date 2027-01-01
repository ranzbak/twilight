`timescale 1ns / 1ns
//////////////////////////////////////////////////////////////////////////////
//
// ddr3_fastram.v -- Zorro-III fast RAM on the board's DDR3.
//
// The front end is rtl/sdram/cpu_cache_new.v, instantiated exactly as
// rtl/sdram/sdram_ctrl.v does (same parameters, same CPU handshake, snoop
// tied off, cache never inhibited).  Only the SDRAM backend is replaced: the
// eight-word cache line becomes one 128-bit DDR3 burst.
//
// SYNC = 1 (default, findings/ddr3/step1-clk114.md): the island's clock is
// phase-locked to clk_114 (rtl/ddr3/ddr3_top.v CLK114 = 1) and the port is a
// plain registered, statically timed interface: req_* are this module's
// registers, held until req_accept; resp_valid/resp_rdata are sampled
// directly.  SYNC = 0: the old asynchronous 100 MHz island, reached through
// rtl/ddr3/ddr3_cdc.v.
//
// See findings/ddr3/design.md (architecture items 1 and 2, decisions D4-D6)
// and findings/ddr3/implementation-plan.md section 3.
//
// ---------------------------------------------------------------------------
// CPU PORT
// ---------------------------------------------------------------------------
//
// Identical to sdram_ctrl's:
//   cpu_req        level; every field below is stable while it is high.
//   cpu_wadr[27:1] word address of word A, registered here into cpuAddr_r,
//                  which is what addresses the DDR3.
//   cpu_we/cpu_ir  write / instruction fetch.
//   cpu_bs[3:0]    {A hi, A lo, A+2 hi, A+2 lo}, active high.  bs[1:0] != 0 is
//                  a two-word unit, and the wrapper guarantees such a unit
//                  never crosses a 16-byte line.
//   cpu_wdat/rdat  {word A, word A+2}.
//   cpu_ack        access complete (level), = cache hit/ack, and only ever
//                  high while cpu_req is.
//
//   longword_en    = cpuLongword && cpuAddr_r[3:1] != 3'b111 && write
//                    -- exactly the sdram_ctrl expression.  The [3:1]!=111
//                    guard is what guarantees a 32-bit write never straddles
//                    a cache line, so it is always ONE DDR3 request.
//
//   ddr_ready      init/reset done.  The wrapper must hold the CPU off this
//                  port until it is high; it is NOT a per-access ready
//                  (that is cpuena).
//
// ---------------------------------------------------------------------------
// ADDRESS MAP
// ---------------------------------------------------------------------------
//
// D6, identity: DDR3 byte address = CPU byte address.  cpuAddr is [27:1],
// i.e. a 16-bit word address, so the byte address is {cpuAddr, 1'b0} and the
// line address is {cpuAddr_r[27:4], 4'b0000} zero-extended to 32 bits
// (256 MB, the whole DDR3 chip: the controller maps byte address bits 27:0).
//
// ---------------------------------------------------------------------------
// WORD ORDER AND BYTE LANE MAPPING  (must match cpu_cache_new exactly)
// ---------------------------------------------------------------------------
//
// A line is 8 x 16-bit words.  Word k (k = 0..7) of the line lives at byte
// offset 2*k within the 16-byte line and occupies bits [16*k+15 : 16*k] of
// the 128-bit bus.  The low byte of a word is at the LOWER bit index:
//
//     bit    127..112 111..96  95..80  79..64  63..48  47..32  31..16  15..0
//     word      7        6       5       4       3       2       1       0
//     bytes   15,14    13,12   11,10    9,8     7,6     5,4     3,2     1,0
//              ^ hi,lo of each word: word k = {byte 2k+1, byte 2k}
//
// req_wr[n] enables byte n of the line, i.e. byte address {line, n}.  So
// word k's low byte is req_wr[2*k] and its high byte is req_wr[2*k+1].
// The same mapping is used for reads and writes.
//
// READ BURST ORDER -- evidence from rtl/sdram/cpu_cache_new.v:
//   * CPU_SM_FILL1 (line ~464) writes the FIRST word delivered with
//     sdr_read_ack into cpu_cacheline_lo/hi[cpu_adr[3:1]].  So the first
//     word must be word index cpuAddr_r[3:1] of the line, not word 0.
//   * CPU_SM_FILL2 (line ~509) writes each subsequent word into
//     cpu_cacheline_lo/hi[cpu_sm_adr_next[2:0]] where
//        cpu_sm_adr_next = {cpu_sm_adr[10:3], cpu_sm_adr[2:0] + 2'b01}
//     (line ~63).  The increment is on the low 3 bits only, so it WRAPS
//     inside the 8-word line.
//   * The 8 acks must be back to back: CPU_SM_FILL2 leaves for CPU_SM_IDLE
//     as soon as it sees a cycle without sdr_read_ack (once the CPU has
//     been acked), which would abandon the rest of the line.
//   That is the SDRAM's wrapped burst order, and it is what this module
//   reproduces from the single 128-bit response.
//
// WRITES -- evidence from rtl/sdram/cpu_cache_new.v and sdram_ctrl.v:
//   * CPU_SM_IDLE (line ~319): sdr_adr <= cpu_adr[25:1],
//     sdr_dqm_w <= {2'b11, ~cpu_bs}, sdr_dat_w <= {cpu_dat_w, cpu_dat_w}.
//     For a 16-bit write the upper half of the mask is 2'b11 = both bytes
//     masked off, so only the word at sdr_adr[3:1] is written.
//   * CPU_SM_WRITE_32BIT (line ~346): sdr_dqm_w[3:2] <= ~cpu_bs and
//     sdr_dat_w[31:16] <= cpu_dat_w for the SECOND word of a longword.
//   * sdram_ctrl issues that as two SDRAM column writes: word sdr_adr[3:1]
//     with dqm = sdr_dqm_w[1:0] and data sdr_dat_w[15:0] (ph0), then word
//     sdr_adr[3:1]+1 with dqm = sdr_dqm_w[3:2] and data sdr_dat_w[31:16]
//     (ph2).  sdr_dqm_w is ACTIVE LOW: 0 = write that byte.
//   Here both words go out in ONE 128-bit request; the 16 byte enables are
//   built from the two dqm halves.  A 32-bit write is therefore one request
//   with two adjacent words, never two requests -- and it can never wrap,
//   because longword_en excludes cpuAddr_r[3:1] == 3'b111.
//
// ---------------------------------------------------------------------------
// BACKEND
// ---------------------------------------------------------------------------
//
// Exactly one request in flight.  Writes have priority over reads, which
// preserves program order: cpu_cache_new can have a posted write outstanding
// (sdr_write_req still high) when a read miss raises sdr_read_req, and the
// write is the older access.  sdr_write_ack is a one-cycle pulse issued when
// the payload has been copied into this module, so the write is posted and
// the CPU is not stalled for the DDR3 round trip; the payload is latched, so
// cpu_cache_new is free to change sdr_dat_w/sdr_dqm_w immediately after.
//
//////////////////////////////////////////////////////////////////////////////

module ddr3_fastram #(
  parameter SYNC = 1,              // 1: island clock = clk_114 locked, 0: via ddr3_cdc
  // RTG video memory in the DDR3 window {RTG_WIN, 24'h0} (0 = none;
  // findings/rtg-review/rtg-ddr3.md): cache-inhibited here, because the RTG
  // blitter writes it behind this cache.
  parameter [3:0] RTG_WIN = 4'h0,
  // 1: cpu_cache_new in front.  0: no cache, for a CPU whose caches fill
  // through the line port: single reads and writes go straight to the backend,
  // and reads inside the last line read are answered from the line the
  // controller holds (port_rdata).
  parameter L2 = 1,
  // 1: every CPU store goes through the RTG window's write combining, not only
  // the window's (H02 part A; for L2 = 0).  0: the window's only.
  parameter POST = 0,
  // 1: a line read is up to four requests, one behind the other, and answered
  // block by block (H02 part B; needs SYNC = 1, L2 = 0).  See the line port.
  parameter LINE64 = 0,
  // 1: the dirty blocks of a line that the CPU's cache throws out come in one
  // job, into the combine buffer (H02 part C; needs SYNC = 1, L2 = 0).  See lw_*.
  parameter LINEW = 0
) (
  // ---- system, clk_sys (113.4375 MHz) -------------------------------------
  input  wire           sysclk,
  input  wire           reset_in,        // active low, as in sdram_ctrl
  input  wire           cache_rst,       // active low, as in sdram_ctrl
  input  wire           cacheline_clr,
  input  wire [  4-1:0] cpu_cache_ctrl,
  output wire           ddr_ready,       // init + reset done
  output wire           wr_idle,         // no CPU write waiting to reach the controller
  // A fence that a stream of writes cannot hold up (wr_idle waits for a pause in it): after a clock with wr_took and then
  // one with wr_sent every write acknowledged before is in the controller, if wr_push is up meanwhile (it empties the combine buffer, and no block of a line gets room)
  output wire           wr_took,         // none waits here
  output wire           wr_sent,         // none is on its way to the controller
  input  wire           wr_push,
  // LINEW = 1 (needs L2 = 0, SYNC = 1): the CPU's cache throws a line's dirty blocks of 16 bytes out.
  //   lw_req    level, never with cpu_req or line_req, no store of the CPU on its way here; falls before the fifth clock after the last lw_room
  //   lw_room   pulse: a block may come; two at the most are on their way, or here and not with the controller
  //   lw_v      a long word is on cpu_wadr, cpu_wdat (cpu_bs all ones): four for each lw_room, upwards, one a clock, seven clocks behind it at least
  //   lw_on     a block has room and is not with the controller: every fence above covers that, and a reset of the CPU has to wait for it
  input  wire           lw_req,
  input  wire           lw_v,
  output reg            lw_room = 1'b0,
  output wire           lw_on,
  input  wire           rtg_wr,          // RTG_WIN: another port wrote the window (pulse)

  // ---- CPU port, identical to sdram_ctrl's --------------------------------
  // cpu -- the unit port (Stage E2 Task 3); see rtl/sdram/cpu_cache_new.v
  input  wire           cpu_req,
  input  wire           cpu_we,
  input  wire           cpu_ir,
  input  wire    [27:1] cpu_wadr,
  input  wire [  4-1:0] cpu_bs,
  input  wire [ 32-1:0] cpu_wdat,
  output wire [ 32-1:0] cpu_rdat,
  output wire           cpu_ack,
  output wire           cpu_hit,
  // the LINE PORT (TG68K.vhd ddr_burst): one read of the whole 16-byte line at
  // cpu_wadr[27:4], past cpu_cache_new (whose L2 the CPU's own writes keep
  // current: write-through, and the write buffer goes to the DDR3 first).
  //   line_req   level, cpu_wadr stable while it is high; never with cpu_req
  //   line_ack   level, from the read's response until line_req drops
  //   line_rdat  the line, word k at [16k+15:16k] (the island's held
  //              response: valid until the next read, i.e. this port's or
  //              cpu_cache_new's next one)
  input  wire           line_req,
  output reg            line_ack = 1'b0,
  output wire [128-1:0] line_rdat,
  // LINE64 = 1: line_ack is not used.  The front end's data register (cpu_rdat)
  // shows the long word at cpu_wadr[3:1] of the held response as it was a clock
  // ago, so the requester steps cpu_wadr[3:2] and needs no line_rdat.
  //   line_all   with line_req: all 64 bytes, from the 16 at cpu_wadr on,
  //              upwards and round; 0: these 16 only
  //   line_beat  pulse, once for each 16 bytes: they are held from this clock
  //              on, for four clocks at least.  line_req may fall at the first
  //   line_go    from ddr3_sched (p0_go_o): [0] no other port is waiting for
  //              its turn, [1] the read queue has room for the others
  input  wire           line_all,
  input  wire [  2-1:0] line_go,
  output wire           line_beat,

  // ---- memory island port, clk_mem (100 MHz; = clk_114 locked with SYNC) --
  input  wire           clk_mem,
  input  wire           init_done,       // island calibration complete
  output wire           req_valid,
  output wire [ 16-1:0] req_wr,          // byte enables, 1 = write; 0 = read
  output wire [ 32-1:0] req_addr,        // byte address, 16-byte aligned
  output wire [128-1:0] req_wdata,
  input  wire           req_accept,
  input  wire           resp_valid,
  input  wire [128-1:0] resp_rdata,

  // ---- debug taps for an ILA on the CPU side (clk_sys domain only) --------
  //
  // Every signal below is a register (or a wire out of one) in the sysclk
  // domain, so an ILA clocked by CLK_114 samples them synchronously; nothing
  // here is a hierarchical peek into the 100 MHz island.  dbg_ack_tgl is the
  // SYNCHRONISED copy of the island's ack toggle, see ddr3_cdc.v.
  //
  // They are outputs rather than hierarchical references so that the ILA can
  // be instantiated in minimig_virtual_top.v without a `XSDB`-style
  // cross-module reference; left unconnected (DDR3_FASTRAM_ILA = 0) synthesis
  // prunes the whole set.
  output wire [  2-1:0] dbg_bstate,      // backend FSM state
  output wire           dbg_cdc_ready,   // CDC can take a request
  output wire           dbg_cdc_req,     // request pulse into the CDC
  output wire           dbg_cdc_done,    // response pulse out of the CDC
  output wire           dbg_req_rd,      // registered request: 1 = read
  output wire [ 16-1:0] dbg_req_be,      //   byte enables
  output wire [ 32-1:0] dbg_req_addr,    //   byte address
  output wire [128-1:0] dbg_req_wdata,   //   write payload
  output wire           dbg_req_tgl,     //   request toggle (source side)
  output wire [128-1:0] dbg_resp_rdata,  // captured response payload
  output wire           dbg_ack_tgl,     // ack toggle, synchronised
  output wire           dbg_sdr_read_req,
  output wire           dbg_sdr_read_ack,
  output wire [ 16-1:0] dbg_sdr_dat_r,
  output wire           dbg_sdr_write_req,
  output wire           dbg_sdr_write_ack,
  output wire [ 26-1:1] dbg_sdr_adr,
  output wire [ 32-1:0] dbg_sdr_dat_w,
  output wire [  4-1:0] dbg_sdr_dqm_w
);


//// local signals ////

// MUST equal ddr3_top.v's CAL_LINE: the island's start-up read calibration
// pattern, see the reset branch of the backend below.
localparam [127:0] CAL_LINE = 128'h3C5A_96E1_0FD2_7B84_C3A5_691E_F02D_84B7;

wire          ccachehit;

reg  [28-1:1] cpuAddr_r;      // registered CPU address, see header

// cache backend handshake
wire          cache_req;      // sdr_read_req  from the cache
wire          fr_hit;         // L2 = 0: the current read is inside the held line
reg           readcache_fill; // sdr_read_ack  to   the cache
reg  [16-1:0] sdr_dat_r;      // read data     to   the cache
wire [28-1:1] writebufferAddr;// sdr_adr       from the cache
wire [32-1:0] writebufferWR;  // sdr_dat_w     from the cache
wire [ 4-1:0] writebuffer_dqm;// sdr_dqm_w     from the cache (active low)
wire          writebuffer_req;// sdr_write_req from the cache
reg           writebuffer_ack;// sdr_write_ack to   the cache

// reset / init
reg  [ 8-1:0] reset_cnt;
reg           reset;
(* ASYNC_REG = "TRUE" *) reg [2-1:0] init_sync;

// request port (cdc_* are the request registers in both modes)
wire          port_done;      // response for the request in flight
wire [128-1:0] port_rdata;    // read data, held until the next read response
wire          cdc_ready;
reg           cdc_req;
reg           cdc_rd;
reg  [ 16-1:0] cdc_be;
reg  [ 32-1:0] cdc_addr;
reg  [128-1:0] cdc_wdata;
wire           cdc_done;
wire [128-1:0] cdc_rdata;

// backend FSM
localparam [1:0]
  B_IDLE    = 2'd0,
  B_WRITE   = 2'd1,
  B_READ    = 2'd2,
  B_DELIVER = 2'd3;

reg  [ 2-1:0] bstate;
reg  [ 3-1:0] burst_cnt;
reg  [ 3-1:0] burst_first;
reg           ln_rd;          // the read in flight is the line port's; LINE64: its answers count (no CPU reset since)
reg  [ 2-1:0] more = 2'd0;    // LINE64: requests of this line still to send
reg  [ 6-1:0] more_age = 6'd0; // ... clocks that the next one has waited
wire          req_wait;       // a request is not accepted yet
wire          last_ans;       // no answer but the one that comes now is outstanding
// the line the controller holds ("RTG window reads" below)
reg           rl_v = 1'b0, rl_ok = 1'b0;   // rl_ok: no write since the read was issued
reg  [27:4]   rl_la;



// LINEW: a line's blocks go through the front end's store registers, one long
// word a clock, into the combine buffer, and from there to the controller like
// any combined store.  There are two places, the buffer and the request
// registers, so two blocks may be on their way: `lw_n` counts them, from
// lw_room to the controller's answer.
wire          lw_word;        // a long word of a line is in the front end's store registers
reg  [ 2-1:0] lw_n = 2'd0;
reg  [ 3-1:0] lw_gap = 3'd0;  // clocks until the next lw_room: the blocks are four clocks long, and the buffer needs one to go out
reg           lw_full = 1'b0; // the combine buffer has a whole block
reg           lw_out = 1'b0;  // the write in flight is one
assign lw_on = LINEW != 0 && lw_n != 2'd0;

//// misc signals ////

// Registered CPU address.  The unit port holds its request until the
// acknowledge, so this is one cycle behind cpu_req rising; the backend
// addresses the DDR3 from it, exactly as before.
always @ (posedge sysclk) cpuAddr_r <= #1 cpu_wadr;

assign cpu_ack = ccachehit;



//// reset and init ////
// hold the cache in reset until the island reports calibration complete, then
// run sdram_ctrl's style of settling counter before releasing the CPU.

always @ (posedge sysclk) init_sync <= #1 {init_sync[0], init_done};

always @ (posedge sysclk) begin
  if (!reset_in) begin
    reset_cnt <= #1 8'd0;
    reset     <= #1 1'b0;
  end else if (init_sync[1]) begin
    if (reset_cnt == 8'hff) reset <= #1 1'b1;
    else                    reset_cnt <= #1 reset_cnt + 8'd1;
  end
end

assign ddr_ready = reset;


//// cpu cache ////
// identical parameters and wiring to the instance in rtl/sdram/sdram_ctrl.v,
// with the snoop port tied off and the cache never inhibited.

generate if (L2 != 0) begin : g_l2
  cpu_cache_new #(.AW(28)) cpu_cache (
      // No unposted writes here: the Zorro III DDR3 board is CPU-private, no
      // chipset DMA reads it, so a buffered write can never be read stale.
    .clk              (sysclk),                     // clock
    .rst              (!reset || !cache_rst),       // cache reset
    .wc_rst           (!reset),
    .cache_en         (1'b1),                       // cache enable
    .cpu_cache_ctrl   (cpu_cache_ctrl),             // CPU cache control
    .cache_inhibit    (RTG_WIN != 4'h0 && cpu_wadr[27:24] == RTG_WIN), // the RTG window
    .cacheline_clr    (cacheline_clr),
    .cpu_req          (cpu_req),
    .cpu_we           (cpu_we),
    .cpu_ir           (cpu_ir),
    .cpu_wadr         (cpu_wadr),
    .cpu_bs           (cpu_bs),
    .cpu_wdat         (cpu_wdat),
    .cpu_rdat         (cpu_rdat),
    .cpu_ack          (ccachehit),
    .cpu_hit          (cpu_hit),
    .sdr_dat_r        (sdr_dat_r),                  // memory read data
    .sdr_read_req     (cache_req),                  // memory read request
    .sdr_read_ack     (readcache_fill),             // memory read acknowledge
    .sdr_adr          (writebufferAddr),
    .sdr_dat_w        (writebufferWR),
    .sdr_dqm_w        (writebuffer_dqm),
    .sdr_write_req    (writebuffer_req),
    .sdr_write_ack    (writebuffer_ack),
    .snoop_act        (1'b0),                       // no chipset snooping here
    .snoop_adr        (28'd0),
    .snoop_dat_w      (32'd0),
    .snoop_bs         (4'b0000)
  );
  assign fr_hit = 1'b0;
  assign lw_word = 1'b0;
end else begin : g_front
  // The requester's rules (ap040_ram_seq): the fields stand a clock before
  // cpu_req and until the acknowledge, a level that falls with cpu_req.
  reg           ack = 1'b0;
  reg  [32-1:0] rdat;
  reg           same;             // the current line is the held one
  reg           live = 1'b0;      // the read in flight has not seen a CPU reset
  reg           wreq = 1'b0;
  reg           lw_w = 1'b0;
  reg  [28-1:1] wadr;
  reg  [32-1:0] wdat;
  reg  [ 4-1:0] wdqm;
  wire [ 3-1:0] blk_b = cpu_wadr[3:1] + 3'd1;
  // a write not yet with the backend, or acknowledged in this clock
  wire          wbusy = wreq || writebuffer_ack;
  assign fr_hit    = SYNC && rl_v && same && !wreq;
  assign cache_req = cpu_req && !cpu_we && !ack && !fr_hit;
  always @ (posedge sysclk) begin
    // (0 while a read runs: rl_la changes with port_rdata, this a clock later)
    same <= #1 rl_la == cpu_wadr[27:4] && bstate == B_IDLE;
    rdat <= #1 {port_rdata[{cpu_wadr[3:1], 4'b0000} +: 16], port_rdata[{blk_b, 4'b0000} +: 16]};
    if (writebuffer_ack) wreq <= #1 1'b0;
    lw_w <= #1 LINEW != 0 && lw_v && lw_on;      // (a CPU reset: what comes late is nobody's)
    if (cpu_req && cpu_we && !ack && !wbusy) wreq <= #1 1'b1;
    if ((cpu_req && cpu_we && !ack && !wbusy) || (LINEW != 0 && lw_v)) begin
      wadr <= #1 cpu_wadr;
      wdat <= #1 {cpu_wdat[15:0], cpu_wdat[31:16]};
      wdqm <= #1 ~{cpu_bs[1:0], cpu_bs[3:2]};
    end
    if (bstate == B_IDLE) live <= #1 1'b1;
    if (!cache_rst)       live <= #1 1'b0;
    ack <= #1 cpu_req && (ack || (cpu_we ? !wbusy : fr_hit || (bstate == B_DELIVER && live)));
    if (!reset) begin wreq <= #1 1'b0; ack <= #1 1'b0; end
  end
  assign ccachehit       = ack && cpu_req;
  assign cpu_rdat        = rdat;
  assign cpu_hit         = 1'b0;        // (this port runs ungated: ddr_gate_free)
  assign writebuffer_req = wreq;
  assign writebufferAddr = wadr;
  assign writebufferWR   = wdat;
  assign writebuffer_dqm = wdqm;
  assign lw_word         = lw_w;
end endgenerate


//// byte enables for a write ////
// writebuffer_dqm is active low: {word1_hi, word1_lo, word0_hi, word0_lo}
// where word0 sits at writebufferAddr[3:1] and word1 at [3:1]+1 (which can
// never wrap out of the line, see longword_en in the header).

wire [3-1:0] wr_word0 = writebufferAddr[3:1];
wire [3-1:0] wr_word1 = writebufferAddr[3:1] + 3'd1;

reg [16-1:0] wr_be;
always @ (*) begin
  wr_be = 16'h0000;
  wr_be[{wr_word0, 1'b0}] = !writebuffer_dqm[0];  // word0 low  byte
  wr_be[{wr_word0, 1'b1}] = !writebuffer_dqm[1];  // word0 high byte
  wr_be[{wr_word1, 1'b0}] = !writebuffer_dqm[2];  // word1 low  byte
  wr_be[{wr_word1, 1'b1}] = !writebuffer_dqm[3];  // word1 high byte
end

// the same 16-bit word replicated into both candidate lanes; only the enabled
// bytes matter, so the rest can be anything.
reg [128-1:0] wr_data;
always @ (*) begin
  wr_data = 128'd0;
  wr_data[{wr_word0, 4'b0000} +: 16] = writebufferWR[15:0];
  wr_data[{wr_word1, 4'b0000} +: 16] = writebufferWR[31:16];
end


//// backend state machine ////
// exactly one request in flight; writes take priority over reads (older).

wire [3-1:0] deliver_idx = burst_first + burst_cnt;   // wraps in the line

// LINE64: the second to fourth request of a line.  The scan-out and the
// engines wait behind this port in ddr3_sched, so these do not go in front of
// one of them twice running, and they leave the read queue half empty; but a
// reader without a pause keeps it so for ever, and would shut the CPU out:
// after 32 clocks only the turn counts.
wire          ln_next = LINE64 != 0 && more != 2'd0 && !cdc_req && !req_wait;
assign line_beat = LINE64 != 0 && port_done && ln_rd;

// RTG window write combining (RTG_WIN != 0): the window is cache-inhibited, so
// every CPU store would be a DDR3 burst of its own, and a store stream would
// take the bus from the scan-out.  Stores to one line gather here (posted,
// acked at once) and go out as one masked write when a store to another line
// or outside the window comes, on any read (program order), when wr_push asks,
// or after 15 idle clocks.  wr_idle covers the buffer: whoever waits for it
// needs a pause in the CPU's stores, so only a write of the CPU itself may
// (Honig's start, Natty's registers).  The RTG blitter and Natty's reads,
// beside which the CPU goes on, use wr_took and wr_sent.
// POST = 1: the same for every store.
// shortcut: stores to one line without a pause, a read or wr_push keep it here
// (until the next interrupt); count wc_age from the line's first store if
// someone must see such a line sooner.
reg           wc_v = 1'b0;
reg  [27:4]   wc_la;
reg  [16-1:0] wc_be;
reg  [128-1:0] wc_d;
reg  [ 4-1:0] wc_age;
// sdr_write_req is still up in the clock after an ack (the same store)
wire          wb_new  = writebuffer_req && !writebuffer_ack && !lw_on;
wire          wc_take = (POST != 0 || (RTG_WIN != 4'h0 && writebufferAddr[27:24] == RTG_WIN)) && wb_new &&
                        (!wc_v || wc_la == writebufferAddr[27:4]);
reg  [128-1:0] wc_merged;
integer        wc_i;
always @ (*)
  for (wc_i = 0; wc_i < 16; wc_i = wc_i + 1)
    wc_merged[8*wc_i +: 8] = wr_be[wc_i] ? wr_data[8*wc_i +: 8] : wc_d[8*wc_i +: 8];
always @ (posedge sysclk)
  if (!wc_v || wc_take || lw_word) wc_age <= #1 4'd0;
  else if (wc_age != 4'hF) wc_age <= #1 wc_age + 4'd1;

// Every CPU write acknowledged so far is in the
// controller, none in the combine buffer (cpu_cache_new raises sdr_write_req before it acknowledges, and
// B_WRITE lasts until the controller's ack, the clock after its accept).
assign wr_idle = !writebuffer_req && bstate != B_WRITE && !wc_v && !lw_on;
assign wr_took = !writebuffer_req || writebuffer_ack;
assign wr_sent = bstate != B_WRITE && !wc_v && !lw_on;

// RTG window reads: the last line read is held by the controller (p0_rdata,
// SYNC), so further units of it are delivered from there until a write to
// the window (the CPU's, or rtg_wr: the blitter's) -- an L1 line fill is four
// units, otherwise four DDR3 reads.
wire          rl_hit = L2 != 0 && SYNC && RTG_WIN != 4'h0 && rl_v && rl_la == cpuAddr_r[27:4];

always @ (posedge sysclk) begin
  if (!reset) begin
    bstate         <= #1 B_IDLE;
    cdc_req        <= #1 1'b0;
    wc_v           <= #1 1'b0;
    rl_v           <= #1 1'b0;
    if (SYNC) begin
      // ddr3_top's read calibration writes and reads back exactly what the
      // port shows while this backend is in reset (it is until init_done):
      // one line at address 0 holding CAL_LINE.  Sync set/reset, no LUTs.
      cdc_be       <= #1 16'h0000;
      cdc_addr     <= #1 32'd0;
      cdc_wdata    <= #1 CAL_LINE;
    end
    if (LINE64 != 0) begin
      more         <= #1 2'd0;
      ln_rd        <= #1 1'b0;
    end
    readcache_fill <= #1 1'b0;
    writebuffer_ack<= #1 1'b0;
    burst_cnt      <= #1 3'd0;
    line_ack       <= #1 1'b0;
    if (LINEW != 0) begin lw_n <= #1 2'd0; lw_room <= #1 1'b0; lw_gap <= #1 3'd0; lw_full <= #1 1'b0; end
    lw_out         <= #1 1'b0;
  end else begin
    cdc_req         <= #1 1'b0;
    writebuffer_ack <= #1 1'b0;
    readcache_fill  <= #1 1'b0;

    case (bstate)
      B_IDLE : begin
        if (LINE64 != 0) ln_rd <= #1 1'b0;     // a write's answer is not a beat
        if (wc_take) begin
          // RTG window: into the combine buffer, posted
          wc_v            <= #1 1'b1;
          wc_la           <= #1 writebufferAddr[27:4];
          wc_be           <= #1 (wc_v ? wc_be : 16'h0000) | wr_be;
          wc_d            <= #1 wc_merged;
          writebuffer_ack <= #1 1'b1;
        end else if (cdc_ready && wc_v && (lw_on ? lw_full : wb_new || cache_req || line_req || (LINEW != 0 && lw_req) || wr_push || wc_age == 4'hF)) begin
          // out with the combined line first: any other write, any read, or idle
          cdc_rd          <= #1 1'b0;
          cdc_be          <= #1 wc_be;
          cdc_addr        <= #1 {4'd0, wc_la, 4'b0000};
          cdc_wdata       <= #1 wc_d;
          cdc_req         <= #1 1'b1;
          wc_v            <= #1 1'b0;
          bstate          <= #1 B_WRITE;
          if (LINEW != 0) begin lw_full <= #1 1'b0; lw_out <= #1 lw_on; end
        end else if (cdc_ready && !lw_on) begin
          if (wb_new) begin
            cdc_rd          <= #1 1'b0;
            cdc_be          <= #1 wr_be;
            cdc_addr        <= #1 {4'd0, writebufferAddr[27:4], 4'b0000};
            cdc_wdata       <= #1 wr_data;
            cdc_req         <= #1 1'b1;
            writebuffer_ack <= #1 1'b1;   // one-cycle ack: the write is posted
            bstate          <= #1 B_WRITE;
          end else if (line_req && !line_ack) begin
            // the line port: writes went first (above), so the read sees them
            rl_ok           <= #1 1'b1;
            cdc_rd          <= #1 1'b1;
            cdc_be          <= #1 16'h0000;
            cdc_addr        <= #1 {4'd0, cpu_wadr[27:4], 4'b0000};
            cdc_wdata       <= #1 128'd0;
            cdc_req         <= #1 1'b1;
            ln_rd           <= #1 1'b1;
            if (LINE64 != 0) more <= #1 {2{line_all}};
            bstate          <= #1 B_READ;
          end else if (cache_req && rl_hit) begin
            burst_first     <= #1 cpuAddr_r[3:1];
            burst_cnt       <= #1 3'd0;
            bstate          <= #1 B_DELIVER;
          end else if (cache_req) begin
            rl_ok           <= #1 1'b1;
            cdc_rd          <= #1 1'b1;
            cdc_be          <= #1 16'h0000;
            cdc_addr        <= #1 {4'd0, cpuAddr_r[27:4], 4'b0000};
            cdc_wdata       <= #1 128'd0;
            cdc_req         <= #1 1'b1;
            burst_first     <= #1 cpuAddr_r[3:1];
            burst_cnt       <= #1 3'd0;
            ln_rd           <= #1 1'b0;
            bstate          <= #1 B_READ;
          end
        end
      end

      B_WRITE : begin
        if (port_done) begin bstate <= #1 B_IDLE; lw_out <= #1 1'b0; end
      end

      B_READ : begin
        if (port_done) begin
          rl_v      <= #1 rl_ok && (L2 == 0 || (RTG_WIN != 4'h0 && cdc_addr[27:24] == RTG_WIN));
          rl_la     <= #1 cdc_addr[27:4];
          burst_cnt <= #1 3'd0;
          if (LINE64 == 0 || (more == 2'd0 && !cdc_req && last_ans))
            bstate  <= #1 ln_rd ? B_IDLE : B_DELIVER;  // port_rdata is valid from next cycle
          if (LINE64 == 0 && ln_rd) line_ack <= #1 1'b1;
        end
        if (ln_next && line_go[0] && (line_go[1] || more_age[5])) begin
          cdc_addr[5:4] <= #1 cdc_addr[5:4] + 2'd1;
          cdc_req       <= #1 1'b1;
          more          <= #1 more - 2'd1;
        end
      end

      B_DELIVER : begin
        // 8 back-to-back words, wrapped inside the line, starting at
        // burst_first = cpuAddr_r[3:1].  See the header.
        sdr_dat_r      <= #1 port_rdata[{deliver_idx, 4'b0000} +: 16];
        readcache_fill <= #1 1'b1;
        burst_cnt      <= #1 burst_cnt + 3'd1;
        // (L2 = 0: one clock, the front end takes its words out of port_rdata)
        if (L2 == 0 || burst_cnt == 3'd7) bstate <= #1 B_IDLE;
      end

      default : bstate <= #1 B_IDLE;
    endcase
    if (!line_req) line_ack <= #1 1'b0;
    if (LINE64 != 0) begin
      more_age <= #1 !ln_next ? 6'd0 : more_age[5] ? more_age : more_age + 6'd1;
      if (!cache_rst) ln_rd <= #1 1'b0;       // the CPU that asked is gone
    end
    if (LINEW != 0) begin
      lw_room <= #1 1'b0;
      if (lw_gap != 3'd0) lw_gap <= #1 lw_gap - 3'd1;
      // (writebuffer_req: a store that waits, behind the line before too: a long word would overwrite it)
      // (wr_push: no more blocks while a fence waits, or a long push keeps wr_sent down to its end.  The ones that have room come whatever the fence does,
      // so it ends; the first clock without wr_push gives room again)
      if (lw_req && !wr_push && lw_gap == 3'd0 && !writebuffer_req && (lw_n == 2'd1 || (lw_n == 2'd0 && bstate == B_IDLE && cdc_ready && !wc_v))) begin
        lw_room <= #1 1'b1;
        lw_gap  <= #1 3'd4;
      end
      lw_n <= #1 lw_n + {1'b0, lw_room} - {1'b0, bstate == B_WRITE && port_done && lw_out};
      if (lw_word) begin
        wc_v    <= #1 1'b1;
        wc_la   <= #1 writebufferAddr[27:4];
        wc_be   <= #1 (wc_v ? wc_be : 16'h0000) | wr_be;
        wc_d    <= #1 wc_merged;
        lw_full <= #1 writebufferAddr[3:2] == 2'd3;
      end
      // the CPU that promised the rest is gone; a whole block goes out like any store
      if (!cache_rst) begin
        lw_n <= #1 2'd0; lw_room <= #1 1'b0; lw_gap <= #1 3'd0; lw_full <= #1 1'b0; lw_out <= #1 1'b0;
        if (lw_on && !lw_full) wc_v <= #1 1'b0;
      end
    end
    if (writebuffer_req || rtg_wr || !cache_rst || lw_on) begin   // over B_READ's set; the CPU's reset: a line's late block is nobody's
      rl_v  <= #1 1'b0;
      rl_ok <= #1 1'b0;
    end
  end
end


assign line_rdat = port_rdata;

initial if (LINEW != 0 && (SYNC == 0 || L2 != 0)) begin $display("ERROR: ddr3_fastram: LINEW needs SYNC = 1 and L2 = 0"); $finish; end
initial if (LINE64 != 0 && (SYNC == 0 || L2 != 0)) begin $display("ERROR: ddr3_fastram: LINE64 needs SYNC = 1 and L2 = 0"); $finish; end


//// debug taps ////
// Pure observation: no logic depends on these, so the module behaves
// identically whether or not they are connected.

assign dbg_bstate        = bstate;
assign dbg_cdc_ready     = cdc_ready;
assign dbg_cdc_req       = cdc_req;
assign dbg_cdc_done      = cdc_done;
assign dbg_req_rd        = cdc_rd;
assign dbg_req_be        = cdc_be;
assign dbg_req_addr      = cdc_addr;
assign dbg_req_wdata     = cdc_wdata;
assign dbg_resp_rdata    = port_rdata;
assign dbg_sdr_read_req  = cache_req;
assign dbg_sdr_read_ack  = readcache_fill;
assign dbg_sdr_dat_r     = sdr_dat_r;
assign dbg_sdr_write_req = writebuffer_req;
assign dbg_sdr_write_ack = writebuffer_ack;
assign dbg_sdr_adr       = writebufferAddr[25:1]; // the ILA probe is 25 bits
assign dbg_sdr_dat_w     = writebufferWR;
assign dbg_sdr_dqm_w     = writebuffer_dqm;


//// the island port ////

generate
if (SYNC) begin : g_sync
  // Same-frequency, phase-locked clocks: every path below is a timed
  // single-cycle path (fpga/openaars/aars_v5.0/xc7a100t/ddr3.xdc).  Exactly
  // one request in flight; ddr3_top never asserts resp_valid in the cycle of
  // req_accept.  resp_rdata needs no copy: it is ddr3_dfi_seq's rd_data_q,
  // which only changes when the NEXT read's data arrives, and the next request
  // is not issued until B_DELIVER has finished (the BIST, the only other
  // master, cannot run while this port is live: it needs DDR3_BIST_VIO and is
  // used with the fast RAM idle).  sim/ddr3/mem_stub.v holds it the same way.
  //
  // req_hold / inflight are deliberately outside the backend's reset, as the
  // toggles of ddr3_cdc are: a reset in the middle of a request does not drop
  // req_valid before req_accept (the controller would then issue a command
  // nobody owns), and B_IDLE starts nothing new until the old response has
  // drained.  A reset there costs one discarded response, nothing else.
  // Only the reset that the island gets too (reset_in) clears them: the answer
  // is lost then, and a waiting inflight would never end.
  reg req_hold = 1'b0;
  // LINE64: with several requests under way, `fly` counts the answers to come.
  reg inflight = 1'b0;
  reg [2:0] fly = 3'd0;
  always @ (posedge sysclk) begin
    if (cdc_req || req_hold) req_hold <= #1 !req_accept;
    if (cdc_req)             inflight <= #1 1'b1;
    else if (resp_valid && last_ans) inflight <= #1 1'b0;
    if (LINE64 != 0)         fly <= #1 fly + {2'd0, cdc_req} - {2'd0, resp_valid};
    if (!reset_in) begin req_hold <= #1 1'b0; inflight <= #1 1'b0; fly <= #1 3'd0; end
  end
  assign req_wait    = req_hold;
  assign last_ans    = LINE64 == 0 || fly == 3'd1;
  assign req_valid   = cdc_req || req_hold;
  assign req_wr      = cdc_be;        // 16'h0000 for a read
  assign req_addr    = cdc_addr;
  assign req_wdata   = cdc_wdata;
  assign cdc_ready   = !inflight && !cdc_req;
  assign port_done   = resp_valid;
  assign port_rdata  = resp_rdata;
  assign cdc_done    = resp_valid;
  assign cdc_rdata   = resp_rdata;
  assign dbg_req_tgl = req_valid;     // no toggles any more: the live valid
  assign dbg_ack_tgl = resp_valid;    // and the response pulse instead
end else begin : g_cdc
  assign req_wait   = 1'b0;
  assign last_ans   = 1'b1;
  assign port_done  = cdc_done;
  assign port_rdata = cdc_rdata;

  ddr3_cdc cdc (
    .src_clk    (sysclk),
    .src_rst    (!reset),
    .src_ready  (cdc_ready),
    .src_req    (cdc_req),
    .src_rd     (cdc_rd),
    .src_wr_be  (cdc_be),
    .src_addr   (cdc_addr),
    .src_wdata  (cdc_wdata),
    .src_done   (cdc_done),
    .src_rdata  (cdc_rdata),
    .dst_clk    (clk_mem),
    .dst_rst    (1'b0),        // power-on only; the island holds the core in
                               // reset until init_done, which gates us anyway
    .req_valid  (req_valid),
    .req_wr     (req_wr),
    .req_addr   (req_addr),
    .req_wdata  (req_wdata),
    .req_accept (req_accept),
    .resp_valid (resp_valid),
    .resp_rdata (resp_rdata),
    .dbg_req_tgl(dbg_req_tgl),
    .dbg_ack_tgl(dbg_ack_tgl),
    .dbg_busy   ()
  );
end
endgenerate

endmodule
