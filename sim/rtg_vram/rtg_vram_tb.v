// RTG video memory bench (findings/rtg-review/report.md R3, R4)
//
// The real rtl/sdram/sdram_ctrl.v (with cpu_cache_new and the SDRAM model)
// serving two masters at once:
//
//   the scan-out   rtl/rtg/VideoStream.vhd (as VideoStream_sim.v, which run.sh
//                  checks against the ghdl netlist of the VHDL), reading
//                  the framebuffer in slot 2 with its 512-word FIFO, one word
//                  every CPW clk_114 of the active line
//   a CPU          the unit port, always one longword write pending (or, with
//                  +rd, one read): sequential through the same framebuffer
//
// The framebuffer is in the SDRAM Zorro III board ($40000000 = SDRAM
// $1000000, banks 2 and 3).  STRIPE (a define, run.sh) is the bank stripe
// bit of R4: 0 is the mapping of before (TG68K.vhd ramaddr, every board-1
// address with A23 ^ (A22 | A21) as its bank bit), N swaps address bit N with
// that bank bit for board 1.  The CPU's address and the scan-out's go through
// the bench's copies of TG68K.vhd's ramaddr and minimig_virtual_top.v's
// rtg_addr_mangled; both copies are below, side by side, and must stay the
// RTL's.
//
// What it reports, against findings/rtg-review/stripe_model.py:
//   * the CPU's share of the 7.09 MHz rounds and its write (or read) rate,
//     over whole frames and over the active lines alone
//   * underruns: a pixel read while the FIFO holds no fetched word
//   * data: every pixel the scan-out delivers is the value the bench put at
//     that address (preloaded, or the CPU's later write of its other value);
//     every longword the CPU wrote is in the SDRAM where the scan-out
//     reads it.  A mapping that differs between the two masters fails here.
//
// PASS needs no underrun, no data error, no timeout; run.sh also fails on
// any timing ERROR of the SDRAM model (two slots in one bank show up there
// first: that is how the stale RTG bank check in sdram_ctrl was found).
//
// Plusargs: +htot= +act= +cpw= +vact= +vtot= (clk_114 per line, active clk_114
// per line, clk_114 per word, lines; default 1280x720 16-bit at 56.72 MHz,
// 1504x754) +frames=  +rd (CPU reads)  +nocpu  +fbofs= (byte offset in the
// board, default 0)
//
// R11 (write combining, WCOMB define, default 1; findings/rtg-review/
// r11-write-combining.md):
//   +z2      the CPU writes Zorro II RAM (SDRAM bank 1) instead of the
//            framebuffer, while the scan-out runs: fast RAM next to RTG
//   +noscan  no scan-out (fast RAM with RTG off)
//   +lat     one isolated longword at a time; each must be in the SDRAM within
//            LAT_BOUND clocks (the combining timeout); reports the worst
//   +notmo   (with -DMUT_NOTMO) see run.sh: the mutation leg
//
// R8 (the blitter, BLIT define, default 1; findings/rtg-review/r8-blitter.md):
// the real rtl/rtg/rtg_blit.v + rtg_blit_sdram.v on sdram_ctrl's bl_* port,
// programmed through its register port as akiko does.  Its targets are
// outside the scanned frame buffer (the scan-out's pixel check stays), in
// the same two banks.  With +nocpu:
//   +bfill   fills: a 2560-byte-wide rectangle (throughput), then unaligned
//            ones in 8, 16 and 32 bits
//   +bcopy   copies: a 2560-byte-wide rectangle (throughput), then unaligned
//            and overlapping ones (scroll up, down, left, right), invert
//   +ccopy   the CPU baseline for copy: per 16-byte line four longword reads
//            (the first misses) and four longword writes, through the frame
//            buffer's mapping
// Every byte of each rectangle, and 16 bytes either side of every row, is
// checked against a model of the copy (memmove semantics) after it is done.
// In write mode every longword the CPU wrote must read back EXACTLY (not just
// "old or new") once the CPU has been idle for LAT_BOUND clocks.

`timescale 1ps / 1ps
`define SOC_SIM

module rtg_vram_tb;

`ifndef STRIPE
`define STRIPE 0
`endif
localparam integer STRIPE = `STRIPE;
`ifndef WCOMB
`define WCOMB 1
`endif
`ifndef BLIT
`define BLIT 1
`endif
// +lat: an isolated write reaches the SDRAM within this many clocks of its
// acknowledge: with WCOMB, 32 clocks of combining timeout plus the wait for a
// slot in its bank (the scan-out holds a bank for 16 rounds of a 256-byte
// stripe).  Measured 2026-12-19 at 720p16: WCOMB=0 307, WCOMB=1 340.  (In a
// stream, a line can also wait behind the line before it in the drain buffer:
// up to two bank waits.  The probe waits for each write, so it sees one.)
localparam integer LAT_BOUND = 400;

