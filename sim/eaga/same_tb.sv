// The old scan-out (EAGA = 0) and EAGA's (1) side by side, both cut out of
// minimig_virtual_top.v by run.sh with the glue around them (strobes, blanks,
// colour registers): same registers, same raster, own DDR3 each.  Random
// pictures as today's driver sets them: 8, 15, 16 and 32 bit, any clocks a
// pixel, any even start, any stride, a split line, words = 0 (an old driver),
// the CRTC's raster and the chipset's (DUAL, with the extend bit).
//
// Compared: the pixel strobe on every clock; the colour where the scaler samples
// it (one clock after the strobe, pal_to_hd_upsample RTG_STB_LAT); in 8, 15 and
// 16 bit the colour on every clock but the row's last, which is a pixel past the
// row, not sampled (the old path shows the next row's first word there).
`timescale 1ns / 1ps
module same_tb;
  logic clk = 0;
  always #4.4 clk = ~clk;
  logic [1:0] div = 0;
  always @(posedge clk) div <= div + 1;

  logic        rst_n = 0, we = 0, crtc_we = 0, ena_mm = 0, clut = 0, f16 = 0, ext = 0, hbl = 1, vbl = 1;
  logic [7:0]  a = 0;
  logic [15:0] d = 0;
  logic [3:0]  pw = 0;
  logic [4:0]  rate = 16;
  wire         stb [0:1], blank [0:1];
  wire [23:0]  rgb [0:1];
  wire         vreq [0:1], vacc [0:1], vval [0:1];
  wire [31:0]  vaddr [0:1];
  wire [127:0] vdata [0:1];
  for (genvar i = 0; i < 2; i++) begin : p
    path #(.EAGA(i)) u (
      .CLK_114(clk), .CLK_28(div[1]), .tg68_rst_114(rst_n), .tg68_host_addr(a), .tg68_host_d(d), .reg_we(we), .crtc_we(crtc_we),
      .ena_mm(ena_mm), .rtg_clut(clut), .rtg_16bit(f16), .rtg_ext(ext), .rtg_pixelwidth(pw), .hbl(hbl), .vbl(vbl),
      .DDR3_VID_REQ_VALID(vreq[i]), .DDR3_VID_REQ_ADDR(vaddr[i]), .DDR3_VID_REQ_ACCEPT(vacc[i]), .DDR3_VID_RESP_VALID(vval[i]),
      .DDR3_RTG_RESP_RDATA(vdata[i]), .VGA_PIXEL(stb[i]), .rgb(rgb[i]), .blank(blank[i]));
    vid_mem m (.clk(clk), .fill(1'b0), .fillw(0), .rate(rate), .vreq(vreq[i]), .vaddr(vaddr[i]), .vaccept(vacc[i]), .vvalid(vval[i]), .vdata(vdata[i]));
    always @(posedge clk) if (vreq[i] && vacc[i] && vaddr[i][27:24] != 4'hF) begin errs++; $display("FAIL %0d: a read outside the card, %h", i, vaddr[i]); end
  end

  int  errs = 0, pixels = 0, clocks = 0, lines = 0, leg = 0, colours = 0;
  logic on = 0, all = 0, sd = 0, diff = 0;
  logic [23:0] was = 0;
  always @(posedge clk) begin
    sd <= stb[0];
    diff <= rgb[0] !== rgb[1];
    if (on) begin
      clocks++;
      if (stb[0] !== stb[1]) bad("strobe");
      if (sd && !blank[0]) begin
        pixels++;
        if (rgb[0] !== was) colours++;
        was = rgb[0];
        if (rgb[0] !== rgb[1]) bad("pixel");
      end
      if (all && diff && !blank[0]) bad("clock");
    end
  end
  function void bad(input string what);
    errs++;
    if (errs <= 20) $display("FAIL leg %0d %s: old %h, EAGA %h at %0t", leg, what, rgb[0], rgb[1], $time);
  endfunction

  task wr(input logic [7:0] o, input logic [15:0] v);
    @(posedge clk); a <= o; d <= v; we <= 1; crtc_we <= o >= 8'h60;
    repeat (2) @(posedge clk);
    we <= 0; crtc_we <= 0; repeat (2) @(posedge clk);
  endtask
  // the chipset's blanks (DUAL); a line starts with its blank, as rtg_crtc's
  int hx = 0, hy = 0, act = 0, htot = 100, vact = 8, vtot = 12;
  always @(posedge clk) begin
    if (hx >= htot - 1) begin hx <= 0; hy <= hy >= vtot - 1 ? 0 : hy + 1; end else hx <= hx + 1;
    hbl <= !(hx >= htot - act && hx < htot - ext);        // with the extend bit the blank comes a clock early
    vbl <= hy >= vact;
  end

  function int rnd(input int lo, input int hi); return lo + $urandom % (hi - lo + 1); endfunction
  int fmt, cpp, w, words, start, sbase, stride, split, hb, dual, legs, n8 = 0, n15 = 0, n16 = 0, n32 = 0, nst = 0, ndual = 0, nsplit = 0;
  initial begin
    if (!$value$plusargs("legs=%d", legs)) legs = 200;
    repeat (20) @(posedge clk);
    rst_n <= 1;
    for (leg = 0; leg < legs; leg++) begin
      on = 0;
      wr(8'h78, 0); ena_mm <= 0;
      fmt  = leg % 4;                                          // 8, 15, 16, 32 bit
      cpp  = fmt == 0 || fmt == 3 ? rnd(2, 6) : rnd(1, 5);     // clocks a strobe (8 bit: two pixels)
      dual = leg % 8 >= 4 && leg % 3 == 0;
      w    = rnd(16, 200);                                     // strobes a row
      words = w * (fmt == 3 ? 2 : 1);
      start = ($urandom & 24'hFFFFFE) % 24'hF00000;
      sbase = ($urandom & 24'hFFFFFE) % 24'hF00000;
      stride = leg % 5 == 0 ? words * 2 : (words * 2 + 2 * rnd(0, 300));
      vact  = rnd(8, 14);
      split = leg % 7 == 3 ? rnd(0, vact) : 4095;
      nst += leg % 11 == 5; nsplit += split != 4095; ndual += dual;
      case (fmt) 0: n8++; 1: n15++; 2: n16++; default: n32++; endcase
      clut <= fmt == 0; f16 <= fmt == 2; pw <= 4'(cpp - 1);
      hb   = rnd(94, 200);
      vtot = vact + 6;
      act  = w * cpp; htot = act + hb;
      ext <= dual && leg % 2 == 1;
      wr(8'h00, 16'h0100 | start[23:16]); wr(8'h02, start[15:0]);
      wr(8'h06, fmt == 3 ? 4 : fmt == 2);
      wr(8'h08, stride);
      wr(8'h0A, leg % 11 == 5 ? 0 : words);
      wr(8'h0C, split); wr(8'h0E, sbase[23:16]); wr(8'h10, sbase[15:0]);
      wr(8'h68, htot - 1); wr(8'h6A, hb - 1); wr(8'h6C, 10); wr(8'h6E, 30);
      wr(8'h70, vtot - 1); wr(8'h72, vtot - vact - 1); wr(8'h74, 1); wr(8'h76, 2);
      if (dual) ena_mm <= 1; else wr(8'h78, 1);
      rate = 5'(rnd(12, 16));
      repeat (htot * vtot * 2) @(posedge clk);                 // it settles
      all = fmt != 3; on = 1;
      repeat (htot * vtot * 2) @(posedge clk);
      if (errs > 0) begin
        $display("leg %0d: fmt %0d, %0d clocks, %0d strobes, start %h, stride %0d, words %0d, split %0d, dual %0d, ext %0d: %0d errors",
                 leg, fmt, cpp, w, start, stride, leg % 11 == 5 ? 0 : words, split, dual, ext, errs);
        break;
      end
    end
    $display("SAME: %0d pictures (8 bit %0d, 15 %0d, 16 %0d, 32 %0d; %0d without words, %0d split, %0d on the chipset's raster), %0d pixels, %0d changes of colour, %0d clocks, %0d errors",
             leg, n8, n15, n16, n32, nst, nsplit, ndual, pixels, colours, clocks, errs);
    $display("SAME TB: %s", errs == 0 && pixels > 1000 * legs && colours > pixels / 2 ? "PASS" : "FAIL");
    $finish;
  end
endmodule
