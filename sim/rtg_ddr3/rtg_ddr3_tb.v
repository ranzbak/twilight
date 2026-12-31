// RTG video memory on the DDR3 (findings/rtg-review/rtg-ddr3.md)
//
// The real rtl/ddr3/ddr3_sched.v behind a DFI-level memory model (below),
// with its three clients as in the openaars image with RTG_DDR3 = 1:
//   p0  the CPU: rtl/ddr3/ddr3_fastram.v (cpu_cache_new, RTG window
//       cache-inhibited), driven through its unit port as ap040_ram_seq does
//   p1  the scan-out: rtg_linegen + rtg_fetch_ddr3 + rtg_fifo, a pixel strobe
//       per raster (one word every cpw clocks, +bpp32 two)
//   p2  the blitter: rtg_blit + rtg_blit_ddr3
// Everything is in the 16 MB window at DDR3 $F000000; the bench addresses
// are byte offsets in it.  The scanned frame buffer (offset 0) is static and
// every word the scan-out delivers must be its pattern; the CPU and the
// blitter work at +800000 and up, in the same banks.
//
// The DFI model takes ACT / RD / WR from the scheduler's DFI flops, keeps the
// data of every written line (unwritten lines read as their pattern), and
// returns read data DLAT clocks after dfi_rddata_en (row-hit latency like the
// island bench: run.sh prints it).  Timing rules are the scheduler's own; the
// Micron model in sim/ddr3_island checks those.
//
// Legs (all in one run, scan-out on unless +noscan): CPU longword writes and
// reads (MB/s), blitter fills and copies (MB/s, every byte checked against a
// memmove model), coherency:
//   C1  the CPU reads a line, the blitter fills it, the CPU reads it again:
//       must see the fill (ddr3_fastram's L2 must not serve the old line)
//   C2  the CPU writes a line, then at once a copy from it starts while the
//       controller cannot take the CPU's write for 64 clocks (as with a full
//       write queue): the copy must carry the CPU's data (the fence)
//   C3  the CPU writes a longword, then at once reads it back: must see it
//       (the combine buffer goes out before the read)
// +lineport: every CPU read is a read of its whole line through ddr3_fastram's
// line port (TG68K.vhd ddr_burst: how the faster core fills a line), not a
// longword unit through cpu_cache_new.
// then +stress: fills and CPU writes at once to the end of the frame.
// Underruns (a word read from an empty FIFO) and the FIFO's lowest level are
// counted over the measured frame.
//
// -DEAGA: the scan-out is rtl/eaga's eaga_regs + eaga_pixel; the same legs,
// the colour of every pixel checked.
//
// Plusargs: +htot= +act= +cpw= +vact= +vtot= (clocks per line, active
// clocks, clocks per word or pixel, lines; default 1280x720 at 56.72 MHz,
// 1504x754) +bpp32 +noscan +nostress +stride= (bytes, default act/cpw*2,
// x2 with bpp32)
`timescale 1ps / 1ps

module rtg_ddr3_tb;

localparam integer T = 8815;
`ifndef DLAT
`define DLAT 4
`endif
`ifndef RTGWIN
`define RTGWIN 4'hF
`endif

reg clk = 1'b0;
always begin #4407 clk = 1'b1; #4408 clk = 1'b0; end
reg rst = 1'b1;

// ---------------------------------------------------------------- pattern
function [15:0] pat(input [23:0] o);   // the word at window byte offset o (even)
  pat = (o[16:1] * 16'h9E37) ^ {o[23:17], o[23:17], 2'b01};
endfunction

// ---------------------------------------------------------------- the controller
wire         p0_valid, p0_accept, p0_ack, p1_valid, p1_accept, p1_ack, p2_valid, p2_accept, p2_ack, p2_ack_rd;
wire [15:0]  p0_wr, p2_wr;
wire [31:0]  p0_addr, p1_addr, p2_addr;
wire [127:0] p0_wdata, p0_rdata, p2_wdata, rdata;
wire [14:0]  dfi_a;
wire [2:0]   dfi_ba;
wire         dfi_cas_n, dfi_cke, dfi_cs_n, dfi_odt, dfi_ras_n, dfi_rst_n, dfi_we_n;
wire [31:0]  dfi_wd;
wire         dfi_wd_en, dfi_rd_en;
wire [3:0]   dfi_wm;
reg  [31:0]  dfi_rd = 32'd0;
reg          dfi_rd_valid = 1'b0;
wire         init_done;
reg          p0_hold = 1'b0;     // C2: the controller does not take p0
wire         fr_valid, fr_accept;

ddr3_sched sch (
  .clk_i(clk), .rst_i(rst), .init_done_o(init_done),
  .p0_valid_i(fr_valid && !p0_hold), .p0_wr_i(p0_wr), .p0_addr_i(p0_addr), .p0_wdata_i(p0_wdata),
  .p0_accept_o(p0_accept), .p0_ack_o(p0_ack), .p0_rdata_o(p0_rdata),
  .p1_valid_i(p1_valid), .p1_addr_i(p1_addr), .p1_accept_o(p1_accept), .p1_ack_o(p1_ack),
  .p2_valid_i(p2_valid), .p2_wr_i(p2_wr), .p2_addr_i(p2_addr), .p2_wdata_i(p2_wdata),
  .p2_accept_o(p2_accept), .p2_ack_o(p2_ack), .p2_ack_rd_o(p2_ack_rd), .rdata_o(rdata),
  .dfi_address_o(dfi_a), .dfi_bank_o(dfi_ba), .dfi_cas_n_o(dfi_cas_n), .dfi_cke_o(dfi_cke),
  .dfi_cs_n_o(dfi_cs_n), .dfi_odt_o(dfi_odt), .dfi_ras_n_o(dfi_ras_n), .dfi_reset_n_o(dfi_rst_n),
  .dfi_we_n_o(dfi_we_n), .dfi_wrdata_o(dfi_wd), .dfi_wrdata_en_o(dfi_wd_en),
  .dfi_wrdata_mask_o(dfi_wm), .dfi_rddata_en_o(dfi_rd_en), .dfi_rddata_i(dfi_rd),
  .dfi_rddata_valid_i(dfi_rd_valid), .dfi_rddata_dnv_i(2'b00)
);
assign fr_accept = p0_accept && !p0_hold;
// scheduler parameter sweeps (run.sh XDEFS="-DSCHED_WB_MAX=16 ...")
`ifdef SCHED_WQ_HI  defparam sch.WQ_HI  = `SCHED_WQ_HI;  `endif
`ifdef SCHED_WQ_LO  defparam sch.WQ_LO  = `SCHED_WQ_LO;  `endif
`ifdef SCHED_WB_MAX defparam sch.WB_MAX = `SCHED_WB_MAX; `endif
`ifdef SCHED_RD_AGE defparam sch.RD_AGE = `SCHED_RD_AGE; `endif

// ---------------------------------------------------------------- DFI memory model
// line index = DDR3 address bits 23:4 = {row[9:0], bank, column[9:3]}
// (BOARDS: bits 27:4, the whole 256 MB, in a sparse store of the lines written)
function [127:0] dflt(input [19:0] l);
  integer k;
  for (k = 0; k < 8; k = k + 1) dflt[16 * k +: 16] = pat({l, 4'b0} + 2 * k);
endfunction
`ifdef BOARDS
localparam LIW = 24;
reg [23:0]  sk [0:4095];
reg [127:0] sv [0:4095];
integer     sn = 0;
function [127:0] mrd(input [23:0] l);
  integer q;
  begin
    mrd = dflt(l[19:0]);
    for (q = 0; q < sn; q = q + 1) if (sk[q] == l) mrd = sv[q];
  end
endfunction
task mwr(input [23:0] l, input [127:0] v);
  integer q, f;
  begin
    f = sn;
    for (q = 0; q < sn; q = q + 1) if (sk[q] == l) f = q;
    sk[f] = l; sv[f] = v;
    if (f == sn) sn = sn + 1;
  end
