#!/bin/bash
# Critic's check of 73303c1d: crt_stage.py (proof of the arithmetic) and crt_tb.sv (whole unit).  ./crt.sh [sed expression: a planted fault]
set -e
cd "$(dirname "$0")"; B=build/crt${2:-}; rm -rf "$B"; mkdir -p "$B"; A=../../rtl/openaars/adv7511
[ -n "$1" ] || python3 crt_stage.py
git show 73303c1d^:rtl/openaars/adv7511/crt_post.v | sed 's/module crt_post/module crt_old/' > $B/old.v
sed "s/module crt_post/module crt_new/;${1:-}" $A/crt_post.v > $B/new.v
verilator --binary --timing -O3 -Wno-fatal -Wno-lint --top-module crt_tb --Mdir $B/o $B/old.v $B/new.v crt_tb.sv > $B/log 2>&1
cd $A; for s in 1 2 3; do $OLDPWD/$B/o/Vcrt_tb +s=$s +n=${N:-3000000} | grep "PASS\|FAIL\|not"; done
