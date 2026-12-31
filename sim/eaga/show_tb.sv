// EAGA's registers (rtl/eaga/eaga_prog.v) with the raster and the pixel path behind them, as minimig_virtual_top.v joins
// them (cut out by run.sh): each step writes what a program, the Copper and the P96 driver write and compares every
// pixel of a whole picture.  The rules themselves are regs_tb.sv's, the sizes raster_tb.sv's.
`timescale 1ns / 1ps
module show_tb;
  logic clk = 0;
  always #4.4 clk = ~clk;
  logic [1:0] div = 0;
  always @(posedge clk) div <= div + 1;
  logic rst_n = 0, we = 0, crtc_we = 0, clut = 0, f16 = 1, eg_we = 0, tgl = 0, vbl = 0, ext = 0;
  logic [3:0] pw = 1;
  logic [7:0] a = 0; logic [15:0] d = 0, td = 0; logic [5:1] ea = 0, ta = 0; logic [31:0] ed = 0;
  wire stb, blank, vreq, vacc, vval, scr, hold; wire [23:0] rgb; wire [31:0] vaddr; wire [127:0] vdata; wire [15:0] q;
  localparam logic [46:0] BOARDS = {1'b1, 1'b0, 1'b1, 1'b0, 3'b000, 8'h48, 32'd0};     // the card, and the first DDR3 board at $48000000
  path #(.EAGA(1)) u (.CLK_114(clk), .CLK_28(div[1]), .tg68_rst_114(rst_n), .tg68_host_addr(a), .tg68_host_d(d), .spr_we(2'b00), .reg_we(we), .crtc_we(crtc_we),
    .ena_mm(1'b0), .rtg_clut(clut), .rtg_16bit(f16), .rtg_ext(ext), .rtg_pixelwidth(pw), .hbl(1'b0), .vbl(vbl), .cpu_boards(BOARDS),
    .eg_we(eg_we), .eg_hold(1'b0), .eg_ra(6'd0), .mg_a(ea), .mg_d(ed), .eg_q(q), .eaga_t_tgl(tgl), .eaga_t_a(ta), .eaga_t_d(td), .eaga_scr(scr), .eaga_hold(hold),
    .DDR3_VID_REQ_VALID(vreq), .DDR3_VID_REQ_ADDR(vaddr), .DDR3_VID_REQ_ACCEPT(vacc), .DDR3_VID_RESP_VALID(vval), .DDR3_RTG_RESP_RDATA(vdata), .VGA_PIXEL(stb), .rgb(rgb), .blank(blank));
  vid_mem m (.clk(clk), .fill(1'b0), .fillw(0), .rate(5'd16), .vreq(vreq), .vaddr(vaddr), .vaccept(vacc), .vvalid(vval), .vdata(vdata));

  int errs = 0, pixels = 0, steps = 0;
  string where = "";
  function automatic void bad(input string s); errs++; if (errs <= 12) $display("FAIL %s: %s at %0t", where, s, $time); endfunction

  // the driver's window, a program's store, the Copper's (a new word at most every fourth clock)
  task drv(input logic [7:0] o, input logic [15:0] v);
    @(posedge clk); a <= o; d <= v; we <= 1; crtc_we <= o >= 8'h60; repeat (3) @(posedge clk); we <= 0; crtc_we <= 0; repeat (3) @(posedge clk);
  endtask
  logic copper = 0;
  task prg(input logic [8:0] r, input logic [15:0] v);
    @(posedge clk);
    if (copper) begin ta <= r[5:1]; td <= v; tgl <= !tgl; end else begin ea <= r[5:1]; ed <= {16'hDEAD, v}; eg_we <= 1; end
    @(posedge clk); eg_we <= 0; repeat (6) @(posedge clk);
  endtask
  task adr(input logic [31:0] v); prg(9'h1EC, v[31:16]); prg(9'h1EE, v[15:0]); endtask

  // ---- the picture: where, which format, bytes from row to row, its size
  logic [31:0] base; logic [2:0] fmt; int step, w, h, x, y, split; logic [31:0] sbase;
  function automatic logic [23:0] want(); return colour(base, fmt, split); endfunction
  function automatic logic [23:0] colour(input logic [31:0] base, input logic [2:0] fmt, input int split);
    logic [31:0] b0; logic [27:0] p; logic [7:0] b [0:3];
    b0 = y >= split ? sbase + (y - split) * step : base + y * step;
    b0 += x * (fmt == 1 ? 1 : fmt == 5 ? 4 : fmt == 4 ? 3 : 2);
    p = b0[31:24] == 8'h40 ? {4'hF, b0[23:0]} : {4'(b0[31:24] - 8'h48), b0[23:0]};
    for (int k = 0; k < 4; k++) b[k] = m.pat(p + 28'(k));
    case (fmt)
      1: return {b[0], ~b[0], b[0][3:0], b[0][7:4]};             // run.sh's palette
      2: return {b[0][7:3], b[0][7:5], b[0][2:0], b[1][7:5], b[0][2:1], b[1][4:0], b[1][4:2]};
      3: return {b[0][6:2], b[0][6:4], b[0][1:0], b[1][7:5], b[0][1:0], b[1][7], b[1][4:0], b[1][4:2]};
      4: return {b[0], b[1], b[2]};
      5: return {b[1], b[2], b[3]};
      default: return 24'd0;
    endcase
  endfunction
  localparam int A = 32'h40123450, B = 32'h40345678, F = 32'h49876540, S = 32'h40600000;
  int dstep = 800, dfmt = 2, dsplit = 4095;
  task settle(input int n); while (int'(u.eaga_cur) != n) @(posedge clk); endtask
  // look at a whole picture: the address, format and row distance; own: Apollo's size 1, 10 or 18, else the driver's 320 x 40
  task look(input string s, input logic [31:0] at, input int f, input int st, input int own = 0, input int sp = 4095);
    int n, sd; where = s; base = at; fmt = 3'(f); step = st; w = own >= 10 ? 1280 : 320; h = own == 18 ? 1024 : own == 10 ? 720 : own ? 200 : 40; split = sp; sbase = S;
    settle(own);                                                 // (a size changes with the chipset's vertical blank)
    repeat (own != 0 ? 1 : 2) begin wait (u.rtg_frame_n); wait (!u.rtg_frame_n); end
    if (int'(u.eaga_cur) != own) bad($sformatf("size %0d shown", u.eaga_cur));
    if (!u.crtc_on || !scr) bad("no RTG picture");
    if (hold != (use_f(at))) bad("hold");
    repeat (8) @(posedge clk);
    x = 0; y = 0; n = 0; sd = 0;
    for (int e = 0; e < 8; e += int'(n != 0 && !u.rtg_frame_n)) begin
      @(posedge clk);
      if (sd != 0) begin
        if (rgb !== want()) bad($sformatf("line %0d pixel %0d: %h, must be %h", y, x, rgb, want()));
        n++; x++; if (x == w) begin x = 0; y++; end
      end
      sd = stb && (own != 0 || !hb2);                           // (the driver's rtg_ext gives one strobe behind a row, black)
    end
    if (n != w * h) bad($sformatf("%0d pixels", n));
    pixels += n; steps++; $display("%-46s %h format %0d: %0d pixels, %0d errors", s, at, f, n, errs); $fflush;
  endtask
  // a write in the clocks around the end of eaga_take: the next picture is wholly the one before (0) or wholly the one after (1), format 0: black
  int t = 0, tf = 0, period = 0, late = 0, got [0:1] = '{0, 0};
  logic tk = 0;
  always @(posedge clk) begin
    t <= t + 1; tk <= u.eaga_take; if (tk && !u.eaga_take) begin period <= t - tf; tf <= t; end
    if (int'(u.eaga_late) > late) late <= int'(u.eaga_late);      // the most it was lengthened
  end
  task aim(input int k); int at; @(negedge u.eaga_take); repeat (4) @(posedge clk); at = tf + period + k; while (t < at) @(posedge clk); endtask
  task either(input string s, input int k, input logic [31:0] a0, input int f0, input int s0, input logic [31:0] a1, input int f1, input int s1, input int own = 0);
    int e0, e1, n; where = $sformatf("%s, %0d", s, k); w = 320; h = own ? 200 : 40; x = 0; y = 0; n = 0; e0 = 0; e1 = 0;
    repeat (30) @(posedge clk);
    for (int e = 0; e < 8; e += int'(n != 0 && !u.rtg_frame_n)) begin
      logic sd; sd = stb && (own != 0 || !hb2);
      @(posedge clk);
      if (sd) begin
        if (rgb !== colour(a0, 3'(f0), s0)) e0++;
        if (rgb !== colour(a1, 3'(f1), s1)) e1++;
        n++; x++; if (x == w) begin x = 0; y++; end
      end
    end
    if (n != w * h) bad($sformatf("%0d pixels", n));
    if (e0 != 0 && e1 != 0) bad($sformatf("a mixed picture: %0d pixels are not the one before, %0d not the one after", e0, e1));
    else got[e1 == 0]++;
    if ($test$plusargs("v")) begin $display("%s: %0d, %0d wrong, take %0d clocks longer, clock %0d", where, e0, e1, late, t); $fflush; end
    pixels += n;
  endtask
  // a CPU, a Copper and the driver that write without a pause until the take is n clocks late (n > 16: on and on)
  logic [4:0] cq = 0;
  always @(posedge clk) begin cq <= u.eaga_cur; if (cq != u.eaga_cur && $test$plusargs("v")) begin $display("size %0d to %0d at clock %0d, asked for %0d", cq, u.eaga_cur, t, u.eaga_size); $fflush; end end
  task flood(input int n); logic lo; lo = 0;
    @(posedge u.eaga_take);
    fork
      while (n > 16 ? !u.rtg_frame_n : int'(u.eaga_late) < n) begin
        @(posedge clk); ea <= lo ? 5'h17 : 5'h16; ed <= lo ? 32'(F[15:0]) : 32'(F[31:16]); lo = !lo; eg_we <= 1; @(posedge clk); eg_we <= 0;
      end
      while (!u.rtg_frame_n && (n > 16 || int'(u.eaga_late) < n)) begin @(posedge clk); ta <= 5'h13; td <= 0; tgl <= !tgl; repeat (3) @(posedge clk); end
    join
    eg_we <= 0;
  endtask
  function automatic logic use_f(input logic [31:0] at); return at[31:24] != 8'h40; endfunction
  logic hb1 = 1, hb2 = 1;
  always @(posedge clk) {hb2, hb1} <= {hb1, u.rtg_blank};

  task p96(input logic [31:0] at, input int f, input int sp = 4095);      // SetGC, SetPanning, SetSwitch as minimig.card does them
    dfmt = f; clut <= f == 1; f16 <= f != 3; pw <= f == 1 ? 4'd3 : 4'd1; dsplit = sp;
    drv(8'h78, 0); repeat (3000) @(posedge clk);
    drv(8'h06, f == 5 ? 4 : 1); drv(8'h08, 16'(dstep)); drv(8'h0A, 16'(f == 1 ? 160 : f == 5 ? 640 : 320)); drv(8'h0C, 16'(sp));
    drv(8'h0E, 16'(S >> 16)); drv(8'h10, 16'(S));
    drv(8'h68, 799); drv(8'h6A, 16'(799 - (f == 5 ? 640 : f == 1 ? 640 : 640))); drv(8'h6C, 8); drv(8'h6E, 40);
    drv(8'h70, 47); drv(8'h72, 7); drv(8'h74, 1); drv(8'h76, 3);
    pan(at); drv(8'h7A, 1); drv(8'h78, 1);
  endtask
  task pan(input logic [31:0] at); drv(8'h00, {8'd0, at[23:16]}); drv(8'h02, at[15:0]); endtask

  initial forever begin vbl = 1; repeat (3000) @(posedge clk); vbl = 0; repeat (2273632 - 3000) @(posedge clk); end
  initial begin repeat (2273632 + 100) @(posedge clk); u.g_raster.myraster.goods = 3'd7; end      // (in step from the third pulse on, not the ninth)
  initial begin
    repeat (20) @(posedge clk); rst_n <= 1; repeat (8) @(posedge clk);
    for (int c = 0; c < 2; c++) begin
      copper = c[0];
      p96(A, 2);                       look("P96, 16 bit", A, 2, 800);
      step = 800; sbase = S; drv(8'h0C, 17); repeat (2) aim(0);
      for (int k = -9; k < 4; k++) begin
        pan(A); prg(9'h1F4, 0); prg(9'h1EC, F[31:16]);
        aim(k); prg(9'h1EE, F[15:0]);  either("a program's address", k, A, 2, 17, F, 2, 4095);
        aim(k); prg(9'h1F4, 16'h0001); either("its format", k, F, 2, 4095, F, 1, 4095);
        aim(k); drv(8'h02, A[15:0]);   either("P96 pans", k, F, 1, 4095, A, 2, 17);
      end
      if (got[0] < 6 || got[1] < 6) bad("the writes were not around the end of eaga_take");
      $display("around the end of eaga_take: %0d pictures before, %0d after, %0d errors", got[0], got[1], errs); $fflush;
      for (int k = -9; k < 4 && !copper; k += 4) begin
        pan(A); prg(9'h1EC, F[31:16]); prg(9'h1EE, F[15:0]); prg(9'h1F4, 16'h0001);
        aim(k); prg(9'h1F4, 16'h0102); either("a program's size, the driver's picture first", k, F, 1, 4095, A, 2, 17);
        prg(9'h1F4, 0); settle(0); aim(0); aim(0);
      end
      p96(A, 2);
      adr(B);                          look("a program's address alone", B, 2, 800);
      prg(9'h1F4, 16'h0002);           look("... with a format of size 0 (RiVA)", B, 2, 800);
      prg(9'h1F4, 16'h0003);           look("... another", B, 3, 800);
      prg(9'h1F4, 16'h0001);           look("... 8 bit over 16 bit", B, 1, 800);
      adr(F);                          look("... in Fast RAM", F, 1, 800);
      prg(9'h1F4, 16'h0002);           look("... in 16 bit", F, 2, 800);
      pan(A + 32'h1000);               look("P96 pans", A + 32'h1000, 2, 800);
      p96(A, 2, 17);                   look("P96 with a lower half", A, 2, 800, 0, 17);
      adr(B);                          look("a program over it", B, 2, 800);
      adr(32'h00100000);               look("its address in chip RAM", A, 2, 800, 0, 17);
      if (copper) break;                                         // (an Apollo size takes 2.3 million clocks a picture)
      prg(9'h1E6, 16'd40); adr(B); prg(9'h1F4, 16'h0102); look("Apollo's 320x200 over P96", B, 2, 680, 1);
      adr(F); prg(9'h1F4, 16'h0101);   look("... 8 bit, in Fast RAM", F, 1, 360, 1);
      prg(9'h1F4, 16'h0105); prg(9'h1E6, -16'sd80); look("... 32 bit, modulo below 0", F, 5, 1200, 1);
      prg(9'h1F4, 16'h0000);           look("... ends, the driver's screen again", A, 2, 800, 0, 17);
      ext = 1; p96(A, 1, 17);          look("P96, 8 bit, a lower half, rtg_ext", A, 1, 800, 0, 17);
      prg(9'h1E6, 16'd40); adr(F); prg(9'h1F4, 16'h0102); look("Apollo's 320x200 over it", F, 2, 680, 1);
      drv(8'h7A, 0); prg(9'h1F4, 16'h0101); look("... 8 bit, P96's display off", F, 1, 360, 1);
      prg(9'h1E6, 0); step = 320;
      for (int k = -5; k < 2; k += 3) begin
        adr(F); prg(9'h1F4, 16'h0101); settle(1); aim(0);       // (its end has forgotten the address)
        aim(k); prg(9'h1F4, 16'h0000); either("the program ends", k, F, 1, 4095, F, 0, 4095, 1);
      end
      adr(F); late = 0; for (int f = 4; f < 6; f++) begin
        prg(9'h1F4, f == 4 ? 16'h1204 : 16'h0A05); settle(f == 4 ? 18 : 10); wait (u.rtg_frame_n);
        fork flood(6); look("the largest pictures, the take some 10 clocks longer", F, f, f == 4 ? 3840 : 5120, f == 4 ? 18 : 10); join
      end
      if (late < 8 || late > 14) bad($sformatf("%0d clocks longer", late));
      prg(9'h1F4, 16'h0101); settle(1); wait (u.rtg_frame_n);
      flood(17); if (late > 16) bad($sformatf("%0d clocks longer", late)); step = 320; either("writes on and on", 0, F, 0, 4095, F, 0, 4095, 1);
      ext = 0; prg(9'h1F4, 16'h0000); prg(9'h1E6, -16'sd80);
      p96(A, 1);                       look("P96, 8 bit", A, 1, 800);
      adr(B);                          look("a program over it", B, 1, 800);
      drv(8'h78, 0); adr(F);
      prg(9'h1F4, 16'h0102);           look("no P96 screen, 320x200", F, 2, 560, 1);
      prg(9'h1F4, 16'h0000); where = "the end"; settle(0); repeat (100) @(posedge clk);
      if (u.crtc_on || scr || hold) bad("the chipset is not shown");
    end
    $display("SHOW: %0d pictures, %0d pixels, %0d errors", steps, pixels, errs);
    $display("SHOW TB: %s", errs == 0 && steps == 34 ? "PASS" : "FAIL");
    $finish;
  end
  initial begin #3s; $display("FAIL time"); $display("SHOW TB: FAIL"); $finish; end
endmodule
