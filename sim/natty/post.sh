#!/usr/bin/env bash
# NATTY_COH with DDR3_POST: the stores that the wrapper has answered are there before Natty reads, and a stream of stores without a pause does not hold
# it up (post_tb.sv: ap040_ram_seq, ddr3_fastram, natty_mem).  minimig_virtual_top.v's nt_gone must pass everywhere; the two wrong ways must be found:
# "TG68K has none and wr_took" in one clock (some readings end only by natty_mem's limit), and without that store (read too early).
set -e
cd "$(dirname "$0")"
S=$HOME/.cache/simslot.sh; [ ! -x $S ] || [ -n "$INSLOT" ] || INSLOT=1 exec $S "$PWD/${0##*/}" "$@"
B=build/post; mkdir -p $B; R=../../rtl
ghdl --synth --std=08 -fsynopsys --out=verilog -gaw=28 -gpost=1 -gline_burst=1 $R/soc/ap040_ram_seq.vhd -e ap040_ram_seq > $B/seq.v
for a in "0 1" "2 2" "4 2" "5 4" "8 2" "16 2" "20 10"; do set -- $a          # a write takes up to $1 + $2 clocks in the controller
	verilator --binary --timing -j ${JOBS:-2} -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -GACC=$1 -GLMAX=$2 --top-module post_tb --Mdir $B/v$1 -o tb post_tb.sv $B/seq.v $R/natty/natty_mem.v \
		$R/ddr3/ddr3_fastram.v ../ddr3/mem_stub.v > $B/build.log 2>&1 || { grep -A3 "%Error\|error:" $B/build.log | head -20; exit 2; }
	for f in 0 1 2; do for p in 0 1 2 3; do for g in 0 4 5 6 8 12; do echo "write $1+$2: $($B/v$1/tb +fence=$f +pat=$p +gap=$g | grep fence)"; done; done; done
done > $B/all.log
rc=0; ok="; 0 of 1000 only by the limit of 4095; 0 read too early"
n=$(grep -c "fence 1" $B/all.log) || true; [ "$n" = 168 ] || { echo "FAIL: $n of 168 legs of nt_gone reported"; rc=1; }
grep "fence 1" $B/all.log | grep -v "$ok" && { echo "FAIL: nt_gone"; rc=1; }
for f in 0 2; do n=$(grep "fence $f" $B/all.log | grep -vc "$ok") || true; echo "fence $f: found in $n of $(grep -c "fence $f" $B/all.log) legs: $(grep "fence $f" $B/all.log | grep -v "$ok" | sort -t: -k4 | tail -n 1)"; [ $n != 0 ] || rc=1; done
echo "nt_gone: $(grep -c "fence 1" $B/all.log) legs, waits $(grep "fence 1" $B/all.log | grep -o "[0-9]* at most" | sort -n | tail -n 1)"
[ $rc = 0 ] && echo "POST TB: PASS" || echo "POST TB: FAIL"
exit $rc
