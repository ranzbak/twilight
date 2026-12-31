#!/usr/bin/env bash
# The size of Natty's blocks with yosys, counted as sim/eaga/size.sh does (LCs + 4 a RAM32M; "raw": every LUT cell by itself).
#   ./size.sh [module ..]       exit 1 over 900 LUTs together (A01's limit).  COH=1 in the environment: with NATTY_COH
cd "$(dirname "$0")"; mkdir -p build
S=$HOME/.cache/simslot.sh; [ ! -x $S ] || [ -n "$INSLOT" ] || INSLOT=1 exec $S "$PWD/${0##*/}" "$@"
sum=0
for m in ${@:-$(cd ../../rtl/natty; ls *.v | sed 's/\.v//')}; do
  yosys -q -p "read_verilog -sv ../../rtl/natty/*.v; chparam -set DDR3 1 -set COH ${COH:-0} natty_mem; synth_xilinx -family xc7 -flatten -top $m; tee -o build/size_$m.txt stat -tech xilinx" > build/yosys_$m.log 2>&1 || { tail -3 build/yosys_$m.log; exit 2; }
  awk -v t="$m" '/number of LCs/ {n = $NF} $1 ~ /^LUT[1-6]$/ {l += $2} $1 == "RAM32M" {r = $2} $1 ~ /^FD/ {f += $2} $1 == "RAMB18E1" {b = $2} $1 == "RAMB36E1" {b += 2 * $2} $1 == "DSP48E1" {d = $2} $1 == "CARRY4" {c = $2}
    END {printf "%-14s %4d LUTs, %4d raw, %4d flip-flops, %d CARRY4, %d half block RAM, %d DSP\n", t, n + 4 * r, l + 4 * r, f, c, b, d}' build/size_$m.txt | tee build/size.line
  sum=$((sum + $(awk '{print $2}' build/size.line)))
done
echo "together $sum LUTs"
[ $sum -le 900 ]
