#!/usr/bin/env bash
# Critic of S08 and X01, one queue (about 90 minutes on 16 cores; merged.sh is the healthy tree's legs):
#   part<n>, eagatest's leg 4096 in parts; stress, critpic.c with EAGA_CHIP = 1 and 0; equal, no picture from chip RAM asked for, EAGA_CHIP = 0 and 1 clock for clock
#   (+bus=1: sums over the chipset's bus, its picture and the SDRAM's pins).  Planted faults: teeth.sh
cd "$(dirname "$0")/../kick"; O=$PWD/../crit_s08/build; mkdir -p $O build/eagatest
export CORE080=$PWD/../../vm_lib/AP68080
SW="AP080=1 DDR3=1 HONIG=1 COH=1 ECOH=1 CMAP=1 NATTY=1 NCOH=1 POST=1 LINE64=1 LINEW=1 B2B=1 CHIP8M=1 L2=0 WC=0"
P="+fast=3 +slow=3 +turbo=3 +beat=100000"
gcc -std=gnu11 -O2 ../../amiga_sw/EagaTest/host.c ../../amiga_sw/EagaTest/pic.c -o build/eagatest/host
free() { while (( $(jobs -rp | wc -l) >= $1 )); do wait -n; done; }
et() { # name fault param pictures
	local d=build/eagatest/$1; rm -rf $d; mkdir -p $d
	./run.sh $SW ECHIP=1 ${2:+FAULT=$2} BUILD=0 ROM=eagatest TAG=$1 +param=$3 $([ $(($3 & 512)) = 0 ] || echo +chip8m=1) +shots=$d $P +w_total=20000 > $O/$1.log 2>&1
	python3 -I ../../amiga_sw/EagaTest/look.py build/eagatest/host $d $4 > $O/$1.look 2>&1; local r=$?
	mkdir -p $O/wrong; for f in $(grep -v "right$\|as it must" $O/$1.look | grep -o "^shot[^:]*" | head -2); do [ -n "$2" ] || cp $d/$f $O/wrong/$1_$f; done; rm -rf $d
	echo "$1: $(grep ^KICK $O/$1.log | cut -c1-70); look $r, $(grep -c "right$" $O/$1.look) right, $(grep -v "right$\|as it must" $O/$1.look | tail -3 | tr '\n' '|')"; }
bld() { for i; do (( $(jobs -rp | wc -l) < 2 )) || wait -n; { JOBS=3 ./run.sh $SW $i ROM=pip RUN=0 > $O/b_${i#*=}.log 2>&1 && echo "built $i" || echo "NOT BUILT $i: $(tail -n2 $O/b_${i#*=}.log)"; } & done; wait; }
st() { ./run.sh $SW ECHIP=$1 BUILD=0 ROM=critpic TAG=stress_$1_$2 +param=$(($2 * 16 + 1)) $P +w_total=9000 > $O/stress_$1_$2.log 2>&1; echo "stress_$1_$2: $(grep ^KICK $O/stress_$1_$2.log)"; }
pi() { ./run.sh $SW ECHIP=1 FAULT=$1 BUILD=0 ROM=pip TAG=$1$2 $P $2 > $O/$1$2.log 2>&1; echo "$1 pip $2: $(grep -q "^KICK PASS" $O/$1$2.log && echo missed || echo found) $(grep "^KICK" $O/$1$2.log | cut -c1-100)"; }
eq() { local t=$1; shift; for e in 0 1; do ./run.sh $SW ECHIP=$e BUILD=0 TAG=eq$e$t +bus=1 +w_total=9000 "$@" > $O/eq$e$t.log 2>&1 & done; wait
	for e in 0 1; do grep "^BUS\| BUS\|test\|clk_114 cycles\|^KICK" $O/eq$e$t.log | sed 's/, [0-9]* s, .*//' > $O/eq$e$t.txt; done
	echo "equal $t: $(wc -l < $O/eq1$t.txt) lines, $(grep -c BUS $O/eq1$t.txt) sums, $(diff $O/eq0$t.txt $O/eq1$t.txt | grep -c '^[<>]') differ; $(grep ^KICK $O/eq1$t.log); $(grep -o '^[0-9]* clk_114' $O/eq1$t.log)"; }
JOBS=14 ./run.sh $SW ECHIP=1 ROM=critpic RUN=0 2>&1 | tail -n 2
bld ECHIP=0 & BP=$!
N=(0 10 10 6 6 6 6 4)
for w in 4 7 5 6; do free 9; st 1 $w & done
for p in 3 2 7 5 1 4 6; do free 9; et part$p "" $((4096 + p * 8192)) ${N[$p]} & done
wait $BP
free 10; eq slots2 ROM=slots +param=1 +fast=3 +slow=3 & free 10; eq slots8 ROM=slots +param=9 +chip8m=1 +fast=3 +slow=3 & free 10; eq earegs ROM=earegs +fast=3 +slow=3 +turbo=3 & free 10; eq fill ROM=nattyfill +fast=3 +slow=3 +turbo=3 &
for w in 4 7 5 6; do free 10; st 0 $w & done
for p in 2 3 7; do free 13; et part${p}_8 "" $((4608 + p * 8192)) ${N[$p]} & done
wait
for l in $O/stress_*.log; do echo "== $l"; grep -a "DRY\|LINE\|ASK\|FILL\|test" $l | tail -n 200 | cut -c1-200; done | head -c 60000
