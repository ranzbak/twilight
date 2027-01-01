#!/usr/bin/env bash
# ./reset_rand.sh [WCOMB] [WAYS] [seed] [accesses]   (reset_rand_tb.sv).  With WAYS = 1 add X=+noclr: a CINV right behind a read that hits is a known fault of the cache, older than C03
set -e; cd "$(dirname "$0")"; mkdir -p build; R=../../rtl; W=${1:-0} Y=${2:-0} S=${3:-1}; T=rr_$W$Y$S
[ -s build/seq.v ] || ghdl --synth --std=08 -fsynopsys --out=verilog $R/soc/ap040_ram_seq.vhd -e ap040_ram_seq > build/seq.v 2> build/ghdl.log
iverilog -g2012 -gspecify -DSOC_SIM -Dsg7 -DWC=$W -DWY=$Y -o build/$T -s reset_rand_tb reset_rand_tb.sv build/seq.v sdram_keep.v ${CTRL:-$R/sdram/sdram_ctrl.v} ${CACHE:-$R/sdram/cpu_cache_new.v} $R/sdram/cpu_enable_cadence.v $R/sdram/dpram_inf_{256x32,be_1024x32,generic}.v
nice -n 19 vvp -n build/$T +nocen +seed=$S +n=${4:-3000} $X | grep -v '^VCD'
