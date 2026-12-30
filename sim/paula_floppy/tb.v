`timescale 1ns/1ps
module tb;
  reg  clk = 0;
  reg  clk7_en = 0;
  reg  clk7n_en = 0;
  reg  reset = 0;
  reg  ntsc = 0;
  reg  sof = 0;
  reg  enable = 0;
  reg [8:1] reg_address_in = 0;
  reg [15:0] data_in = 0;
  reg  _step = 0;
  reg  direc = 0;
  reg [3:0] _sel = 0;
  reg  side = 0;
  reg  _motor = 0;
  reg  wordsync = 0;
  reg  _scs = 0;
  reg  sdi = 0;
  reg  sck = 0;
  reg [1:0] floppy_drives = 0;
  reg  direct_scs = 0;
  reg  direct_sdi = 0;
  reg  hdd_cmd_req = 0;
  reg  hdd_dat_req = 0;
  reg [15:0] hdd_data_in = 0;
  wire [15:0] data_out, o_data_out;
  wire  dmal, o_dmal;
  wire  dmas, o_dmas;
  wire  _track0, o__track0;
  wire  _change, o__change;
  wire  _ready, o__ready;
  wire  _wprot, o__wprot;
  wire  index, o_index;
  wire  blckint, o_blckint;
  wire  syncint, o_syncint;
  wire  sdo, o_sdo;
  wire  disk_led, o_disk_led;
  wire [2:0] hdd_addr, o_hdd_addr;
  wire [15:0] hdd_data_out, o_hdd_data_out;
  wire  hdd_wr, o_hdd_wr;
  wire  hdd_status_wr, o_hdd_status_wr;
  wire  hdd_data_wr, o_hdd_data_wr;
  wire  hdd_data_rd, o_hdd_data_rd;
  wire  hdd_port, o_hdd_port;
  wire  hdd_xfer_wr, o_hdd_xfer_wr;
  wire  hdd_regs_rd, o_hdd_regs_rd;
  wire [7:0] trackdisp, o_trackdisp;
  wire [13:0] secdisp, o_secdisp;
  wire  floppy_fwr, o_floppy_fwr;
  wire  floppy_frd, o_floppy_frd;
  paula_floppy dut (.clk(clk), .clk7_en(clk7_en), .clk7n_en(clk7n_en), .reset(reset), .ntsc(ntsc), .sof(sof), .enable(enable), .reg_address_in(reg_address_in), .data_in(data_in), .data_out(data_out), .dmal(dmal), .dmas(dmas), ._step(_step), .direc(direc), ._sel(_sel), .side(side), ._motor(_motor), ._track0(_track0), ._change(_change), ._ready(_ready), ._wprot(_wprot), .index(index), .blckint(blckint), .syncint(syncint), .wordsync(wordsync), ._scs(_scs), .sdi(sdi), .sdo(sdo), .sck(sck), .disk_led(disk_led), .floppy_drives(floppy_drives), .direct_scs(direct_scs), .direct_sdi(direct_sdi), .hdd_cmd_req(hdd_cmd_req), .hdd_dat_req(hdd_dat_req), .hdd_addr(hdd_addr), .hdd_data_out(hdd_data_out), .hdd_data_in(hdd_data_in), .hdd_wr(hdd_wr), .hdd_status_wr(hdd_status_wr), .hdd_data_wr(hdd_data_wr), .hdd_data_rd(hdd_data_rd), .hdd_port(hdd_port), .hdd_xfer_wr(hdd_xfer_wr), .hdd_regs_rd(hdd_regs_rd), .trackdisp(trackdisp), .secdisp(secdisp), .floppy_fwr(floppy_fwr), .floppy_frd(floppy_frd));
  old_floppy old (.clk(clk), .clk7_en(clk7_en), .clk7n_en(clk7n_en), .reset(reset), .ntsc(ntsc), .sof(sof), .enable(enable), .reg_address_in(reg_address_in), .data_in(data_in), .data_out(o_data_out), .dmal(o_dmal), .dmas(o_dmas), ._step(_step), .direc(direc), ._sel(_sel), .side(side), ._motor(_motor), ._track0(o__track0), ._change(o__change), ._ready(o__ready), ._wprot(o__wprot), .index(o_index), .blckint(o_blckint), .syncint(o_syncint), .wordsync(wordsync), ._scs(_scs), .sdi(sdi), .sdo(o_sdo), .sck(sck), .disk_led(o_disk_led), .floppy_drives(floppy_drives), .direct_scs(direct_scs), .direct_sdi(direct_sdi), .hdd_cmd_req(hdd_cmd_req), .hdd_dat_req(hdd_dat_req), .hdd_addr(o_hdd_addr), .hdd_data_out(o_hdd_data_out), .hdd_data_in(hdd_data_in), .hdd_wr(o_hdd_wr), .hdd_status_wr(o_hdd_status_wr), .hdd_data_wr(o_hdd_data_wr), .hdd_data_rd(o_hdd_data_rd), .hdd_port(o_hdd_port), .hdd_xfer_wr(o_hdd_xfer_wr), .hdd_regs_rd(o_hdd_regs_rd), .trackdisp(o_trackdisp), .secdisp(o_secdisp), .floppy_fwr(o_floppy_fwr), .floppy_frd(o_floppy_frd));
  wire [255:0] a = {data_out, dmal, dmas, _track0, _change, _ready, _wprot, index, blckint, syncint, sdo, disk_led, hdd_addr, hdd_data_out, hdd_wr, hdd_status_wr, hdd_data_wr, hdd_data_rd, hdd_port, hdd_xfer_wr, hdd_regs_rd, trackdisp, secdisp, floppy_fwr, floppy_frd};
  wire [255:0] b = {o_data_out, o_dmal, o_dmas, o__track0, o__change, o__ready, o__wprot, o_index, o_blckint, o_syncint, o_sdo, o_disk_led, o_hdd_addr, o_hdd_data_out, o_hdd_wr, o_hdd_status_wr, o_hdd_data_wr, o_hdd_data_rd, o_hdd_port, o_hdd_xfer_wr, o_hdd_regs_rd, o_trackdisp, o_secdisp, o_floppy_fwr, o_floppy_frd};

  always #17 clk = ~clk;
  reg [1:0] ph = 0;
  always @(posedge clk) begin ph <= ph + 1; clk7_en <= ph == 0; clk7n_en <= ph == 2; end

  integer seed, bad = 0, nfull = 0, nint = 0, nzero = 0, nwords = 0, n;
  reg lz_d = 1, fu_d = 0, started = 0, stop = 0;
  // the bus: Agnus answers dmal with a transfer (rate changes), the program writes DSKLEN
  reg [7:0] rate = 200; reg lenwr = 0; reg [15:0] lenval;
  always @(posedge clk) if (clk7_en) begin
    data_in <= $random(seed);
    if (lenwr) begin reg_address_in <= 9'h024 >> 1; data_in <= lenval; lenwr <= 0; end
    else if (dmal && ($random(seed) & 255) < rate) reg_address_in <= (dmas ? 9'h026 : 9'h008) >> 1;
    else reg_address_in <= 8'hff;
  end
  always @(negedge clk) if (started) begin
    if (a !== b || dut.lenzero !== (dut.dsklen[13:0] == 0) ||
        dut.fifo_full !== (dut.db1.cnt == 2048)) begin
      if (bad == 0) $display("FAIL seed %0d at %0t: outputs %s, lenzero %b len %h, full %b cnt %0d",
                             n, $time, a === b ? "same" : "differ", dut.lenzero, dut.dsklen, dut.fifo_full, dut.db1.cnt);
      bad = bad + 1;
    end
    if (clk7_en) begin
      if (dut.fifo_full && !fu_d) nfull = nfull + 1;
      if (dut.lenzero && !lz_d) nzero = nzero + 1;
      if (blckint) nint = nint + 1;
      fu_d = dut.fifo_full; lz_d = dut.lenzero;
    end
  end
  // the SPI host: one word, as fast as the synchronisers allow
  task word(input [15:0] w); integer i; begin
    for (i = 15; i >= 0; i = i - 1) begin sdi = w[i]; #40 sck = 1; #40 sck = 0; end
    #400 nwords = nwords + 1;
  end endtask
  task wrlen(input [15:0] v); begin @(posedge clk); lenval = v; lenwr = 1; wait (!lenwr); @(posedge clk); end endtask
  // one disk job: direction, length, bus rate, SPI words sent (more or fewer than the length)
  task job(input wr, input [13:0] len, input [7:0] r, input integer words); integer k; begin
    rate = r;
    wrlen({1'b1, wr, len}); wrlen({1'b1, wr, len});     // armed by the second write
    _scs = 0; #200 word(16'h0000); word(16'h0000);      // cmd_fdd, then the start of the DMA
    word(16'h0000);
    for (k = 0; k < words; k = k + 1) begin
      word($random(seed));
      if (k == 0 && wr) #(20000 * ($random(seed) & 3));
    end
    #2000 _scs = 1; #2000 ;
  end endtask
  integer j, L;
  initial begin
    if (!$value$plusargs("seed=%d", seed)) seed = 1; n = seed;
    enable = 1; _sel = 4'he; _motor = 1; _step = 1; _scs = 1; floppy_drives = 1; reset = 1;
    #3000 @(posedge clk) reset = 0; started = 1; #1000;
    job(1, 14'd2600, 255, 700);                          // write to disk: the FIFO fills up, then drains
    job(1, 14'd2048, 255, 2100);
    job(0, 14'd2300, 0, 2200);                           // read: nobody takes the words, the FIFO fills from the SPI side
    rate = 255; #300000;
    for (j = 0; j < 60; j = j + 1) begin
      L = $random(seed) & 63;
      job($random(seed), L, $random(seed), L + ($random(seed) & 7) - 2 > 0 ? L + ($random(seed) & 7) : 1);
      case ($random(seed) & 7)
        0: wrlen(16'h4000);                              // abort
        1: begin @(posedge clk) reset = 1; #500 @(posedge clk) reset = 0; end
        2: wrlen({2'b11, 14'd0});
        default: ;
      endcase
      #($random(seed) & 8191);
    end
    if (nfull < 3 || nzero < 20 || nint < 8) begin $display("FAIL too little covered"); bad = bad + 1; end
    $display("%s seed %0d: %0d clocks differ; FIFO full %0d times, length reached zero %0d, DSKBLK %0d, %0d SPI words",
             bad ? "FAIL" : "PASS", n, bad, nfull, nzero, nint, nwords);
    $finish;
  end
endmodule
