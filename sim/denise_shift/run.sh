#!/usr/bin/env bash
# The Denise sprite and bitplane shifters against the ones of commit bda2bf99.
#   ./run.sh [seed]
#   MUT=1 ./run.sh    a pixel count that starts one late: MUST fail
set -e
cd "$(dirname "$0")"; mkdir -p build
R=../../rtl/minimig; F="denise_sprites denise_sprites_shifter denise_bitplanes denise_bitplane_shifter"
for f in $F; do
  git show bda2bf99:rtl/minimig/$f.v | sed -E 's/\b(denise_(sprites_shifter|bitplane_shifter|sprites|bitplanes))\b/o_\1/' > build/o_$f.v
  cp $R/$f.v build/$f.v
done
[ "${MUT:-0}" = 1 ] && sed -i "s/cnt <= 7'd0/cnt <= 7'd1/" build/denise_sprites_shifter.v
verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -O3 --x-initial 0 --top-module tb --Mdir build/obj \
  tb.v build/denise_*.v build/o_denise_*.v > build/vl.log 2>&1 || { tail -20 build/vl.log; exit 1; }
nice -n 19 build/obj/Vtb +verilator+seed+${1:-1} | tee build/run.log
grep -q ^PASS build/run.log
