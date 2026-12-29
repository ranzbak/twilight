#!/usr/bin/env bash
# For tools/cloud/hzsim.sh run <worktree> . -- bash sim/honig/vm.sh <what run.sh takes> ..: 4 cores, the logs come back in build/honig_unit
cd "$(dirname "$0")"; JOBS=${JOBS:-4} ./run.sh "$@"; rc=$?
mkdir -p ../../build/honig_unit; cp build/*.log build/*.gen build/*result.txt build/mutants.txt ../../build/honig_unit/ 2>/dev/null
exit $rc
