#!/usr/bin/env bash
# own.sh: g07.s on the whole machine with the new and the old rtl/minimig, in the copies that kick.sh made; on the simulation VM.  g07.rom beside it (vasm, see g07.s) in ROM.
set -uo pipefail
cd "$(dirname "$0")"; H=$PWD; T=/root/g07kick; mkdir -p build
for m in new old; do (cp kicktap.sv $T/$m/sim/g07_ab/tap2.sv; cd $T/$m/sim/kick; EXTRA=../g07_ab/tap2.sv JOBS=3 bash run.sh AP080=1 TAG=own ROM="$(readlink -f "${ROM:-$H/g07.rom}")" +own=1 +param=1 +w_total=400 L2=0 > $H/build/own_$m.log 2>&1; echo "$m: $(grep '^KICK' $H/build/own_$m.log)") & done; wait
