#!/usr/bin/env bash
# build/scl/Vscl_top: old (REF) and new scaler side by side.   ./scl_build.sh [the new file] [folder]
set -e; cd "$(dirname "$0")"; B=$HOME/.cache/f01crit/${2:-scl}; mkdir -p $B; U=rtl/openaars/adv7511; REF=${REF:-8e61af11}
git show $REF:$U/pal_to_hd_upsample.sv | sed 's/^module pal_to_hd_upsample/module scl_old/' > $B/old.sv
nice -n 19 verilator --cc --exe --build -O3 -CFLAGS -O2 -Wno-fatal -Wno-lint -Wno-style -Wno-WIDTH --x-initial fast --top-module scl_top --Mdir $B/obj scl_top.sv $B/old.sv ${1:-../../$U/pal_to_hd_upsample.sv} ../../$U/signal_generator.sv ../../$U/bram_tdp.v scl.cpp > $B/vl.log 2>&1 || { grep -A3 -i error $B/vl.log | head -30; exit 1; }
echo $B/obj/Vscl_top
