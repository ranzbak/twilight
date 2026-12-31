#!/usr/bin/env bash
# The hard reset with reads and writes under way (reset_tb.v), iverilog, seconds.
#   ./run.sh         every unit must work again
#   ./run.sh teeth   the units are not told of the controller's reset: every one must fail
set -e
cd "$(dirname "$0")"; mkdir -p build; R=${RTL:-../../rtl}
iverilog -g2012 -DSOC_SIM ${1:+-DTEETH} $DEFS -o build/reset_tb -s reset_tb reset_tb.v $R/eaga/eaga_fetch.v $R/rtg/rtg_fetch_ddr3.v $R/rtg/rtg_blit2.v \
  $R/honig/honig_mem.v $R/rtg/rtg_blit_ddr3.v
vvp -n build/reset_tb | grep -v "finish\|^ERROR" | tee build/run.log
grep -q "TB: $([ -n "$1" ] && echo 5 || echo 0) of 5" build/run.log
