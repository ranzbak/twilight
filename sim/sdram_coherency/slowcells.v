// Can the chipset read slow RAM ($C00000), which the CPU writes through the SDRAM port on AGA (TG68K.vhd turboslow_d)?  Then the late writes that
// sdram_coherency_tb.v shows would reach a picture without Turbo chip RAM.  gary.v selects slow RAM for DMA at $080000 with 0.5 MB of each
// (sel_slow[0]), but selects chip RAM as well, and in the bridge that wins.  Every 4 KB of DMA addresses, every memory setting: PASS = none.
//   M=../../rtl/minimig; iverilog -g2012 -o build/slowcells slowcells.v $M/gary.v $M/minimig_bankmapper.v $M/minimig_sram_bridge.v && vvp build/slowcells
module slowcells;
reg [3:0] mc; reg [22:1] dma = 0; reg [23:1] cpu; reg dbr, ecs, c8; wire [23:1] ra, a; wire [3:0] sc; wire [2:0] ss; wire [7:0] bank; wire hi, rd, oe_n;
gary g (.clk(1'b0), .cpu_address_in(cpu), .dma_address_in(dma), .ram_address_out(ra), .dbr(dbr), .dbwe(1'b0), .chip8m(c8), .sel_chiphi(hi), .memory_config(mc),
  .ecs(ecs), .a1k(1'b0), .cpu_rd(1'b1), .cpu_hwr(1'b0), .cpu_lwr(1'b0), .cpu_hwr2(1'b0), .cpu_lwr2(1'b0), .cpu_hlt(1'b0), .ovl(1'b0), .hdc_ena(2'b0),
  .ram_rd(rd), .sel_chip(sc), .sel_slow(ss));
minimig_bankmapper b (.chip0(sc[0]), .chip1(sc[1]), .chip2(sc[2]), .chip3(sc[3]), .slow0(ss[0]), .slow1(ss[1]), .slow2(ss[2]), .kick(1'b0), .kickext(1'b0),
  .kick1mb(1'b0), .cart(1'b0), .ecs(ecs), .memory_config(mc), .bank(bank));
minimig_sram_bridge r (.clk(1'b0), .c1(1'b0), .c3(1'b0), .bank(bank), .chiphi(hi), .address_in(ra), .rd(rd), .hwr(1'b0), .lwr(1'b0), .hwr2(1'b0), .lwr2(1'b0),
  .address(a), ._oe(oe_n));
reg slow [0:31]; integer i, k, n = 0, cells = 0;             // the SDRAM's 512 KB blocks that hold slow RAM, as the CPU has it on the bus
initial begin
  for (i = 0; i < 64; i = i + 1) begin
    {c8, ecs, mc} = i; for (k = 0; k < 32; k = k + 1) slow[k] = 0;
    dbr = 0; for (k = 24; k < 27; k = k + 1) begin cpu = k << 18; #1 if (|ss) begin slow[a[23:19]] = 1; cells = cells + 1; end end
    dbr = 1; for (k = 0; k < 2048; k = k + 1) begin dma = k << 11; #1 if (!oe_n && slow[a[23:19]]) begin n = n + 1;
      if (n < 5) $display("setting %b, ecs %b, 8 MB %b: DMA at %h reads slow RAM at %h", mc, ecs, c8, {dma, 1'b0}, {a, 1'b0}); end end
  end
  $display("%0d blocks of slow RAM, read by %0d DMA addresses", cells, n);
  $display("=== %0s ===", n == 0 && cells == 96 ? "PASS" : "FAIL"); $finish;
end
endmodule
