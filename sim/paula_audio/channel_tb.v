// One channel of paula_audio.v between a small Agnus (one word a line, the pointer as agnus_audiodma.v has it) and a program.
// A word's value is its number, so a hole, a repeat or a word too few shows.  Rules: Hardware Reference Manual, chapter 5, figure 5-8.
`timescale 1ns/1ps
module channel_tb;
  reg clk = 0; always #70 clk = ~clk;
  reg cck = 0; always @(posedge clk) cck <= ~cck;       // a DMA or Copper write is on the bus while cck = 1, the CPU's while cck = 0 (agnus_copper.v, minimig_m68k_bridge.v)
  reg reset = 1, aen = 0, dma = 0, pen = 0; reg [3:1] ra = 0; reg [15:0] d = 0; reg [7:0] h = 0;
  wire strhor = h == 13 && cck; always @(posedge clk) if (cck) h <= h == 226 ? 0 : h + 1;
  wire [6:0] vol; wire [7:0] smp; wire irq, dmareq, dmas;
  paula_audio_channel dut (.clk(clk), .clk7_en(1'b1), .cck(cck), .reset(reset), .aen(aen), .dmaena(dma), .reg_address_in(ra), .data(d), .volume(vol), .sample(smp),
    .intreq(irq), .intpen(pen), .dmareq(dmareq), .dmas(dmas), .strhor(strhor));

  // INTREQ's bit, as paula_intcontroller.v: set wins
  reg clr = 0; integer nirq = 0, tirq = 0, t = 0;
  always @(posedge clk) begin t = t + 1; pen <= (pen & ~clr) | irq; if (irq && !pen) begin nirq = nirq + 1; tirq = t; end end

  // Agnus: a word in the line's slot; "from the start" sets the pointer after the word that is still on its way
  integer len = 0, ptr = 0; reg l = 0, s = 0, busy = 0;
  always @(posedge clk) if (strhor) begin l <= dmareq; s <= dmas; end
  always @(posedge clk) #1 if (h == 20 && cck && l && !busy) begin aen = 1; ra = 5; d = {ptr[7:0], ptr[7:0]}; ptr = s ? 1 : ptr + 1; busy = 1; end
                       else if (busy) begin aen = 0; busy = 0; l = 0; end

  integer fails = 0, i, n, first; reg [7:0] was;
  task bad(input [8*60-1:0] w, input integer a, input integer b); begin fails = fails + 1; $display("FAIL %0s: %0d, must be %0d", w, a, b); end endtask
  task w(input [3:1] r, input [15:0] v, input copper); begin
    @(posedge clk); while (cck == copper) @(posedge clk); #1 aen = 1; ra = r; d = v; @(posedge clk); #1 aen = 0; end endtask
  task ack; begin @(posedge clk); while (!cck) @(posedge clk); #1 clr = 1; @(posedge clk); #1 clr = 0; end endtask

  // the words of three rounds, each long enough to be seen
  task dma_rounds(input integer words); begin
    len = words; ptr = 1; w(2, words, 0); w(3, 300, 0); w(4, 64, 0); #1 dma = 1; nirq = 0;
    for (i = 0; i < 3 * words; i = i + 1) begin
      n = 0; while (!(dut.pbufld1 && cck) && n < 4000) begin @(negedge clk); n = n + 1; end
      if (dut.auddat[7:0] != i % words + 1) bad("word of a sample", dut.auddat[7:0], i % words + 1);
      @(negedge clk); @(negedge clk);
      if (pen) ack;
    end
    if (nirq != (words == 1 ? 3 : 4)) bad("interrupts in the first three rounds", nirq, words == 1 ? 3 : 4);     // at the start, and with the last word of each round (one word: a round later)
    dma = 0; repeat (4000) @(posedge clk); ack; repeat (4) @(posedge clk);
  end endtask

  // AUDxDAT by hand: the word is heard, and the interrupts come: at once, and (when that one was taken) when the word is at its end
  task by_hand(input copper); begin
    w(3, 200, 0); nirq = 0; w(5, 16'h1122, 0); repeat (1000) @(posedge clk); ack; repeat (4) @(posedge clk);   // (the first word after DMA is silent on purpose)
    nirq = 0; first = t; w(5, 16'h3344, copper); repeat (10) @(posedge clk);
    if (nirq != 1) bad("interrupts at the write", nirq, 1);
    if (smp != 8'h33) bad("first byte", smp, 8'h33);
    ack; repeat (420) @(posedge clk);
    if (smp != 8'h44) bad("second byte", smp, 8'h44);
    repeat (400) @(posedge clk);
    if (nirq != 2) bad("interrupts at the word's end", nirq, 2);
    repeat (1000) @(posedge clk);                                            // not taken: the channel stops
    if (dut.audio_state != 0) bad("state after an interrupt that nobody took", dut.audio_state, 0);
    ack; repeat (4) @(posedge clk);
  end endtask

  initial begin
    repeat (4) @(posedge clk); #1 reset = 0;
    dma_rounds(2); dma_rounds(3); dma_rounds(5); dma_rounds(1);
    by_hand(0); by_hand(1);
    if (fails == 0) $display("TB: PASS"); else $display("TB: FAIL (%0d)", fails);
    $finish;
  end
  initial begin #200000000 $display("TB: FAIL (no end)"); $finish; end
endmodule