// FAST corner board delays, as sim/sdram_coherency
localparam integer DLY_CLK_PIN = 6999;
localparam integer T_CO        = 200;
localparam integer T_IN        = 493;

reg clk = 1'b0;
always begin #4407 clk = 1'b1; #4408 clk = 1'b0; end
reg pin_clk = 1'b0;
always @(clk) pin_clk <= #DLY_CLK_PIN clk;
reg [3:0] c16 = 4'd0;
always @(posedge clk) c16 <= c16 + 4'd1;
wire clk7_en = (c16 < 4'd4);

// ---------------------------------------------------------------- the two address mappings
// TG68K.vhd ramaddr for board 1 (sel_z3ram): {01, x23..x0} with bit 23
// A23 ^ (A22 | A21), and with STRIPE that bank bit swapped with bit STRIPE.
function [25:0] cpu_map(input [23:0] x);   // x: byte offset in board 1
  reg b23;
  begin
    b23 = x[23] ^ (x[22] | x[21]);
    cpu_map = {2'b01, b23, x[22:0]};
    if (STRIPE != 0) begin
      cpu_map[23]     = x[STRIPE];
      cpu_map[STRIPE] = b23;
    end
  end
endfunction
// TG68K.vhd ramaddr for Zorro II RAM ($200000-$9FFFFF): bank 1,
// bit 23 = A23 ^ (A22 | A21) = 1; x is the byte offset from $200000
function [25:0] z2_map(input [23:0] x);
  reg [23:0] a;
  begin
    a = 24'h200000 + x;
    z2_map = {2'b00, a[23] ^ (a[22] | a[21]), a[22:0]};
  end
endfunction
reg z2_mode;
function [25:0] cpu_tgt(input [23:0] x);
  cpu_tgt = z2_mode ? z2_map(x) : cpu_map(x);
endfunction
// minimig_virtual_top.v rtg_addr_mangled, from VideoStream's address
function [25:0] rtg_map(input [25:0] a);
  reg b23;
  begin
    b23 = a[23] ^ (a[22] | a[21]);
    rtg_map = {a[25:24], b23, a[22:0]};
    if (STRIPE != 0 && a[25:24] == 2'b01) begin
      rtg_map[23]     = a[STRIPE];
      rtg_map[STRIPE] = b23;
    end
  end
endfunction

// the value at a board-1 word (byte offset x): two per word, the preload's
// (v=0) and the CPU's (v=1)
function [15:0] pat(input [23:0] x, input v);
  pat = (x[16:1] * 16'h9E37) ^ {x[23:17], x[23:17], 2'b01} ^ (v ? 16'hFFFF : 16'h0000);
endfunction

// ---------------------------------------------------------------- DUT
reg          reset_in = 1'b0;
wire [12:0]  sdaddr;
wire [3:0]   sd_cs;
wire [1:0]   ba, dqm;
wire         sd_we, sd_ras, sd_cas;
wire [15:0]  sdata_fpga;
wire         reset_out;

reg  [25:1]  cpu_wadr = 25'd0;
reg          cpu_req = 1'b0, cpu_we = 1'b0;
reg  [3:0]   cpu_bs = 4'b0000;
reg  [31:0]  cpu_wdat = 32'd0;
wire [31:0]  cpu_rdat;
wire         cpu_ack;

wire [25:0]  vs_a;
wire         vs_req;
wire [15:0]  rtgRd, vs_q;
wire         rtgfill;
reg          vs_rst_n = 1'b0;
reg          rdreq = 1'b0;
reg  [25:0]  fb_base;
reg          noscan = 1'b0;

// the blitter (R8)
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
rtg_blit_sdram #(.STRIPE(STRIPE)) blt_sd (
  .rd_ofs(blt_rd_ofs), .wr_ofs(blt_wr_ofs), .wr_be(blt_wr_be),
  .rd_adr(bl_rd_adr), .wr_adr(bl_wr_adr), .wr_dqm(bl_wr_dqm)
);

sdram_ctrl #(.WCOMB(`WCOMB), .BLIT(`BLIT)) sdc (
  .sysclk(clk), .clk7_en(clk7_en), .reset_in(reset_in), .cache_rst(reset_in),
  .cache_inhibit(1'b0), .cacheline_clr(1'b0), .cpu_cache_ctrl(4'b0011), .reset_out(reset_out),
  .snoop_stb_out(), .snoop_addr_out(),
  .sdaddr(sdaddr), .sd_cs(sd_cs), .ba(ba), .sd_we(sd_we), .sd_ras(sd_ras), .sd_cas(sd_cas),
  .dqm(dqm), .sdata(sdata_fpga),
  .hostWR(32'd0), .hostAddr(22'd0), .hostce(1'b0), .hostwe(1'b0), .hostbytesel(4'b0000),
  .hostRD(), .hostena(),
  .chipAddr(23'd0), .chipL(1'b1), .chipU(1'b1), .chipL2(1'b1), .chipU2(1'b1),
  .chipRW(1'b1), .chip_dma(1'b1), .chipWR(16'd0), .chipWR2(16'd0), .chipRD(), .chip48(),
  .rtgAddr(rtg_map(vs_a)), .rtgce(vs_req && !noscan), .rtgfill(rtgfill), .rtgRd(rtgRd),
  .audAddr(23'd0), .audce(1'b0), .audfill(), .audRd(),
  .cpu_req(cpu_req), .cpu_we(cpu_we), .cpu_ir(1'b0), .cpu_wadr(cpu_wadr),
  .cpu_bs(cpu_bs), .cpu_wdat(cpu_wdat), .cpu_rdat(cpu_rdat),
  .enaWRreg(), .ena7RDreg(), .ena7WRreg(), .cpu_ack(cpu_ack), .cpu_hit(),
  .bl_rd_req(bl_rd_req), .bl_rd_adr(bl_rd_adr), .bl_rd_ack(bl_rd_ack), .bl_rd_valid(bl_rd_valid),
  .bl_rd_dat(bl_rd_dat), .bl_wr_req(bl_wr_req), .bl_wr_adr(bl_wr_adr), .bl_wr_dat(bl_wr_dat),
  .bl_wr_dqm(bl_wr_dqm), .bl_wr_ack(bl_wr_ack), .bl_fence(bl_fence), .bl_fence_ok(bl_fence_ok),
  .bl_wr_idle(bl_wr_idle)
);

// minimig_virtual_top.v: enable = rtg_ena, reset_n = !vblank_out & rtg_ena,
// baseaddr = the Akiko base (16-byte aligned), fill = rtg_fill
VideoStream_sim vs (
  .clk(clk), .reset_n(vs_rst_n), .enable(1'b1), .baseaddr(fb_base),
  .a(vs_a), .req(vs_req), .d(rtgRd), .fill(rtgfill), .rdreq(rdreq), .q(vs_q)
);

wire [12:0] pin_addr;  assign #T_CO pin_addr = sdaddr;
wire [1:0]  pin_ba;    assign #T_CO pin_ba   = ba;
wire        pin_cs;    assign #T_CO pin_cs   = sd_cs[0];
wire        pin_ras;   assign #T_CO pin_ras  = sd_ras;
wire        pin_cas;   assign #T_CO pin_cas  = sd_cas;
wire        pin_we;    assign #T_CO pin_we   = sd_we;
wire [1:0]  pin_dqm;   assign #T_CO pin_dqm  = dqm;
wire        oe = !sdc.sdata_oe_n[0];
reg         oe_d = 1'b0;      always @(oe)            oe_d     <= #T_CO oe;
reg  [15:0] dq_out_d;         always @(sdc.sdata_out) dq_out_d <= #T_CO sdc.sdata_out;
wire [15:0] dq_pin = oe_d ? dq_out_d : 16'bz;
reg  [15:0] dq_in_d = 16'bz;  always @(dq_pin)        dq_in_d  <= #T_IN dq_pin;
assign sdata_fpga = oe ? 16'bz : dq_in_d;
sdr16mx16 sdram (
  .Dq(dq_pin), .Addr(pin_addr), .Ba(pin_ba), .Clk(pin_clk), .Cke(1'b1),
  .Cs_n(pin_cs), .Ras_n(pin_ras), .Cas_n(pin_cas), .We_n(pin_we),
  .LDQM(pin_dqm[0]), .UDQM(pin_dqm[1])
);
initial force sdram.Debug = 1'b0;
// writebuffer_hold has no reset value: the FPGA powers it up at 0, here only
// a first slot write clears its X (sim/sdram_coherency does chip writes first)
initial sdc.writebuffer_hold = 1'b0;

// backdoor to the model: SDRAM word address p (bits 24:1): bank p[24:23],
// {row, column} p[22:1]
task bd_write(input [25:0] p, input [15:0] v);
  case (p[24:23])
    2'd0: sdram.Bank0[p[22:1]] = v;
    2'd1: sdram.Bank1[p[22:1]] = v;
    2'd2: sdram.Bank2[p[22:1]] = v;
    2'd3: sdram.Bank3[p[22:1]] = v;
  endcase
endtask
function [15:0] bd_read(input [25:0] p);
  case (p[24:23])
    2'd0: bd_read = sdram.Bank0[p[22:1]];
    2'd1: bd_read = sdram.Bank1[p[22:1]];
    2'd2: bd_read = sdram.Bank2[p[22:1]];
    2'd3: bd_read = sdram.Bank3[p[22:1]];
  endcase
endfunction

// ---------------------------------------------------------------- raster
integer htot, act, cpw, vact, vtot, frames, fbofs, fbbytes;
reg     rd_mode, cpu_on;
integer x = 0, y = 0, wc = 0, frame = 0;
reg     measuring = 1'b0, active = 1'b0, done = 1'b0;
// counters
integer n_cyc = 0, n_cyc_act = 0, n_cpu = 0, n_cpu_act = 0, n_rtg = 0, n_rtg_act = 0;
integer n_under = 0, n_bad = 0, n_bad_cpu = 0, minlvl = 512, fills = 0, reads = 0;
integer pix = 0;   // words the scan-out has delivered this frame

// The raster.  Line 0..vact-1 active (one word every cpw clocks for the first
// act clocks), then blank; the FIFO is held in reset from line vact to the
// line before the last, so it has one line to fill before line 0 (the
// driver's rtg_vbend gives it more).
always @(posedge clk) if (reset_out && !done) begin
  rdreq <= 1'b0;
  if (y < vact && x < act && !noscan) begin
    wc <= wc + 1;
    if (wc == cpw - 1) begin wc <= 0; rdreq <= 1'b1; end
  end else wc <= 0;
  vs_rst_n <= !(y >= vact && y < vtot - 1);
  if (x == htot - 1) begin
    x <= 0;
    if (y == vtot - 1) begin
      y <= 0;
      if (measuring) frame = frame + 1;
      measuring <= 1'b1;               // frame 0 warms up, then measure
      if (measuring && frame == frames) done <= 1'b1;
    end else y <= y + 1;
  end else x <= x + 1;
  active <= (y < vact);
end

// the FIFO's fill level (words fetched minus words read since its reset),
// and every delivered word against the two values its address may hold
reg rdreq_d = 1'b0;
always @(posedge clk) begin
  rdreq_d <= rdreq;
  if (!vs_rst_n) begin fills = 0; reads = 0; pix = 0; end
  else begin
    // (a word filled at this edge is not yet readable at it)
    if (rdreq) begin
      if (reads >= fills && measuring) n_under = n_under + 1;
      reads = reads + 1;
      if (measuring && fills - reads < minlvl) minlvl = fills - reads;
    end
    if (rtgfill) fills = fills + 1;
  end
  if (rdreq_d && measuring) begin : chk
    reg [23:0] o;
    o = fbofs + 2 * pix;
    if (vs_q !== pat(o, 1'b0) && vs_q !== pat(o, 1'b1)) begin
      n_bad = n_bad + 1;
      if (n_bad <= 10) $display("FAIL pixel: line %0d word %0d (board +%06h) = %04h, expect %04h or %04h",
                                y, pix, o, vs_q, pat(o, 1'b0), pat(o, 1'b1));
    end
  end
  if (rdreq_d) pix = pix + 1;
end

// slot accounting: one sample per round, at the RAS of each slot
always @(posedge clk) if (measuring && !done) begin
  if (sdc.sdram_state == 4'd2) begin   // slot 1 was allocated at ph1
    n_cyc = n_cyc + 1; if (active) n_cyc_act = n_cyc_act + 1;
    if (sdc.slot1_type == 3'd3 || sdc.slot1_type == 3'd2) begin n_cpu = n_cpu + 1; if (active) n_cpu_act = n_cpu_act + 1; end
  end
  if (sdc.sdram_state == 4'd10) begin  // slot 2 at ph9
    if (sdc.slot2_type == 3'd3 || sdc.slot2_type == 3'd2) begin n_cpu = n_cpu + 1; if (active) n_cpu_act = n_cpu_act + 1; end
    if (sdc.slot2_type == 3'd5) begin n_rtg = n_rtg + 1; if (active) n_rtg_act = n_rtg_act + 1; end
  end
end

// ---------------------------------------------------------------- the CPU
// One unit at a time, request low for one clock between units (the wrapper's
// contract).  Writes: longword fill through the whole framebuffer, the
// second value of each word; reads: one per 16-byte line (each a fill).
integer cpu_ofs, n_units_m = 0, n_units_act = 0;
task cpu_unit(input we_, input [23:0] o);
  integer c;
  reg [25:0] p;
  begin
    p = cpu_tgt(o);
    @(posedge clk); cpu_wadr = p[25:1]; cpu_we = we_; cpu_bs = 4'b1111;
                    cpu_wdat = {pat(o, 1'b1), pat(o + 2, 1'b1)};
    @(posedge clk); cpu_req = 1'b1;
    c = 0;
    @(posedge clk);
    while (cpu_ack !== 1'b1 && c < 4000) begin @(posedge clk); c = c + 1; end
    if (c >= 4000) begin
      n_bad_cpu = n_bad_cpu + 1;
      $display("FAIL CPU timeout at board +%06h (sdram %07h, wb_req %b, cache_req %b, rtgce %b, y %0d, sm %0d, wena %b)",
               o, p, sdc.writebuffer_req, sdc.cache_req, vs_req, y, sdc.cpu_cache.cpu_sm_state, sdc.cpu_cache.write_ena);
    end else if (!we_ && cpu_rdat !== {pat(o, 1'b0), pat(o + 2, 1'b0)}
                      && cpu_rdat !== {pat(o, 1'b1), pat(o + 2, 1'b1)}) begin
      n_bad_cpu = n_bad_cpu + 1;
      if (n_bad_cpu <= 10) $display("FAIL CPU read board +%06h = %08h", o, cpu_rdat);
    end
    cpu_req = 1'b0; cpu_we = 1'b0;
    if (measuring && !done) begin n_units_m = n_units_m + 1; if (active) n_units_act = n_units_act + 1; end
  end
endtask

// ---------------------------------------------------------------- the blitter
// board-1 byte, through the CPU's mapping (the blitter's adapter maps the same)
function [7:0] bd_rb(input [23:0] o);
  reg [15:0] w;
  begin
    w = bd_read(cpu_map({o[23:1], 1'b0}));
    bd_rb = o[0] ? w[7:0] : w[15:8];
  end
endfunction
task bd_wb(input [23:0] o, input [7:0] v);
  reg [15:0] w;
  begin
    w = bd_read(cpu_map({o[23:1], 1'b0}));
    if (o[0]) w[7:0] = v; else w[15:8] = v;
    bd_write(cpu_map({o[23:1], 1'b0}), w);
  end
endtask
task bl_reg(input [3:0] a, input [15:0] v);
  begin
    @(posedge clk); bl_a = a; bl_d = v; bl_we = 1'b1;
    repeat (3) @(posedge clk); bl_we = 1'b0;
    repeat (2) @(posedge clk);
  end
endtask
integer n_blit_err = 0, n_blits = 0;
real    bl_mb_fill = 0.0, bl_mb_copy = 0.0, bl_mb_ccopy = 0.0;
// the expected bytes: the model is built before the blit from the SDRAM
reg [7:0] exp_mem [0:24'h1FFFFF];   // the targets are in +100000..+1FFFFF
// One blit, checked.  op: 0 fill, 1 copy, 5 copy inverted.  dst/src: the
// first row (top-down); the model decides bottom-up like the driver.
// Returns the MB/s of the blit (bytes of the rectangle / its time).
task blit(input integer op, input [23:0] dst, input [23:0] src, input integer w, input integer h,
          input integer dstr, input integer sstr, input [31:0] pat, output real mbs);
  integer r, c, t0, t1, e0;
  reg [23:0] d0, s0;
  reg up;
  begin
    // the model: every destination byte from the source as it was (memmove)
    for (r = 0; r < h; r = r + 1)
      for (c = -16; c < w + 16; c = c + 1)
        exp_mem[(dst + r * dstr + c) & 24'h1FFFFF] = bd_rb(dst + r * dstr + c);
    for (r = 0; r < h; r = r + 1)
      for (c = 0; c < w; c = c + 1)
        if (op == 0) exp_mem[(dst + r * dstr + c) & 24'h1FFFFF] = pat >> (8 * (3 - ((dst + r * dstr + c) & 3)));
        else exp_mem[(dst + r * dstr + c) & 24'h1FFFFF] = bd_rb(src + r * sstr + c) ^ (op == 5 ? 8'hFF : 8'h00);
    up = op != 0 && dst > src;
    d0 = up ? dst + (h - 1) * dstr : dst;
    s0 = up ? src + (h - 1) * sstr : src;
    bl_reg(4'h0, d0[23:16]); bl_reg(4'h1, d0[15:0]);
    bl_reg(4'h2, s0[23:16]); bl_reg(4'h3, s0[15:0]);
    bl_reg(4'h4, dstr);      bl_reg(4'h5, sstr);
    bl_reg(4'h6, w);         bl_reg(4'h7, h);
    bl_reg(4'h8, pat[31:16]); bl_reg(4'h9, pat[15:0]);
    t0 = $time / 8815;
    bl_reg(4'hA, op | (up ? 2 : 0));
    while (bl_busy !== 1'b0 || t0 + 8 > $time / 8815) @(posedge clk);
    t1 = $time / 8815;
    mbs = (1.0 * w * h) / ((t1 - t0) * 8.815e-3);
    e0 = n_blit_err;
    for (r = 0; r < h; r = r + 1)
      for (c = -16; c < w + 16; c = c + 1)
        if (bd_rb(dst + r * dstr + c) !== exp_mem[(dst + r * dstr + c) & 24'h1FFFFF]) begin
          n_blit_err = n_blit_err + 1;
          if (n_blit_err <= 10)
            $display("FAIL blit %0d row %0d byte %0d (board +%06h) = %02h, expect %02h",
                     n_blits, r, c, dst + r * dstr + c, bd_rb(dst + r * dstr + c), exp_mem[(dst + r * dstr + c) & 24'h1FFFFF]);
        end
    $display("RTG_VRAM blit %0d: %0s dst +%06h src +%06h %0d x %0d bytes, strides %0d/%0d: %0.2f MB/s, %0d wrong",
             n_blits, op == 0 ? "fill" : op == 5 ? "invert" : "copy", dst, src, w, h, dstr, sstr, mbs, n_blit_err - e0);
    n_blits = n_blits + 1;
  end
endtask
// a region with a known pattern (any byte value), for copies
task bl_preload(input [23:0] o, input integer n);
  integer k;
  for (k = 0; k < n; k = k + 2) bd_write(cpu_map(o + k), (o + k) * 16'h3B1D ^ 16'h5A00);
endtask
// CPU copy baseline: per line, four longword reads then four longword writes
task cpu_copy(input [23:0] dst, input [23:0] src, input integer n, output real mbs);
  integer k, j, t0;
  reg [31:0] v [0:3];
  reg [25:0] p;
  begin
    t0 = $time / 8815;
    for (k = 0; k < n; k = k + 16) begin
      for (j = 0; j < 4; j = j + 1) begin
        p = cpu_map(src + k + 4 * j);
        // #1: driven like a registered master (zero-delay races the port check)
        @(posedge clk); #1 cpu_wadr = p[25:1]; cpu_we = 1'b0; cpu_bs = 4'b1111;
        @(posedge clk); #1 cpu_req = 1'b1;
        @(posedge clk); while (cpu_ack !== 1'b1) @(posedge clk);
        v[j] = cpu_rdat; cpu_req = 1'b0;
      end
      for (j = 0; j < 4; j = j + 1) begin
        p = cpu_map(dst + k + 4 * j);
        @(posedge clk); #1 cpu_wadr = p[25:1]; cpu_we = 1'b1; cpu_bs = 4'b1111; cpu_wdat = v[j];
        @(posedge clk); #1 cpu_req = 1'b1;
        @(posedge clk); while (cpu_ack !== 1'b1) @(posedge clk);
        cpu_req = 1'b0; cpu_we = 1'b0;
      end
    end
    mbs = n / (($time / 8815 - t0) * 8.815e-3);
    repeat (LAT_BOUND) @(posedge clk);
    for (k = 0; k < n; k = k + 1)
      if (bd_rb(dst + k) !== bd_rb(src + k)) begin
        n_blit_err = n_blit_err + 1;
        if (n_blit_err <= 10) $display("FAIL cpu copy byte %0d", k);
      end
    $display("RTG_VRAM CPU copy %0d bytes: %0.2f MB/s", n, mbs);
  end
endtask
integer bmode;   // 0 none, 1 fill, 2 copy, 3 CPU copy
real    mbs;
task blit_legs;
  begin
    if (bmode == 1) begin
      blit(0, 24'h100000, 0, 2560, 48, 2560, 0, 32'h1234ABCD, bl_mb_fill);   // throughput: 48 rows of 1280 16-bit pixels
      blit(0, 24'h140003, 0, 77, 5, 2560, 0, 32'h5A5A5A5A, mbs);             // 8 bit, odd start and end
      blit(0, 24'h150006, 0, 202, 7, 1000, 0, 32'hF00FF00F, mbs);            // 16 bit, unaligned edges, stride 1000
      blit(0, 24'h160004, 0, 40, 9, 5120, 0, 32'h11223344, mbs);             // 32 bit
      blit(0, 24'h170000, 0, 16, 3, 16, 0, 32'h99999999, mbs);               // one line a row, rows adjacent
      blit(0, 24'h17100F, 0, 1, 1, 16, 0, 32'h77777777, mbs);                // one byte
    end else if (bmode == 2) begin
      bl_preload(24'h100000, 2560 * 50);
      blit(1, 24'h180000, 24'h100000, 2560, 48, 2560, 2560, 0, bl_mb_copy);  // throughput, aligned
      blit(1, 24'h1C0007, 24'h100003, 1203, 9, 2560, 2560, 0, mbs);          // unaligned both sides, shift 4
      blit(1, 24'h1C8002, 24'h10100B, 333, 6, 1000, 1800, 0, mbs);           // odd shift, other strides
      blit(1, 24'h100000, 24'h100000 + 2560, 2560, 20, 2560, 2560, 0, mbs);   // scroll up one row
      blit(1, 24'h100000 + 3 * 2560 + 2, 24'h100000 + 2, 500, 20, 2560, 2560, 0, mbs);   // scroll down three rows
      blit(1, 24'h108005, 24'h108000, 1500, 4, 2560, 2560, 0, mbs);          // right by 5, same rows
      blit(1, 24'h109000, 24'h109009, 1500, 4, 2560, 2560, 0, mbs);          // left by 9, same rows
      blit(1, 24'h1D0000, 24'h100000, 4080, 2, 4096, 4096, 0, mbs);          // the widest copy
      blit(5, 24'h10A001, 24'h10A001, 300, 5, 2560, 2560, 0, mbs);           // invert in place
    end else if (bmode == 3) begin
      bl_preload(24'h100000, 2560 * 48);
      cpu_copy(24'h180000, 24'h100000, 2560 * 48, bl_mb_ccopy);
    end
  end
endtask

integer i, err_bd, err_ex = 0, cpu_start, lat_mode, lat, lat_max = 0, n_lat = 0, err_lat = 0;
reg [25:0] lp;
real    rounds, rounds_act, us;
initial begin
  if (!$value$plusargs("htot=%d", htot))   htot = 1504 * 2;
  if (!$value$plusargs("act=%d", act))     act = 1280 * 2;
  if (!$value$plusargs("cpw=%d", cpw))     cpw = 2;
  if (!$value$plusargs("vact=%d", vact))   vact = 720;
  if (!$value$plusargs("vtot=%d", vtot))   vtot = 754;
  if (!$value$plusargs("frames=%d", frames)) frames = 1;
  if (!$value$plusargs("fbofs=%h", fbofs)) fbofs = 0;
  rd_mode = $test$plusargs("rd");
  cpu_on  = !$test$plusargs("nocpu");
  z2_mode = $test$plusargs("z2");
  noscan  = $test$plusargs("noscan");
  lat_mode = $test$plusargs("lat");
  bmode = $test$plusargs("bfill") ? 1 : $test$plusargs("bcopy") ? 2 : $test$plusargs("ccopy") ? 3 : 0;
  if (bmode != 0) begin cpu_on = 1'b0; frames = 1 << 30; end   // the blits end the run
  fbbytes = vact * (act / cpw) * 2;
  fb_base = {2'b01, 24'd0} + fbofs;
  $display("RTG_VRAM WCOMB=%0d target=%0s scan-out=%0s%0s", `WCOMB, z2_mode ? "Zorro II RAM (bank 1)" : "framebuffer",
           noscan ? "off" : "on", lat_mode ? ", latency probe" : "");
  $display("RTG_VRAM STRIPE=%0d htot=%0d act=%0d cpw=%0d vact=%0d vtot=%0d frames=%0d fb +%06h (%0d bytes) cpu=%0s",
           STRIPE, htot, act, cpw, vact, vtot, frames, fbofs, fbbytes, !cpu_on ? "off" : rd_mode ? "read" : "write");
  // the framebuffer's first value, through the CPU's mapping
  for (i = 0; i < fbbytes + 64; i = i + 2) bd_write(cpu_map(fbofs + i), pat(fbofs + i, 1'b0));
  repeat (20) @(posedge clk);
  reset_in = 1'b1;
  @(posedge reset_out);
  if (bmode != 0) begin
    wait (measuring);
    blit_legs;
    @(posedge clk) done <= 1'b1;
  end
  cpu_ofs = fbbytes / 2;               // start mid-screen, away from the scan-out
  cpu_start = cpu_ofs;
  while (!done) begin
    if (cpu_on && lat_mode) begin
      // one longword on its own line, then nothing until it is in the SDRAM
      // (the location goes back to its first value first: after a wrap it may
      // already hold the CPU's, and the probe would see it at once)
      bd_write(cpu_tgt(fbofs + (cpu_ofs & ~32'h3)), pat(fbofs + (cpu_ofs & ~32'h3), 1'b0));
      cpu_unit(1'b1, fbofs + (cpu_ofs & ~32'h3));
      lp = cpu_tgt(fbofs + (cpu_ofs & ~32'h3));
      lat = 0;
      while (bd_read(lp) !== pat(fbofs + (cpu_ofs & ~32'h3), 1'b1) && lat < 4 * LAT_BOUND) begin
        @(posedge clk); lat = lat + 1;
      end
      n_lat = n_lat + 1;
      if (lat > lat_max) lat_max = lat;
      if (lat > LAT_BOUND) begin
        err_lat = err_lat + 1;
        if (err_lat <= 10) $display("FAIL latency: board +%06h reached the SDRAM after %0d clocks (bound %0d) at %0t ps, line %0d",
                                    fbofs + (cpu_ofs & ~32'h3), lat, LAT_BOUND, $time, y);
      end
      cpu_ofs = cpu_ofs + 16 * (1 + ({$random} % 7));   // another line, another column
      if (cpu_ofs >= fbbytes - 16) cpu_ofs = 0;
    end else if (cpu_on) begin
      cpu_unit(!rd_mode, fbofs + (cpu_ofs & ~32'h3));
      cpu_ofs = cpu_ofs + (rd_mode ? 16 : 4);
      if (cpu_ofs >= fbbytes) cpu_ofs = 0;
    end else @(posedge clk);
  end
  // the CPU is idle: whatever it wrote must be in the SDRAM within the bound
  repeat (LAT_BOUND) @(posedge clk);
  if (cpu_on && !rd_mode && !lat_mode)
    for (i = cpu_start; i != cpu_ofs; i = (i + 2 >= fbbytes) ? 0 : i + 2)
      if (bd_read(cpu_tgt(fbofs + i)) !== pat(fbofs + i, 1'b1)) begin
        err_ex = err_ex + 1;
        if (err_ex <= 10) $display("FAIL written board +%06h = %04h, the CPU wrote %04h",
                                   fbofs + i, bd_read(cpu_tgt(fbofs + i)), pat(fbofs + i, 1'b1));
      end
  // every longword the CPU wrote reads back where the scan-out fetches it
  err_bd = 0;
  if (cpu_on && !rd_mode && !z2_mode)
    for (i = 0; i < fbbytes; i = i + 2)
      if (bd_read(rtg_map(fb_base + i)) !== pat(fbofs + i, 1'b0) &&
          bd_read(rtg_map(fb_base + i)) !== pat(fbofs + i, 1'b1)) begin
        err_bd = err_bd + 1;
        if (err_bd <= 10) $display("FAIL readback board +%06h = %04h", fbofs + i, bd_read(rtg_map(fb_base + i)));
      end
  rounds = n_cyc; rounds_act = n_cyc_act; us = n_cyc / 7.09;
  $display("RTG_VRAM scan-out: %0.1f%% of rounds (active lines %0.1f%%), FIFO min %0d words, underruns %0d",
           100.0 * n_rtg / rounds, 100.0 * n_rtg_act / rounds_act, minlvl, n_under);
  $display("RTG_VRAM CPU %0s: %0.1f%% of rounds (active lines %0.1f%%) -> %0.2f MB/s (active lines %0.2f MB/s); %0d slot grants, %0d units acknowledged",
           rd_mode ? "16-byte line reads" : "longword writes",
           100.0 * n_cpu / rounds, 100.0 * n_cpu_act / rounds_act,
           n_units_m * (rd_mode ? 16.0 : 4.0) / us, n_units_act * (rd_mode ? 16.0 : 4.0) / (n_cyc_act / 7.09),
           n_cpu, n_units_m);
  if (lat_mode)
    $display("RTG_VRAM latency: %0d isolated longwords, worst %0d clocks to the SDRAM (bound %0d), %0d over",
             n_lat, lat_max, LAT_BOUND, err_lat);
  $display("RTG_VRAM data: %0d pixel errors, %0d CPU errors, %0d readback errors, %0d written words wrong",
           n_bad, n_bad_cpu, err_bd, err_ex);
  if (bmode != 0)
    $display("RTG_VRAM blitter: %0d blits, %0d bytes wrong; fill %0.2f MB/s, copy %0.2f MB/s, CPU copy %0.2f MB/s",
             n_blits, n_blit_err, bl_mb_fill, bl_mb_copy, bl_mb_ccopy);
  if (n_under == 0 && n_bad == 0 && n_bad_cpu == 0 && err_bd == 0 && err_ex == 0 && err_lat == 0 && n_cyc > 0
      && n_blit_err == 0)
    $display("RTG_VRAM TB: PASS");
  else
    $display("RTG_VRAM TB: FAIL");
  $finish;
end

endmodule
