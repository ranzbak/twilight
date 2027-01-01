#!/usr/bin/env bash
# F01: the data registers and shifters of denise_sprites and denise_bitplanes in LUT RAM (denise_word) are the same
# machine as commit REF's with flip-flops, for every input.  yosys and yices, two steps:
#   word   denise_word with denise_word_bus is a register of 64 bits and its copy (word_ref below), by induction
#   sprites, planes   with word_ref in place of both, the two modules are the old ones: each register and output, by induction
# One thing is taken from amiga_clk.v: clk7_en is every fourth clock, and high when c1 and c3 are low.
#   ./formal.sh            all three, then a planted fault in each part, which must fail
set -eo pipefail
cd "$(dirname "$0")/../denise_shift"; mkdir -p build/fc; R=../../rtl/minimig; REF=${REF:-e88883d4}; B=build/fc
S=$HOME/.cache/simslot.sh; [ ! -x "$S" ] || [ -n "$INSLOT" ] || INSLOT=1 exec "$S" "$PWD/${0##*/}" "$@"

cat > $B/ref.v <<'V'
// the two modules as plain registers: the bus is 64 bits wide and not delayed
module denise_word_bus (input clk, clk7_en, input [63:0] data_in, output [1:0] part, output [63:0] data_out);
  assign part = 0, data_out = data_in;
endmodule
module denise_word (input clk, clk7_en, wr, load, input [1:0] part, input [63:0] data_in, input [5:0] cnt, output out);
  reg [63:0] dat, shadow;
  always @(posedge clk) begin
    if (clk7_en && wr) dat <= data_in;
    if (load) shadow <= dat;
  end
  assign out = shadow[~cnt];
