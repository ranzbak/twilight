#!/usr/bin/env bash
# F01 critic: faults of my own for sim/scl_seq (values) and for the keys' and palettes' proofs.
cd "$(dirname "$0")/../scl_seq"; U=rtl/openaars/adv7511/pal_to_hd_upsample.sv; mkdir -p build
sed '/^if \[ "$1" = faults \]/,$d' run.sh > build/one.sh
while IFS='|' read -r n f; do
	sed -E "$f" ../../$U > build/badc.sv; ! cmp -s build/badc.sv ../../$U || { echo "$n: changes nothing"; continue; }
	r=$(INSLOT=1 bash -c 'set -- x; . build/one.sh; one build/badc.sv 20000 5' run.sh | tail -1); case $r in FAIL*) echo "found: $n";; *) echo "NOT FOUND: $n ($r)";; esac
done <<'F'
half a line, 2^-24 off|s/mem\[HALF\]    = 40'd8388608/mem[HALF]    = 40'd8388609/
move not sign-extended|s/XL:      w_hi = \{\{5\{lc\[10\]\}\}, lc\}/XL:      w_hi = {5'd0, lc}/
VPOS not sign-extended|s/XV:      w_hi = \{\{8\{voff\[7\]\}\}, voff\}/XV:      w_hi = {8'd0, voff}/
TOP not sign-extended|s/16'd0 : \{\{4\{topm\[11\]\}\}, topm\}/16'd0 : {4'd0, topm}/
W \/ 2 not rounded down|s/w_hi = \{5'd0, wm\[11:1\]\}/w_hi = {5'd0, wm[11:1] + {10'd0, wm[0]}}/
half product rounds to 0|s/w_wd = \{mp\[39\], mp\[39:1\]\}/w_wd = {mp[39], mp[39:1]} + 40'(mp[39] \& mp[0])/
p not limited|s/7'd15: w_i = f\(LD, Z\)/7'd15: w_i = f(LD, P)/
d at q + band compared the other way at equal|s/7'd46: w_i = n\(SUB, D, 4'd0\)/7'd46: w_i = n(SUB, D, 4'd0)/;s/7'd29: w_i = n\(LD, D, 4'd0\)/7'd29: w_i = n(LD, Z, 4'd0)/
T taken once only (inputs held: cannot be seen here)|s/7'd3: w_i = n\(STX, TL, XT\)/7'd3: w_i = n(LD, TL, XT)/
KM of 60 Hz|s/hz60 \? KM60 : KM50/KM50/
F
