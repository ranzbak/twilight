#!/usr/bin/env bash
# Critic of S08: the OSD CPU asks again at a fixed place in the SDRAM's round (+hostph=0..15), as a loop that the SDRAM itself has brought into step: what the picture costs it
cd "$(dirname "$0")"; B=build/port; mkdir -p $B; R=../../rtl
sed 's/^\( *always RAS_clk = \)#0.5 /\1#100 /' ../../lib/models/AS4C16M16SA.v > $B/sdram_fast.v
iverilog -g2012 -gspecify -DSOC_SIM -Dsg7 -DFAST -o $B/tb -s chip_tb chip_tb.sv $R/eaga/eaga_fetch.v $R/natty/natty_mem.v $R/sdram/sdram_ctrl.v $R/sdram/cpu_enable_cadence.v $R/sdram/cpu_cache_new.v $R/sdram/dpram_inf_256x32.v $R/sdram/dpram_inf_be_1024x32.v $R/sdram/dpram_inf_generic.v $B/sdram_fast.v || exit 2
for p in ${@:-0 1 2 3 8 12 13 14 15}; do nice -n 19 vvp -n $B/tb +cpu=0 +hostany +hostph=$p +us=300 +chip=${CHIP:-25} | grep "CRIT\|FAIL" | head -4; done
