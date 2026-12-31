#!/usr/bin/env bash
# memtest.sh [teeth] [seeds=<n>]: memtest.s, the memory test of the whole path (README.md, "The memory test").
# Every leg must say KICK PASS; with "teeth" every planted fault must be found ("noack": survived).  JOBS_T legs at a time (default 4).
# In the environment: BUILD=0: the simulators are there already; ONLY=<pattern>: only these legs or faults.  Logs: build/kick/mt_*.log.
set -uo pipefail
cd "$(dirname "$0")"
A=AP080=1 TEETH=0 SEEDS=1
for a in "$@"; do case $a in teeth) TEETH=1 ;; seeds=*) SEEDS=${a#*=} ;; *) echo "memtest.sh: $a?"; exit 2 ;; esac; done
L=../../build/kick; mkdir -p "$L"; rm -f "$L"/mt_*.res
free() { while (( $(jobs -rp | wc -l) >= ${JOBS_T:-4} )); do wait -n; done; }
leg() { # <tag> <PASS, or the pattern of the FAIL> <run.sh arguments>
	local t=$1 must=$2 got; shift 2; [[ $t =~ ${ONLY:-.} ]] || return 0
	./run.sh "$A" ROM=memtest TAG="mt_$t" BUILD=0 +beat=100000 +w_total=300 "$@" > /dev/null 2>&1
	got=$(grep "^KICK" "$L/mt_$t.log" || echo "no verdict")
	if [ "$must" = PASS ]; then [[ $got == "KICK PASS"* ]] && r=ok || r=BAD
	else [[ $got =~ KICK\ FAIL.*($must) ]] && r=ok || r="BAD (not: $must)"; fi
	echo "$r $t: ${got%; first milestone*} $(grep -o '([0-9.]* ms of Amiga time)' "$L/mt_$t.log")" | tee "$L/mt_$t.res"
}
if [ $TEETH = 0 ]; then
	# DDR3=0: chip, slow, Zorro II, two SDRAM Zorro III boards; DDR3=1: chip, slow, Zorro II, RTG, four DDR3 boards, SDRAM Zorro III
	for d in 0 1; do ./run.sh "$A" DDR3=$d RUN=0 BUILD=${BUILD:-1} || exit 1; done
	for d in 0 1; do for u in 0 3; do
		c="DDR3=$d +fast=3 +slow=3 +turbo=$u +boards=$((d ? 9 : 5))"
		leg "d${d}_t${u}_mem" PASS $c +param=1 & free
		leg "d${d}_t${u}_irq" PASS $c +param=2 & free
		for s in $(seq "$SEEDS"); do leg "d${d}_t${u}_reset$s" PASS $c +param=4 +seed="$s" & free; done
	done; done
	# 8 MB of chip RAM in place of the Zorro II board; c8_switch: from reset 12 on, with dirty lines of that board
	./run.sh "$A" CHIP8M=1 RUN=0 BUILD=${BUILD:-1} || exit 1
	c="CHIP8M=1 +fast=3 +slow=3 +turbo=0"
	leg c8_mem    PASS $c +boards=7 +minhi=1000 +chip8m=1 +param=1 & free
	leg c8_irq    PASS $c +boards=7 +chip8m=1 +param=2 & free
	leg c8_reset  PASS $c +boards=5 +chip8m=1 +param=4 & free
	leg c8_switch PASS $c +boards=5 +chip8m=2 +param=4 & free
else
	tooth() { [[ $1 =~ ${ONLY:-.} ]] || return 0; ./run.sh "$A" DDR3="$2" FAULT="$1" $(grep -o "CHIP8M=1" <<< "$*") RUN=0 && leg "x_$1$(grep -q CHIP8M=1 <<< "$*" && echo _c8)" "$3" DDR3="$2" FAULT="$1" +fast=3 +slow=3 "${@:4}"; }
	export JOBS=2
	tooth decode   1 "test|no instruction|halted"  +turbo=0 +param=1 & free
	tooth bytes    0 "test 02"                     +turbo=3 +param=1 & free
	tooth nosnoop  0 "test 06"                     +turbo=0 +param=1 & free
	tooth norstreq 1 "test 11"                     +turbo=0 +param=4 +noack=1 & free
	tooth hold     0 "test 11|did not answer"      +turbo=0 +param=4 & free
	tooth hold8    0 "test 12"                     CHIP8M=1 +chip8m=2 +turbo=0 +param=4 & free
	tooth top8     0 "test|halted|no instruction"  CHIP8M=1 +chip8m=1 +turbo=0 +param=1 & free
	tooth tg8      0 "long words written"          CHIP8M=1 +chip8m=1 +turbo=0 +param=1 +minhi=1000 & free
	grep -qsw chip8m "${CORE080:-../../lib/AP68080}/rtl/ap68080.sv" &&      # a core that caches code from there
	tooth snoop8   0 "test 06"                     CHIP8M=1 +chip8m=1 +turbo=0 +param=1 & free
	tooth hurry    0 "test 13|did not answer"      +turbo=0 +param=4 & free
	tooth noack    0 PASS                          +turbo=3 +param=4 +noack=1 & free   # the reset comes all the same
fi
wait
! grep -q "^BAD" "$L"/mt_*.res || {      # (not cat | grep -q: with pipefail a BAD could get lost)
  echo "=== MEMTEST FAILED"; exit 1; }
echo "=== MEMTEST OK"
