#!/usr/bin/env bash
# Every bench of the Maggie unit once, with the planted errors; for tools/cloud/hzsim.sh run <worktree> . -- bash sim/maggie/all.sh
# 4 cores, half an hour; the logs come back in build/maggie_all, this output is the short form
cd "$(dirname "$0")"; export JOBS=4 JOBS_PAR=4; O=$PWD/../../build/maggie_all; mkdir -p $O; rc=0
t() { local n=$1 r=pass; shift; "$@" > $O/$n.txt 2>&1 || { r=FAIL; rc=1; }; echo "== $r $n ($SECONDS s)"; grep -i "^fail\|NOT FOUND\|MISSED\|^mutant\|changes nothing\|not build\|not seen" $O/$n.txt | cut -c1-150; }
t unit ./run.sh full
t unit_mut ./run.sh mutants
t speed ./run.sh speed
python3 table.py > $O/table.txt; cat $O/table.txt; cp build/{speed_*,scene,direct,batch,think,cpu,cpu0}_dut.log $O/
t mem mem/run.sh full; t mem_mut mem/run.sh mutants
t pix pix/run.sh 1000; t pix_mut pix/run.sh mutants
t span span/run.sh; t span_mut span/run.sh mut
t unit_iv env SIM=iv NAME=iv ./run.sh x1
exit $rc
