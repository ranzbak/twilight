#!/usr/bin/env bash
# The Denise sprite and bitplane shifters against the ones of commit bda2bf99; as ours
# since G04 L3 and L4, those take the sprite's words one lores pixel earlier here (tb.v: spres_o) and
# only the odd sprite's attach bit counts.
#   ./run.sh [seed]
#   CHIPSET_LUTRAM=1 ./run.sh    with the registers in LUT RAM (F01)
#   MUT=1 ./run.sh    a pixel count that starts one late: MUST fail
set -e
cd "$(dirname "$0")"; mkdir -p build
R=../../rtl/minimig; F="denise_sprites denise_sprites_shifter denise_bitplanes denise_bitplane_shifter"
for f in $F; do
  git show bda2bf99:rtl/minimig/$f.v | sed -E 's/\b(denise_(sprites_shifter|bitplane_shifter|sprites|bitplanes))\b/o_\1/' > build/o_$f.v
  cp $R/$f.v build/$f.v
done
[ "${CHIPSET_LUTRAM:-0}" = 0 ] || sed -i 's/CHIPSET_LUTRAM = 0/CHIPSET_LUTRAM = 1/' build/denise_*.v
sed -i -e 's/load_del <= load;/load_del <= load; hela <= datla; helb <= datlb;/' -e 's/^reg    load_del;/&\nreg [63:0] hela, helb;/' \
  -e 's/shifta\[63:0\] <= datla/shifta[63:0] <= hela/; s/shiftb\[63:0\] <= datlb/shiftb[63:0] <= helb/' build/o_denise_sprites_shifter.v
sed -i 's/ || (!aga \&\& attach[0246])//' build/o_denise_sprites.v
[ "${MUT:-0}" = 1 ] && sed -i "s/cnt <= 7'd0/cnt <= 7'd1/" build/denise_sprites_shifter.v
verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -O3 --x-initial 0 --top-module tb --Mdir build/obj \
  tb.v build/denise_*.v build/o_denise_*.v > build/vl.log 2>&1 || { tail -20 build/vl.log; exit 1; }
nice -n 19 build/obj/Vtb +verilator+seed+${1:-1} | tee build/run.log
grep -q ^PASS build/run.log