endtask
`elsif HONIG
// the whole 256 MB for sim/honig/mem: block F as below, 2 x 64 KB of each
// other 16 MB block (its ends), with the line's address kept: a write to a
// line that shares a place with another one is an address nobody asked for
localparam LIW = 24;
localparam MSZ = (1 << 20) + (1 << 17);
reg [127:0] mem [0:MSZ - 1];
reg [23:0]  mln [0:MSZ - 1];
reg         wrt [0:MSZ - 1];
integer     li, n_fold = 0;
reg         wild = 1'b0;                // Honig writes anywhere: ../honig/unit/mg_mem.vh
initial for (li = 0; li < MSZ; li = li + 1) wrt[li] = 1'b0;
function [20:0] mix(input [23:0] l);
  mix = &l[23:20] ? {1'b0, l[19:0]} : {4'b1000, l[23:19], l[11:0]};
endfunction
function [127:0] mrd(input [23:0] l);
  mrd = wrt[mix(l)] && mln[mix(l)] == l ? mem[mix(l)] : dflt(l[19:0]) ^ {32{~l[23:20]}};
endfunction
task mwr(input [23:0] l, input [127:0] v);
  begin
    if (wrt[mix(l)] && mln[mix(l)] != l && !wild) begin
      n_fold = n_fold + 1; $display("FAIL write to DDR3 %h0, where %h0 is", l, mln[mix(l)]);
    end
    mem[mix(l)] = v; wrt[mix(l)] = 1'b1; mln[mix(l)] = l;
  end
endtask
`else
localparam LIW = 20;
reg [127:0] mem [0:(1 << 20) - 1];
reg         wrt [0:(1 << 20) - 1];
integer     li;
initial for (li = 0; li < (1 << 20); li = li + 1) wrt[li] = 1'b0;
function [127:0] mrd(input [19:0] l);
  mrd = wrt[l] ? mem[l] : dflt(l);
endfunction
task mwr(input [19:0] l, input [127:0] v);
  begin mem[l] = v; wrt[l] = 1'b1; end
