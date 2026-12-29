#!/usr/bin/env bash
# maggie.sh [plain|coh|teeth|cohteeth]...: the span unit in the whole machine (maggie.c, README.md).  JOBS_T legs at a time (default 4).
# coh legs need a core with EXT_WRITER: CORE080=<folder> in the environment, or lib/AP68080.  Logs: build/kick/mg_*.log.
set -uo pipefail
cd "$(dirname "$0")"
L=../../build/kick; mkdir -p "$L"; rm -f "$L"/mg_*.res
free() { while (( $(jobs -rp | wc -l) >= ${JOBS_T:-4} )); do wait -n; done; }
leg() { # <tag> <PASS, or the pattern of the FAIL> <run.sh arguments>
	local t=$1 must=$2 got; shift 2
	JOBS=2 ./run.sh AP080=1 DDR3=1 TAG="mg_$t" +fast=3 +slow=3 +turbo=3 +beat=100000 "$@" > "$L/mg_$t.txt" 2>&1
	got=$(grep "^KICK" "$L/mg_$t.log" || tail -n 1 "$L/mg_$t.txt")
	if [ "$must" = PASS ]; then [[ $got == "KICK PASS"* ]] && r=ok || r=BAD
	else [[ $got =~ KICK\ FAIL.*($must) ]] && r=ok || r="BAD (not: $must)"; fi
	echo "$r $t: ${got%; first milestone*} $(grep -o '([0-9.]* ms of Amiga time)' "$L/mg_$t.log")" | tee "$L/mg_$t.res"
}
for a in "${@:-plain}"; do case $a in
plain) leg plain PASS MAGGIE=1 ROM=maggie & free ;;
teeth)
	leg x_busy  "test 03"  MAGGIE=1 ROM=maggie FAULT=mgbusy & free
	leg x_resp  "test|no instruction|time" MAGGIE=1 ROM=maggie FAULT=mgresp +w_total=100 & free
	# FAULT=mgfence survives here (README.md): sim/maggie/port finds it
	leg x_push  "test (0[45]|1)"  MAGGIE=1 ROM=maggie_coh & free ;;          # no push, and the cache knows nothing
coh) leg coh PASS MAGGIE=1 COH=1 ROM=maggie_coh & free ;;
cohteeth) leg x_stb "test (05|1)" MAGGIE=1 COH=1 ROM=maggie_coh FAULT=mgstb & free ;;
*) echo "maggie.sh: $a?"; exit 2 ;;
esac; done
wait
cat "$L"/mg_*.res | grep -q "^BAD" && { echo "=== MAGGIE FAILED"; exit 1; }
echo "=== MAGGIE OK"
