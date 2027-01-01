#!/usr/bin/env bash
# F01: kbd_release_gate with its table in a small RAM (CHIPSET_LUTRAM = 1; 0: sim/chipset_lutram/proof.sh), and freeze_release, have in every clock the outputs of commit REF's, which had
# 128 flip-flops: for every input, by induction (yosys, yices), from power-up on.
# Assumed: a reset lasts at least 130 clocks (the CPU's RESET 512, minimig_syscontrol a few fields), and the two sources are never in one clock.
#   ./formal.sh      the proof, then planted faults, each of which must give a counterexample
set -eo pipefail
cd "$(dirname "$0")"; mkdir -p build/f; F=rtl/minimig/amiga_keyboard.v; REF=${REF:-e88883d4}; B=build/f
S=$HOME/.cache/simslot.sh; [ ! -x "$S" ] || [ -n "$INSLOT" ] || INSLOT=1 exec "$S" "$PWD/${0##*/}" "$@"
unit() { sed -n "/^module kbd_release_gate/,/^endmodule/p; /^module freeze_release/,/^endmodule/p" | sed -E "s/^module (kbd_release_gate|freeze_release)/module $1_\1/"; }
git show "$REF:$F" | unit old > $B/old.v
ST="st:2 key_d:1 cnt:17 again:1"
{	echo 'module top (input clk, clk7_en, reset, disabled, strobe_a, strobe_b, freeze_key, keyack, input [7:0] code_a, code_b);'
	for m in o n; do
		echo "wire ${m}_pa, ${m}_pb, ${m}_clr, ${m}_inj, ${m}_fire; wire [6:0] ${m}_idx; wire [127:0] ${m}_t;"
		for r in $ST; do echo "wire [${r#*:}-1:0] ${m}_${r%:*};"; done
	done
	echo 'wire [7:0] sweep; wire reset_d; wire [127:0] n_down;'
	for m in o n; do
		[ $m = o ] && u=old d="o_t" || u=new d="n_down"
		echo "${u}_kbd_release_gate g$m (.clk(clk), .clk7_en(clk7_en), .reset(reset), .disabled(disabled), .strobe_a(strobe_a), .code_a(code_a), .strobe_b(strobe_b), .code_b(code_b), .pass_a(${m}_pa), .pass_b(${m}_pb), .clr(${m}_clr), .clr_idx(${m}_idx)"
		if [ $m = o ]; then echo ', .down_o(o_t));'; else echo ', .down_o(n_down), .\g_ram.sweep (sweep), .\g_ram.reset_d (reset_d)'; for ((k = 0; k < 128; k++)); do printf ', .\\g_ram.mem[%d] (n_t[%d])' $k $k; done; echo ');'; fi
		echo "${u}_freeze_release f$m (.clk(clk), .clk7_en(clk7_en), .reset(reset), .freeze_key(freeze_key), .down($d), .busy(${m}_pa || ${m}_pb), .keyack(keyack), .inject(${m}_inj), .idx(${m}_idx), .clr(${m}_clr), .fire(${m}_fire)"
		for r in $ST; do printf ', .%s(%s_%s)' "${r%:*}" $m "${r%:*}"; done; echo ');'
	done
	cat <<'V'
  reg [7:0] held = 130; reg was = 0;                    // clocks of this reset
  always @(posedge clk) begin was <= reset; if (reset && !was) held <= 1; else if (reset && held < 130) held <= held + 1; end
  integer k;
  always @(*) begin
    if (was && held < 130) assume (reset);
    assume (!(strobe_a && strobe_b));
    assert ({o_pa, o_pb, o_clr, o_inj, o_fire, o_idx} == {n_pa, n_pb, n_clr, n_inj, n_fire, n_idx});
    assert ({o_st, o_key_d, o_cnt, o_again} == {n_st, n_key_d, n_cnt, n_again});
    assert (reset_d == was && sweep <= 128 && held <= 130 && held != 0);
    if (was) assert (o_t == 0);
    if (!sweep[7]) assert (was && held == sweep + 1);
    for (k = 0; k < 128; k = k + 1) if (k < sweep) assert (n_t[k] == o_t[k]);
  end
endmodule
V
} > $B/top.v
ex() { local r; for r in $ST; do printf '%s_freeze_release/w:%s ' $1 "${r%:*}"; done; }
prove() { # the new file
	unit new < "$1" > $B/new.v; rm -f $B/*.log
	yosys -q -l $B/y.log -p "read_verilog $B/old.v $B/new.v; chparam -set CHIPSET_LUTRAM 1 new_kbd_release_gate; proc; memory_map; opt_clean -purge; expose $(ex old) $(ex new) new_kbd_release_gate/w:g_ram.mem[*] new_kbd_release_gate/w:g_ram.sweep new_kbd_release_gate/w:g_ram.reset_d
		read_verilog -sv -formal $B/top.v; hierarchy -check -top top; proc; flatten; opt_clean; async2sync; dffunmap; setundef -zero -init; write_smt2 -wires $B/o.smt2" > /dev/null || { tail -3 $B/y.log; return 2; }
	yosys-smtbmc --noprogress -s yices -t 3 $B/o.smt2 > $B/b.log && yosys-smtbmc --noprogress -s yices -i -t 1 $B/o.smt2 > $B/i.log && echo proven
}
U=../../$F; r=$(prove $U) || { echo "NOT proven: $r"; exit 1; }; echo "kbd_release_gate: $r"
while IFS='~' read -r n f; do
	sed -E "$f" $U > $B/bad.v; ! cmp -s $B/bad.v $U || { echo "$n: changes nothing"; exit 1; }
	prove $B/bad.v > /dev/null && { echo "fault NOT FOUND: $n"; exit 1; }
	grep -q "Assert failed in top" $B/b.log $B/i.log 2> /dev/null && echo "fault found: $n" || { echo "$n: no verdict"; exit 1; }
done <<'E2'
the clearing writes ones~s/<= sweep\[7\] && wv;/<= !sweep[7] || wv;/
reads during the clearing~s/q_ev  = sweep\[7\] && /q_ev  = /
a release does not clear~s|wv = pass_a \? !code_a\[7\]|wv = pass_a ? 1'b1|
entry 0 is not cleared~s/sweep <= 8'd0;/sweep <= 8'd1;/
E2
