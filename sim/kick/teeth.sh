#!/usr/bin/env bash
# teeth.sh [AP080=0|1]: the planted faults, one thread each, in parallel (JOBS_T at once, default 4).
# Each must end in KICK FAIL at the milestone given here.
set -uo pipefail
cd "$(dirname "$0")"
A=${1:-AP080=0}
./run.sh "$A" RUN=0 || exit 1
leg() { # name, first milestone missing, plusargs
	local n=$1 m=$2 got; shift 2
	./run.sh "$A" BUILD=0 TAG="tooth_$n" +beat=100000 "$@" > /dev/null
	got=$(grep "^KICK" "../../build/kick/tooth_$n.log")
	[[ $got == "KICK FAIL:"*"first milestone missing: $m "* ]] && echo "ok   $n: $got" || echo "BAD  $n (must miss milestone $m): $got"
}
free() { while (( $(jobs -rp | wc -l) >= ${JOBS_T:-4} )); do wait -n; done; }
leg vec   6 +fault=vec +fault_at=5 &          # after the ROM's chip RAM test, which would find it
free; leg vbl   6 +fault=vbl &
free; leg rom   3 +fault=rom &
free; leg dtack 6 +fault=dtack +fault_at=5 &
wait
