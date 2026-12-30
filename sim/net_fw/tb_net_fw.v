// The network card's firmware on the real host CPU: rv_hostcpu + hostcache + the SDRAM model of sim/host_bridge, the
// bridge's state machine (host_bridge.vhd) and cfide's handshake in Verilog, and a model of the card (net-contract.md
// sections 1, 2 and 6) with an Amiga that keeps the descriptor rings full and a PC that sends a file at the line's speed.
// Counts instructions and clocks inside the interrupt handler and the time an event waits.  Not a test of the RTL card.
// +LINE=<hex bytes> +NBOOT=<bytes to send before the change of speed> +SLAT= +SJIT= +TXN=<frames the Amiga sends>
// +TXLEN= +HW=<extra clk_28 cycles of a card access> +MS=<length> +FILL=<byte in all transmitted data> +FLOOD=<see run.py>
`timescale 1ns/1ps
module tb_net_fw;
  reg clk = 0;
  always #4.409 clk = ~clk;
  reg rst_n = 0;
  integer cyc = 0;
  always @(posedge clk) begin cyc <= cyc + 1; if (cyc == 8) rst_n <= 1; end

  wire [31:2] addr;  wire [31:0] q;  wire [3:0] sel;  wire wr, req;
  reg  ack = 0;  reg [31:0] d;  reg irq = 0;
  rv_hostcpu cpu (.clk(clk), .reset_n(rst_n), .addr(addr), .q(q), .sel(sel), .wr(wr), .req(req), .ack(ack), .d(d),
    .irq_ext(irq), .irq_timer(1'b0), .irq_soft(1'b0), .jtag_tck(1'b0), .jtag_tms(1'b1), .jtag_tdi(1'b0), .jtag_tdo());

  // ---- bridge
  reg [31:0] rom [0:2047];
  reg [1023:0] f;
  initial begin
    if ($value$plusargs("ROM=%s", f)) $readmemh(f, rom);
  end
  localparam WAITING = 0, ROMS = 1, HW = 2, RAM = 3, REL = 4;
  reg [2:0] st = WAITING;
  reg cache_req = 0, hw_req = 0, hw_ack = 0;
  reg [31:0] rom_q;  reg [15:0] hw_q;
  wire [31:0] cache_q;  wire cache_ack, ram_req, ram_ack;  wire [15:0] ram_d;
  always @(posedge clk) begin
    ack <= 0;
    rom_q <= rom[addr[12:2]];
    if (!rst_n) st <= WAITING;
    else case (st)
      WAITING: if (req && !ack) begin
        if (addr[23]) begin hw_req <= 1; st <= HW; end
        else if (addr[22:13] == 0) st <= ROMS;
        else begin cache_req <= 1; st <= RAM; end
      end
      ROMS: begin
        d <= rom_q; ack <= 1; st <= WAITING;
        if (wr) begin
          if (sel[0]) rom[addr[12:2]][31:24] <= q[31:24];
          if (sel[1]) rom[addr[12:2]][23:16] <= q[23:16];
          if (sel[2]) rom[addr[12:2]][15:8]  <= q[15:8];
          if (sel[3]) rom[addr[12:2]][7:0]   <= q[7:0];
        end
      end
      RAM: if (cache_ack) begin cache_req <= 0; d <= cache_q; ack <= 1; st <= WAITING; end
      HW:  if (hw_ack) begin d <= {16'h0, hw_q}; hw_req <= 0; ack <= 1; st <= REL; end
      default: if (!hw_ack) st <= WAITING;
    endcase
  end
  hostcache cache (.sysclk(clk), .reset_n(rst_n), .a(addr[24:2]), .q(cache_q), .req(cache_req), .wr(wr), .ack(cache_ack),
    .sdram_d(ram_d), .sdram_req(ram_req), .sdram_ack(ram_ack));
  sdram_host_model sdram (.clk(clk), .ram_req(ram_req), .ram_ack(ram_ack), .ram_d(ram_d), .addr({9'd0, addr[22:2]}), .q(q),
    .sel(sel), .wr(wr), .rst_n(rst_n));

  // ---- cfide's handshake: ack is a clk_28 register
  integer hwx = 0, hwn = 0;
  initial if ($value$plusargs("HW=%d", hwx)) ;
  reg hw_d = 0;
  wire go = hw_req && !hw_d;               // one clock per access
  always @(posedge clk) begin
    hw_d <= hw_req;
    if (cyc[1:0] == 0) begin
      if (!hw_req) begin hw_ack <= 0; hwn <= 0; end
      else if (hw_d) begin hwn <= hwn + 1; if (hwn >= hwx) hw_ack <= 1; end
    end
  end

  // ---- the card
  reg [15:0] ram [0:16383];
  reg [15:0] csr0 = 4;  reg [4:0] ev = 0;  reg [2:0] irqen = 0;  reg [11:0] mark = 4095, ucfg = 0;
  reg [7:0] rxf [0:4095], txf [0:2047];
  reg [12:0] rxw = 0, rxr = 0;  reg [11:0] txw = 0, txr = 0;
  integer idle = 0, lost = 0;
  wire [12:0] rxl = rxw - rxr;
  wire [11:0] txl = txw - txr;
  wire [2:0] pend = {txl < 1024, rxl >= {1'b0, mark} || (idle > 2 && rxl != 0), ev != 0};
  reg [15:0] mask = 0, mode = 0;
  reg in_h = 0;
  wire net_irq = |(pend & irqen);
  always @(posedge clk) if (cyc[1:0] == 0) irq <= net_irq && mask[5];
  wire [15:0] csr0r = csr0 | (|csr0[14:11] ? 16'h8000 : 0) | (|{csr0[14], csr0[12:8]} ? 16'h80 : 0);
  wire netsel = !addr[20];

  // timing of the handler: a write to 0xFFFFFF90 (1 = in, 0 = out), 0xFFFFFF94: numbers for the report, F8: end
  integer in0 = 0, ins0 = 0, ins = 0, h_n = 0, h_cyc = 0, h_ins = 0, h_max = 0, hw0 = 0, hwc = 0, h_hw = 0, sdw0 = 0, h_sdw = 0,
          sdr0 = 0, h_sdr = 0, h_maxins = 0;
  integer lp_n = 0, lp_s = 0, lp_e = 0, lp_min = 1 << 30, lp_gap = 0;     // the main loop: passes, begin and end of one, its work, the longest gap
  // TIMER: 5.805 ms a count as on the board while measuring, before that 40 times as fast
  reg [15:0] ticks = 0;  integer tc = 0;
  always @(posedge clk) begin tc <= tc + 1; if (tc >= (meas ? 658240 : 16384) - 1) begin tc <= 0; ticks <= ticks + 1; end end
  integer t_event = 0, w_event = 0, t_rx = 0, w_rx = 0, t_td = 0, w_td = 0, tx_done = 0, rx_done = 0;

  always @(posedge clk) begin
    if (go) begin
      hwc <= hwc + 1;
      if (netsel && !addr[16]) begin
        if (wr) ram[addr[15:2]] <= q[15:0];
        hw_q <= ram[addr[15:2]];
      end else if (netsel) begin
        case ({addr[7:2], 2'b00})
          8'h00: hw_q <= 16'hA265;
          8'h04: hw_q <= {11'd0, ev};
          8'h08: hw_q <= csr0r;
          8'h24: hw_q <= {7'd0, rxl != 0, rxf[rxr[11:0]]};
          8'h28: hw_q <= {rxf[rxr[11:0]], rxf[rxr[11:0] + 12'd1]};
          8'h2C: hw_q <= {3'd0, rxl};
          8'h30: hw_q <= {txl != 0 || tx_bits != 0, 3'd0, 12'd2048 - txl};
          8'h38: hw_q <= lost[15:0];
          default: hw_q <= 0;
        endcase
        if (wr) case ({addr[7:2], 2'b00})
          8'h04: begin
            ev = ev & ~((ev[2] | ev[4]) ? q[4:0] & 5'h14 : q[4:0]);  // contract 6.8
            if (q[3]) begin if (cyc - t_event > w_event) w_event <= cyc - t_event; end
          end
          8'h08: if (!ev[2] && !ev[4]) begin
            csr0 = csr0 | q[15:0];
          end
          8'h0C: if (!ev[2] && !ev[4]) csr0 = csr0 & ~q[15:0];
          8'h24: begin txf[txw[10:0]] <= q[7:0]; txw <= txw + 1; end
          8'h28: begin txf[txw[10:0]] <= q[15:8]; txf[txw[10:0] + 11'd1] <= q[7:0]; txw <= txw + 2; end
          8'h34: ucfg <= q[11:0];
          8'h3C: irqen <= q[2:0];
          8'h44: mark <= q[11:0];
          default: ;
        endcase
        if (!wr && addr[7:2] == 6'h09 && rxl != 0) rxr = rxr + 1;
        if (!wr && addr[7:2] == 6'h0A) rxr = rxr + 2;
      end else begin
        hw_q <= 0;
        case ({addr[7:2], 2'b00})
          8'h30: hw_q <= net_irq && mask[5] ? 16'h20 : 16'h0;
          8'h34: begin hw_q <= mask; if (wr) mask <= q[15:0]; end
          8'h3C: begin hw_q <= mode; if (wr) mode <= q[15:0]; end
          8'hD0: hw_q <= ticks;
          8'hF0: $write("%c", q[7:0]);
          8'h90: begin hw_q <= meas; if (wr) begin
            in_h <= q[0] && meas;
            if (q[0]) begin in0 <= cyc; ins0 <= ins; hw0 <= hwc; sdw0 <= sdram.n_wr; sdr0 <= sdram.n_rd; end
            else if (meas) begin
              h_n <= h_n + 1; h_cyc <= h_cyc + cyc - in0; h_ins <= h_ins + ins - ins0; h_hw <= h_hw + hwc - hw0;
              h_sdw <= h_sdw + sdram.n_wr - sdw0; h_sdr <= h_sdr + sdram.n_rd - sdr0;
              if (cyc - in0 > h_max) h_max <= cyc - in0;
              if (ins - ins0 > h_maxins) h_maxins <= ins - ins0;
            end
          end end
          8'h94: if (wr && meas) begin
            if (q[0]) lp_s <= cyc;
            else begin
              if (lp_s != 0) begin lp_n <= lp_n + 1; if (cyc - lp_s < lp_min) lp_min <= cyc - lp_s; end
              if (lp_e != 0 && cyc - lp_e > lp_gap) lp_gap <= cyc - lp_e;
              lp_e <= cyc;
            end
          end
          default: ;
        endcase
      end
    end
    // the PC's bytes and the Amiga's CSR0 writes, below
    if (rx_stb) begin
      if (rxl == 4096) lost <= lost + 1;
      else begin rxf[rxw[11:0]] <= rx_byte; rxw = rxw + 1; end
    end
    if (am_stb) begin
      csr0 = (csr0 & ~16'h40 & ~(am_v & 16'h7F00)) | (am_v & 16'h40);
      ev = ev | {1'b0, am_v[3], 1'b0, am_v[1:0]};
    end
    if (fl_stb && fl_v[2]) begin
      if (!csr0[2]) csr0 = 4;
      ev = (ev & 5'h10) | 5'h04;
    end else if (fl_stb) ev = ev | {1'b0, fl_v[3], 1'b0, fl_v[1:0]};
    if (tx_pop) txr <= txr + 1;
  end

  // ---- an Amiga gone wild
  integer flood = 0, fi = 0;  reg fl_stb = 0;  reg [15:0] fl_v = 0;
  initial if ($value$plusargs("FLOOD=%d", flood)) ;
  always @(negedge clk) if (meas && flood != 0) begin
    fi = (fi + 1) % (113 * 3);
    fl_stb <= flood < 4 && fi % 113 == 0;
    fl_v <= flood == 1 ? 16'h48 : flood == 2 || fi < 113 ? 16'h04 : fi < 226 ? 16'h41 : 16'h42;
    if (flood >= 4 && !ram[257 + 4 * (fi % 8)][15]) ram[257 + 4 * (fi % 8)] = flood == 5 && fi % 8 == 0 ? 16'h8200 : 16'h8000;
  end

  // ---- the line: 10 bits of 8192 * 4 / step clocks each
  reg [7:0] line [0:1048575];
  integer nline = 0, nboot = 0, ln = 0, out;
  integer rx_acc = 0, tx_acc = 0, rx_bits = 0, tx_bits = 0;
  reg rx_stb = 0, tx_pop = 0, switched = 0, meas = 0;  reg [7:0] rx_byte;
  initial begin
    if ($value$plusargs("LINE=%s", f)) $readmemh(f, line);
    if ($value$plusargs("NLINE=%d", nline)) ;
    if ($value$plusargs("NBOOT=%d", nboot)) ;
    if ($value$plusargs("OUT=%s", f)) out = $fopen(f, "w");
  end
  integer step;
  always @(posedge clk) begin
    rx_stb <= 0; tx_pop <= 0;
    step = ucfg[11:1];
    if (ucfg[11:1] > 100) switched <= 1;
    // a byte in 10 bits
    rx_acc = rx_acc + step;
    if (rx_acc >= 8192 * 4) begin
      rx_acc = rx_acc - 8192 * 4;
      rx_bits = rx_bits + 1;
      idle = idle + (rx_bits == 10);
      if (rx_bits == 10) begin
        rx_bits = 0;
        if (cyc > 900000 && (ln < nboot || switched && meas && ln < nline)) begin
          rx_byte <= line[ln]; rx_stb <= 1; ln = ln + 1; idle = 0;
          if (ln < nline && line[ln-1] == 8'h7E && line[ln] == 8'h7E) t_rx = cyc;    // the end of a frame
        end
      end
    end
    tx_acc = tx_acc + step;
    if (tx_acc >= 8192 * 4) begin
      tx_acc = tx_acc - 8192 * 4;
      if (tx_bits != 0) tx_bits = tx_bits - 1;
      if (tx_bits == 0 && txl != 0) begin
        $fwrite(out, "%02x %0d\n", txf[txr[10:0]], cyc);
        tx_pop <= 1; tx_bits = 10;
      end
    end
  end

  // ---- the Amiga: rings of 8, receive buffers at 0x1000, transmit buffers at 0x5000 (byte addresses), one frame each
  reg am_stb = 0;  reg [15:0] am_v;
  integer i, k, txn = 0, txlen = 1514, ti = 0, ri = 0, ms = 60, rxf_o;
  task csrw(input [15:0] v); begin @(negedge clk); am_v = v; am_stb = 1; @(negedge clk); am_stb = 0; end endtask
  reg [15:0] w;
  initial begin
    #20000000 if (!switched) begin
      $display("FAIL: no change of speed: pc %h addr %h instructions %0d ucfg %h csr0 %h ev %h mask %h irqen %h rx %0d tx %0d sent %0d", d, {addr, 2'b0},
               ins, ucfg, csr0, ev, mask, irqen, rxl, txl, ln);
      $finish;
    end
  end
  initial begin
    if ($value$plusargs("TXN=%d", txn)) ;
    if ($value$plusargs("TXLEN=%d", txlen)) ;
    if ($value$plusargs("MS=%d", ms)) ;
    if ($value$plusargs("RXOUT=%s", f)) rxf_o = $fopen(f, "w");
    if (!$value$plusargs("FILL=%d", k)) k = 0;
    for (i = 0; i < 16384; i = i + 1) ram[i] = k != 0 ? k * 257 : i * 40503;
    ram[0] = 0; ram[1] = 16'h8000; ram[2] = 16'h4F10; ram[3] = 16'h0141;
    for (i = 4; i < 8; i = i + 1) ram[i] = 0;
    ram[8] = 16'h0100; ram[9] = 16'h6000; ram[10] = 16'h0200; ram[11] = 16'h6000;
    for (i = 0; i < 8; i = i + 1) begin
      ram[128 + 4*i] = 16'h1000 + 1536 * i; ram[129 + 4*i] = 16'h8000; ram[130 + 4*i] = -1536;
      ram[256 + 4*i] = 16'h5000 + 1280 * i; ram[257 + 4*i] = 0; ram[258 + 4*i] = -txlen;
    end
    wait (ucfg != 0);
    csrw(16'h0041);
    wait (csr0[8]);
    csrw(16'h0142);
    wait (switched);
    #1000000 meas = 1;
    $display("START %0d", cyc);
    fork
      while (1) begin                     // receive
        @(negedge clk);
        if (csr0[10]) begin
          if (!ram[129 + 4*ri][15]) begin
            if (rx_done > 0 || 1) if (cyc - t_rx > w_rx) w_rx = cyc - t_rx;
            for (k = 0; k < ram[131 + 4*ri]; k = k + 2) $fwrite(rxf_o, "%04x", ram[(16'h1000 + 1536 * ri + k) >> 1]);
            $fwrite(rxf_o, " %0d\n", ram[131 + 4*ri]);
            ram[129 + 4*ri] = 16'h8000;
            ri = (ri + 1) % 8; rx_done = rx_done + 1;
          end else csrw(16'h0440);
        end
      end
      while (1) begin                     // transmit: as fast as descriptors come free
        @(negedge clk);
        if (flood < 4 && tx_done < txn && !ram[257 + 4*ti][15]) begin
          ram[257 + 4*ti] = 16'h8300;
          ti = (ti + 1) % 8; tx_done = tx_done + 1;
          if (!ev[3]) t_event = cyc;
          csrw(16'h0048);
        end
        repeat (200) @(negedge clk);
      end
      repeat (ms) #1000000;
    join_any
    $display("handler: %0d calls, %0d clocks, %0d instructions, %0d card/cfide accesses, %0d SDRAM writes, %0d SDRAM fills",
             h_n, h_cyc, h_ins, h_hw, h_sdw, h_sdr);
    $display("longest call: %0d clocks = %0d us, %0d instructions", h_max, h_max / 113, h_maxins);
    $display("share of the time: %0d.%0d %%", h_cyc / (ms * 1134), h_cyc * 10 / (ms * 1134) % 10);
    $display("main loop: %0d passes, %0d.%0d %% of the time, longest gap %0d us", lp_n, lp_n * (lp_min / 100) / (ms * 1134 / 100),
             lp_n * (lp_min / 100) / (ms * 1134 / 1000) % 10, (lp_gap - lp_min) / 113);
    $display("TDMD taken after at most %0d clocks = %0d us; RINT after the last byte at most %0d us", w_event, w_event / 113, w_rx / 113);
    $display("received %0d frames of %0d line bytes, FIFO lost %0d; transmitted %0d; csr0 %04x", rx_done, ln - nboot, lost, tx_done, csr0r);
    $finish;
  end
endmodule

// counts the instructions that leave the pipeline, and where the handler's clocks go
module ins_probe (input wire clk, input wire f, input wire [31:0] pc);
  reg [31:0] n [0:16383], t [0:16383];
  reg [13:0] last = 0;
  integer i, o;
  initial for (i = 0; i < 16384; i = i + 1) begin n[i] = 0; t[i] = 0; end
  always @(posedge clk) begin
    if (f) begin tb_net_fw.ins <= tb_net_fw.ins + 1; last <= pc[14:1]; end
    if (tb_net_fw.in_h) begin t[last] <= t[last] + 1; if (f) n[pc[14:1]] <= n[pc[14:1]] + 1; end
  end
  final begin
    o = $fopen("prof.txt", "w");
    for (i = 0; i < 16384; i = i + 1) if (t[i] != 0) $fwrite(o, "%x %0d %0d\n", i * 2, n[i], t[i]);
  end
endmodule
bind VexOsd ins_probe probe (.clk(clk), .f(writeBack_arbitration_isFiring), .pc(writeBack_PC));
