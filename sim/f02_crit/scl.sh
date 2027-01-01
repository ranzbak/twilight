#!/bin/bash
# Critic's check of c3a419b6 (scl_tb.sv).  ./scl.sh <first seed> <last seed> [+chg]      MUT=<sed expression>: a planted fault in the new file
# OLDF: the file before (build/scl/before.sv, made from git when there is a repository)
set -e
cd "$(dirname "$0")"; A=../../rtl/openaars/adv7511; T=${TAG:-x}; B=build/scl_$T; mkdir -p $B
git show c3a419b6^:rtl/openaars/adv7511/pal_to_hd_upsample.sv > scl_before.sv.tmp 2>/dev/null && mv scl_before.sv.tmp scl_before.sv || rm -f scl_before.sv.tmp
ren() { sed -E "s/\b(pal_to_hd_upsample|scl_seq)\b/\1_$1/g; s/^module pal_to_hd_upsample_$1/module scl_$1/"; }
ren old < scl_before.sv > $B/old.sv; sed -E "${MUT:-}" $A/pal_to_hd_upsample.sv | ren new > $B/new.sv
verilator --binary --timing -O3 -CFLAGS -O2 -j 4 -Wno-fatal -Wno-lint --top-module scl_tb --Mdir $B/o $B/old.sv $B/new.sv $A/bram_tdp.v $A/signal_generator.sv scl_tb.sv > $B/log 2>&1 || { tail -20 $B/log; exit 1; }
seq $1 $2 | xargs -P ${J:-3} -I{} sh -c "$B/o/Vscl_tb +s={} $3 +frames=${FR:-8} | grep 'PASS\|FAIL\|frame'"
