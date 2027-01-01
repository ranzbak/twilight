#!/usr/bin/env bash
# The switch CHIPSET_LUTRAM (F01).  For denise_sprites, denise_bitplanes and the keyboard's table with freeze_release:
#   0   every register and output is that of commit BASE, before F01
#   1   ... of commit NEW, the version that had LUT RAM and no switch (equal to BASE: sim/denise_shift/formal.sh, sim/kbd_gate/formal.sh)
# denise_word and denise_word_bus are the same text in both (compared here) and black boxes in the proof, each of their inputs a point.
# yosys: points matched by name, equiv_simple, then induction.  Then a planted fault on each side, which must leave points unproven.
#   ./proof.sh
set -eo pipefail
cd "$(dirname "$0")"; mkdir -p build; M=rtl/minimig; BASE=${BASE:-8e61af11} NEW=${NEW:-b3fa3cfe} B=build
S=$HOME/.cache/simslot.sh; [ ! -x "$S" ] || [ -n "$INSLOT" ] || INSLOT=1 exec "$S" "$PWD/${0##*/}" "$@"
F="denise_sprites denise_sprites_shifter denise_bitplanes denise_bitplane_shifter amiga_keyboard"
get() { mkdir -p $B/$1; for f in $F; do if [ $1 = now ]; then cp ../../$M/$f.v $B/now/; else git show "$1:$M/$f.v" > $B/$1/$f.v; fi; done; }
half() { # name, folder, unit, switch or -: the unit flat, in RTLIL
	local d=$B/$2 top=$3 p=""; local f="$d/denise_sprites.v $d/denise_sprites_shifter.v $d/denise_bitplanes.v $d/denise_bitplane_shifter.v"
	[ "$4" = - ] || p="chparam -set CHIPSET_LUTRAM $4 $top;"
	if [ $top = keys ]; then
		f="$d/keys.v $d/amiga_keyboard.v"; local a="wire [127:0] down;" o=".down_o(down)"; grep -q down_o $d/amiga_keyboard.v || { a="wire down;"; o=".clr_down(down)"; }
		[ "$4" = - ] && p="" || o="$o); defparam g.CHIPSET_LUTRAM = CHIPSET_LUTRAM; wire unused = (0"
		cat > $d/keys.v <<-V
			module keys #(parameter CHIPSET_LUTRAM = 0) (input clk, clk7_en, reset, dis, sa, sb, fk, ka, input [7:0] ca, cb, output pa, pb, inj, fire, output [6:0] idx);
			$a wire clr;
			freeze_release f(.clk(clk), .clk7_en(clk7_en), .reset(reset), .freeze_key(fk), .down(down), .busy(pa || pb), .keyack(ka), .inject(inj), .idx(idx), .clr(clr), .fire(fire));
			kbd_release_gate g(.clk(clk), .clk7_en(clk7_en), .reset(reset), .disabled(dis), .strobe_a(sa), .code_a(ca), .strobe_b(sb && !sa), .code_b(cb), .pass_a(pa), .pass_b(pb), .clr(clr), .clr_idx(idx), $o);
			endmodule
		V
	fi
	yosys -q -l $B/$1.log -p "read_verilog -sv $f; blackbox denise_word denise_word_bus; $p hierarchy -check -top $top; proc; memory_map; flatten; opt_clean -purge; rename -top $1; write_rtlil $B/$1.il" > /dev/null
	sed -i 's/\\g\.g_ram\.mem\[/\\g.down[/; s/g_ram\.//g' $B/$1.il      # the level of names that the switch adds, and the table's old name
}
same() { # unit, commit, switch [folder]
	half old $2 $1 -; half new ${4:-now} $1 $3
	yosys -l $B/eq.log -p "read_rtlil $B/old.il; read_rtlil $B/new.il; equiv_make old new eq; hierarchy -top eq; async2sync; opt -share_all; equiv_simple -undef; equiv_induct -undef -seq 2; equiv_status -assert" > $B/eq.out 2>&1 || true
	grep -E 'Of those cells|successfully proven|^ERROR' $B/eq.log | tail -n 2 | sed 's/^ *//' | tr '\n' ' '
}
get $BASE; get $NEW; get now; rc=0
word() { sed -n "/^module denise_word/,/^endmodule/p" $B/$1/denise_bitplane_shifter.v; }
[ -n "$(word now)" ] && cmp <(word now) <(word $NEW) && echo "denise_word, denise_word_bus: the same text as $NEW" || rc=1
for u in denise_sprites denise_bitplanes keys; do for v in 0 1; do
	[ $v = 0 ] && c=$BASE || c=$NEW
	r=$(same $u $c $v); echo "$u, $v = $c: $r"; [[ $r == *"successfully proven"* ]] || rc=1
done; done
while IFS='~' read -r u v f s; do
	rm -rf $B/bad; cp -r $B/now $B/bad; sed -i -E "$s" $B/bad/$f.v; ! cmp -s $B/bad/$f.v $B/now/$f.v || { echo "$u $v: the sed changes nothing"; exit 1; }
	[ $v = 0 ] && c=$BASE || c=$NEW
	r=$(same $u $c $v bad); [[ $r =~ [1-9][0-9]*\ unproven|[1-9][0-9]*\ are\ unproven ]] && echo "fault in $u, $v: found" || { echo "fault in $u, $v: NOT FOUND: $r"; rc=1; }
done <<'E2'
denise_sprites~0~denise_sprites_shifter~s/datlb\[63:0\] <= spr_fmode_dat/datlb[63:0] <= {spr_fmode_dat[63:1], 1'b0}/
denise_sprites~1~denise_sprites_shifter~s/\.cnt\(cnt\[5:0\]\)/.cnt(cnt[5:0] ^ 6'd32)/
denise_bitplanes~0~denise_bitplanes~s/^  \.data_in\(bpl3dat\)/  .data_in(bpl4dat)/
denise_bitplanes~1~denise_bitplanes~s/\.wr\(bpl_wr\[3\]\)/.wr(bpl_wr[4])/
keys~0~amiga_keyboard~s/assign down_o     = CHIPSET_LUTRAM != 0/assign down_o     = CHIPSET_LUTRAM == 0/
keys~1~amiga_keyboard~s/assign q_ev  = sweep\[7\] \&\& /assign q_ev  = /
E2
exit $rc