endmodule
V
cat > $B/top.v <<'V'
module top (input clk, input wr, load, input [63:0] d, input [5:0] cnt);
  reg [1:0] ph = 0; always @(posedge clk) ph <= ph + 1;
  wire en = ph == 0;
  wire [1:0] part; wire [15:0] pd; wire [63:0] bd; wire out, last, show, we; wire [15:0] m [0:7];
  denise_word_bus b (.clk(clk), .clk7_en(en), .data_in(d), .part(part), .data_out(pd), .data(bd));
  denise_word w (.clk(clk), .clk7_en(en), .wr(wr), .load(load && en), .part(part), .data_in(pd), .cnt(cnt), .out(out), .last(last), .show(show), .we(we),
    .\mem[0] (m[0]), .\mem[1] (m[1]), .\mem[2] (m[2]), .\mem[3] (m[3]), .\mem[4] (m[4]), .\mem[5] (m[5]), .\mem[6] (m[6]), .\mem[7] (m[7]));
  reg [63:0] dat = 0, shadow = 0;
  always @(posedge clk) if (en) begin if (wr) dat <= d; if (load) shadow <= dat; end
  integer k;
  always @(*) begin
    assert (out == shadow[~cnt]);
    // what makes the induction go through
    if (we) assert (part == ph - 2'd1 && last != show && bd == dat);
    for (k = 0; k < 4; k = k + 1) begin
      assert (m[{show, k[1:0]}] == shadow[63 - 16 * k -: 16]);
      if (!we || k < part) assert (m[{last, k[1:0]}] == dat[63 - 16 * k -: 16]);
    end
  end
endmodule
V
word() { # denise_bitplane_shifter.v -> PROVEN or not
	yosys -q -l $B/word.log -p "read_verilog $1; hierarchy -check; proc; memory_map denise_word; opt_clean denise_word; expose denise_word/w:mem[?] denise_word/w:last denise_word/w:show denise_word/w:we denise_word_bus/w:data
		read_verilog -sv -formal $B/top.v; hierarchy -check -top top; proc; flatten; opt_clean; async2sync; dffunmap; setundef -zero -init; write_smt2 -wires $B/word.smt2" > /dev/null
	yosys-smtbmc -s yices -t 12 $B/word.smt2 > $B/word_b.log && yosys-smtbmc -s yices -i -t 2 $B/word.smt2 > $B/word_i.log && echo proven
}
same() { # module, folder of the new files
	local m=$1 w=$2 ren="" n i
	[ $m = denise_sprites ] && for n in 0 1 2 3 4 5 6 7; do for i in a b; do ren+="rename sps$n.word$i.dat sps$n.datl$i; rename sps$n.word$i.shadow sps$n.shadow$i; "; done; done
	[ $m = denise_bitplanes ] && for n in 1 2 3 4 5 6 7 8; do ren+="rename bplshft$n.word.dat bpl${n}dat; rename bplshft$n.word.shadow bplshft$n.shadow; "; done
	for f in denise_sprites denise_sprites_shifter denise_bitplanes denise_bitplane_shifter; do
		git show $REF:rtl/minimig/$f.v > $B/old_$f.v
		sed -E '/^\/\/ A data register of 64 bits/,$d; s/\[15:0\] part_dat/[63:0] part_dat/; s/\[ 16-1:0\] data_in,  \/\/ \(denise_word\)/[63:0] data_in,/' $w/$f.v > $B/new_$f.v
	done
	for v in old new; do
		yosys -q -l $B/$m.$v.log -p "read_verilog $B/${v}_denise_*.v $([ $v = new ] && echo $B/ref.v); hierarchy -check -top $m; proc; flatten; opt_clean
			$([ $v = new ] && echo "cd $m; $ren cd ..;") rename $m $v; write_rtlil $B/$m.$v.il" > /dev/null
	done
	yosys -l $B/$m.log -p "read_rtlil $B/$m.old.il; read_rtlil $B/$m.new.il; equiv_make old new eq; hierarchy -top eq
		async2sync; opt -share_all; equiv_simple -undef; equiv_induct -undef -seq 2; equiv_status -assert" | grep -E 'Found .* \$equiv cells|Of those|successfully proven' | sed 's/^ *//' | tr '\n' ' '
}
fail() { # name, file, sed, the proof: it must end with a counterexample or unproven cells, not with an error
	rm -rf $B/$1 $B/*.log; mkdir $B/$1; cp $R/denise_*.v $B/$1/; sed -i "$3" $B/$1/$2.v; ! cmp -s $R/$2.v $B/$1/$2.v || { echo "$1: the sed changes nothing"; exit 1; }
	if $4 2>&1 | grep -qi 'proven$'; then echo "fault $1: NOT FOUND"; return; fi
	grep -qE 'Assert failed in top|Found [1-9][0-9]* unproven' $B/*.log && echo "fault $1: found" || { echo "fault $1: no verdict, see $B"; }
}
# the critic's faults
W=denise_bitplane_shifter
fail last_toggles $W "s/last <= !show_next/last <= !last/" "word $B/last_toggles/$W.v"
fail always_we    $W "s/if (we) mem/if (1'b1) mem/" "word $B/always_we/$W.v"
fail wr_and_load  $W "s/wire show_next = load ? last : show;/wire show_next = (load \&\& !wr) ? last : show;/" "word $B/wr_and_load/$W.v"
fail part_late    $W "s/part <= clk7_en ? 2'd0 : part + 2'd1/part <= clk7_en ? 2'd1 : part + 2'd1/" "word $B/part_late/$W.v"
fail cnt_part     $W "s/mem\[{show, cnt\[5:4\]}\]/mem[{show_next, cnt[5:4]}]/" "word $B/cnt_part/$W.v"
fail plane_step   denise_bitplanes "s/BPL1DAT\[8:1\] + p - 1;/BPL1DAT[8:1] + (p ^ (p == 8)) - 1;/" "same denise_bitplanes $B/plane_step"
fail aen          denise_sprites_shifter "s/wr(aen \&\& address==DATA)/wr(address==DATA)/" "same denise_sprites $B/aen"
fail spr_load     denise_sprites_shifter "s/load(clk7_en \&\& load)/load(load)/" "same denise_sprites $B/spr_load"
fail bpl_fmode    denise_bitplanes "s/data_in({data_in,chip48_fmode})/data_in({data_in,chip48})/" "same denise_bitplanes $B/bpl_fmode"
