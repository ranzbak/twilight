#!/usr/bin/env bash
# l2.sh: the SDRAM's second-level cache without its storage (SDRAM_L2=0) against today's: what chip RAM reads cost
# (chipspd.s, clocks of 113 MHz) and the memory test.  Two simulators, 9 legs, JOBS_T at a time (6).
set -uo pipefail
cd "$(dirname "$0")"; O=../../build/kick; mkdir -p "$O"
for l in 0 1; do JOBS=${JOBS:-3} ./run.sh AP080=1 L2=$l RUN=0 > "$O/l2_build$l.txt" 2>&1 & done; wait
free() { while (( $(jobs -rp | wc -l) >= ${JOBS_T:-6} )); do wait -n; done; }
leg() { local t=$1; shift; ./run.sh AP080=1 BUILD=0 TAG="$t" +beat=100000 +w_total=300 "$@" > /dev/null 2>&1; }
for l in 0 1; do for u in 3 0; do leg spd_l${l}_t$u L2=$l ROM=chipspd +turbo=$u +param=1 & free; done; done
M="ROM=memtest +fast=3 +slow=3 +boards=5"
leg mt_l1_t3_mem L2=1 $M +turbo=3 +param=1 & free
leg mt_l0_t3_mem L2=0 $M +turbo=3 +param=1 & free
leg mt_l0_t3_irq L2=0 $M +turbo=3 +param=2 & free
leg mt_l0_t3_reset L2=0 $M +turbo=3 +param=4 +seed=1 & free
leg mt_l0_t0_mem L2=0 $M +turbo=0 +param=1 &
wait
for f in "$O"/spd_*.log; do echo "$(basename "$f" .log): $(awk '/test 0/ {if (p) printf "%s=%d ", n, $1 - p; p = $1; for (i = 1; i < NF; i++) if ($i == "test") n = $(i + 1)}' "$f") $(grep '^KICK' "$f")"; done
rc=0; for f in "$O"/mt_l*.log; do v=$(grep '^KICK' "$f" || echo "no verdict"); echo "$(basename "$f" .log): $v $(tail -40 "$f" | grep -o '([0-9.]* ms of Amiga time)')"; [[ $v == "KICK PASS"* ]] || rc=1; done
exit $rc
