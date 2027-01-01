#!/usr/bin/env bash
# Critic of S08 and X01: the legs of sim/kick on the merged tree with the switches of the board's image and EAGA_CHIP=1.  On the rented machine: needs vm_lib/ (cores and ROMs; make them here with ROMONLY)
#   merged.sh [<leg>]...    a leg: see leg() calls; without: all.  Logs: sim/crit_s08/build/<leg>.log
cd "$(dirname "$0")/../kick"; O=$PWD/../crit_s08/build; mkdir -p $O build/eagatest
export CORE080=$PWD/../../vm_lib/AP68080
SW="AP080=1 DDR3=1 HONIG=1 COH=1 ECOH=1 CMAP=1 NATTY=1 NCOH=1 POST=1 LINE64=1 LINEW=1 B2B=1 ECHIP=${ECHIP:-1} CHIP8M=1 L2=0 WC=0"
gcc -std=gnu11 -O2 ../../amiga_sw/EagaTest/host.c ../../amiga_sw/EagaTest/pic.c -o build/eagatest/host
JOBS=14 ./run.sh $SW ROM=natty RUN=0 2>&1 | tail -3
want=" $* "
free() { while (( $(jobs -rp | wc -l) >= ${J:-13} )); do wait -n; done; }
leg() { local t=$1; shift; [ "$want" = "  " ] || [[ $want == *" $t "* ]] || return 0; free
	( ./run.sh $SW BUILD=0 TAG=$t$SUF +fast=3 +slow=3 +turbo=3 +beat=100000 "$@" > $O/$t$SUF.log 2>&1; echo "$t$SUF: $(grep "^KICK" $O/$t$SUF.log || tail -n1 $O/$t$SUF.log)" ) & }
leg earegs ROM=earegs; leg copper ROM=copper; leg copper8 ROM=copper +chip=8 +fmode=0; leg copper0 ROM=copper +chip=0 +fmode=0
leg pip ROM=pip; leg pip8 ROM=pip +chip=8 +fmode=0
leg cophonig ROM=cophonig; leg copall ROM=copall +w_total=3000; leg eaga ROM=eaga; leg coh ROM=honig_coh
leg natty ROM=natty +w_total=60; leg natty8 ROM=natty +chip8m=1 +w_total=60; leg nattycop ROM=copnatty
leg nattywait ROM=nattyco; leg nattyfill ROM=nattyfill
for l in 1 2 4 8 16 64 192 256 768 1024 1536 2048; do rm -rf build/eagatest/$l; mkdir -p build/eagatest/$l
	leg et$l ROM=eagatest +param=$l $([ $((l & 512)) = 0 ] || echo +chip8m=1) +shots=build/eagatest/$l +w_total=9000; done
wait
declare -A N=([1]=16 [2]=16 [4]=10 [8]=11 [16]=12 [64]=4 [192]=0 [256]=6 [768]=6 [1024]=9 [1536]=12 [2048]=4)
for l in "${!N[@]}"; do [ -f $O/et$l.log ] && { echo -n "et$l "; python3 -I ../../amiga_sw/EagaTest/look.py build/eagatest/host build/eagatest/$l ${N[$l]} 2>&1 | tail -2; }; done
for l in wait fill; do [ -f $O/natty$l.log ] && ./natty.sh judge $l $O/natty$l.log; echo "judge $l: $?"; done
rm -rf build/eagatest/*/shot*.ppm
