#!/usr/bin/env bash
# The fence around the registers of the overlay windows (X01, minimig.v) changes nothing without a screen of EAGA's.  yosys, a minute.
#   ./fence_same.sh           against b3b5f3c3, the last commit without it;  BASE=<commit> or BASEDIR=<folder with rtl/..>: another.  In the machine: ../kick/pip.c
# 1  EAGA = 0: minimig.v has that commit's netlist
# 2  EAGA = 1, as on the board, eaga_scr = 0: the same.  So the fence goes one clock after eaga_scr does, whatever was before, and has no other state
# 3  minimig_virtual_top.v has that one pin more.  Then a fault in each must show
cd "$(dirname "$0")"; B=build/fence; mkdir -p $B
S=$HOME/.cache/simslot.sh; [ ! -x "$S" ] || [ -n "$INSLOT" ] || INSLOT=1 exec "$S" "$PWD/${0##*/}" "$@"
R=../../rtl; rc=0
base() { if [ -n "$BASEDIR" ]; then cat "$BASEDIR/$1"; else git show "${BASE:-b3b5f3c3}:$1"; fi; }
say() { if [ "$1" = 0 ]; then echo "same:  $2"; else echo "FAIL:  $2"; rc=1; fi; }
found() { if [ "$1" != 0 ] && grep -q "that differ$" $B/cmp.log; then echo "found: $2"; else echo "MISSED $2"; rc=1; fi; }
net() { # file, name, parameters, words
  yosys -q -p "read_verilog -sv -D SOC_SIM -I $R/soc -I $R/minimig $1; hierarchy -top minimig $3; proc; $4 opt -full; opt_clean -purge; write_json $B/$2.json" > $B/$2.log 2>&1 || { tail -3 $B/$2.log; return 1; }; }
cmp2() { python3 -I ../natty/netcmp.py $B/$1.json $B/$2.json > $B/cmp.log; local r=$?; [ $r = 0 ] || tail -2 $B/cmp.log; return $r; }
base rtl/minimig/minimig.v > $B/base.v; cp $R/minimig/minimig.v $B/now.v; sed "s/eaga_scr && sel_reg/sel_reg/" $B/now.v > $B/gate.v; sed "s/EAGA != 0 && eaga_scr/eaga_scr/" $B/now.v > $B/eaga.v
BOARD="-chparam SD_ENGINE 1 -chparam NET_A2065 1 -chparam NATTY 1 -chparam Z3RAM3_DDR3 1 -chparam Z3RAM3_DDR3_LOG2 27 -chparam Z3RAM3_EXTRA 3 -chparam RTG_DDR3 1"
OFF="delete -port minimig/i:eaga_scr; cd minimig; connect -set eaga_scr 1'b0; cd ..;"
net $B/base.v b0 "$BOARD" && net $B/now.v n0 "$BOARD" && cmp2 b0 n0; say $? "minimig, EAGA = 0"
net $B/base.v b1 "$BOARD -chparam EAGA 1" && net $B/now.v n1 "$BOARD -chparam EAGA 1" "$OFF" && cmp2 b1 n1; say $? "minimig, EAGA = 1, no mode and no P96 screen"
base rtl/soc/minimig_virtual_top.v | diff - <(grep -v '^    \.eaga_scr     (eaga_scr ' $R/soc/minimig_virtual_top.v); say $? "minimig_virtual_top without the pin"
net $B/eaga.v f0 "$BOARD" && cmp2 b0 f0; found $? "EAGA not looked at"
net $B/gate.v f1 "$BOARD -chparam EAGA 1" "$OFF" && cmp2 b1 f1; found $? "eaga_scr not looked at"
net $B/now.v f2 "$BOARD -chparam EAGA 1" && cmp2 b1 f2; found $? "eaga_scr = 1"
exit $rc
