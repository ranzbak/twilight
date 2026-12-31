#!/bin/bash
# H02: a line of 64 bytes at ddr3_sched's CPU port, four reads one by one, in a row, or in a row by the scheduler's rule (DDR3_LINE64), after 0 to 4 writes, with nothing else / the display / the display and a blitter that writes or reads.  Then a line at the SDRAM.
# ./run.sh     about six minutes; needs iverilog
set -e
cd "$(dirname "$0")"; mkdir -p build
iverilog -g2012 -DXILINX_SIMULATOR -o build/tb ddr3_burst_tb.v ../../rtl/ddr3/ddr3_sched.v
for load in "" "+scan" "+scan +blit" "+scan +blit +blr"; do for w in 0 1 4; do for b in "" "+burst" "+burst +rule"; do vvp build/tb $load $b +w=$w | grep -v finish; done; done; done
# the same line at sdram_ctrl's CPU port, as long words
R=../../rtl/sdram
iverilog -g2012 -DSOC_SIM -o build/sd sdram_line_tb.v $R/sdram_ctrl.v $R/cpu_enable_cadence.v $R/cpu_cache_new.v $R/dpram_inf_256x32.v $R/dpram_inf_be_1024x32.v $R/dpram_inf_generic.v 2>&1 | grep -i error || true
for b in 1 0; do for a in "" "+wr" "+chip" "+chip +wr"; do vvp -n build/sd +bank=$b $a | grep -v finish; done; done
