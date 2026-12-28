#!/usr/bin/env bash
# The long run, for tools/cloud/hzsim.sh run <worktree> . -- bash sim/maggie/pix/vm.sh
set -euo pipefail
cd "$(dirname "$0")"; export JOBS=4
./run.sh "${1:-5000}"; ./run.sh mutants
