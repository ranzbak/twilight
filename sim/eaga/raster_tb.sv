// EAGA's raster (eaga_raster.v, S03) with the pixel path behind it, both cut out
// of minimig_virtual_top.v by run.sh, beside the real beam counter of Agnus.  The
// registers of rtl/eaga/eaga_prog.v are the bench's: size, address, modulo, format.
//
// Always checked, against the picture's definition (size and place, not the raster):
//   every pixel at the scaler's tap: colour, W a line, H lines a picture (640x200: 400, each row twice)
//   the address, modulo and format are those at the end of the blank, for a whole picture
//   one vsync and one interrupt a picture; the vsync interval: the chipset's while in step, the table's else
//   in step: the change to and from an Apollo size falls on the chipset's vertical blank
//   hsync 64 clocks, vsync two lines from line 5 on, the line number, the address taken one line before the first pixel
// Beneath every leg but flip lies a driver's screen with everything set that must not reach Apollo's: ON, DISP off, 8 bit,
// a clock a strobe, the extend bit, 32 bit, a split line.
//
//   +test=sizes +from=N +to=M   the sizes, in turn with 313 lines, 312 and both; formats 1 to 6, modulos in turn
//   +test=flip                  a two-buffer program in both orders ("write, wait, draw" and "wait, write, draw") on the
//                               shortest blank and on a small size: no picture may show the buffer being drawn
//   +test=modes +from=N +to=M   steps 0 to 11: PAL, NTSC, DblPAL, a beam that stands still, and back; sizes at any time; the driver's
//                               picture and the chipset's before and after
//   +test=mix                   a program that waits for the blank and then writes a new size, address, modulo and format, or ends:
//                               the picture between (still the old size) is black; begun over a driver's screen, that one shows until then
//   +test=jit                   every third picture of the chipset longer: the raster runs by itself, not in and out of step; then PAL again
//   +test=dual                  pictures a little shorter and longer than PAL's (BEAMCON0): not followed
`timescale 1ns / 1ps
module raster_tb;
  logic clk = 0;
  always #4.4 clk = ~clk;
  logic [1:0] div = 0, c7 = 0;
  logic       cck = 0;
  always @(posedge clk) div <= div + 1;
  wire        clk28 = div[1], clk7_en = c7 == 3;
  always @(posedge clk28) begin c7 <= c7 + 1; if (clk7_en) cck <= !cck; end

  // ---- Agnus's beam counter
  logic [8:1]  ra = 8'hFF;
  logic [15:0] rd = 0;
  logic        creset = 1;
  wire         vbl_int;
  agnus_beamcounter chip (.clk(clk28), .clk7_en(clk7_en), .reset(creset), .cck(cck), .ntsc(1'b0), .aga(1'b1), .ecs(1'b1), .a1k(1'b0), .data_in(rd), .data_out(),
    .reg_address_in(ra), .hpos(), .vpos(), ._hsync(), .hsyncpol(), ._vsync(), .vsyncpol(), ._csync(), .blank(), .vbl(), .vblend(), .eol(), .eof(), .vbl_int(vbl_int),
    .htotal_out(), .harddis_out(), .varbeamen_out(), .rtg_ena(), .hblank_out());
  task cwr(input logic [8:0] adr, input logic [15:0] v);
    @(posedge clk28); while (!clk7_en) @(posedge clk28);
    ra <= adr[8:1]; rd <= v;
    @(posedge clk28); while (!clk7_en) @(posedge clk28);
    ra <= 8'hFF;
  endtask
  typedef enum {LONG, SHORT, LACE, NTSC, DBLPAL, STILL} chip_t;
  chip_t cm = LONG;
  task chipmode(input chip_t m);
    cwr(9'h100, m == LACE ? 16'h0004 : m == STILL ? 16'h0002 : 16'h0000);
    cwr(9'h1DC, m == NTSC ? 16'h0000 : m == DBLPAL ? 16'h00A0 : 16'h0020);
    cwr(9'h1C0, 16'h0079); cwr(9'h1C8, 16'h0270);              // DblPAL: 122 colour clocks, 625 lines
    cwr(9'h02A, m == SHORT ? 16'h0000 : 16'h8000);
    cm = m; @(posedge clk);                                      // pal follows cm
  endtask
  wire pal = cm == LONG || cm == SHORT || cm == LACE;

  // ---- the path
  logic        rst_n = 0, crtc_we = 0, dirty = 0;     // dirty: the driver's screen beneath
  logic [7:0]  a = 0;
  logic [15:0] d = 0, modulo = 0;
  logic [4:0]  size = 0;
  logic [31:0] base = 32'h40000000;
  logic [2:0]  fmt = 2;
  wire         stb, blank, vreq, vacc, vval;
  wire [23:0]  rgb;
  wire [31:0]  vaddr;
  wire [127:0] vdata;
  path #(.EAGA(1)) u (.CLK_114(clk), .CLK_28(clk28), .tg68_rst_114(rst_n), .tg68_host_addr(a), .tg68_host_d(d), .spr_we(2'b00), .reg_we(crtc_we && a[7:5] == 0), .crtc_we(crtc_we && a[7:5] == 3),
    .ena_mm(1'b0), .rtg_clut(dirty), .rtg_16bit(1'b1), .rtg_ext(dirty), .rtg_pixelwidth(dirty ? 4'd0 : 4'd3), .hbl(1'b0), .vbl(vbl_int),
    .eaga_size(size), .eaga_base(base), .eaga_modulo(modulo), .e_fmt(fmt),
    .DDR3_VID_REQ_VALID(vreq), .DDR3_VID_REQ_ADDR(vaddr), .DDR3_VID_REQ_ACCEPT(vacc), .DDR3_VID_RESP_VALID(vval), .DDR3_RTG_RESP_RDATA(vdata), .VGA_PIXEL(stb), .rgb(rgb), .blank(blank));
  vid_mem m (.clk(clk), .fill(1'b0), .fillw(0), .rate(5'd16), .vreq(vreq), .vaddr(vaddr), .vaccept(vacc), .vvalid(vval), .vdata(vdata));
  task wr(input logic [7:0] o, input logic [15:0] v);
    @(posedge clk); a <= o; d <= v; crtc_we <= 1;
    repeat (2) @(posedge clk);
    crtc_we <= 0; repeat (2) @(posedge clk);
  endtask

  int errs = 0;
  string where = "";
  function automatic void bad(input string s);
    errs++;
    if (errs <= 12) $display("FAIL %s: %s at %0t", where, s, $time);
  endfunction

  // ---- Apollo's sizes
  localparam int SW [0:21] = '{640, 320, 320, 320, 640, 640, 640, 960, 480, 304, 1280, 640, 800, 1024, 720, 848, 640, 1920, 1280, 1280, 1440, 720};
  localparam int SH [0:21] = '{480, 200, 240, 256, 400, 480, 512, 540, 270, 224, 720, 360, 600, 768, 576, 480, 400, 1080, 1024, 800, 900, 405};
  function automatic int bpp(input logic [2:0] f); return f == 1 ? 1 : f == 4 ? 3 : f == 5 ? 4 : 2; endfunction

  // ---- the picture as it should be: what the registers held at the end of the blank
  logic [4:0]  cur = 0;
  logic [31:0] pbase = 0;
  logic [15:0] pmod = 0;
  logic [2:0]  pfmt = 0;
  int          x = 0, y = 0, pics = 0, pixels = 0, cuts = 0;
  logic [3:0]  ends = 0;
  logic        lastl = 0, sd = 0, tk = 0, hbq = 1, vbq = 1, whole = 0, ended = 0, mixed = 0;
  int          blacks = 0, dpix = 0;
  logic        drv_chk = 0;                                     // cur 0: the driver's own screen is checked too
  function automatic logic [23:0] want(input int px, input int py);
    logic [27:0] p = 28'(pbase + 32'((py >> (cur == 16)) * (SW[cur] * bpp(pfmt) + int'($signed(pmod))) + px * bpp(pfmt)));
    logic [7:0] b [0:3];
    if (mixed || (pfmt == 5 && (cur == 17 || cur == 18 || cur == 20))) return 24'd0;     // of two modes; 32 bit at a clock a pixel
    p[27:24] = 4'hF;
    for (int k = 0; k < 4; k++) b[k] = m.pat(p + 28'(k));
    case (pfmt)
      1: return {b[0], ~b[0], b[0][3:0], b[0][7:4]};
      2: return {b[0][7:3], b[0][7:5], b[0][2:0], b[1][7:5], b[0][2:1], b[1][4:0], b[1][4:2]};
      3: return {b[0][6:2], b[0][6:4], b[0][1:0], b[1][7:5], b[0][1:0], b[1][7], b[1][4:0], b[1][4:2]};
      4: return {b[0], b[1], b[2]};
      5: return {b[1], b[2], b[3]};
      default: begin                                           // YUV, BT.601 (as pixel_tb)
        int iy, iu, iv; real yy, uu, vv;
        iy = b[0]; iu = m.pat({p[27:2], 2'd1}); iv = m.pat({p[27:2], 2'd3});
        yy = (iy - 16) / 219.0; uu = (iu - 128) / 224.0; vv = (iv - 128) / 224.0;
        return {c8(255.0 * (yy + 1.402 * vv)), c8(255.0 * (yy - (0.299 * 1.402 * vv + 0.114 * 1.772 * uu) / 0.587)), c8(255.0 * (yy + 1.772 * uu))};
      end
    endcase
  endfunction
  function automatic logic [7:0] c8(input real v); return v < 0.0 ? 8'd0 : v > 255.0 ? 8'd255 : 8'(int'(v)); endfunction
  function automatic logic differs(input logic [23:0] p, input logic [23:0] q);      // YUV: one off is rounding
    int e;
    if (^p === 1'bx) return 1;
    for (int k = 0; k < 24; k += 8) begin
      e = int'({24'd0, p[k +: 8]}) - int'({24'd0, q[k +: 8]});
      if (pfmt == 6 && !mixed ? e > 1 || e < -1 : e != 0) return 1;
    end
    return 0;
  endfunction
  wire  in_step = u.g_raster.myraster.follow && u.g_raster.myraster.want;
  logic follow_new = 0, fq = 0;
  wire  cut_ok = follow_new || (in_step && !fq);
  always @(posedge clk) begin
    sd  <= stb;
    tk  <= u.eaga_take;
    hbq <= u.crtc_hblank;
    vbq <= u.crtc_vblank;
    if (tk && !u.eaga_take) begin pbase = base; pmod = modulo; pfmt = fmt; whole = 1; mixed = size != u.eaga_cur && u.eaga_cur != 0; blacks += mixed;
      if (u.eaga_cur == 0) begin pbase = 32'h40000000; pmod = 0; pfmt = 2; whole = drv_chk; end end
    if (sd && (cur != 0 || drv_chk)) begin
      if (cur != 0) pixels++; else if (whole && size != 0) dpix++;
      // (a program that ends while the raster runs by itself: its very last pixel is behind the switch to the chipset's picture,
      // or to the driver's, whose extend bit adds a black one)
      if (whole && !ended && !(cur != 0 && u.eaga_cur == 0 && x >= SW[cur] - 1 && y == SH[cur] - 1) && differs(rgb, want(x, y)))
        bad($sformatf("size %0d fmt %0d line %0d pixel %0d: %h, expect %h", cur, pfmt, y, x, rgb, want(x, y)));
      x++;
    end
    // the last pixel of a line is through 4 clocks after its end
    ends <= {ends[2:0], u.crtc_hblank && !hbq && !vbq};
    if (ends[0]) lastl = u.crtc_vblank;
    if (ends[3] && (cur != 0 || drv_chk)) begin
      if (x != SW[cur] && cur != 0 && !(u.eaga_cur == 0 && y == SH[cur] - 1 && x >= SW[cur] - 2)) begin if (cut_ok) cuts++; else bad($sformatf("size %0d: a line of %0d pixels", cur, x)); end
      x = 0; y++;
      if (lastl) begin
        if (y != SH[cur] && cur != 0) begin if (cut_ok) cuts++; else bad($sformatf("size %0d: %0d lines", cur, y)); end
        else if (cur != 0) pics++;
        y = 0; cur = u.eaga_cur; whole = 0;
      end
    end
    else if (u.crtc_vblank && !vbq && hbq) begin               // put in step between two lines of a picture: no line end
      if (y != 0 && cur != 0) begin if (cut_ok) cuts++; else bad($sformatf("size %0d: %0d lines", cur, y)); end
      x = 0; y = 0; cur = u.eaga_cur; whole = 0;
    end
    else if (u.crtc_vblank && vbq && ends == 0 && cur != u.eaga_cur) begin cur = u.eaga_cur; x = 0; y = 0; end
  end

  // ---- vsyncs, interrupts, the chipset's pulse
  int   t = 0, tv = -1, tp = -1000000, n_odd = 0, ival = 0, irqs = 0, vss = 0, n_lock = 0, plen = 0;
  logic vsq = 0, irqq = 0, pq = 0, strict = 0;
  logic [4:0] cq = 0;
  function automatic int own(input logic [4:0] n);             // the table's picture, from the raster itself
    return (int'(u.g_raster.myraster.ht) + 1) * (int'(u.g_raster.myraster.vt) + 1);
  endfunction
  always @(posedge clk) begin
    t <= t + 1;
    pq <= vbl_int; vsq <= u.crtc_vs; irqq <= u.crtc_irq; fq <= in_step; cq <= u.eaga_cur;
    if (vbl_int && !pq) begin plen = t - tp; tp = t; end
    if (in_step && !fq) begin follow_new = 1; n_lock++; end              // the raster was just put in step: one cut picture
    if (tk && !u.eaga_take) begin
      follow_new = 0;
      if (strict && in_step && t - tp < (u.eaga_cur == 17 ? 50000 : 60000)) bad("the address was taken too early");
    end
    if (u.eaga_cur != cq && strict && in_step && t - tp > 8) bad($sformatf("size %0d to %0d %0d clocks after the chipset's vertical blank", cq, u.eaga_cur, t - tp));
    if (u.crtc_irq && !irqq) irqs++;
    if (u.crtc_vs && !vsq && u.eaga_cur != 0) begin
      ival = t - tv; tv = t; vss++;
      if (vss > 1) begin
        if (irqs != 1) begin if (strict) bad($sformatf("%0d interrupts between two vsyncs", irqs)); end
        if (in_step ? ival != 2266368 && ival != 2273632 : ival != own(cur)) begin
          n_odd++;
          if (strict) $display("odd: %0d clocks, in step %0d, size %0d, %0d after the pulse, at %0t", ival, in_step, cur, t - tp, $time);
        end
      end
      irqs = 0;
    end
    if (u.eaga_cur == 0) vss = 0;
  end
  // the raster's own signals, seen from outside
  int   hst = 0, vst = 0, lno = 0, tkt = -1;
  logic stq = 0, hsq = 0, hsx = 1, vsx = 1, blq = 1;
  always @(posedge clk) begin
    stq <= u.g_raster.myraster.start; hsq <= u.crtc_hs; blq <= u.rtg_blank;
    if (stq) begin lno = 0; hsx = 1; vsx = 1; tkt = -1; end else if (u.crtc_hblank && !hbq) lno++;
    if (u.crtc_hs && !hsq) begin hst = t; hsx = 0; end
    if (u.crtc_vs && !vsq) begin vst = t; vsx = 0; end
    if (tk && !u.eaga_take) tkt = t;
    if (u.eaga_cur != 0) begin
      if (u.eaga_line !== 12'(lno)) bad($sformatf("line %0d, says %0d", lno, u.eaga_line));
      if (!u.crtc_hs && hsq && !hsx && t - hst != 64) bad($sformatf("an hsync of %0d clocks", t - hst));
      if (u.crtc_vs && !vsq && lno != 5) bad($sformatf("the vsync begins in line %0d", lno));
      if (!u.crtc_vs && vsq && !vsx && t - vst != 2 * (int'(u.g_raster.myraster.ht) + 1)) bad($sformatf("a vsync of %0d clocks", t - vst));
      if (!u.rtg_blank && blq && tkt >= 0) begin
        if (t - tkt != int'(u.g_raster.myraster.ht) + 1) bad($sformatf("the address taken %0d clocks before the picture", t - tkt));
        tkt = -1;
      end
    end
  end
  // the driver's interrupt, acknowledged at once
  logic ack = 0;
  always @(posedge clk) if (ack && u.crtc_irq) begin repeat (100) @(posedge clk); wr(8'h7E, 0); end

  function automatic int rnd(input int lo, input int hi); return lo + $urandom % (hi - lo + 1); endfunction
  task pulse; @(posedge vbl_int); endtask
  task pulses(input int n); repeat (n) pulse; endtask
  task steady(input int n, input string s);                    // n pictures without any irregularity
    int o, c, p;
    where = s;
    o = n_odd; c = cuts; p = pics;
    strict = 1;
    if (pal) pulses(n); else repeat (n) @(posedge u.crtc_vs);
    repeat (200000) @(posedge clk);
    strict = 0;
    if (n_odd != o) bad($sformatf("%0d vsyncs at a wrong distance, the last %0d", n_odd - o, ival));
    if (cuts != c) bad("a cut picture");
    if (size != 0 && pics - p < n - 1) bad($sformatf("%0d pictures in %0d", pics - p, n));
    if (size != 0 && u.eaga_cur != size) bad("the size is not shown");
    if (size != 0 && in_step != pal) bad(pal ? "not in step" : "in step");
    $display("%0s: %0d pictures, %0d pixels, %0d errors", s, pics, pixels, errs); $fflush;
  endtask

  // ---- a program with two buffers
  logic [31:0] buf_ [0:1];
  int   drawing = -1, n_flip = 0, seen_new = 0;
  logic watch = 0;
  always @(posedge clk) if (watch && stb && cur != 0 && drawing >= 0 && pbase == buf_[drawing]) begin bad("the buffer shown is being drawn"); watch = 0; end
  task flips(input logic wait_first, input int n);
    int b = 0;
    watch = 1;
    repeat (n) begin
      drawing = -1;                                            // drawn: ready
      repeat (rnd(1, 1500000)) @(posedge clk);
      if (wait_first) begin pulse; repeat (rnd(200, 60000)) @(posedge clk); end   // interrupt latency, up to 0.5 ms
      b = 1 - b; base = buf_[b];
      if (!wait_first) pulse;
      repeat (20) @(posedge clk);
      drawing = 1 - b; n_flip++;
      repeat (rnd(200000, 2200000)) @(posedge clk);
    end
    drawing = -1; watch = 0;
  endtask

  string test = "sizes";
  int from = 1, to = 21, o, c;
  logic drv_on = 0;
  task pick(input int n);                                      // a format the size can show, 16 bit and others in turn
    logic [2:0] f;
    case (n % 6) 0: f = 6; 1: f = 3; 2: f = 4; 3: f = 5; 4: f = 2; default: f = 1; endcase
    fmt = f; modulo = n % 3 == 0 ? 16'd0 : n % 3 == 1 ? 16'(4 * rnd(1, 500)) : 16'(-4 * rnd(1, 60));
    base = 32'h40100000 + ($urandom % 32'h200000 & (f == 1 || f == 4 ? 32'hFFFFFFFF : 32'hFFFFFFFC));
  endtask
  task under;                                                  // the driver's screen beneath, 640x480; all of it must stay beneath
    wr(8'h68, 16'd4383); wr(8'h6A, 16'd1823); wr(8'h6C, 16'd64); wr(8'h6E, 16'd320);
    wr(8'h70, 16'd516); wr(8'h72, 16'd36); wr(8'h74, 16'd12); wr(8'h76, 16'd17);
    wr(8'h00, 0); wr(8'h02, 0); wr(8'h06, 16'd4); wr(8'h08, 16'd1280); wr(8'h0A, 16'd640); wr(8'h0C, 16'd50); wr(8'h0E, 16'h20); wr(8'h10, 0);
    wr(8'h7A, 0); dirty = 1;
  endtask
  task chip_early(input chip_t m); pulse; chipmode(m); endtask // in the chipset's first lines: no picture of an odd length (VPOSW sets the line)
  initial begin
    void'($value$plusargs("test=%s", test));
    void'($value$plusargs("from=%d", from));
    void'($value$plusargs("to=%d", to));
    repeat (200) @(posedge clk);
    creset = 0; rst_n = 1;
    cwr(9'h02C, 0); cwr(9'h02A, 0);
    repeat (200) @(posedge clk);
    chipmode(LONG);
    wr(8'h7C, 1); ack = 1;
    if (test != "flip") under;
    if (test != "modes") pulses(11);                           // in step from the first size on
    if (test == "sizes") begin
      wr(8'h78, 1);
      for (int n = from; n <= to; n++) begin
        repeat (rnd(100000, 2000000)) @(posedge clk);
        pick(n); size = 5'(n);
        chip_early(n % 2 ? LONG : SHORT); pulses(2);
        steady(2, $sformatf("size %0d, %0s", n, cm.name()));
        repeat (rnd(100000, 2000000)) @(posedge clk);             // another format under a running picture; 8 bit in every size
        fmt = fmt == 1 ? 3'd2 : 3'd1; base[1:0] = 0;
        chip_early(LACE); pulses(2);
        steady(2, $sformatf("size %0d, %0s", n, cm.name()));
        if (n == 17 || n == 18 || n == 20) begin fmt = 5; pulses(1); steady(1, $sformatf("size %0d, 32 bit", n)); end
      end
    end else if (test == "flip") begin
      buf_[0] = 32'h40100000; buf_[1] = 32'h40600000;
      base = buf_[0]; fmt = 2; modulo = 0;
      for (int k = 0; k < 4; k++) begin
        size = k[1] ? 5'd2 : 5'd10; chip_early(k[0] ? SHORT : LONG); pulses(2);
        where = $sformatf("flips, size %0d, %0s", size, cm.name());
        flips(0, 5); flips(1, 5);
      end
      if (n_flip != 40) bad("flips missing");
    end else if (test == "mix") begin
      // the driver's own screen, 16 bit from the card's start
      wr(8'h06, 0); wr(8'h0C, 16'hFFF); wr(8'h7A, 1); wr(8'h78, 1); dirty = 0;
      pulses(2); drv_chk = 1; pulses(2);
      for (int k = 0; k < 4; k++) begin
        // one longer frame of the driver's raster, which ran beside the chipset's: its blank is half a picture before the pulse
        wr(8'h70, 16'd800); @(posedge u.crtc_vblank); wr(8'h70, 16'd516);
        @(posedge u.crtc_vblank) repeat (rnd(20, k[0] ? 100000 : 4000)) @(posedge clk);          // in the driver's blank, before its address is taken and after
        c = k == 0 ? 5 : k == 1 ? 18 : k == 2 ? 9 : 12;
        pick(c); size = 5'(c); where = $sformatf("size %0d begun over a P96 screen", c);
        pulses(3); steady(1, where);
        c = 1 + (c + 6) % 21;
        pulse; repeat (rnd(20, 60000)) @(posedge clk);
        pick(c); size = 5'(c); where = $sformatf("size %0d written in the blank", c);
        pulses(2); steady(1, where);
        pulse; repeat (rnd(20, 60000)) @(posedge clk);
        where = "ended in the blank"; pick(k); size = 0;
        pulse; repeat (10) @(posedge clk);
        if (u.eaga_cur != 0) bad("Apollo's picture is still there");
        pulses(2);
      end
      if (blacks != 8) bad($sformatf("%0d black pictures, not 8", blacks));
      if (dpix < 100000) bad($sformatf("only %0d pixels of the driver's screen with a size waiting", dpix));
    end else if (test == "jit") begin
      pick(10); size = 10; pulses(2); steady(1, "size 10");
      where = "every third picture longer"; o = n_lock;
      for (int k = 0; k < 24; k++) begin
        pulse;
        if (k % 3 == 0) begin repeat (7264 * 20) @(posedge clk); cwr(9'h02C, 16'd17 << 8); end   // VHPOSW: back to line 17
      end
      if (n_lock != o) bad($sformatf("in and out of step %0d times", n_lock - o));
      pulses(11); steady(2, "PAL again");
      if (n_lock != o + 1) bad("not once back into step");
    end else if (test == "dual") begin
      pick(10); size = 10;
      for (int k = 0; k < 3; k++) begin
        automatic int l = k == 0 ? 532 : k == 1 ? 311 : 314, cc = k == 0 ? 133 : 227;    // k 0: 2264192 clocks, between two rasters of the table
        cwr(9'h100, 0); cwr(9'h1DC, 16'h00A0); cwr(9'h1C0, 16'(cc - 1)); cwr(9'h1C8, 16'(l - 1)); cwr(9'h02A, 0);
        cm = DBLPAL; pulses(11);
        steady(2, $sformatf("%0d lines of %0d", l, cc));
        if (plen != l * cc * 32) bad($sformatf("the chipset's picture has %0d clocks", plen));
      end
    end else begin
      // the driver's picture shown from half way on
      pulses(1);
      void'($urandom(from));
      for (int k = from; k <= to; k++) begin
        automatic chip_t cmn;
        case (k) 0: cmn = LONG; 1: cmn = NTSC; 2: cmn = LACE; 3: cmn = DBLPAL; 4: cmn = SHORT; 5: cmn = STILL; 6: cmn = LONG; default: cmn = chip_t'($urandom % 6); endcase
        if (k == from) begin pick(5); size = 5; end
        repeat (rnd(1000, 2000000)) @(posedge clk);
        where = $sformatf("%0s to %0s", cm.name(), cmn.name());
        o = n_odd; c = cuts;
        chipmode(cmn);
        if (pal) pulses(11); else repeat (cm == NTSC ? 10 : 3) @(posedge u.crtc_vs);
        if (k > from && n_odd - o > (pal ? 2 : 0)) bad($sformatf("%0d vsyncs at a wrong distance", n_odd - o));
        if (cuts - c > 2) bad($sformatf("%0d cuts", cuts - c));     // a line and the lines of one picture
        steady(2, $sformatf("%0s after a change", cm.name()));
        if (k % 3 == 1) begin wr(8'h78, 16'(k[0])); drv_on = k[0]; end                                   // the driver's picture on, under the program's
        if (k % 3 == 2) begin                                       // the program ends, another begins
          where = "size 0";
          repeat (rnd(1000, 2000000)) @(posedge clk);
          size = 0;
          if (pal) begin pulse; repeat (10) @(posedge clk); end else @(posedge u.crtc_vblank) repeat (10) @(posedge clk);
          if (u.eaga_cur != 0) bad("Apollo's picture is still there");
          if (u.crtc_on != drv_on) bad("ON");
          repeat (rnd(1000, 5000000)) @(posedge clk);
          size = 5'(rnd(1, 21)); pick(int'(size));
          if (pal) pulses(3); else repeat (3) @(posedge u.crtc_vs);
          steady(1, $sformatf("size %0d begun in %0s", size, cm.name()));
        end
      end
      ended = 1; rst_n = 0; repeat (4) @(posedge clk);
      if (u.crtc_on) bad("shown after a reset");
    end
    $display("RASTER: %s: %0d whole pictures, %0d pixels, %0d cut, %0d black, %0d flips, %0d errors", test, pics, pixels, cuts, blacks, n_flip, errs);
    $display("RASTER TB: %s", errs == 0 && pics >= (test == "sizes" ? 8 * (to - from + 1) : test == "flip" ? 40 : 8) && pixels > 1000000 ? "PASS" : "FAIL");
    $finish;
  end
endmodule
