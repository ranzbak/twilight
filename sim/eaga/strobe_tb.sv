// The scan-out of minimig_virtual_top.v (EAGA = 0 and 1, cut out by run.sh, with the mouse sprite) in the P96 modes of
// amiga_sw/rtg/Picasso96Settings.txt, registers as minimig.card SetCrtc writes them, read where the scaler samples it:
// one clock after the strobe (pal_to_hd_upsample RTG_STB_LAT).  Pixel x of a row holds x.  Every row must give each
// pixel once and in order, none lost at its ends, the sprite's colour on exactly the pixels it covers, and black on
// every clock outside the picture.  Frames are shortened to 40 rows.
`timescale 1ns / 1ps
module strobe_tb;
  logic clk = 0;
  always #4.4 clk = ~clk;
  logic [1:0] div = 0;
  always @(posedge clk) div <= div + 1;
  logic rst_n = 0, we = 0, crtc_we = 0, clut = 0, f16 = 0, meas = 0;
  logic [1:0] swe = 0;
  logic [7:0] a = 0; logic [15:0] d = 0; logic [3:0] pw = 0;
  wire stb [0:1], blank [0:1], vreq [0:1]; wire [23:0] rgb [0:1]; wire [31:0] vaddr [0:1];
  int w = 1280, h = 32, fmt = 0, cpr = 0, sx = 0, sy = 0, errs = 0, modes = 0, tot = 0, totspr = 0;
  localparam logic [23:0] SPR = 24'h2B_2B_2B;                  // not a colour of any picture here

  function logic [7:0] mem(input int off);                     // the picture's bytes: pixel x is x
    int x; x = off % (w * (fmt == 32 ? 4 : fmt == 8 ? 1 : 2)) / (fmt == 32 ? 4 : fmt == 8 ? 1 : 2);
    case (fmt)
      8:       return 8'(x);
      32:      return off % 4 == 0 ? 8'h00 : off % 4 == 1 ? 8'(x >> 8) : off % 4 == 2 ? 8'(x) : 8'h5A;
      default: return off % 2 == 0 ? 8'(x >> 8) : 8'(x);
    endcase
  endfunction
  function logic [23:0] want(input int x, input int y);
    if (x >= sx && x < sx + 32 && y >= sy && y < sy + 32) return SPR;
    case (fmt)
      8:       return {8'(x), ~8'(x), x[3:0], x[7:4]};        // run.sh's palette
      32:      return {8'(x >> 8), 8'(x), 8'h5A};
      default: return {x[15:11], x[15:13], x[10:5], x[10:9], x[4:0], x[4:2]};
    endcase
  endfunction

  for (genvar i = 0; i < 2; i++) begin : p
    logic vv = 0; logic [127:0] vd; logic [27:4] q [0:31]; int due [0:31]; int wp = 0, rp = 0, t = 0;
    wire acc = vreq[i] && wp - rp < 11;
    path #(.EAGA(i)) u (.CLK_114(clk), .CLK_28(div[1]), .tg68_rst_114(rst_n), .tg68_host_addr(a), .tg68_host_d(d), .spr_we(swe), .reg_we(we), .crtc_we(crtc_we),
      .ena_mm(1'b0), .rtg_clut(clut), .rtg_16bit(f16), .rtg_ext(1'b0), .rtg_pixelwidth(pw), .hbl(1'b1), .vbl(1'b1),
      .DDR3_VID_REQ_VALID(vreq[i]), .DDR3_VID_REQ_ADDR(vaddr[i]), .DDR3_VID_REQ_ACCEPT(acc), .DDR3_VID_RESP_VALID(vv),
      .DDR3_RTG_RESP_RDATA(vd), .VGA_PIXEL(stb[i]), .rgb(rgb[i]), .blank(blank[i]));
    // the DDR3 (vid_mem.sv's byte order): a line 20 clocks later, one in four clocks
    always @(posedge clk) begin
      t <= t + 1; vv <= 0;
      if (acc) begin q[wp % 32] <= vaddr[i][27:4]; due[wp % 32] <= t + 20; wp <= wp + 1; end
      if (rp < wp && t >= due[rp % 32] && t % 4 == 0) begin vv <= 1; rp <= rp + 1; end
    end
    always @(negedge clk) if (vv) for (int k = 0; k < 16; k++)
      vd[16 * (k / 2) + (k % 2 ? 0 : 8) +: 8] <= mem(int'({q[(rp - 1) % 32][23:4], 4'(k)}));

    logic sd = 0, hb1 = 1, hb2 = 1, hb3 = 1; int n = 0, y = 0;
    always @(posedge clk) begin
      sd <= stb[i];
      {hb3, hb2, hb1} <= {hb2, hb1, u.rtg_blank};              // hb3: outside the picture at the colour register
      if (meas) begin
        if (hb3 && rgb[i] !== 24'd0) bad(i, "a colour in the blank", n, y, rgb[i], 24'd0);
        if (sd) begin
          if (hb3) bad(i, "a sample outside the picture", n, y, rgb[i], 24'd0);
          else if (rgb[i] !== want(n, y)) bad(i, "pixel", n, y, rgb[i], want(n, y));
          if (rgb[i] === SPR) totspr++;
          n = n + 1; tot++;
        end else if (hb3 && n != 0 && !u.rtg_clut_stb) begin   // the row is over
          if (n != w) bad(i, "pixels in the row", n, y, 0, 24'(w));
          n = 0; y = y + 1;
        end
      end else begin n = 0; y = 0; end
    end
  end
  function void bad(input int i, input string what, input int x, input int y, input logic [23:0] got, exp);
    errs++; if (errs <= 12) $display("FAIL EAGA %0d, %0d bit, %0d x2 clocks a pixel, sprite at %0d, %0d: %s at %0d, %0d: %h, want %h", i, fmt, cpr, sx, sy, what, x, y, got, exp);
  endfunction

  task wr(input logic [7:0] o, input logic [15:0] v, input logic [1:0] s = 0);
    @(posedge clk); a <= o; d <= v; swe <= s; we <= s == 0; crtc_we <= s == 0 && o >= 8'h60;
    repeat (2) @(posedge clk); we <= 0; crtc_we <= 0; swe <= 0; repeat (2) @(posedge clk);
  endtask
  task mode(input int depth, wd, ht, hss, hsz, cw);
    int lc, vt, h0, h1, words;
    fmt = depth; w = wd; cpr = (cw + 1) * (depth == 8 ? 1 : 2); lc = ht * cpr / 2; vt = h + 8;
    h0 = (hss < 0 ? 0 : hss) * cpr / 2; h1 = h0 + hsz * cpr / 2; if (h1 >= lc) h1 -= lc;
    words = depth == 8 ? wd / 2 : depth == 32 ? wd * 2 : wd;
    clut <= depth == 8; f16 <= 1; pw <= 4'(cw);
    wr(8'h78, 0); repeat (3000) @(posedge clk);
    wr(8'h00, 16'h0100); wr(8'h02, 0); wr(8'h06, depth == 32 ? 4 : 1); wr(8'h08, 16'(words * 2)); wr(8'h0A, 16'(words)); wr(8'h0C, 4095);
    wr(8'h68, 16'(lc - 1)); wr(8'h6A, 16'(lc - wd * cpr / 2 - 1)); wr(8'h6C, 16'(h0)); wr(8'h6E, 16'(h1));
    wr(8'h70, 16'(vt - 2)); wr(8'h72, 16'(vt - 2 - h)); wr(8'h74, 1); wr(8'h76, 3); wr(8'h78, 1);
    for (int k = 0; k < 4; k++) begin                          // left edge, middle, right edge, the whole picture's corner
      sx = k == 0 ? -5 : k == 1 ? wd / 2 - 3 : k == 2 ? wd - 9 : 0; sy = k == 0 ? 3 : k == 1 ? -4 : k == 2 ? h - 7 : 0;
      wr(8'h80, 16'(sx), 1); wr(8'h82, 16'(sy), 1); wr(8'h84, 1, 1); wr(8'h86, 0, 1);
      repeat (k == 0 ? 2 : 0) begin wait (p[0].u.rtg_frame_n); wait (!p[0].u.rtg_frame_n); end
      repeat (lc / 2) @(posedge clk);
      meas = 1; wait (p[0].u.rtg_frame_n); wait (!p[0].u.rtg_frame_n);
      repeat (8) @(posedge clk);                               // the last row's end
      if (p[0].y != h || p[1].y != h) bad(0, "rows", 0, p[0].y, 24'(p[1].y), 24'(h));
      meas = 0;
    end
    modes++; if ($test$plusargs("v")) $display("mode %0d bit %0d, %0d errors", fmt, w, errs);
  endtask

  int fd, dep, wd, ht, hss, hsz, cw;
  initial begin
    repeat (20) @(posedge clk); rst_n <= 1; repeat (8) @(posedge clk);
    for (int r = 0; r < 128; r++) wr(8'(2 * r), 16'hFFFF, 2);  // the image: colour 3 all over
    wr(8'h90, 16'(SPR[23:16]), 1); wr(8'h92, SPR[15:0], 1);
    fd = $fopen("build/modes.txt", "r");
    while ($fscanf(fd, "%d %d %d %d %d %d\n", dep, wd, ht, hss, hsz, cw) == 6) mode(dep, wd, ht, hss, hsz, cw);
    $display("STROBE: %0d modes, %0d samples, %0d of them the sprite's, %0d errors", modes, tot, totspr, errs);
    $display("STROBE TB: %s", errs == 0 && modes >= 30 && totspr > 1000 * modes ? "PASS" : "FAIL");
    $finish;
  end
endmodule
