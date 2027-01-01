#!/usr/bin/env bash
# F01 critic: faults in the new sequencer that only show in the scaler around it; each must make the bench (scl.cpp) show a difference, VPOS held.
cd "$(dirname "$0")"; U=../../rtl/openaars/adv7511/pal_to_hd_upsample.sv; B=$HOME/.cache/f01crit
while IFS='|' read -r n f; do sed -E "$f" $U > $B/bad.sv; cmp -s $B/bad.sv $U && { echo "$n: changes nothing"; continue; }
	./scl_build.sh $B/bad.sv bad > /dev/null || { echo "$n: no build"; continue; }
	r=$(nice -n 19 $B/bad/obj/Vscl_top 3 50 23 | grep '^seed' | sed 's/.*| //'); echo "$n: $r"; done <<'F'
the flag without the move|s/o_val <= valid \&\& acc\[34:24\] == lc/o_val <= valid/
a second start restarts the program|s/if \(ir.op == FIN \&\& !start\) pc <= 7'd0/if (start || ir.op == FIN \&\& !start) pc <= 7'd0/
the program runs on after the end|s/if \(ir.op == FIN \&\& !start\) pc/if (ir.op == FIN \&\& !start \&\& !m31) pc/
q 2^-16 off|s/7'd4: w_i = n\(STQ, Q, 4'd0\)/7'd4: w_i = n(STQ, Q, 4'd1)/; s/STQ:     w_wd = \{1'b0, quo\[38:0\]\}/STQ:     w_wd = {1'b0, quo[38:0]} + {31'd0, ir.x[0], 8'd0}/
F
