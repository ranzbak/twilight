#!/usr/bin/env bash
# ./clear_rand.sh [WCOMB = BLIT] [seed] [trials] (clear_rand_tb.sv), X=<more>: +noclr, +nofill (the CPU reads the lines only when all is quiet), +reset (of the CPU); CACHE=<file> another cpu_cache_new.v
set -e; cd "$(dirname "$0")"; mkdir -p build; R=../../rtl; W=${1:-1} S=${2:-1}; T=cr_$W$S${TAG}
[ -s build/seq.v ] || ghdl --synth --std=08 -fsynopsys --out=verilog $R/soc/ap040_ram_seq.vhd -e ap040_ram_seq > build/seq.v 2> build/ghdl.log
iverilog -g2012 -gspecify -DSOC_SIM -Dsg7 -DWC=$W -o build/$T -s clear_rand_tb clear_rand_tb.sv build/seq.v sdram_keep.v ${CTRL:-$R/sdram/sdram_ctrl.v} ${CACHE:-$R/sdram/cpu_cache_new.v} $R/sdram/cpu_enable_cadence.v $R/sdram/dpram_inf_{256x32,be_1024x32,generic}.v
vvp -n build/$T +seed=$S +n=${3:-1000} $X
