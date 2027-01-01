#!/usr/bin/env bash
# The hard reset with reads and writes under way (reset_tb.v), iverilog, a minute.
#   ./run.sh         every unit must work again
#   ./run.sh teeth   the units take no notice of the controller's reset: every one must fail; ddr3_fastram's count for LINE64 alone: only that one;
#                    the counts cleared with the CPU's reset too: the two that run on through it (eaga_fetch, rtg_fetch_ddr3)
set -e
cd "$(dirname "$0")"; mkdir -p build; R=../../rtl
run() { # <name> <units that must fail> <ddr3_fastram.v> [define]
  iverilog -g2012 -DSOC_SIM $4 -o build/$1 -s reset_tb reset_tb.v $R/eaga/eaga_fetch.v $R/rtg/rtg_fetch_ddr3.v $R/rtg/rtg_blit2.v \
    $R/honig/honig_mem.v $R/rtg/rtg_blit_ddr3.v "$3" $R/ddr3/ddr3_cdc.v $R/sdram/cpu_cache_new.v $R/sdram/dpram_inf_256x32.v $R/sdram/dpram_inf_be_1024x32.v $R/sdram/dpram_inf_generic.v
  echo "== $1"; vvp -n build/$1 | grep -v "finish\|^ERROR" | tee build/$1.log
  grep -q "TB: $2 of 7" build/$1.log
}
FA=$R/ddr3/ddr3_fastram.v
if [ -z "$1" ]; then run all 0 $FA; exit; fi
mut() { sed "$1" $FA > build/fa_$2.v; ! cmp -s $FA build/fa_$2.v; }
mut "s/if (!reset_in) begin req_hold/if (1'b0) begin req_hold/" none; run none 7 build/fa_none.v -DTEETH
mut "s/ fly <= #1 3'd0; end/ end/" fly; run fly 1 build/fa_fly.v
run cpu 2 $FA -DTOOTH_CPU
