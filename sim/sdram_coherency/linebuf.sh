#!/usr/bin/env bash
# The line buffer's rule (a CPU write into its line drops it) in the controllers we build, and its mutant.  6 jobs, on the VM:
#   tools/cloud/hzsim.sh run . . -- bash sim/sdram_coherency/linebuf.sh
# F6 must have 0 errors, and 80 with the mutant.  F5 (a CPU reset right behind a write) must have 0 in every leg (C03).  Two rounds take
# 10 to 16 minutes; the P2C checks need ROUNDS=50.
cd "$(dirname "$0")"; mkdir -p build; rm -f build/lb_*.txt
leg() { local n=$1; shift; { env RUNTAG=lb_$n "$@" fast sg7 +rounds=${ROUNDS:-2} +noblit; } > build/lb_$n.txt 2>&1; }
leg w0y0      WCOMB=0 WAYS=0 ./run.sh & leg w1y1 ./run.sh & leg w1y0 WAYS=0 ./run.sh & leg w0y1 WCOMB=0 ./run.sh &
leg w0y0_mut  WCOMB=0 WAYS=0 MUT=keepline ./run.sh & leg w1y1_mut MUT=keepline ./run.sh &
wait
for f in build/lb_*.txt; do echo "== $(basename "$f" .txt)"; grep -E 'FAILED|FAIL:|PASS|rror' "$f" | grep -v ' 0 FAILED'; done
