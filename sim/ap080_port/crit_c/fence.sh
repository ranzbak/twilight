#!/usr/bin/env bash
# fence.sh: what wr_push costs in both directions beside CPUSHA of a dirty cache: how long the fences of Natty and the blitter wait, how long a push, an interrupt and an instruction do.
# The machine as it is (new), without the room condition's !wr_push (old), DDR3_LINEW=0 (off).  JOBS, P
set -u; cd "$(dirname "$0")"; export C=../../../lib/AP68080 VASM=${VASM:-/opt/vbcc/bin/vasmm68k_mot}; mkdir -p build/p
bash run.sh build new; bash run.sh build old 'fast=s/lw_req \&\& !wr_push \&\&/lw_req \&\&/'; LINEW=0 bash run.sh build off
for k in "1 1" "5 1" "15 1" "15 3"; do set -- $k; p=build/p/big$1.$2; python3 -I big.py $1 $2 $p; $VASM -quiet -Fbin -m68040 -no-opt -o $p.bin $p.s; python3 $C/tb/bin2hex.py $p.bin $p.hex; done
one() { IFS='|' read -r n k t a <<< "$1"; l=build/$n/f$k.$t.log; build/$n/obj/tb +prog=build/p/big$k.hex +exp=build/p/big$k.exp +turbo=1 +timeout=30000000 $a > $l 2>&1
 echo "$k $t $n: $(grep -c '^AP080 PORT: PASS' $l) $(grep -c '^CRIT memory' $l) $(grep -h '^CRIT push' $l) $(grep -ho 'fence [0-9]* [a-z ]*most' $l | paste -sd' ') $(grep -m1 'RULE\|ERROR\|time limit' $l)"; }; export -f one
B="+snd +blt"; I="+irqp=3000"
for k in 1.1 5.1 15.1 15.3; do for n in new old off; do
echo "$n|$k|a_irq|$I"; echo "$n|$k|b_normal|$B $I +scan +eng"; echo "$n|$k|c_hard|$B $I +sgap=0 +bgap=0 +scan +eng"; echo "$n|$k|d_hardnoirq|$B +sgap=0 +bgap=0 +scan +eng"; echo "$n|$k|e_full|$B $I +sgap=0 +bgap=0 +engfull"; echo "$n|$k|f_ham|$I +scan +eng +hon=170 +hoff=0"; echo "$n|$k|g_plain|"
done; done | xargs -P ${P:-4} -I{} bash -c 'one "{}"' | sort
