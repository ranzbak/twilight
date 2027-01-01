#!/usr/bin/env bash
# big.sh <name> [+plusargs]: how long the fences of Natty and of the blitter wait beside a CPUSHA of a dirty cache
cd "$(dirname "$0")"; C=../../../lib/AP68080 VASM=${VASM:-/opt/vbcc/bin/vasmm68k_mot}; n=$1; shift; mkdir -p build/p
for m in 1 8 5 7 15; do for st in 1 3; do p=build/p/big$m.$st
	[ -s $p.hex ] || { python3 -I big.py $m $st $p; $VASM -quiet -Fbin -m68040 -no-opt -o $p.bin $p.s; python3 $C/tb/bin2hex.py $p.bin $p.hex; }
	l=build/$n/big$m.$st.log; build/$n/obj/tb +prog=$p.hex +exp=$p.exp +turbo=1 +timeout=20000000 "$@" > $l 2>&1
	echo "$n blocks $m, every line in $st: $(grep -c '^AP080 PORT: PASS' $l) $(grep -h '^CRIT [^m]' $l | paste -sd' ') $(grep -m1 RULE $l)"; done; done