endtask
`endif
reg  [13:0]  mrow [0:7];
reg  [LIW-1:0] wq [0:63];
reg  [127:0] rq [0:63];
integer      wq_w = 0, wq_r = 0, rq_w = 0, rq_r = 0, wbeat = 0, rbeat = 0;
reg  [`DLAT:0] rd_en_d = 0;
wire [3:0]   dcmd = {dfi_cs_n, dfi_ras_n, dfi_cas_n, dfi_we_n};
wire [23:0]  dli_full = {mrow[dfi_ba], dfi_ba, dfi_a[9:3]};
wire [LIW-1:0] dli = dli_full[LIW-1:0];
always @(posedge clk) if (!rst) begin : model
  reg [127:0] v;
  integer b;
  if (dcmd == 4'b0011) mrow[dfi_ba] <= dfi_a[13:0];
  if (dcmd == 4'b0101) begin rq[rq_w % 64] = mrd(dli); rq_w = rq_w + 1; end   // the line as at the RD
  if (dcmd == 4'b0100) begin wq[wq_w % 64] = dli; wq_w = wq_w + 1; end
  if (dfi_wd_en) begin
    v = mrd(wq[wq_r % 64]);
    for (b = 0; b < 4; b = b + 1) if (!dfi_wm[b]) v[32 * wbeat + 8 * b +: 8] = dfi_wd[8 * b +: 8];
    mwr(wq[wq_r % 64], v);
    wbeat = (wbeat + 1) % 4; if (wbeat == 0) wq_r = wq_r + 1;
  end
  rd_en_d <= {rd_en_d[`DLAT-1:0], dfi_rd_en};
  dfi_rd_valid <= rd_en_d[`DLAT-1];
  if (rd_en_d[`DLAT-1]) begin
    dfi_rd <= rq[rq_r % 64][32 * rbeat +: 32];
    rbeat = (rbeat + 1) % 4; if (rbeat == 0) rq_r = rq_r + 1;
  end
end
// window bytes (the bench's view: byte o is the Amiga byte at offset o)
function [7:0] bd_rb(input [23:0] o);
  reg [127:0] l;
  begin
    l = mrd({4'hF, o[23:4]});   // BOARDS, HONIG: the RTG block
    bd_rb = l[16 * o[3:1] + (o[0] ? 0 : 8) +: 8];
  end
endfunction
task bd_wb(input [23:0] o, input [7:0] v);
  reg [127:0] l;
  begin
    l = mrd({4'hF, o[23:4]});   // BOARDS, HONIG: the RTG block
    l[16 * o[3:1] + (o[0] ? 0 : 8) +: 8] = v;
    mwr({4'hF, o[23:4]}, l);
  end
endtask

// ---------------------------------------------------------------- p0: the CPU
reg  [27:1] cpu_wadr = 27'd0;
reg         cpu_req = 1'b0, cpu_we = 1'b0;
reg  [3:0]  cpu_bs = 4'b0000;
reg  [31:0] cpu_wdat = 32'd0;
wire [31:0] cpu_rdat;
wire        cpu_ack, ddr_ready, cpu_wr_idle;
reg         sys_rst_n = 1'b0;
reg         lineport = 1'b0, ln_req = 1'b0;
wire        ln_ack;
wire [127:0] ln_rdat;
ddr3_fastram #(.SYNC(1), .RTG_WIN(`RTGWIN)) fr (
  .sysclk(clk), .reset_in(sys_rst_n), .cache_rst(sys_rst_n), .cacheline_clr(1'b0),
  .cpu_cache_ctrl(4'b0001), .ddr_ready(ddr_ready), .wr_idle(cpu_wr_idle), .rtg_wr(p2_valid && p2_accept && p2_wr != 16'd0),
  .cpu_req(cpu_req), .cpu_we(cpu_we), .cpu_ir(1'b0), .cpu_wadr(cpu_wadr), .cpu_bs(cpu_bs),
  .cpu_wdat(cpu_wdat), .cpu_rdat(cpu_rdat), .cpu_ack(cpu_ack), .cpu_hit(), .line_req(ln_req), .line_ack(ln_ack), .line_rdat(ln_rdat),
  .clk_mem(clk), .init_done(init_done),
  .req_valid(fr_valid), .req_wr(p0_wr), .req_addr(p0_addr), .req_wdata(p0_wdata),
  .req_accept(fr_accept), .resp_valid(p0_ack), .resp_rdata(p0_rdata),
  .dbg_bstate(), .dbg_cdc_ready(), .dbg_cdc_req(), .dbg_cdc_done(), .dbg_req_rd(), .dbg_req_be(),
  .dbg_req_addr(), .dbg_req_wdata(), .dbg_req_tgl(), .dbg_resp_rdata(), .dbg_ack_tgl(),
  .dbg_sdr_read_req(), .dbg_sdr_read_ack(), .dbg_sdr_dat_r(), .dbg_sdr_write_req(),
  .dbg_sdr_write_ack(), .dbg_sdr_adr(), .dbg_sdr_dat_w(), .dbg_sdr_dqm_w()
);
// one longword unit; the window is DDR3 {F, offset}.  #1: like a registered master
integer n_bad_cpu = 0;
task cpu_unit(input we_, input [27:0] o, input [31:0] wv, output [31:0] rv);
  integer c;
  begin
    @(posedge clk); #1 cpu_wadr = o[27:1]; cpu_we = we_; cpu_bs = 4'b1111; cpu_wdat = wv;
    @(posedge clk); #1 cpu_req = 1'b1;
    c = 0;
    @(posedge clk);
    while (cpu_ack !== 1'b1 && c < 4000) begin @(posedge clk); c = c + 1; end
    if (c >= 4000) begin n_bad_cpu = n_bad_cpu + 1; $display("FAIL CPU timeout at DDR3 %07h", o); end
    rv = cpu_rdat;
    #1 cpu_req = 1'b0; cpu_we = 1'b0;
  end
endtask
task cpu_wr(input [23:0] o, input [31:0] v); reg [31:0] d; cpu_unit(1'b1, {4'hF, o}, v, d); endtask
task cpu_rd(input [23:0] o, output [31:0] v);
  integer c;
  begin
    if (lineport) begin
      // the line port: address and request on one edge (ap040_ram_seq RS_IDLE)
      @(posedge clk); #1 cpu_wadr = {4'hF, o[23:1]}; ln_req = 1'b1;
      c = 0;
      @(posedge clk);
      while (ln_ack !== 1'b1 && c < 4000) begin @(posedge clk); c = c + 1; end
      if (c >= 4000) begin n_bad_cpu = n_bad_cpu + 1; $display("FAIL CPU line timeout at %06h", o); end
      v = {ln_rdat[32 * o[3:2] +: 16], ln_rdat[32 * o[3:2] + 16 +: 16]};
      #1 ln_req = 1'b0;
    end
    else cpu_unit(1'b0, {4'hF, o}, 32'd0, v);
  end
endtask

// ---------------------------------------------------------------- p1: the scan-out
reg          lg_rst_n = 1'b0, lg_we = 1'b0, pre = 1'b0, line_end = 1'b0, rdreq = 1'b0, vs_rst_n = 1'b0;
reg  [7:1]   lg_a = 7'd0;
reg  [15:0]  lg_d = 16'd0;
wire [25:1]  ln_addr;
wire [11:0]  ln_words;
wire         ln_next, f_we, fmt32;
wire [15:0]  f_wd, vs_q;
wire [10:0]  f_level;
wire [23:0]  rgb32;
wire         vid_low;
reg          noscan = 1'b0;
`ifdef EAGA
// EAGA's pixel path instead (rtl/eaga): a strobe a pixel, and the colour is
// looked at, not the word.  f_level: what its FIFO holds, in 16-bit words too.
wire         e_we, e_black;
wire [23:0]  e_rgb;
wire [23:1]  e_start, e_sbase;
wire [15:1]  e_stride;
wire [11:0]  e_split;
integer      efmt = 0;               // +efmt=: the format as a program sets it (4: 24 bit), not by the driver's registers
reg          dense;                  // +dense: say that it is a pixel a clock
wire [6:0]   e_lines = epix.fetch.wline - epix.unpack.rptr[8:2];
assign f_level = {1'b0, e_lines, 3'b000};
eaga_regs ereg (.clk(clk), .reset_n(lg_rst_n), .we(lg_we), .a(lg_a), .d(lg_d), .start(e_start), .sbase(e_sbase),
                .stride(e_stride), .words(ln_words), .split(e_split), .fmt32(fmt32));
eaga_pixel epix (.clk(clk), .reset_n(vs_rst_n && !noscan), .z3_base(32'd0), .z3_ena(4'd0), .card_ena(1'b1),
                .base({8'h40, e_start, 1'b0}), .fmt(efmt != 0 ? efmt[2:0] : fmt32 ? 3'd5 : 3'd2), .dense(dense),
                .width(ln_words), .unit(efmt == 4 ? 2'd2 : 2'd1), .step_own(1'b1), .step({e_stride, 1'b0}), .split(e_split), .sbase({e_sbase, 1'b0}), .twice(1'b0),
                .vreq(p1_valid), .vaddr(p1_addr), .vaccept(p1_accept), .vvalid(p1_ack), .vdata(rdata), .low(vid_low),
                .aux_req(1'b0), .aux_addr(24'd0), .aux_accept(), .aux_valid(),
                .adv(rdreq), .line_end(line_end), .rgb(e_rgb), .black(e_black));
`else
rtg_linegen lg (.clk(clk), .reg_rst_n(lg_rst_n), .reset_n(vs_rst_n), .we(lg_we), .a(lg_a), .d(lg_d),
                .fmt32(fmt32), .ln_addr(ln_addr), .ln_words(ln_words), .ln_next(ln_next));
rtg_fetch_ddr3 #(.BASE(4'hF)) fetch (.clk(clk), .reset_n(vs_rst_n), .enable(!noscan),
                .ln_addr(ln_addr), .ln_words(ln_words), .ln_next(ln_next),
                .vreq(p1_valid), .vaddr(p1_addr), .vaccept(p1_accept), .vvalid(p1_ack), .vdata(rdata),
                .we(f_we), .wd(f_wd), .level(f_level), .low(vid_low));
rtg_fifo fifo (.clk(clk), .reset_n(vs_rst_n), .we(f_we), .wd(f_wd), .level(f_level), .words(ln_words),
               .line_end(line_end), .rdreq(rdreq), .pre(pre), .fmt32(fmt32), .q(vs_q), .rgb32(rgb32));
`endif
task lg_write(input [7:0] o, input [15:0] v);
  begin
    @(posedge clk); lg_a <= o[7:1]; lg_d <= v; lg_we <= 1'b1;
    @(posedge clk); lg_we <= 1'b0;
  end
endtask

// ---------------------------------------------------------------- p2: the blitter
// rtg_blit2 (default) or, with OLDBLIT, rtg_blit + rtg_blit_ddr3
reg          bl_we = 1'b0;
reg  [4:1]   bl_a = 4'd0;
reg  [15:0]  bl_d = 16'd0;
reg          bl_we32 = 1'b0;
reg  [5:0]   bl_a32 = 6'd0;
reg  [31:0]  bl_d32 = 32'd0;
wire         bl_busy;
// the blitter's port: p2 itself, or (HONIG) the memory side of the Honig 3D
// unit, which shares p2 with it (sim/honig/mem)
wire         bp_valid, bp_accept, bp_ack;
wire [15:0]  bp_wr;
wire [31:0]  bp_addr;
wire [127:0] bp_wdata, bp_rdata;
`ifdef HONIG
reg          mm_rst_n = 1'b0;
`include "mg_mem.vh"
wire         bl_rst_n = sys_rst_n && mm_rst_n;
`else
wire         bl_rst_n = sys_rst_n;
assign p2_valid = bp_valid, p2_wr = bp_wr, p2_addr = bp_addr, p2_wdata = bp_wdata;
assign bp_accept = p2_accept, bp_ack = p2_ack, bp_rdata = rdata;
`endif
`ifdef OLDBLIT
wire         rd_req, rd_ack, rd_valid, wr_req, wr_ack, fence, fence_ok, wr_idle;
wire [23:4]  rd_adr, wr_adr;
wire [15:0]  rd_dat, wr_be;
wire [127:0] wr_dat;
rtg_blit blt (
  .clk(clk), .reset_n(sys_rst_n), .reg_we(bl_we), .a(bl_a), .d(bl_d), .busy(bl_busy), .status(),
  .rd_req(rd_req), .rd_adr(rd_adr), .rd_ack(rd_ack), .rd_valid(rd_valid), .rd_dat(rd_dat),
  .wr_req(wr_req), .wr_adr(wr_adr), .wr_dat(wr_dat), .wr_be(wr_be), .wr_ack(wr_ack),
  .fence(fence), .fence_ok(fence_ok), .wr_idle(wr_idle)
);
rtg_blit_ddr3 #(.BASE(4'hF)) bad (
  .clk(clk),
  .rd_req(rd_req), .rd_adr(rd_adr), .rd_ack(rd_ack), .rd_valid(rd_valid), .rd_dat(rd_dat),
  .wr_req(wr_req), .wr_adr(wr_adr), .wr_dat(wr_dat), .wr_be(wr_be), .wr_ack(wr_ack),
  .fence(fence), .fence_ok(fence_ok), .wr_idle(wr_idle), .cpu_wr_idle(cpu_wr_idle), .hold(vid_low),
  .req_valid(bp_valid), .req_wr(bp_wr), .req_addr(bp_addr), .req_wdata(bp_wdata),
  .req_accept(bp_accept), .resp_valid(bp_ack), .resp_rdata(bp_rdata)
);
`else
rtg_blit2 #(.BASE(4'hF)) blt (
  .clk(clk), .reset_n(bl_rst_n), .reg_we(bl_we), .a(bl_a), .d(bl_d),
  .reg_we32(bl_we32), .a32(bl_a32), .d32(bl_d32), .busy(bl_busy), .status(),
  .cpu_wr_idle(cpu_wr_idle), .hold(vid_low),
  .req_valid(bp_valid), .req_wr(bp_wr), .req_addr(bp_addr), .req_wdata(bp_wdata),
  .req_accept(bp_accept), .resp_valid(bp_ack), .resp_rdata(bp_rdata)
);
`endif

// ---------------------------------------------------------------- raster and scan-out check
integer htot, act, cpw, vact, vtot, stride, words;
reg     bpp32, measuring = 1'b0, keep = 1'b0, done = 1'b0, active = 1'b0;
integer x = 0, y = 0, wc = 0, frame = 0;
integer n_under = 0, n_bad = 0, minlvl = 1024, n_words = 0;
always @(posedge clk) if (lg_rst_n && !done) begin
  rdreq <= 1'b0; pre <= 1'b0;
  line_end <= y < vact && x == act + 1;
  if (y < vact && x < act && !noscan) begin
    wc <= wc + 1;
    if (bpp32 && wc == cpw - 2) pre <= 1'b1;
    if (wc == cpw - 1) begin wc <= 0; rdreq <= 1'b1; end
  end else wc <= 0;
  vs_rst_n <= y != vact;            // the frame reset is the blank's first line, as rtg_crtc's (minimig_virtual_top.v rtg_frame_n)
  if (x == htot - 1) begin
    x <= 0;
    if (y == vtot - 1) begin
      y <= 0;
      if (measuring) frame = frame + 1;
      measuring <= 1'b1;               // frame 0 warms up
      if (measuring && !keep) done <= 1'b1;     // one measured frame
    end else y <= y + 1;
  end else x <= x + 1;
  active <= y < vact;
end
integer ry = 0, k = 0;
reg        rd_d = 1'b0, chk_d = 1'b0;
reg [23:0] exp_o;
wire       rd_any = rdreq || (bpp32 && pre);
`ifdef EAGA
reg [15:0] w0, w1;
reg [23:0] w24;
integer    dry0 = 0;
function [7:0] pb(input integer o); reg [15:0] w; begin w = pat(o & ~1); pb = o & 1 ? w[7:0] : w[15:8]; end endfunction
wire [23:0] e_exp = dense && bpp32 ? 24'd0 : efmt == 4 ? w24 : bpp32 ? {w0[7:0], w1} : rgb16(w0);
function [23:0] rgb16(input [15:0] w); rgb16 = {w[15:11], w[15:13], w[10:5], w[10:9], w[4:0], w[4:2]}; endfunction
always @(posedge clk) begin
  chk_d <= rdreq && measuring && vs_rst_n;
  w0 <= pat(ry * stride + 2 * k); w1 <= pat(ry * stride + 2 * k + 2);
  w24 <= {pb(ry * stride + 3 * k), pb(ry * stride + 3 * k + 1), pb(ry * stride + 3 * k + 2)};
  if (!measuring) dry0 = epix.unpack.n_dry;
  n_under = epix.unpack.n_dry - dry0;
  if (!vs_rst_n) begin ry = 0; k = 0; end
  else begin
    if (chk_d && (e_black ? 24'd0 : e_rgb) !== e_exp) begin
      n_bad = n_bad + 1;
      if (n_bad <= 10) $display("FAIL pixel: line %0d, before word %0d = %06h, expect %06h", ry, k, e_rgb, e_exp);
    end
    if (rdreq) begin
      if (measuring && f_level < minlvl) minlvl = f_level;
      if (measuring) n_words = n_words + (bpp32 ? 2 : 1);
      k = k + (bpp32 ? 2 : 1);
    end
    if (line_end) begin ry = ry + 1; k = 0; end
  end
end
`else
always @(posedge clk) begin
  rd_d <= rd_any;
  if (!vs_rst_n) begin ry = 0; k = 0; chk_d <= 1'b0; end
  else begin
    if (rd_d && chk_d && measuring && vs_q !== pat(exp_o)) begin
      n_bad = n_bad + 1;
      if (n_bad <= 10) $display("FAIL word: line %0d +%06h = %04h, expect %04h", ry, exp_o, vs_q, pat(exp_o));
    end
    if (rd_any) begin
      if (measuring && k < words && (f_level == 0 || f_level[10])) n_under = n_under + 1;
      if (measuring && f_level < minlvl && !f_level[10]) minlvl = f_level;
      exp_o <= ry * stride + 2 * k;
      chk_d <= k < words;
      if (measuring) n_words = n_words + 1;
      k = k + 1;
    end
    if (line_end) begin ry = ry + 1; k = 0; end
  end
end
`endif

// posted writes still in the controller's write queue are not in the model's
// memory yet (a read through the controller would see them: RAW): wait for
// them before the bench looks at the memory directly
task drain;
  begin
    while (sch.wq_n != 0 || sch.wd_n != 0) @(posedge clk);
    repeat (4) @(posedge clk);
  end
endtask

// ---------------------------------------------------------------- blits
task bl_reg(input [3:0] a, input [15:0] v);
  begin
    @(posedge clk); bl_a = a; bl_d = v; bl_we = 1'b1;
    @(posedge clk); bl_we = 1'b0;
    @(posedge clk);
  end
endtask
integer n_blit_err = 0, n_blits = 0;
reg [7:0] exp_mem [0:24'h3FFFFF];   // targets in +800000..+BFFFFF
task blit_setup(input integer op, input [23:0] dst, input [23:0] src, input integer w, input integer h,
                input integer dstr, input integer sstr, input [31:0] pt);
  integer r, c;
  reg [23:0] d0, s0;
  reg up;
  begin
    for (r = 0; r < h; r = r + 1)
      for (c = -16; c < w + 16; c = c + 1)
        exp_mem[(dst + r * dstr + c) & 24'h3FFFFF] = bd_rb(dst + r * dstr + c);
    for (r = 0; r < h; r = r + 1)
      for (c = 0; c < w; c = c + 1)
        if (op == 0) exp_mem[(dst + r * dstr + c) & 24'h3FFFFF] = pt >> (8 * (3 - ((dst + r * dstr + c) & 3)));
        else exp_mem[(dst + r * dstr + c) & 24'h3FFFFF] = bd_rb(src + r * sstr + c) ^ (op == 5 ? 8'hFF : 8'h00);
    up = op != 0 && dst > src;
    d0 = up ? dst + (h - 1) * dstr : dst;
    s0 = up ? src + (h - 1) * sstr : src;
    bl_reg(4'h0, d0[23:16]); bl_reg(4'h1, d0[15:0]);
    bl_reg(4'h2, s0[23:16]); bl_reg(4'h3, s0[15:0]);
    bl_reg(4'h4, dstr);      bl_reg(4'h5, sstr);
    bl_reg(4'h6, w);         bl_reg(4'h7, h);
    bl_reg(4'h8, pt[31:16]); bl_reg(4'h9, pt[15:0]);
  end
endtask
task blit_check(input integer op, input [23:0] dst, input [23:0] src, input integer w, input integer h,
                input integer dstr, input integer sstr, input real mbs);
  integer r, c, e0;
  begin
    e0 = n_blit_err;
    for (r = 0; r < h; r = r + 1)
      for (c = -16; c < w + 16; c = c + 1)
        if (bd_rb(dst + r * dstr + c) !== exp_mem[(dst + r * dstr + c) & 24'h3FFFFF]) begin
          n_blit_err = n_blit_err + 1;
          if (n_blit_err <= 10)
            $display("FAIL blit %0d row %0d byte %0d (+%06h) = %02h, expect %02h",
                     n_blits, r, c, dst + r * dstr + c, bd_rb(dst + r * dstr + c), exp_mem[(dst + r * dstr + c) & 24'h3FFFFF]);
        end
    $display("RTG_DDR3 blit %0d: %0s dst +%06h src +%06h %0d x %0d bytes, strides %0d/%0d: %0.1f MB/s, %0d wrong",
             n_blits, op == 0 ? "fill" : op == 5 ? "invert" : "copy", dst, src, w, h, dstr, sstr, mbs, n_blit_err - e0);
    n_blits = n_blits + 1;
  end
endtask
// scheduler statistics over a blit (printed for the two SUMMARY blits)
reg     st_on = 1'b0, st_pm = 1'b0;
integer st_clk, st_rd1, st_rd2, st_rd0, st_wr, st_w2r, st_low, st_lvl;
always @(posedge clk) st_pm <= sch.wr_mode_q;
always @(posedge clk) if (st_on) begin
  st_clk = st_clk + 1;
  if (sch.is_col && sch.wr_mode_q) st_wr = st_wr + 1;
  if (sch.is_col && !sch.wr_mode_q) case (sch.rq_id[0]) 0: st_rd0 = st_rd0 + 1; 1: st_rd1 = st_rd1 + 1; default: st_rd2 = st_rd2 + 1; endcase
  if (st_pm && !sch.wr_mode_q) st_w2r = st_w2r + 1;
  if (vid_low) st_low = st_low + 1;
  if (f_level < st_lvl && !noscan) st_lvl = f_level;
end
task blit(input integer op, input [23:0] dst, input [23:0] src, input integer w, input integer h,
          input integer dstr, input integer sstr, input [31:0] pt, output real mbs);
  integer t0;
  reg up;
  begin
    blit_setup(op, dst, src, w, h, dstr, sstr, pt);
    up = op != 0 && dst > src;
    t0 = $time / T;
    st_clk = 0; st_rd0 = 0; st_rd1 = 0; st_rd2 = 0; st_wr = 0; st_w2r = 0; st_low = 0; st_lvl = 2047; st_on = 1'b1;
    bl_reg(4'hA, op | (up ? 2 : 0));
    while (bl_busy !== 1'b0) @(posedge clk);
    st_on = 1'b0;
    mbs = (1.0 * w * h) / (($time / T - t0) * T * 1.0e-6);
    if (w * h >= 100000)
      $display("RTG_DDR3 STATS %0s: %0d clk, bus %0.1f %% (rd p0 %0d p1 %0d p2 %0d, wr %0d), %0d wr->rd turns, low %0.1f %%, FIFO lowest %0d",
               op == 0 ? "fill" : "copy", st_clk, 400.0 * (st_rd0 + st_rd1 + st_rd2 + st_wr) / st_clk,
               st_rd0, st_rd1, st_rd2, st_wr, st_w2r, 100.0 * st_low / st_clk, st_lvl);
    drain;
    blit_check(op, dst, src, w, h, dstr, sstr, mbs);
  end
endtask

// minimig.card BlitPattern: a copy one period (p rows) down, top-down although
// the destination is below the source: each row copies a row the blit itself
// wrote, so the p rows at o repeat down the rectangle (rows p .. p + h - 1)
task blit_rep(input [23:0] o, input integer p, input integer w, input integer h, input integer str);
  integer r, c, e0, t0;
  reg [23:0] dst;
  real mb;
  begin
    dst = o + p * str;
    for (r = 0; r < h; r = r + 1)
      for (c = -16; c < w + 16; c = c + 1)
        exp_mem[(dst + r * str + c) & 24'h3FFFFF] = (c < 0 || c >= w) ? bd_rb(dst + r * str + c) : bd_rb(o + (r % p) * str + c);
    bl_reg(4'h0, dst[23:16]); bl_reg(4'h1, dst[15:0]);
    bl_reg(4'h2, o[23:16]);   bl_reg(4'h3, o[15:0]);
    bl_reg(4'h4, str);        bl_reg(4'h5, str);
    bl_reg(4'h6, w);          bl_reg(4'h7, h);
    t0 = $time / T;
    bl_reg(4'hA, 16'h0001);
    while (bl_busy !== 1'b0) @(posedge clk);
    mb = (1.0 * w * h) / (($time / T - t0) * T * 1.0e-6);
    drain;
    blit_check(1, dst, o, w, h, str, str, mb);
  end
endtask


`ifndef OLDBLIT
// ---------------------------------------------------------------- hardware hooks (rtg_blit2 FASTREG ..)
// findings/rtg-review/hw-hooks.md.  The long-word window as TG68K.vhd drives
// it: one clock per long write.  Every op is checked byte for byte against a
// model of Picasso96's routine (WinUAE od-win32/picasso96_win.cpp for
// template, pattern and planar-to-chunky; the P96 wiki's Bresenham for lines),
// 16 bytes either side of each row included.
task bl_reg32(input [5:0] a, input [31:0] v);
  begin
    @(posedge clk); bl_a32 = a; bl_d32 = v; bl_we32 = 1'b1;
    @(posedge clk); bl_we32 = 1'b0;
  end
endtask
reg [7:0] hk_name [0:15];
task rect_snap(input [23:0] dst, input integer wb, input integer h, input integer str);
  integer r, c;
  for (r = 0; r < h; r = r + 1)
    for (c = -16; c < wb + 16; c = c + 1)
      exp_mem[(dst + r * str + c) & 24'h3FFFFF] = bd_rb(dst + r * str + c);
endtask
task hk_go(input [31:0] ctl, output real us);
  integer t0;
  begin
    t0 = $time / T;
    bl_reg32(6'd5, ctl);
    @(posedge clk);
    while (bl_busy !== 1'b0) @(posedge clk);
    us = ($time / T - t0) * T * 1.0e-6;
    drain;
  end
endtask
task hk_check(input [8*12-1:0] nm, input [23:0] dst, input integer wb, input integer h, input integer str, input real us);
  integer r, c, e0;
  begin
    e0 = n_blit_err;
    for (r = 0; r < h; r = r + 1)
      for (c = -16; c < wb + 16; c = c + 1)
        if (bd_rb(dst + r * str + c) !== exp_mem[(dst + r * str + c) & 24'h3FFFFF]) begin
          n_blit_err = n_blit_err + 1;
          if (n_blit_err <= 10)
            $display("FAIL blit %0d (%0s) row %0d byte %0d (+%06h) = %02h, expect %02h",
                     n_blits, nm, r, c, dst + r * str + c, bd_rb(dst + r * str + c), exp_mem[(dst + r * str + c) & 24'h3FFFFF]);
        end
    $display("RTG_DDR3 blit %0d: %0s dst +%06h %0d x %0d bytes, stride %0d: %0.2f us, %0d wrong",
             n_blits, nm, dst, wb, h, str, us, n_blit_err - e0);
    n_blits = n_blits + 1;
  end
endtask
function [7:0] penb(input [31:0] pen, input [23:0] a);
  penb = pen >> (8 * (3 - a[1:0]));
endfunction
// the expanded pixel: JAM1 / JAM2 / COMPLEMENT on the model
task hk_px(input integer dm, input bt, input [23:0] a, input integer bpp, input [31:0] fg, input [31:0] bg);
  integer b;
  for (b = 0; b < bpp; b = b + 1)
    if (dm == 1 || bt)
      exp_mem[(a + b) & 24'h3FFFFF] = dm == 2 ? exp_mem[(a + b) & 24'h3FFFFF] ^ 8'hFF : bt ? penb(fg, a + b) : penb(bg, a + b);
endtask
reg tbm [0:131071];   // template / plane bits of the model, [row * 2048 + pixel]
reg [31:0] tl;
integer hr, hc, hg, hk, hi;
// BlitTemplate: dm 0 JAM1, 1 JAM2, 2 COMPLEMENT; inv INVERSVID
task tmpl(input [23:0] dst, input integer wpx, input integer h, input integer str, input integer lb,
          input integer dm, input integer inv, input [31:0] fg, input [31:0] bg);
  integer bpp, ts, lead, nb;
  real us;
  begin
    bpp = 1 << lb;
    ts = (wpx + (16 >> lb) - 1 + 31) / 32;
    rect_snap(dst, wpx * bpp, h, str);
    for (hr = 0; hr < h; hr = hr + 1)
      for (hc = 0; hc < wpx; hc = hc + 1) begin
        tbm[hr * 2048 + hc] = $random;
        hk_px(dm, tbm[hr * 2048 + hc] ^ inv[0], dst + hr * str + hc * bpp, bpp, fg, bg);
      end
    for (hr = 0; hr < h; hr = hr + 1) begin
      lead = ((dst + hr * str) & 15) >> lb;
      for (hg = 0; hg < ts; hg = hg + 1) begin
        tl = $random;   // bits outside the row: garbage, the enables must drop them
        for (hi = 0; hi < 32; hi = hi + 1) begin
          nb = hg * 32 + hi - lead;
          if (nb >= 0 && nb < wpx) tl[31 - hi] = tbm[hr * 2048 + nb];
        end
        bl_reg32(6'd7, tl);
      end
    end
    bl_reg32(6'd0, dst); bl_reg32(6'd1, dst);
    bl_reg32(6'd2, {str[15:0], str[15:0]});
    bl_reg32(6'd3, {2'b00, 14'(wpx * bpp), 4'd0, 12'(h)});
    bl_reg32(6'd4, fg); bl_reg32(6'd6, bg);
    bl_reg32(6'd8, ts);
    hk_go((lb << 9) | (inv << 7) | (1 << 4) | (dm != 1 ? 8 : 0) | (dm == 2 ? 5 : 0), us);
    hk_check(dm == 0 ? "tmpl JAM1" : dm == 1 ? "tmpl JAM2" : "tmpl COMP", dst, wpx * bpp, h, str, us);
  end
endtask
// BlitPattern: 1 << sz rows of 16 pixels, XOffset xo, YOffset yo
reg [15:0] prw [0:255];
task patt(input [23:0] dst, input integer wpx, input integer h, input integer str, input integer lb,
          input integer dm, input integer inv, input integer sz, input integer xo, input integer yo,
          input [31:0] fg, input [31:0] bg);
  integer bpp, pm, pr, pc;
  real us;
  begin
    bpp = 1 << lb;
    pm = (1 << sz) - 1;
    for (hi = 0; hi <= pm; hi = hi + 1) prw[hi] = $random;
    rect_snap(dst, wpx * bpp, h, str);
    for (hr = 0; hr < h; hr = hr + 1)
      for (hc = 0; hc < wpx; hc = hc + 1) begin
        pr = (hr + yo) & pm;
        pc = (hc + xo) & 15;
        hk_px(dm, prw[pr][15 - pc] ^ inv[0], dst + hr * str + hc * bpp, bpp, fg, bg);
      end
    for (hi = 0; hi <= pm; hi = hi + 1) bl_reg32(6'd7, {$random, prw[hi]});   // bits 31:16 unused
    bl_reg32(6'd0, dst); bl_reg32(6'd1, dst);
    bl_reg32(6'd2, {str[15:0], str[15:0]});
    bl_reg32(6'd3, {2'b00, 14'(wpx * bpp), 4'd0, 12'(h)});
    bl_reg32(6'd4, fg); bl_reg32(6'd6, bg);
    bl_reg32(6'd8, {12'd0, 4'(xo), 16'd0});
    bl_reg32(6'd9, {16'd0, 8'(pm), 8'(yo & pm)});
    hk_go((lb << 9) | (inv << 7) | (2 << 4) | (dm != 1 ? 8 : 0) | (dm == 2 ? 5 : 0), us);
    hk_check(dm == 0 ? "patt JAM1" : dm == 1 ? "patt JAM2" : "patt COMP", dst, wpx * bpp, h, str, us);
  end
endtask
// BlitPlanar2Chunky (minterm $C, mask $FF): dp planes -> 8-bit pixels
task p2c(input [23:0] dst, input integer wpx, input integer h, input integer str, input integer dp);
  integer ts, lead, nb, gs;
  reg [7:0] v;
  real us;
  begin
    gs = (wpx + 15 + 31) / 32;
    ts = gs * dp;
    rect_snap(dst, wpx, h, str);
    for (hr = 0; hr < h; hr = hr + 1)
      for (hc = 0; hc < wpx; hc = hc + 1) begin
        v = $random;
        v = v & ((1 << dp) - 1);
        for (hk = 0; hk < 8; hk = hk + 1) tbm[(hk * 16 + hr) * 1024 + hc] = v[hk];
        exp_mem[(dst + hr * str + hc) & 24'h3FFFFF] = v;
      end
    for (hr = 0; hr < h; hr = hr + 1) begin
      lead = (dst + hr * str) & 15;
      for (hg = 0; hg < gs; hg = hg + 1)
        for (hk = 0; hk < dp; hk = hk + 1) begin
          tl = $random;
          for (hi = 0; hi < 32; hi = hi + 1) begin
            nb = hg * 32 + hi - lead;
            if (nb >= 0 && nb < wpx) tl[31 - hi] = tbm[(hk * 16 + hr) * 1024 + nb];
          end
          bl_reg32(6'd7, tl);
        end
    end
    bl_reg32(6'd0, dst);
    bl_reg32(6'd2, {str[15:0], 16'd0});
    bl_reg32(6'd3, {2'b00, 14'(wpx), 4'd0, 12'(h)});
    bl_reg32(6'd8, {17'd0, 3'(dp - 1), 3'd0, 9'(ts)});
    hk_go((3 << 4), us);
    hk_check("p2c", dst, wpx, h, str, us);
  end
endtask
// DrawLine, solid, one pen: (x0,y0) -> (x1,y1) in a bitmap at bm (stride str),
// the segment of pixels k0 .. k1 of it (a clipped line)
task line(input [23:0] bm, input integer str, input integer lb, input integer x0, input integer y0,
          input integer x1, input integer y1, input integer k0, input integer k1, input [31:0] fg);
  integer bpp, dx, dy, hz, l, sd, e, x, y, sx, sy, n, ek, xk, yk, lo, hi_, mj, mn, ln;
  real us;
  begin
    bpp = 1 << lb;
    dx = x1 - x0; dy = y1 - y0;
    sx = dx < 0 ? -1 : 1; sy = dy < 0 ? -1 : 1;
    hz = (dx < 0 ? -dx : dx) > (dy < 0 ? -dy : dy);
    l = hz ? (dx < 0 ? -dx : dx) : (dy < 0 ? -dy : dy);
    sd = hz ? (dy < 0 ? -dy : dy) : (dx < 0 ? -dx : dx);
    lo = y0 < y1 ? y0 : y1; hi_ = y0 < y1 ? y1 : y0;
    rect_snap(bm + lo * str, str, hi_ - lo + 1, str);
    e = 2 * sd - l; x = x0; y = y0;
    for (n = 0; n <= l; n = n + 1) begin
      if (n == k0) begin ek = e; xk = x; yk = y; end
      if (n >= k0 && n <= k1) hk_px(1, 1'b1, bm + y * str + x * bpp, bpp, fg, fg);
      if (e >= 0) begin
        if (hz) y = y + sy; else x = x + sx;
        e = e - 2 * l;
      end
      if (hz) x = x + sx; else y = y + sy;
      e = e + 2 * sd;
    end
    mj = hz ? sx * bpp : sy * str;
    mn = hz ? sy * str : sx * bpp;
    ln = k1 - k0 + 1;
    bl_reg32(6'd0, bm + yk * str + xk * bpp);
    bl_reg32(6'd4, fg);
    bl_reg32(6'd10, mj);
    bl_reg32(6'd11, mn);
    bl_reg32(6'd12, {16'(ek), 16'(ln)});
    bl_reg32(6'd13, {16'(2 * sd), 16'(2 * l)});
    hk_go((lb << 9) | (4 << 4), us);
    hk_check("line", bm + lo * str, str, hi_ - lo + 1, str, us);
  end
endtask
task hooks;
  begin
    // template: the three modes, INVERSVID, 8/16/32 bit, odd widths and starts,
    // a stride that is not a multiple of 16 (the lead changes per row)
    tmpl(24'hA20003,  77,  9, 2560, 0, 1, 0, 32'h11223344, 32'h55667788);
    tmpl(24'hA28005, 333,  5, 1000, 0, 0, 0, 32'hA5A5A5A5, 32'h0);
    tmpl(24'hA30002, 101,  7,  998, 1, 1, 1, 32'h12345678, 32'h9ABCDEF0);
    tmpl(24'hA38004,  45, 11, 2560, 2, 0, 0, 32'hCAFEBABE, 32'h0);
    tmpl(24'hA40001,  19, 13, 2561, 0, 2, 0, 32'h0, 32'h0);
    tmpl(24'hA48002,  33,  6, 2560, 1, 2, 1, 32'h0, 32'h0);
    tmpl(24'hA50000,   1,  1, 2560, 2, 1, 0, 32'h01020304, 32'h05060708);
    tmpl(24'hA58000, 640, 16, 1280, 0, 1, 0, 32'h0F0F0F0F, 32'hF0F0F0F0);   // a text line's worth
    // pattern: rotations, periods 1..256 rows, 8/16/32 bit, the three modes
    patt(24'hA60003, 100, 12, 2560, 0, 1, 0, 2, 5, 3, 32'h11111111, 32'h22222222);
    patt(24'hA68002,  37, 20, 1002, 1, 0, 0, 3, 11, 6, 32'h33443344, 32'h0);
    patt(24'hA70000,  50,  9, 2560, 2, 1, 1, 0, 0, 0, 32'h55667788, 32'h99AABBCC);
    patt(24'hA78005,  23, 17, 2560, 0, 2, 0, 4, 15, 9, 32'h0, 32'h0);
    patt(24'hA80400, 300,  6, 2563, 0, 1, 0, 8, 7, 200, 32'hDEADBEEF, 32'h01234567);
    // planar to chunky: 1..8 planes, odd starts and widths
    p2c(24'hA88003,  70, 5, 2560, 8);
    p2c(24'hA90007,  33, 4, 1001, 3);
    p2c(24'hA98000,  16, 3, 2560, 1);
    p2c(24'hAA0009, 200, 2, 2560, 5);
    p2c(24'hAA800F,   1, 1, 2560, 8);
    // lines: all octants, 8/16/32 bit, slope 1/2 (the work variable hits 0),
    // one pixel, clipped segments
    line(24'hB00000 + 24'h40000, 2560, 0, 100, 10, 160, 40, 0, 60, 32'h7E7E7E7E);
    line(24'hB00000 + 24'h40000, 2560, 0, 160, 50, 100, 20, 0, 60, 32'h6D6D6D6D);
    line(24'hB00000 + 24'h40000, 2560, 1, 300, 10, 310, 70, 0, 60, 32'h12341234);
    line(24'hB00000 + 24'h40000, 2560, 1, 310, 140, 300, 80, 0, 60, 32'h56785678);
    line(24'hB00000 + 24'h40000, 2560, 2, 400, 10, 340, 30, 0, 60, 32'h00ABCDEF);
    line(24'hB00000 + 24'h40000, 2560, 2, 340, 100, 400, 40, 0, 60, 32'h00FEDCBA);
    line(24'hB00000 + 24'h40000, 2560, 0, 20, 100, 5, 160, 0, 60, 32'h44444444);
    line(24'hB00000 + 24'h40000, 2560, 0, 5, 230, 20, 170, 0, 60, 32'h45454545);
    line(24'hB00000 + 24'h40000, 2560, 0, 500, 10, 540, 30, 0, 40, 32'h46464646);  // slope 1/2
    line(24'hB00000 + 24'h40000, 2560, 1, 600, 10, 600, 10, 0, 0, 32'h47474747);    // one pixel
    line(24'hB00000 + 24'h40000, 2560, 0, 700, 10, 997, 61, 37, 211, 32'h48484848); // clipped
    line(24'hB00000 + 24'h40000, 2560, 2, 900, 90, 870, 9, 15, 50, 32'h00494949);   // clipped, steep
  end
endtask
`endif

// ---------------------------------------------------------------- legs
real    mb_fill = 0, mb_copy = 0, mb_cwr = 0, mb_crd = 0, mbs;
integer n_coh = 0, i, j, t0;
reg [31:0] v;
task cpu_stream(input we_, input [23:0] o, input integer n, output real mb);
  integer q, t;
  reg [31:0] r;
  begin
    t = $time / T;
    for (q = 0; q < n; q = q + 4) begin
      if (we_) cpu_wr(o + q, {pat(o + q) ^ 16'hFFFF, pat(o + q + 2) ^ 16'hFFFF});
      else begin
        cpu_rd(o + q, r);
        if (r !== {bd_rb(o + q), bd_rb(o + q + 1), bd_rb(o + q + 2), bd_rb(o + q + 3)}) begin
          n_bad_cpu = n_bad_cpu + 1;
          if (n_bad_cpu <= 10) $display("FAIL CPU read +%06h = %08h", o + q, r);
        end
      end
    end
    mb = n / (($time / T - t) * T * 1.0e-6);
    // writes: every longword in memory
    if (we_) begin
      repeat (40) @(posedge clk);   // the combine buffer's idle flush
      drain;
      for (q = 0; q < n; q = q + 2)
        if ({bd_rb(o + q), bd_rb(o + q + 1)} !== (pat(o + q) ^ 16'hFFFF)) begin
          n_bad_cpu = n_bad_cpu + 1;
          if (n_bad_cpu <= 10) $display("FAIL CPU write +%06h", o + q);
        end
    end
  end
endtask
// C1: read, fill, read: the second read must see the fill
task c1(input [23:0] o);
  integer q;
  reg [31:0] r;
  begin
    for (q = 0; q < 16; q = q + 4) cpu_rd(o + q, r);
    blit(0, o, 0, 16, 1, 16, 0, 32'hC1C1C1C1 ^ o, mbs);
    for (q = 0; q < 16; q = q + 4) begin
      cpu_rd(o + q, r);
      if (r !== (32'hC1C1C1C1 ^ o)) begin
        n_coh = n_coh + 1;
        if (n_coh <= 10) $display("FAIL C1 stale CPU read +%06h = %08h, expect %08h", o + q, r, 32'hC1C1C1C1 ^ o);
      end
    end
  end
endtask
// C3: CPU write, then at once a read of it
task c3(input [23:0] o);
  reg [31:0] r;
  begin
    cpu_wr(o, 32'hC3C30000 ^ o);
    cpu_rd(o, r);
    if (r !== (32'hC3C30000 ^ o)) begin
      n_coh = n_coh + 1;
      if (n_coh <= 10) $display("FAIL C3 CPU read after its write +%06h = %08h, expect %08h", o, r, 32'hC3C30000 ^ o);
    end
  end
endtask
// C2: CPU write, then at once a copy from it, the CPU's write held off p0
task c2(input [23:0] o);
  integer q;
  begin
    blit_setup(1, o + 24'h10000, o, 16, 1, 16, 16, 0);
    for (q = 0; q < 16; q = q + 1) exp_mem[(o + 24'h10000 + q) & 24'h3FFFFF] = 8'hA0 + q[7:0];
    // the four stores combine into one line, which the controller then cannot
    // take (p0 held): the copy's fence must wait for it
    for (q = 0; q < 16; q = q + 4) cpu_wr(o + q, {8'hA0 + q[7:0], 8'hA1 + q[7:0], 8'hA2 + q[7:0], 8'hA3 + q[7:0]});
    p0_hold = 1'b1;
    bl_reg(4'hA, 16'h0001);
    repeat (64) @(posedge clk);
    p0_hold = 1'b0;
    while (bl_busy !== 1'b0) @(posedge clk);
    drain;
    for (q = 0; q < 16; q = q + 1)
      if (bd_rb(o + 24'h10000 + q) !== 8'hA0 + q[7:0]) begin
        n_coh = n_coh + 1;
        if (n_coh <= 10) $display("FAIL C2 copy +%06h byte %0d = %02h, expect %02h (fence)", o, q, bd_rb(o + 24'h10000 + q), 8'hA0 + q[7:0]);
      end
  end
endtask

// row-hit latency of p0 (the bench's DLAT against the island's 18 clocks)
integer lat_t0 = 0, lat = -1;
always @(posedge clk) begin
  if (p0_valid && p0_accept && p0_wr == 16'd0 && lat < 0) lat_t0 = $time / T;
  if (p0_ack && lat_t0 != 0 && lat < 0) lat = $time / T - lat_t0;
end
assign p0_valid = fr_valid && !p0_hold;

`ifdef BOARDS
// ---------------------------------------------------------------- +boards: the DDR3 map
// TG68K.vhd's z3_ddr3_decode (run.sh: ghdl --synth of the entity, 128 MB +
// 3 extra boards) in front of the CPU port: the four DDR3 fast RAM boards and
// the RTG card at Amiga addresses the OS could give them.  Every point (0,
// the last longword, every address bit alone) gets its own pattern; all are
// written first and read after, through the controller and in the model at
// the DDR3 address the map says, so two points on one DDR3 address fail.
reg  [31:0] dec_a = 32'd0, dec_base = 32'd0;
reg  [3:0]  dec_ena = 4'b1111;
wire        dec_sel;
wire [27:0] dec_d;
wire        dec_32  = dec_a[31:24] != 8'h00 && dec_a[31:24] != 8'hFF;
// TG68K.vhd's sel_z3ram with rtg_ddr3 (the RTG card), below the boards
wire        dec_rtg = dec_a[31:30] == 2'b01 && dec_a[26:24] == 3'b000 && !dec_sel;
z3_ddr3_decode dec (.addr(dec_a), .sel_32(dec_32), .base(dec_base), .ena(dec_ena), .rtg(dec_rtg),
                    .sel(dec_sel), .ddraddr(dec_d));
integer n_brd = 0, n_pts = 0;
function [31:0] bpat(input integer pass, input [31:0] a);
  bpat = a ^ (32'h9E3779B9 * (pass + 1));
endfunction
// region r: 0..3 the DDR3 boards (128 MB >> r), 4 the RTG card
function [31:0] r_base(input integer r);
  r_base = r == 4 ? 32'h40000000 : {dec_base[8 * r +: 8], 24'h0};
endfunction
function [27:0] r_ddr(input integer r);
  r_ddr = r == 0 ? 28'h0 : r == 1 ? 28'h8000000 : r == 2 ? 28'hC000000 : r == 3 ? 28'hE000000 : 28'hF000000;
endfunction
function integer r_log2(input integer r);
  r_log2 = r == 4 ? 24 : 27 - r;
endfunction
function [31:0] r_off(input integer r, input integer j);   // j = 0 .. log2 - 1
  r_off = j == 0 ? 32'd0 : j == 1 ? (32'd1 << r_log2(r)) - 4 : 32'd1 << j;
endfunction
function [31:0] ddr_rl(input [27:0] d);   // the model's longword at DDR3 d
  reg [127:0] l;
  begin
    l = mrd(d[27:4]);
    ddr_rl = {l[16 * d[3:1] +: 16], l[16 * (d[3:1] + 1) +: 16]};
  end
endfunction
task bpoint(input integer pass, input integer r, input integer j, input we_);
  reg [31:0] a, v;
  reg [27:0] e;
  begin
    a = r_base(r) + r_off(r, j);
    e = r_ddr(r) | r_off(r, j);
    dec_a = a; #1;
    if (dec_sel !== (r < 4) || dec_rtg !== (r == 4) || dec_d !== e) begin
      n_brd = n_brd + 1;
      if (n_brd <= 10) $display("FAIL decode %08h: sel %b rtg %b DDR3 %07h, expect DDR3 %07h", a, dec_sel, dec_rtg, dec_d, e);
    end
    if (we_) begin cpu_unit(1'b1, dec_d, bpat(pass, a), v); n_pts = n_pts + 1; end
    else begin
      cpu_unit(1'b0, dec_d, 32'd0, v);
      if (v !== bpat(pass, a) || ddr_rl(e) !== bpat(pass, a)) begin
        n_brd = n_brd + 1;
        if (n_brd <= 10) $display("FAIL read %08h (DDR3 %07h) = %08h, in DDR3 %07h %08h, expect %08h",
                                  a, dec_d, v, e, ddr_rl(e), bpat(pass, a));
      end
    end
  end
endtask
task bout(input [31:0] a);   // no board here
  begin
    dec_a = a; #1;
    if (dec_sel !== 1'b0) begin
      n_brd = n_brd + 1;
      if (n_brd <= 10) $display("FAIL decode %08h: a board answers (DDR3 %07h)", a, dec_d);
    end
  end
endtask
task boards(input integer pass, input [31:0] bases);
  integer r, j;
  begin
    dec_base = bases;
    for (r = 0; r < 5; r = r + 1) for (j = 0; j < r_log2(r); j = j + 1) bpoint(pass, r, j, 1'b1);
    repeat (40) @(posedge clk);   // the combine buffer's idle flush
    drain;
    for (r = 0; r < 5; r = r + 1) for (j = 0; j < r_log2(r); j = j + 1) bpoint(pass, r, j, 1'b0);
    bout(32'h00F80000); bout(32'hFF000000); bout(32'h57000000);   // ROM, vectors, the SDRAM board
    if (pass == 0) begin bout(32'h41000000); bout(32'h47FFFFFC); end   // the hole below board 0
    else           begin bout(32'h50000000); bout(32'h5FFFFFFC); end
    dec_ena = 4'b1011; bout({bases[23:16], 24'h0}); dec_ena = 4'b1111;  // board 2 not configured
    $display("RTG_DDR3 BOARDS pass %0d, bases $%02x $%02x $%02x $%02x (+ RTG $40): %0d errors so far",
             pass, bases[7:0], bases[15:8], bases[23:16], bases[31:24], n_brd);
  end
endtask
`endif

reg stress = 1'b0;
integer n_stress_fill = 0, n_stress_cpu = 0;
initial begin
  if (!$value$plusargs("htot=%d", htot)) htot = 1504 * 2;
  if (!$value$plusargs("act=%d", act))   act = 1280 * 2;
  if (!$value$plusargs("cpw=%d", cpw))   cpw = 2;
  if (!$value$plusargs("vact=%d", vact)) vact = 720;
  if (!$value$plusargs("vtot=%d", vtot)) vtot = 754;
  y = vact;   // start in the blank: the scan-out starts from a frame reset
  bpp32  = $test$plusargs("bpp32");
  noscan = $test$plusargs("noscan");
  lineport = $test$plusargs("lineport");
`ifdef EAGA
  if (!$value$plusargs("efmt=%d", efmt)) efmt = 0;
  dense  = $test$plusargs("dense");
`endif
  words  = act / cpw * (bpp32 ? 2 : 1);
  if (!$value$plusargs("stride=%d", stride)) stride = words * 2;
`ifdef EAGA
  if (efmt == 4 && !$test$plusargs("stride=")) stride = words * 3;
`endif
  $display("RTG_DDR3 raster %0d/%0d clocks x %0d/%0d lines, %0d clocks a word%0s, %0d words a line, stride %0d, DLAT %0d%0s",
           act, htot, vact, vtot, cpw, bpp32 ? " (32 bit: two a pixel)" : "", words, stride, `DLAT, noscan ? ", NO scan-out" : "");
  repeat (10) @(posedge clk);
  rst = 1'b0;
  while (!init_done) @(posedge clk);
  sys_rst_n = 1'b1;
  while (!ddr_ready) @(posedge clk);
`ifdef BOARDS
  if ($test$plusargs("boards")) begin
    boards(0, {8'h56, 8'h54, 8'h50, 8'h48});   // the OS packing them up from $48000000
    boards(1, {8'h41, 8'h42, 8'h44, 8'h48});   // one filling the holes below
    $display("RTG_DDR3 BOARDS: %0d points written and read back, %0d errors, CPU errors %0d", n_pts, n_brd, n_bad_cpu);
    if (n_brd == 0 && n_bad_cpu == 0) $display("RTG_DDR3 TB: PASS");
    else                              $display("RTG_DDR3 TB: FAIL");
    $finish;
  end
`endif
`ifndef OLDBLIT
  // +hooksonly: the hook legs alone, no scan-out (quick, while iterating)
  if ($test$plusargs("hooksonly")) begin
    hooks;
    $display("RTG_DDR3 SUMMARY hooks only, blit errors %0d", n_blit_err);
    if (n_blit_err == 0) $display("RTG_DDR3 TB: PASS"); else $display("RTG_DDR3 TB: FAIL");
    $finish;
  end
`endif
  lg_rst_n = 1'b1;
  // the driver's registers: start $1000000 (bit 24 is dropped), stride, words
  lg_write(8'h00, 16'h0100);
  lg_write(8'h02, 16'h0000);
  lg_write(8'h06, bpp32 ? 16'h0004 : 16'h0000);
  lg_write(8'h08, stride);
  lg_write(8'h0A, words);
  while (!measuring) @(posedge clk);
`ifdef HONIG
  mg_legs;                       // the clients on; +mgonly ends here
`endif
  // CPU, then the blitter, each alone (scan-out on)
  cpu_stream(1'b1, 24'h800000, 16384, mb_cwr);
  $display("RTG_DDR3 CPU longword writes, 16 KB: %0.1f MB/s", mb_cwr);
  cpu_stream(1'b0, 24'h840000, 16384, mb_crd);
  $display("RTG_DDR3 CPU longword reads, 16 KB: %0.1f MB/s", mb_crd);
  $display("RTG_DDR3 p0 read latency (first, idle-ish): %0d clocks", lat);
  blit(0, 24'h900000, 0, 2560, 48, 2560, 0, 32'h1234ABCD, mb_fill);
  blit(0, 24'h940003, 0, 77, 5, 2560, 0, 32'h5A5A5A5A, mbs);
  blit(0, 24'h950006, 0, 202, 7, 1000, 0, 32'hF00FF00F, mbs);
  blit(0, 24'h97100F, 0, 1, 1, 16, 0, 32'h77777777, mbs);
  blit(1, 24'h980000, 24'h840000, 2560, 48, 2560, 2560, 0, mb_copy);
  blit(1, 24'h9C0007, 24'h840003, 1203, 9, 2560, 2560, 0, mbs);
  blit(1, 24'h900000, 24'h900000 + 2560, 2560, 20, 2560, 2560, 0, mbs);           // scroll up
  blit(1, 24'h900000 + 3 * 2560 + 2, 24'h900000 + 2, 500, 20, 2560, 2560, 0, mbs); // scroll down
  blit(1, 24'h908005, 24'h908000, 1500, 4, 2560, 2560, 0, mbs);                   // right by 5
  blit(5, 24'h90A001, 24'h90A001, 300, 5, 2560, 2560, 0, mbs);                    // invert
  // unaligned and overlapping, both directions (rtg_blit2's byte shifter and row order)
  blit(1, 24'h90C003, 24'h90C00A, 777, 6, 2560, 2560, 0, mbs);                    // left by 7
  blit(1, 24'h910000 + 2 * 2560 + 1, 24'h910009, 1000, 12, 2560, 2560, 0, mbs);   // down 2, left 8
  blit(1, 24'h918000 + 13, 24'h918000 + 3 * 2560 + 2, 600, 10, 2560, 2560, 0, mbs); // up 3, right 11
  blit(1, 24'h920001, 24'h93000F, 4080, 3, 4096, 4096, 0, mbs);                   // widest, 256 source lines
  blit(1, 24'h938001, 24'h93800E, 3, 4, 2560, 2560, 0, mbs);                      // in one line, two source lines
  blit(1, 24'h93900E, 24'h939001, 5, 3, 2560, 2560, 0, mbs);                      // one source line, two lines
  blit(1, 24'h93A00F, 24'h93A100, 1, 1, 16, 16, 0, mbs);
  blit(5, 24'h93B002, 24'h93C00B, 333, 3, 2560, 2560, 0, mbs);                    // inverted, shifted
  blit(1, 24'h960004, 24'h961009, 250, 6, 1024, 3000, 0, mbs);                    // two strides
  blit(0, 24'h9E0007, 0, 9000, 2, 9216, 0, 32'h89ABCDEF, mbs);                    // fill, 564 lines a row
  blit_rep(24'h9A0003, 4, 300, 13, 2560);                                       // pattern: 4 rows repeated
  blit_rep(24'h9A8000, 1, 64, 5, 2560);                                          // 1 row (the row just written)
  // a small rectangle: 16 x 16 pixels of 16 bit (the per-blit cost)
  blit(0, 24'h9F0002, 0, 32, 16, 2560, 0, 32'h13579BDF, mbs);
  blit(1, 24'h9F8006, 24'h9F0002, 32, 16, 2560, 2560, 0, mbs);
`ifndef OLDBLIT
  if (!$test$plusargs("nohooks")) hooks;
`endif
  for (i = 0; i < 4; i = i + 1) c1(24'hA00000 + i * 24'h1230);
  for (i = 0; i < 4; i = i + 1) c2(24'hA80000 + i * 24'h340);
  for (i = 0; i < 4; i = i + 1) c3(24'hAC0004 + i * 24'h1238);
  // to the end of the frame: fills and CPU writes at once
  if (!$test$plusargs("nostress")) begin
    stress = 1'b1;
    fork
      while (!done) begin blit(0, 24'hB00000, 0, 2560, 16, 2560, 0, 32'h0F1E2D3C + n_stress_fill, mbs); n_stress_fill = n_stress_fill + 1; end
      while (!done) begin cpu_stream(1'b1, 24'hB80000, 4096, mbs); n_stress_cpu = n_stress_cpu + 1; end
    join
  end
  while (!done) @(posedge clk);
`ifdef HONIG
  mg_finish;
  n_coh = n_coh + mg_err;
`endif
  $display("RTG_DDR3 stress: %0d fills of 2560 x 16, %0d CPU runs of 4 KB, to the end of the frame", n_stress_fill, n_stress_cpu);
  $display("RTG_DDR3 scan-out: %0d words, %0d underruns, FIFO lowest %0d, %0d wrong words", n_words, n_under, minlvl, n_bad);
  $display("RTG_DDR3 SUMMARY fill %0.1f MB/s, copy %0.1f MB/s, CPU write %0.1f MB/s, CPU read %0.1f MB/s, blit errors %0d, CPU errors %0d, coherency errors %0d",
           mb_fill, mb_copy, mb_cwr, mb_crd, n_blit_err, n_bad_cpu, n_coh);
  if (n_under == 0 && n_bad == 0 && n_blit_err == 0 && n_bad_cpu == 0 && n_coh == 0 && (noscan || n_words > 0))
    $display("RTG_DDR3 TB: PASS");
  else
    $display("RTG_DDR3 TB: FAIL");
  $finish;
end
initial begin #(64'd400_000_000_000); $display("RTG_DDR3 TB: FAIL timeout"); $finish; end
endmodule
