// Apollo's new pointer (S07) from the CPU's bus to the pixels: honig_port and the scan-out of minimig_virtual_top.v (run.sh
// new_path) with rtg_sprite and eaga_prog in it.  It only carries out a list of commands and writes down what the scaler
// would see; newptr.py makes the list and says from its own model what must be there.
//   W a d / L a d   a word, a long of the CPU through honig_port ($DFFxxx, $DFD000); what is Akiko's goes to the sprite's door
//   B a d           a byte
//   D o d           a word to the driver's window $B80000 + o
//   M clut f16 pw   Akiko's: the driver's format, clocks a fetch - 1
//   S n             wait until Apollo's size n is shown (0: none)
//   T               wait for the start of the next vertical blank
//   Y l             wait for the raster's line l of the frame
//   G               wait until the picture to be written down begins
//   N n             wait n clocks
//   C name w h cpp  write down the next picture that begins, h lines of the raster (cpp 0: clocks a pixel not even), beside what follows
//   E               wait until it is written
//   R               the board's reset
`timescale 1ns / 1ps
module newptr_tb;
  logic clk = 0;
  always #4.4 clk = ~clk;
  logic [1:0] div = 0;
  always @(posedge clk) div <= div + 1;
  logic crst = 0; logic rst_n = 0, reg_we = 0, crtc_we = 0, clut = 0, f16 = 1;
  logic [1:0] spr_we = 0, eg_spr_we = 0;
  logic [3:0] pw = 1;
  logic [7:0] a = 0; logic [15:0] d = 0;
  wire stb, blank, vreq, vacc, vval; wire [23:0] rgb; wire [31:0] vaddr; wire [127:0] vdata; wire [15:0] eg_q;

  // the CPU's port
  logic req = 0, cwe = 0; logic [1:0] csize = 0; logic [31:0] caddr = 0, cdata = 0;
  wire sel, sel_ak, done, eg_we, eg_hold, np_we, np_win; wire [5:1] reg_a; wire [10:6] nt_a; wire [31:0] reg_d; wire [6:1] eg_ra;
  honig_port port (.clk(clk), .reset(rst_n), .req(req), .we(cwe), .size(csize), .addr(caddr), .wdata(cdata), .sel(sel), .done(done), .rd_stb(), .rdata(), .wr_idle(1'b1),
    .reg_we(), .reg_long(), .reg_a(reg_a), .reg_d(reg_d), .reg_busy(1'b0), .reg_q(16'd0), .sel_ak(sel_ak), .eg_we(eg_we), .eg_ra(eg_ra), .eg_hold(eg_hold), .eg_q(eg_q),
    .np_we(np_we), .np_win(np_win), .nt_we(), .nt_a(nt_a), .nt_busy(1'b0), .nt_q(16'd0));

  localparam logic [46:0] BOARDS = {1'b1, 1'b0, 1'b1, 1'b0, 3'b000, 8'h48, 32'd0};     // the card, and the first DDR3 board at $48000000
  path #(.EAGA(1)) u (.CLK_114(clk), .CLK_28(div[1]), .tg68_rst_114(rst_n), .tg68_host_addr(a), .tg68_host_d(d), .spr_we(spr_we), .reg_we(reg_we), .crtc_we(crtc_we),
    .ena_mm(1'b0), .chipset_reset(crst), .rtg_clut(clut), .rtg_16bit(f16), .rtg_ext(1'b0), .rtg_pixelwidth(pw), .hbl(1'b0), .vbl(1'b0), .cpu_boards(BOARDS),
    .eg_we(eg_we), .eg_hold(eg_hold), .eg_ra(eg_ra), .mg_a(reg_a), .mg_d(reg_d), .eg_q(eg_q), .eaga_t_tgl(1'b0), .eaga_t_a(5'd0), .eaga_t_d(16'd0), .eaga_scr(), .eaga_hold(),
    .eg_spr_we(eg_spr_we), .eg_np_we(np_we), .eg_np_win(np_win), .eg_np_a({nt_a, reg_a}), .eg_np_d(reg_d[15:0]),
    .DDR3_VID_REQ_VALID(vreq), .DDR3_VID_REQ_ADDR(vaddr), .DDR3_VID_REQ_ACCEPT(vacc), .DDR3_VID_RESP_VALID(vval), .DDR3_RTG_RESP_RDATA(vdata), .VGA_PIXEL(stb), .rgb(rgb), .blank(blank));
  vid_mem m (.clk(clk), .fill(1'b0), .fillw(0), .rate(5'd16), .vreq(vreq), .vaddr(vaddr), .vaccept(vacc), .vvalid(vval), .vdata(vdata));

  int errs = 0, fo, fi, code, x1, x2, x3, x4; string cmd, name, dir;
  function automatic void bad(input string s); errs++; if (errs <= 12) $display("FAIL %s at %0t", s, $time); endfunction

  task drv(input logic [10:0] o, input logic [15:0] v);     // akiko.vhd's windows
    @(posedge clk); a <= o[7:0]; d <= v;
    reg_we <= o >= 'h100 && o < 'h180; crtc_we <= o >= 'h160 && o < 'h180; spr_we <= {o >= 'h300 && o < 'h400, o >= 'h180 && o < 'h1C0};
    repeat (3) @(posedge clk); reg_we <= 0; crtc_we <= 0; spr_we <= 0; repeat (2) @(posedge clk);
  endtask
  task cpu(input logic [31:0] at, input int n, input logic [31:0] v);
    @(posedge clk); req <= 1; cwe <= 1; csize <= n == 1 ? 0 : n == 2 ? 1 : 2; caddr <= at; cdata <= v;
    @(negedge clk);
    if (sel_ak) begin                                         // Akiko's sequencer: the old pointer's colours and image, words
      automatic logic [31:0] sh = v << (32 - 8 * n), p = at;
      if (n == 1) bad("a byte for Akiko");
      for (int k = 0; k < n; k += 2) begin
        @(posedge clk); a <= p[7:0]; d <= sh[31:16];
        eg_spr_we <= {p[11:6] == 6'b100000, p[11:3] == 9'h074}; repeat (3) @(posedge clk); eg_spr_we <= 0; repeat (2) @(posedge clk);
        p += 2; sh <<= 16;
      end
    end else if (sel) begin
      for (int t = 0; !done && t < 40; t++) @(negedge clk);
      if (!done) bad($sformatf("no answer at %h", at));
    end else begin
      if (at[11:0] < 'h1C0 || at[11:0] > 'h1FF) bad($sformatf("%h goes to the chipset", at));
      repeat (12) @(posedge clk);
    end
    @(posedge clk); req <= 0; @(posedge clk);
  endtask

  // the picture: at each strobe the colour a clock later, as the scaler takes it; and clock by clock: a new colour, the pointer's too,
  // comes always the same number of clocks after the strobe, and black outside
  int w, h, cpp, n, nc, arm = 0, fin = 0, armed = 0, since, ph; logic vb_q = 1, sd = 0; logic [23:0] was;
  bit run = 0;
  always @(posedge clk) begin
    vb_q <= u.rtg_vbl;
    sd   <= stb;
    if (rst_n && blank && rgb != 0) bad($sformatf("%h in the blank", rgb));
    if (armed != arm && !run && vb_q && !u.rtg_vbl) begin run <= 1; armed <= arm; n <= 0; nc <= 0; since <= -1; ph <= -1; end
    else if (run) begin
      if (!blank) begin
        if (cpp != 0 && since >= 0 && rgb != was) begin
          if (ph < 0) ph <= since; else if (since != ph) bad($sformatf("%s: behind pixel %0d the colour changes from %h to %h %0d clocks after the strobe, not %0d", name, n, was, rgb, since, ph));
        end
        was <= rgb; nc <= nc + 1; since <= sd ? 0 : since < 0 ? -1 : since + 1;
      end else since <= -1;
      if (sd && !blank) begin $fwrite(fo, "%06x\n", rgb); n <= n + 1; end
      if (n == w * h && blank) begin
        run <= 0; fin <= fin + 1; $fclose(fo);
        if (cpp != 0 && nc != n * cpp) bad($sformatf("%s: %0d clocks, not %0d", name, nc, n * cpp));
      end
      if (vb_q && u.rtg_vbl && blank && n != w * h && n != 0) begin bad($sformatf("%s: only %0d pixels", name, n)); run <= 0; fin <= fin + 1; $fclose(fo); end
    end
  end

  initial begin
    repeat (20) @(posedge clk); rst_n <= 1; repeat (8) @(posedge clk);
    if (!$value$plusargs("dir=%s", dir)) $fatal;
    fi = $fopen({dir, "/cmd"}, "r"); if (fi == 0) $fatal;
    while ($fscanf(fi, "%s", cmd) == 1) begin
      case (cmd)
        "W": begin code = $fscanf(fi, "%h %h", x1, x2); cpu(x1, 2, x2); end
        "L": begin code = $fscanf(fi, "%h %h", x1, x2); cpu(x1, 4, x2); end
        "B": begin code = $fscanf(fi, "%h %h", x1, x2); cpu(x1, 1, x2); end
        "D": begin code = $fscanf(fi, "%h %h", x1, x2); drv(11'(x1), 16'(x2)); end
        "M": begin code = $fscanf(fi, "%h %h %h", x1, x2, x3); clut <= x1[0]; f16 <= x2[0]; pw <= x3[3:0]; end
        "S": begin code = $fscanf(fi, "%d", x1); while (int'(u.eaga_cur) != x1) @(posedge clk); end
        "T": begin while (u.rtg_vbl) @(posedge clk); while (!u.rtg_vbl) @(posedge clk); repeat (4) @(posedge clk); end
        "Y": begin code = $fscanf(fi, "%d", x1); while (int'(u.eaga_line) != x1) @(posedge clk); end
        "R": begin rst_n <= 0; repeat (40) @(posedge clk); rst_n <= 1; repeat (8) @(posedge clk); end
        "X": begin crst <= 1; repeat (4000) @(posedge clk); crst <= 0; repeat (8) @(posedge clk); end
        "G": while (armed != arm) @(posedge clk);
        "N": begin code = $fscanf(fi, "%d", x1); repeat (x1) @(posedge clk); end
        "C": begin code = $fscanf(fi, "%s %d %d %d", name, w, h, cpp); fo = $fopen({dir, "/", name}, "w"); arm = arm + 1; end
        "E": while (fin != arm) @(posedge clk);
        default: begin bad({"command ", cmd}); $finish; end
      endcase
    end
    $display("NEWPTR: %0d pictures, %0d errors in the clocks", fin, errs);
    $finish;
  end
endmodule
