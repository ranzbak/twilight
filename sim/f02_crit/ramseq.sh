#!/bin/bash
# Critic's check of be3f7e52 (ramseq_tb.sv) in six builds, among them those that the builder's proof leaves out.  MUT=<sed>: a planted fault
cd "$(dirname "$0")"; B=build/ramseq; mkdir -p $B; F=rtl/soc/ap040_ram_seq.vhd; rc=0; W=${W:-+wild=0 +wild=1}
git show be3f7e52^:$F > $B/old.vhd; sed -E "${MUT:-}" ../../$F > $B/new.vhd
for g in "26" "28 -gline_burst=1 -gpost=1 -gline64=1" "28 -gline_burst=1" "28 -gline_burst=1 -gpost=1" "28 -gpost=1" "28 -gline_mutant=1"; do
	set -- $g; aw=$1; shift
	for v in old new; do ghdl --synth --std=08 --workdir=$B --out=verilog -gaw=$aw "$@" $B/$v.vhd -e ap040_ram_seq 2> $B/$v.log | sed "s/^module ap040_ram_seq[^ (]*/module seq_$v/" > $B/$v.v; done
	verilator --binary --timing -O3 -j 2 -Wno-fatal -Wno-lint --x-initial 0 --top-module ramseq_tb -GAW=$aw --Mdir $B/o $B/old.v $B/new.v ramseq_tb.sv > $B/log 2>&1 || { tail $B/log; exit 1; }
	for w in $W; do r=$($B/o/Vramseq_tb +n=${N:-1000000} $w | grep "PASS\|FAIL\|clock"); echo "aw $g $w: $r"; case $r in PASS*) ;; *) rc=1;; esac; done
done
exit $rc
