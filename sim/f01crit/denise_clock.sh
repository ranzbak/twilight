#!/usr/bin/env bash
# F01 critic: denise_word behind the clock enables of amiga_clk.v itself, the PLL's lock at any time.
#   1  clk7_en is high exactly when c1 and c3 are low and every fourth clock, from the second pulse after the lock on   (induction)
#   2  the word is a register and its copy if nothing is written before that                                              (induction)
#   3  a write in the clock of the lock itself (clk7_en, and again three clocks later) loses its last 16 bits                                                     (counterexample expected)
set -e; cd "$(dirname "$0")"; B=$HOME/.cache/f01crit/clk; mkdir -p $B; R=../../rtl
{ echo 'module gen (input clk_28, locked, output clk7_en, c1, c3, output [1:0] cnt); assign cnt = clk7_cnt;'
  sed -n '/^    reg \[2-1:0\] clk7_cnt/,/^    assign c1 = c1_r/p' $R/clock/amiga_clk.v | sed 's/, negedge locked//; /clk7n_en/d'; echo endmodule; } > $B/gen.v
sed -n '/^module denise_word$/,$p' $R/minimig/denise_bitplane_shifter.v > $B/word.v
cat > $B/top.v <<'V'
module top (input clk, input locked, input wr, load, input [63:0] d, input [5:0] cnt);
  wire en, c1, c3; wire [1:0] cc; gen g (.clk_28(clk), .locked(locked), .clk7_en(en), .c1(c1), .c3(c3), .cnt(cc));
  wire [1:0] part; wire [15:0] pd; wire [63:0] bd; wire out, last, show, we; wire [15:0] m [0:7];
  denise_word_bus b (.clk(clk), .clk7_en(en), .data_in(d), .part(part), .data_out(pd), .data(bd));
  denise_word w (.clk(clk), .clk7_en(en), .wr(wr), .load(load && en), .part(part), .data_in(pd), .cnt(cnt), .out(out), .last(last), .show(show), .we(we),
    .\mem[0] (m[0]), .\mem[1] (m[1]), .\mem[2] (m[2]), .\mem[3] (m[3]), .\mem[4] (m[4]), .\mem[5] (m[5]), .\mem[6] (m[6]), .\mem[7] (m[7]));
  reg [4:0] age = 0;  always @(posedge clk) age <= !locked ? 0 : age[4] ? age : age + 1;      // clocks since the lock
  reg [2:0] gap = 0;  always @(posedge clk) gap <= en ? 0 : gap + 1;
  reg [63:0] dat = 0, shadow = 0; integer k;
  always @(posedge clk) if (en) begin if (wr) dat <= d; if (load) shadow <= dat; end
  always @(*) begin
`ifdef EARLY
    if (!locked) assume (!wr);
`else
    if (age < 3) assume (!wr);
`endif
    if (age != 0) assume (locked);          // a lock that is lost again is a dead machine anyway
    if (age == 0) assert (cc == 2 && en); else assert ((age[4] || cc == age[1:0] - 2'd2) && en == (cc == 1) && c3 == (cc == 3 || cc == 0));
    if (age >= 2) assert (c1 == (cc == 2 || cc == 3) && en == (!c1 && !c3));
    if (age >= 4) assert (gap == {1'b0, cc - 2'd2} && en == (gap == 3));
    assert (out == shadow[~cnt]);
`ifndef EARLY
    if (age < 3) assert (!we);
    if (we) assert (part == cc - 2'd2 && last != show && bd == dat);
    for (k = 0; k < 4; k = k + 1) begin
      assert (m[{show, k[1:0]}] == shadow[63 - 16 * k -: 16]);
      if (!we || k < part) assert (m[{last, k[1:0]}] == dat[63 - 16 * k -: 16]);
    end
`endif
  end
endmodule
V
go() { yosys -q -l $B/y.log -p "read_verilog $B/word.v $B/gen.v; proc; memory_map denise_word; opt_clean; expose denise_word/w:mem[?] denise_word/w:last denise_word/w:show denise_word/w:we denise_word_bus/w:data
  read_verilog -sv -formal $1 $B/top.v; hierarchy -check -top top; proc; flatten; opt_clean; async2sync; dffunmap; setundef -zero -init; write_smt2 -wires $B/t.smt2" >/dev/null || { tail -5 $B/y.log; exit 1; }; }
go ""; yosys-smtbmc --noprogress -s yices -t 24 $B/t.smt2 | tail -3; yosys-smtbmc --noprogress -s yices -i -t 20 $B/t.smt2 | tail -3
go -DEARLY; yosys-smtbmc --noprogress -s yices -t 24 $B/t.smt2 | grep -E "failed|Status"
