// The sprite and bitplane units against the ones of commit bda2bf99 (o_*,
// load multiplexer on every shift register bit), same random stimulus:
// outputs equal on every clock.
module tb;
reg clk = 0, clk7_en = 0, reset = 1, c1 = 0, c3 = 0, aga = 1, hires = 0, shres = 0, sprena = 1;
reg [1:0] ph = 0, spres = 0; reg [7:0] spres_o = 0;   // ours shifts one lores pixel earlier and shows it later
always @(posedge clk) spres_o <= {spres_o[5:0], spres};
reg [8:1] ra = 0; reg [8:0] hpos = 0; reg [15:0] d = 0; reg [47:0] c48 = 0;
reg [3:0] es = 1, os = 2;
wire [7:0] ns, nso, sd, sdo, bd, bdo;
denise_sprites    s (clk, clk7_en, reset, c1, c3, aga, ra, hpos, d, c48, sprena, es, os, spres, ns, sd);
o_denise_sprites  so(clk, clk7_en, reset, c1, c3, aga, ra, hpos, d, c48, sprena, es, os, spres_o[7:6], nso, sdo);
denise_bitplanes   b(clk, clk7_en, reset, c1, c3, aga, ra, d, c48, hires, shres, hpos, bd);
o_denise_bitplanes bo(clk, clk7_en, reset, c1, c3, aga, ra, d, c48, hires, shres, hpos, bdo);
always #5 clk = ~clk;
integer i, k, r, ndiff = 0, npix = 0, nspr = 0, dens = 0;
initial begin
  for (i = 0; i < 2000000; i = i + 1) begin
    @(negedge clk);
    // as amiga_clk: clk7_en once in four clocks, c1/c3 the quadrature phases
    ph = ph + 1; clk7_en = (ph == 0); c1 = (ph == 1 || ph == 2); c3 = (ph == 2 || ph == 3);
    if (i == 100) reset = 0;
    if (i % 5000 == 0) begin   // a new screen mode now and then
      r = $urandom; {shres, hires, aga, spres} = r[4:0]; dens = r[7:5]; es = r[11:8]; os = r[15:12];
    end
    if (ph == 1) begin
      hpos = hpos + 1; if (hpos == 453) hpos = 0;
      if ($urandom % 400 == 0) hpos = $urandom;
      d = $urandom; c48 = {$urandom, $urandom};
      r = $urandom & 32'h7FFFFFFF;
      ra = 8'hFF;
      if (r % 32 <= dens * 3) case ((r >> 5) % 16)
        0: ra = 9'h1fc >> 1;                               // FMODE
        1: ra = 9'h102 >> 1;                               // BPLCON1
        2, 3, 4, 5, 6: ra = (9'h110 >> 1) + ((r >> 9) % 8);  // BPLxDAT
        7: ra = 9'h110 >> 1;                               // BPL1DAT, the load
        default: ra = (9'h140 >> 1) + ((r >> 9) % 32);     // SPRxPOS/CTL/DATA/DATB
      endcase
    end
    @(posedge clk); #1;
    // the shift registers had no reset: compare once 64 pixels have left
    if (i > 600) begin
      if (ns !== nso || sd !== sdo || bd !== bdo) begin
        ndiff = ndiff + 1;
        if (ndiff < 5) $display("DIFF clk %0d: sprites %h/%h %h/%h bitplanes %h/%h", i, ns, nso, sd, sdo, bd, bdo);
      end
      if (bdo != 0) npix = npix + 1;
      if (nso != 0) nspr = nspr + 1;
    end
  end
  // both units must have had something to show
  $display("%s: %0d clocks, %0d with bitplane pixels, %0d with sprite pixels, %0d differences",
           (ndiff == 0 && npix > 100000 && nspr > 100000) ? "PASS" : "FAIL", i, npix, nspr, ndiff);
  $finish;
end
endmodule
