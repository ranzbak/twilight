// eaga_pixel against a model that knows only the picture's definition: where
// its rows are, which bytes a pixel has and which colour they mean.  Random
// pictures in the six formats, any start byte, any board, both kinds of row
// step (a signed modulo, rows going up included), a split, 1 to 4 clocks a
// pixel, short blanks; and by turns:
//   nothing to show   an address outside the DDR3 or a format that is none:
//                     black, not one read, and low (which holds up Honig and
//                     the blitter) never set
//   colour bars       the known YUV values of the eight bars, $00800080 black
//   dry               the memory stands still in the middle of a picture, up to
//                     eight rows' ends: low is set, and soon the picture is right
//                     again
//   past the end      of the card, or before its start: it goes on at the other end
// The mean error of the YUV colours must be next to nothing (they are rounded).
// A second reader (aux_*) asks at random all the time, also without a picture.
`timescale 1ns / 1ps
module pixel_tb;
  logic clk = 0;
  always #4.4 clk = ~clk;

  logic         rst_n = 0, own = 0, card = 1, dense = 0, adv = 0, line_end = 0, fill = 0, aux_req = 0;
  logic [31:0]  base = 0, z3b = {8'h56, 8'h54, 8'h50, 8'h48}, fillw = 0;
  logic [3:0]   ena = 4'hF;
  logic [2:0]   fmt = 1;
  logic [11:0]  width = 0, split = 12'hFFF;
  logic [1:0]   unit = 0;
  logic [15:0]  step = 0;
  logic [23:0]  sbase = 0;
  logic         twice = 0;
  logic [27:4]  aux_addr = 0;
  logic [4:0]   rate = 16;
  wire          vreq, vacc, vval, low, aux_acc, aux_val, black;
  wire [31:0]   vaddr;
  wire [127:0]  vdata;
  wire [23:0]   rgb;
  eaga_pixel dut (.clk(clk), .mem_rst(1'b0), .chip8m(1'b0), .prog_hi(3'd0), .c_req(), .c_addr(), .c_fill(1'b0), .c_d(16'd0), .reset_n(rst_n), .z3_base(z3b), .z3_ena(ena), .card_ena(card), .base(base), .in_drv(1'b0), .in_board(), .in_card(), .fmt(fmt), .dense(dense), .width(width), .unit(unit),
    .step_own(own), .step(step), .split(split), .sbase(sbase), .twice(twice), .vreq(vreq), .vaddr(vaddr), .vaccept(vacc), .vvalid(vval), .vdata(vdata), .low(low),
    .aux_req(aux_req), .aux_addr(aux_addr), .aux_accept(aux_acc), .aux_valid(aux_val), .adv(adv), .line_end(line_end), .rgb(rgb), .black(black));
  vid_mem m (.clk(clk), .fill(fill), .fillw(fillw), .rate(rate), .vreq(vreq), .vaddr(vaddr), .vaccept(vacc), .vvalid(vval), .vdata(vdata));

  int errs = 0, pixels = 0, leg = 0, n_aux = 0, n_read = 0, n_neg = 0, n_black = 0, n_dryl = 0, n_late = 0, n_full = 0, n_past = 0, n_long = 0, n_twice = 0, nf [0:7];
  function automatic void bad(input string s);
    errs++;
    if (errs <= 20) $display("FAIL leg %0d %s at %0t", leg, s, $time);
  endfunction

  // ---- the second reader
  logic [27:4] aq [$];
  logic        aux_on = 0;
  always @(posedge clk) begin
    if (aux_acc) begin aq.push_back(aux_addr); aux_req <= 0; end
    else if (!aux_req && aux_on && $urandom % 40 == 0) begin aux_req <= 1; aux_addr <= 24'($urandom); end
    if (vreq && vacc && !aux_acc) n_read++;
    if (aux_val) begin
      n_aux++;
      if (aq.size() == 0) bad("the second reader: an answer to no question");
      else begin
        automatic logic [27:4] l = aq.pop_front();
        if (!fill) for (int k = 0; k < 16; k++) if (vdata[16 * (k / 2) + (k % 2 ? 0 : 8) +: 8] !== m.pat({l, 4'(k)})) begin bad("the second reader: another line"); break; end
      end
    end
  end

  // ---- the model
  logic past = 0;
  function automatic int by(input longint a);
    logic [27:0] x = 28'(a);
    if (past) x[27:24] = 4'hF;                                 // a picture in the card stays in it
    return fill ? 32'(fillw[8 * (3 - int'(x[1:0])) +: 8]) : 32'(m.pat(x));
  endfunction
  real ideal [0:2], ysum = 0.0;                                // YUV: the exact colour, the sum of the errors
  int  yn = 0;
  function automatic int c8(input real v); return v < 0.0 ? 0 : v > 255.0 ? 255 : int'(v); endfunction
  int  mr, mg, mb, tol;
  function automatic void colour(input longint a);
    int hw = by(a) * 256 + by(a + 1);
    real y, u, v;
    tol = 0;
    case (fmt)
      1: begin mr = by(a); mg = -1; mb = -1; end
      2: begin mr = hw >> 11; mg = (hw >> 5) & 63; mb = hw & 31; mr = mr * 8 + mr / 4; mg = mg * 4 + mg / 16; mb = mb * 8 + mb / 4; end
      3: begin mr = (hw >> 10) & 31; mg = (hw >> 5) & 31; mb = hw & 31; mr = mr * 8 + mr / 4; mg = mg * 8 + mg / 4; mb = mb * 8 + mb / 4; end
      4: begin mr = by(a); mg = by(a + 1); mb = by(a + 2); end
      5: begin mr = by(a + 1); mg = by(a + 2); mb = by(a + 3); end
      default: begin        // ITU-R BT.601: from the luma coefficients, not from the factors of eaga_yuv
        y = (by(a) - 16) / 219.0; u = (by((a & ~3) + 1) - 128) / 224.0; v = (by((a & ~3) + 3) - 128) / 224.0;
        ideal[0] = 255.0 * (y + 2 * (1 - 0.299) * v);
        ideal[2] = 255.0 * (y + 2 * (1 - 0.114) * u);
        ideal[1] = 255.0 * (y - (0.299 * 2 * (1 - 0.299) * v + 0.114 * 2 * (1 - 0.114) * u) / 0.587);
        mr = c8(ideal[0]); mg = c8(ideal[1]); mb = c8(ideal[2]);
        tol = 1;
      end
    endcase
  endfunction
  function automatic int far(input int a, input int b); return a - b > tol || b - a > tol; endfunction

  // ---- raster: a line begins with its blank, a frame with six blank lines, the first of them the frame reset
  int  hx = 0, hy = 0, htot = 100, act = 50, cpp = 1, vact = 8, w = 50, bpp = 1, from = 0;
  longint ddr = 0;
  int  rstep = 0, rlen = 5;
  logic run = 0, chk = 0, expect_black = 0, adv_d = 0;
  int  px = 0, adv_x = 0, row = 0, adv_y = 0;
  logic rst_d = 0, off_seen = 0;
  always @(posedge clk) begin
    if (run) begin
      if (hx == htot - 1) begin hx <= 0; hy <= hy == vact + 5 ? 0 : hy + 1; end else hx <= hx + 1;
    end else begin hx <= 0; hy <= 0; end
    rst_n    <= run && (hy != 0 || hx >= rlen);
    adv      <= hy >= 6 && hx >= htot - act && (hx - (htot - act)) % cpp == cpp - 1;
    line_end <= hy >= 7 && hx == 1;
    adv_x    <= (hx - (htot - act)) / cpp;
    row      <= hy - 6;
    adv_d    <= adv; px <= adv_x; adv_y <= row;
    rst_d    <= rst_n;
    if (rst_d && chk && expect_black && low) bad("low with nothing to show");
    if (rst_d && rst_n && !low) off_seen = 1;
    if (adv_d && chk && adv_y >= from) begin
      pixels++;
      if (expect_black) begin if (!black) bad("not black"); end
      else begin
        colour(split != 12'hFFF && adv_y >= int'(split) ? longint'({4'hF, sbase}) + (adv_y - int'(split)) * rstep + px * bpp : ddr + (twice ? adv_y / 2 : adv_y) * rstep + px * bpp);
        if (fmt == 6 && !fill) for (int c = 0; c < 3; c++) if (ideal[c] > 1.0 && ideal[c] < 254.0) begin ysum += real'(rgb[8 * (2 - c) +: 8]) - ideal[c]; yn++; end
        if (black || far(int'(rgb[23:16]), mr) || (mg >= 0 && (far(int'(rgb[15:8]), mg) || far(int'(rgb[7:0]), mb))))
          bad($sformatf("fmt %0d row %0d pixel %0d: %h%s, expect %02h %02h %02h", fmt, adv_y, px, rgb, black ? " (black)" : "", mr, mg & 255, mb & 255));
      end
    end
  end

  function automatic int rnd(input int lo, input int hi); return lo + $urandom % (hi - lo + 1); endfunction
  logic dry;
  int  legs, brd, kind, md, r0, d0, d1, hb, late;
  // the DDR3 map, as findings/rtg-review/rtg-ddr3.md 1a gives it
  localparam longint DB [0:4] = '{0, 64'h8000000, 64'hC000000, 64'hE000000, 64'hF000000};
  task one(input int k);
    kind = k;
    w    = leg % 8 == 6 ? rnd(400, 2000) : rnd(16, 260);      // rows of up to 8 KB
    n_long += 32'(leg % 8 == 6);
    cpp  = rnd(1, 4);
    bpp  = fmt == 1 ? 1 : fmt == 4 ? 3 : fmt == 5 ? 4 : 2;
    hb   = rnd(24, 90);
    vact = rnd(8, 20);
    act  = w * cpp;
    while (w * bpp * 5 > (act + hb) * 12) hb += 50;          // what the memory gives
    htot = act + hb;
    z3b  = $urandom % 2 ? {8'h56, 8'h54, 8'h50, 8'h48} : {8'h41, 8'h42, 8'h44, 8'h48};
    brd  = rnd(0, 4);
    own  = 1'($urandom % 2);
    unit = 2'(bpp - 1); width = 12'(w);
    if (own && $urandom % 2 && w * bpp % 2 == 0) begin unit = 1; width = 12'(w * bpp / 2); end   // as the driver: in words
    md   = own ? rnd(0, 65535) : $urandom % 3 == 0 ? 0 : $urandom % 2 ? rnd(1, 3000) : -rnd(1, 4000);
    if (!own && $urandom % 8 == 0) md = $urandom % 2 ? 32767 : -32768;
    if (fmt != 1 && fmt != 4) md &= ~1;
    if (fmt == 6) md &= ~3;
    if (fmt == 6 && (w * 2) % 4 != 0) begin w++; act = w * cpp; htot = act + hb; width = unit == 2'd1 ? 12'(w) : width; end
    step = 16'(md);
    rstep = own ? md : w * bpp + md;
    if (rstep < w * bpp) n_neg++;
    ddr  = DB[brd] + 64'h200000 + ($urandom % (12 << 20));
    if (fmt != 1 && fmt != 4) ddr &= ~1;
    base = (brd == 4 ? 32'h40000000 : {z3b[8 * brd +: 8], 24'd0}) + 32'(ddr - DB[brd]);
    if (brd < 3 && $urandom % 2) begin ddr += 32'h1000000 * rnd(1, (8 >> brd) - 2); base = {z3b[8 * brd +: 8], 24'd0} + 32'(ddr - DB[brd]); end
    past = brd == 4;
    if (past && $urandom % 3 == 0) begin                      // over the card's end, or before its start
      ddr = md < 0 && !own ? DB[4] + rnd(0, 2000) : DB[4] + 64'h1000000 - rnd(4, w * bpp * 4);
      ddr &= ~3; base = 32'h40000000 + 32'(ddr - DB[4]);
      n_past++;
    end
    split = $urandom % 6 == 0 ? 12'(rnd(0, vact)) : 12'hFFF;
    sbase = 24'($urandom % (12 << 20)) & ~24'd3;
    twice = split == 12'hFFF && leg % 5 == 1; n_twice += 32'(twice);
    fill = 0; expect_black = 0; from = 0; dense = cpp == 1 && fmt != 5;
    case (kind)
      1: begin                                                // nothing to show
        expect_black = 1;
        case ($urandom % 6)
          0: base = $urandom & 32'h00FFFFFF;                  // chip RAM and the rest of the 24-bit space
          1: base = 32'h57000000 | ($urandom & 24'hFFFFFF);   // the SDRAM board
          2: fmt = $urandom % 2 ? 0 : 7;
          3: base = 32'h80000000 | $urandom;
          4: begin fmt = 5; dense = 1; end                    // 32 bit at a pixel a clock
          default: base = 32'h00000000;
        endcase
        n_black++;
      end
      2: begin fill = 1; fmt = 6; unit = 1; own = 0; width = 12'(w & ~1); end
      default: ;
    endcase
    if (kind == 2) begin w = w & ~1; bpp = 2; act = w * cpp; htot = act + hb; end
    nf[fmt]++;
    rate = 5'(rnd(13, 16));
    rlen = $urandom % 2 ? 5 : htot;                           // short: what was asked before it is still to come
    d0 = dut.unpack.n_dry; r0 = n_read;
    run <= 1; chk = 1;
    if (kind == 3) begin                                      // dry: from row 1 on nothing comes for longer than the FIFO lasts and a little over a row
      vact = 60; from = 0;
      while (!(hy == 7 && hx == 0)) @(posedge clk);
      rate = 0; chk = 0;
      while (dut.unpack.n_dry == d0 && !dut.unpack.missed && hy < 28) @(posedge clk);
      late = dut.unpack.missed ? 2 : 0; d1 = rnd(2, 8);       // missed: it ran dry just at a row's end, and the next has ended too
      dry = dut.unpack.missed || dut.unpack.n_dry != d0;
      if ($urandom % 2) while (late < d1) begin @(posedge clk); late += 32'(line_end); end
      else repeat (rnd(1, htot)) begin @(posedge clk); late += 32'(line_end); end
      n_late += 32'(late >= 2);                               // more rows' ends while the first is waited for
      if (dry && !low) bad("dry, and low is not set");
      rate = 16; from = adv_y + 5 + 2 * late; chk = 1;
      n_dryl += 32'(dry);
      repeat (2 * (vact + 6) * htot) begin @(posedge clk); if (hy == 1) from = 0; end
      d0 = dut.unpack.n_dry;
    end
    repeat (2 * (vact + 6) * htot) @(posedge clk);
    n_full += 32'(off_seen); off_seen = 0;
    if (dut.unpack.n_dry != d0) bad("the FIFO ran dry");
    if (expect_black && n_read != r0) bad("a read for a picture that is not there");
    if (!expect_black && n_read == r0) bad("no read");
    if (errs > 0) $display("leg %0d: kind %0d fmt %0d w %0d cpp %0d hb %0d base %h ddr %h own %0d unit %0d step %0d split %0d twice %0d", leg, kind, fmt, w, cpp, hb, base, ddr, own, unit, $signed(step), split, twice);
    run <= 0; chk = 0; repeat (100) @(posedge clk);
  endtask

  // the eight bars, 100 %, as in any table of BT.601
  localparam int BAR [0:8][0:5] = '{'{235, 128, 128, 255, 255, 255}, '{210, 16, 146, 255, 255, 0}, '{170, 166, 16, 0, 255, 255}, '{145, 54, 34, 0, 255, 0},
    '{106, 202, 222, 255, 0, 255}, '{81, 90, 240, 255, 0, 0}, '{41, 240, 110, 0, 0, 255}, '{16, 128, 128, 0, 0, 0}, '{0, 128, 128, 0, 0, 0}};
  initial begin
    if (!$value$plusargs("legs=%d", legs)) legs = 300;
    aux_on = 1;
    repeat (200) @(posedge clk);
    for (leg = 0; leg < legs && errs == 0; leg++) begin
      fmt = 3'(1 + leg % 6);
      one(leg % 10 == 7 ? 1 : leg % 10 == 3 ? 3 : 0);
    end
    for (int b = 0; b < 9 && errs == 0; b++) begin
      fillw = {8'(BAR[b][0]), 8'(BAR[b][1]), 8'(BAR[b][0]), 8'(BAR[b][2])};
      one(2);
      tol = 2;
      if (far(int'(rgb[23:16]), BAR[b][3]) || far(int'(rgb[15:8]), BAR[b][4]) || far(int'(rgb[7:0]), BAR[b][5])) bad($sformatf("bar %0d (%h): %h", b, fillw, rgb));
      if (b >= 7 && rgb !== 24'd0) bad($sformatf("%h is not black: %h", fillw, rgb));
      leg++;
    end
    if (errs == 0 && n_dryl < legs / 20) bad("too few dry legs");
    if (errs == 0 && n_late < 5) bad("too few legs dry over two row ends");
    if (errs == 0 && n_full < legs * 3 / 4) bad("low is set for good");
    if (errs == 0 && (yn < 10000 || ysum / yn > 0.1 || ysum / yn < -0.1)) bad($sformatf("YUV not rounded: mean error %f", ysum / yn));
    if (errs == 0 && n_past < legs / 50) bad("too few pictures past the card's end");
    if (n_aux < 100) bad("the second reader was not served");
    $display("PIXEL: %0d pictures (8 bit %0d, 16 %0d, 15 %0d, 24 %0d, 32 %0d, YUV %0d, %0d not to be shown, %0d with rows over each other or going up, %0d run dry on purpose, %0d of them over two and more row ends, %0d over the card's end, %0d with long rows, %0d with each row twice), %0d pixels, YUV's mean error %0.3f, %0d lines for the second reader, %0d errors",
             leg, nf[1], nf[2], nf[3], nf[4], nf[5], nf[6], n_black, n_neg, n_dryl, n_late, n_past, n_long, n_twice, pixels, ysum / yn, n_aux, errs);
    $display("PIXEL TB: %s", errs == 0 && pixels > 1000 * legs ? "PASS" : "FAIL");
    $finish;
  end
endmodule
