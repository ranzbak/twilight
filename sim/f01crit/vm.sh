#!/usr/bin/env bash
# on the rented machine, in a folder with old.sv and the new files: ./vm.sh jobs "kind frames seeds" ...
set -e; J=$1; shift; mkdir -p build; B=/root/f01crit/$(basename $(dirname $PWD)); mkdir -p $B
verilator --cc --exe --build -j 6 -O3 -CFLAGS "-O3 -march=native" -Wno-fatal -Wno-lint -Wno-style -Wno-WIDTH --x-initial fast --top-module scl_top --Mdir $B/obj scl_top.sv old.sv pal_to_hd_upsample.sv signal_generator.sv bram_tdp.v scl.cpp > build/vl.log 2>&1 || { tail -20 build/vl.log; exit 1; }
for j in "$@"; do set -- $j; for s in $(seq ${4:-1} $((${4:-1} + $3 - 1))); do echo "$s $2 $1"; done; done | shuf --random-source=<(yes) | xargs -P $J -L 1 $B/obj/Vscl_top > build/scl.log
