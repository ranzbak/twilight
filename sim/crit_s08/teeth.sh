#!/usr/bin/env bash
# Critic of S08 and X01: my planted faults in the whole machine, each with the first words of why.  A leg without a KICK line has not run.  Healthy: merged.sh.
#   teeth.sh fence             the fence's, pip.c with and without the bench's own look; on the rented machine (NOBUILD=1: they are built)
#   teeth.sh <fault> <leg>..   one of S08's in legs of EagaTest, one after the other
# 2027-01-01: kdrv found by 1024, kcn by 768; kfshown and kfbyte by both, kfe4 by the bench's look only, kfpage (other copies of the page, $DF03DC ..) by neither; klow (Honig waits for a
# picture in chip RAM) passes ../eaga/chip_port.sh's bench too; k8m not run
cd "$(dirname "$0")/../kick"; O=$PWD/../crit_s08/build; mkdir -p $O build/eagatest
export CORE080=$PWD/../../vm_lib/AP68080
SW="AP080=1 DDR3=1 HONIG=1 COH=1 ECOH=1 CMAP=1 NATTY=1 NCOH=1 POST=1 LINE64=1 LINEW=1 B2B=1 CHIP8M=1 L2=0 WC=0"
P="+fast=3 +slow=3 +turbo=3 +beat=100000"
verdict() { grep -q "^KICK" $1 || { echo "HAS NOT RUN: $(tail -n 1 $1)"; return; }; grep -q "^KICK PASS" $1 && echo missed || echo "found: $(grep "^KICK" $1 | head -1 | cut -c1-150)"; }
if [ "$1" = fence ]; then
	for f in kfpage kfshown kfe4 kfbyte; do for n in "" +nowatch; do
		( [ -n "$n$NOBUILD" ] || JOBS=3 ./run.sh $SW FAULT=$f ROM=pip RUN=0 > $O/b_$f.log 2>&1 || tail -n 2 $O/b_$f.log ); ( ./run.sh $SW FAULT=$f BUILD=0 ROM=pip TAG=$f$n $P $n > $O/$f$n.log 2>&1; echo "$f ${n:-watched}: $(verdict $O/$f$n.log)" ) & done; done; wait; exit
fi
f=$1; shift; declare -A N=([256]=6 [768]=6 [1024]=9 [1536]=12)
JOBS=1 ./run.sh $SW ECHIP=1 FAULT=$f ROM=eagatest RUN=0 2>&1 | grep "rror"
gcc -std=gnu11 -O2 ../../amiga_sw/EagaTest/host.c ../../amiga_sw/EagaTest/pic.c -o build/eagatest/host
for l; do d=build/eagatest/${f}_$l; rm -rf $d; mkdir -p $d
	nice -n 19 ./run.sh $SW ECHIP=1 FAULT=$f BUILD=0 ROM=eagatest TAG=${f}_$l +param=$l $([ $((l & 512)) = 0 ] || echo +chip8m=1) +shots=$d $P +w_total=20000 > $O/${f}_$l.log 2>&1
	python3 -I ../../amiga_sw/EagaTest/look.py build/eagatest/host $d ${N[$l]} > $O/${f}_$l.look 2>&1
	echo "$f $l: $(grep "^KICK" $O/${f}_$l.log | cut -c1-80 || echo HAS NOT RUN); $(tail -n 1 $O/${f}_$l.look); $(grep -m2 WRONG $O/${f}_$l.look | tr '\n' ' ')"; done
