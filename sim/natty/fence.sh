#!/usr/bin/env bash
# NATTY_COH: the stores on their way to the DDR3 are there before Natty reads (fence_tb.sv), without and with the L2 cache.  Verilator, a few seconds.
#   ./fence.sh     MUT=<name> ./fence.sh   a planted fault, MUST FAIL       ./fence.sh mutants   all of them
set -e
cd "$(dirname "$0")"
S=$HOME/.cache/simslot.sh; [ ! -x $S ] || [ -n "$INSLOT" ] || INSLOT=1 exec $S "$PWD/${0##*/}" "$@"
R=../../rtl; B=build/fence${MUT:+_$MUT}; mkdir -p $B
declare -A M=(   # on natty_mem.v and ddr3_fastram.v
  [card]="s/bstate != B_WRITE \&\& !wc_v;\$/bstate != B_WRITE;/"               # a store still in the card's combine buffer
  [push]="s/ wr_push ||//"                                                        # one line, stored into without a pause, never leaves that buffer
  [took]="s/wr_took\[at\[0\]\]/1'b1/"
  [sent]="s/wr_sent\[at\[0\]\]/1'b1/"
)
if [ "$1" = mutants ]; then rc=0; for m in "${!M[@]}"; do
  if MUT=$m "$PWD/${0##*/}" > build/mut_fence_$m.log 2>&1; then echo "MISSED  $m"; rc=1; elif grep -q "TB: FAIL" build/mut_fence_$m.log; then echo "found   $m: $(grep -m1 '^FAIL' build/mut_fence_$m.log)"; else echo "BROKEN  $m"; tail -3 build/mut_fence_$m.log; rc=1; fi
done; exit $rc; fi
cp $R/natty/natty_mem.v $R/ddr3/ddr3_fastram.v $B/
if [ -n "$MUT" ]; then sed -i "${M[$MUT]}" $B/*.v; ! { cmp -s $B/natty_mem.v $R/natty/natty_mem.v && cmp -s $B/ddr3_fastram.v $R/ddr3/ddr3_fastram.v; } || { echo "MUT=$MUT changes nothing"; exit 2; }; fi
rc=0
for l in 0 1; do
  verilator --binary --timing -j ${JOBS:-2} -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN --top-module fence_tb -GL2=$l --Mdir $B/v$l -o tb fence_tb.sv ../ddr3/mem_stub.v $B/natty_mem.v $B/ddr3_fastram.v $R/sdram/dpram_inf_generic.v \
    -y $R/ddr3 -y $R/sdram +libext+.v > $B/build.log 2>&1 || { grep -A3 "%Error\|error:" $B/build.log | head -20; exit 2; }
  echo "L2 = $l"; $B/v$l/tb | grep -v "^-" | tee $B/leg.log; grep -q "TB: PASS" $B/leg.log || rc=1
done
exit $rc
