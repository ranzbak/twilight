#!/usr/bin/env bash
# For tools/cloud/hzsim.sh run <worktree> . -- bash sim/maggie/vm.sh <what run.sh takes> ..: 4 cores, the logs come back in build/maggie_unit
cd "$(dirname "$0")"; JOBS=${JOBS:-4} ./run.sh "$@"; rc=$?
mkdir -p ../../build/maggie_unit; cp build/*.log build/*.gen build/*result.txt build/mutants.txt ../../build/maggie_unit/ 2>/dev/null
exit $rc
