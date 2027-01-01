#!/bin/bash
# Critic's check of 90333278 (i2cq_tb.sv).  i2cq.sh: the module as it is; i2cq.sh mutants: planted faults and the version before, each must be found
cd "$(dirname "$0")"; B=build/i2cq; mkdir -p $B; rc=0
one() { # name file
	verilator --binary --timing -O3 -j 2 --build-jobs 2 -Wno-fatal -Wno-lint -Wno-style --top-module i2cq_tb --Mdir $B/$1 $2 i2cq_tb.sv > $B/$1.log 2>&1 || { echo "$1: does not build, $B/$1.log"; return 2; }
	for s in ${SEEDS:-1 2 3}; do timeout 60 $B/$1/Vi2cq_tb +s=$s | grep "PASS\|FAIL" || echo "FAIL no result"; done > $B/$1.txt; ! grep -q FAIL $B/$1.txt; }
N=../../rtl/host/i2c_master_mmio.sv
one new $N; rc=$?; cat $B/new.txt; [ "$1" = mutants ] || exit $rc
m() { sed "$2" $N > $B/$1.sv; cmp -s $N $B/$1.sv && { echo "$1: the sed changes nothing"; rc=1; return; }; one $1 $B/$1.sv; r=$?; [ $r = 1 ] && echo "$1: found" || { echo "$1: NOT found"; rc=1; }; }
m full  "s/if (flush || !full) wp/if (1'b1) wp/"
m head  "s/rp + {2'd0, !empty}/rp/"
m late  "s/rp + {2'd0, !empty}/rp + 3'd1/"
m tail  "s/wire \[2:0\] slot  = flush ? .* : wp;/wire [2:0] slot = wp;/"
git show 90333278^:$(git rev-parse --show-prefix)$N 2>/dev/null > $B/before.sv || (cd ../.. && git show 90333278^:rtl/host/i2c_master_mmio.sv) > $B/before.sv
one before $B/before.sv; [ $? = 1 ] && echo "before: found" || { echo "before: NOT found"; rc=1; }
exit $rc
