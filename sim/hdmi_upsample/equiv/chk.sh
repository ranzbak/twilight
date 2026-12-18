#!/bin/bash
# chk.sh [FILE [GOLD]]: verilator -Wall lint of FILE (default and pal_to_ddr
# parameters, -DSYNTHESIS) and formal equivalence (eq.sh) against GOLD with the
# default and pal_to_ddr parameters.  FILE defaults to the working tree's
# pal_to_hd_upsample.sv, GOLD to the same file at HEAD.
S=$(dirname "$(readlink -f "$0")")
W=$(readlink -f "$S/../../..")
A=$W/rtl/openaars/adv7511
O=${EQ_OUT:-$S/../build/equiv}
export EQ_OUT=$O
mkdir -p "$O/lint"
F=$(readlink -f "${1:-$A/pal_to_hd_upsample.sv}")
if [ -n "$2" ]; then
	G=$(readlink -f "$2")
else
	G=$O/head.sv
	git -C "$W" show HEAD:rtl/openaars/adv7511/pal_to_hd_upsample.sv > "$G" || exit 1
fi
rm -f "$O"/lint/*
L=$O/lint/pal_to_hd_upsample.${F##*.}
cp "$F" "$L"
cd "$O/lint" || exit 1
echo "== lint default"
nice -n 19 verilator --lint-only -Wall --top-module pal_to_hd_upsample "$L" $A/bram_tdp.v 2>&1 | grep "%" | cut -c1-170
echo "== lint pal_to_ddr parameters"
nice -n 19 verilator --lint-only -Wall -GXP50=198 -GXP60=196 -GRTG_VB50=-6 -GRTG_VB60=-9 --top-module pal_to_hd_upsample "$L" $A/bram_tdp.v 2>&1 | grep "%" | cut -c1-170
echo "== lint -DSYNTHESIS"
nice -n 19 verilator --lint-only -Wall -DSYNTHESIS --top-module pal_to_hd_upsample "$L" $A/bram_tdp.v 2>&1 | grep "%" | cut -c1-170
echo "== formal default"
CHP= "$S/eq.sh" "$G" "$F" | grep -E "Of those|proven!|exit"
echo "== formal pal_to_ddr parameters"
CHP="-set XP50 198 -set XP60 196 -set RTG_VB50 -6 -set RTG_VB60 -9" "$S/eq.sh" "$G" "$F" | grep -E "Of those|proven!|exit"
