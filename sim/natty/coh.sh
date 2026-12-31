#!/usr/bin/env bash
# NATTY_COH without a core: natty and natty_mem beside a model of the cache and of the stores on their way (coh_tb.sv).  Verilator, half a minute.
#   ./coh.sh [+plusargs]     MUT=<name> ./coh.sh   a planted fault, MUST FAIL       ./coh.sh mutants   all of them
# (sim/kick/natty.sh wait, fill have the real core; they need its repair T089 to pass)
set -e
cd "$(dirname "$0")"
S=$HOME/.cache/simslot.sh; [ ! -x $S ] || [ -n "$INSLOT" ] || INSLOT=1 exec $S "$PWD/${0##*/}" "$@"
R=../../rtl/natty; B=build/coh${MUT:+_$MUT}; mkdir -p $B
declare -A M=(   # on natty_mem.v
  [noask]="s/wire *may *= .*/wire may = 1'b1;/"
  [late]="s/snd_ok \&\& snd_req \&\& mineq/snd_ok \&\& snd_req/"             # the answer to an earlier reading's question counts for this one
  [line]="s/snd_ln <= rd_addr\[31:6\]/snd_ln <= {rd_addr[31:7], 1'b0}/"
  [took]="s/wr_took\[at\[0\]\]/1'b1/"
  [sent]="s/wr_sent\[at\[0\]\]/1'b1/"
  [swap]="s/wr_took\[at\[0\]\]/wr_took[!at[0]]/;s/wr_sent\[at\[0\]\]/wr_sent[!at[0]]/"
  [back]="s/if (snd_ok) snd_req <= 1'b0;/if (snd_ok || !go) snd_req <= 1'b0;/"      # the question is taken back
  [push]="s/wr_push <= out\[0\] \&\& !free/wr_push <= 1'b0/"                          # a line that the CPU stores into without a pause stays there
  [nohurry]="s/if (hurry || /if (/"                                              # a sample that is due waits for the core
  [endless]="s/ || (\&held)//"                                             # a channel that starts waits as long as the core likes
  [short]="s/reg  \[11:0\] held  = 12'd0/reg  [8:0] held  = 9'd0/"                # ... and hardly at all
  [sticky]="s/if (!go || f_last) begin mineq <= 1'b0; out <= 2'd0; free <= 1'b0; end/if (!go || f_last) mineq <= 1'b0;/"
)
if [ "$1" = mutants ]; then rc=0; for m in "${!M[@]}"; do
  if MUT=$m "$PWD/${0##*/}" > build/mut_coh_$m.log 2>&1; then echo "MISSED  $m"; rc=1; elif grep -q "TB: FAIL" build/mut_coh_$m.log; then echo "found   $m: $(grep -m1 '^FAIL' build/mut_coh_$m.log)"; else echo "BROKEN  $m"; tail -3 build/mut_coh_$m.log; rc=1; fi
done; exit $rc; fi
cp ${SRC:-$R/natty_mem.v} $B/natty_mem.v
if [ -n "$MUT" ]; then sed -i "${M[$MUT]}" $B/natty_mem.v; ! cmp -s $B/natty_mem.v $R/natty_mem.v || { echo "MUT=$MUT changes nothing"; exit 2; }; fi
verilator --binary --timing -j ${JOBS:-2} -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN --top-module coh_tb --Mdir $B/v -o tb coh_tb.sv $R/natty.v $B/natty_mem.v > $B/build.log 2>&1 || { grep -A3 "%Error\|error:" $B/build.log | head -20; exit 2; }
rc=0
leg() { echo "$1: $*"; $B/v/tb "${@:2}" | grep -v "^-" | tee $B/leg.log; grep -q "TB: PASS" $B/leg.log || rc=1; }
if [ $# -gt 0 ]; then leg 1 "$@"; else
  leg 1; leg 2 +long=60 +stores=300 +seed=2; leg 3 +nchip=8 +chip=1500 +long=60 +seed=3; leg 4 +per=59 +ans=300 +seed=4; leg 5 +ans=500000 +seed=5; leg 6 +hot=1 +stores=0 +all=1 +long=60 +nch=6 +us=8000 +seed=6; fi
exit $rc
