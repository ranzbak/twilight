#!/usr/bin/env bash
# F01: scl_seq (pal_to_hd_upsample.sv) gives bit for bit what the sequencer of commit REF gave, which had an adder for
# each formula.  Random, real and extreme inputs, held for a run; both start together, all nine outputs compared.
#   ./run.sh [runs] [seed]     default 300000
#   ./run.sh faults            a wrong constant, operation, condition, step: each must be seen
set -e
cd "$(dirname "$0")"; mkdir -p build; U=rtl/openaars/adv7511/pal_to_hd_upsample.sv; REF=${REF:-e88883d4}
S=$HOME/.cache/simslot.sh; [ ! -x "$S" ] || [ -n "$INSLOT" ] || INSLOT=1 exec "$S" "$PWD/${0##*/}" "$@"
git show "$REF:$U" > build/was.sv
{ cat old_head.svh; sed -n '/^function automatic logic signed \[27:0\] band_q/,/^endfunction/p; /^localparam logic \[47:0\] QHD50/,/^localparam logic \[25:0\] DMIN/p; /^\/\/ outputs (static between commits)/,/^  `undef SEQ_DIV/p' build/was.sv |
	sed 's/^assign w_vprtg = .*/assign w_vprtg = voff;/; s/^assign w_hh = .*/assign w_hh = hh;/; /^logic signed \[10:0\] r_qlc /d; /^logic  *r_qmrtg /d; /^logic  *r_qm31 /d; /^  r_sgo <= /,/^  end$/d; s/^logic \[1:0\]  *r_sgo .*/wire [1:0] r_sgo = {start, 1'"'"'b0};/'
  echo "end"; echo "endmodule"; } > build/old.sv
one() { # the file with scl_seq, runs, seed
	sed -n '/^module scl_seq /,/^endmodule/p' "$1" > build/new.sv
	rm -rf build/obj; verilator --binary --timing -O3 -Wno-fatal -Wno-lint -Wno-style --top-module tb --Mdir build/obj tb.sv build/old.sv build/new.sv > build/vl.log 2>&1 || { grep -A3 Error build/vl.log | head -20; exit 2; }
	build/obj/Vtb "+runs=$2" "+verilator+seed+$3" | grep -v '^- '; }
if [ "$1" = faults ]; then
	while IFS='|' read -r n f; do
		sed "$f" ../../$U > build/bad.sv; ! cmp -s build/bad.sv ../../$U || { echo "$n: changes nothing"; exit 1; }
		r=$(one build/bad.sv 20000 1 | tail -1); case $r in FAIL*) echo "found: $n ($r)";; *) echo "NOT FOUND: $n ($r)"; exit 1;; esac
	done <<-'F'
		band 19 lines|s/mem\[6\] = 40'd442732/mem[6] = 40'd442733/
		the lag's constant|s/40'd5872026 -/40'd5900000 -/
		quotient one step short|s/cnt != 6'd41/cnt != 6'd40/
		saturation left out|s/= f(LD, SAT);/= f(LD, Z);/
		TOP at 31 kHz|s/XTOP:    w_hi = m31 ? 16'd0 :/XTOP:    w_hi =/
		condition ignored|s/w_go  = !ir.c || neg/w_go  = 1'b1/
		valid|s/o_l   <= valid ? /o_l   <= 1'b1 ? /
	F
	exit
fi
one ../../$U "${1:-300000}" "${2:-1}" | tee build/run.log; grep -q ^PASS build/run.log
