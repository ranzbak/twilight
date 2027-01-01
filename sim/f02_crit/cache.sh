#!/bin/bash
# Critic's proof of d29ce0fc: cpu_cache_new alone, before and after.  Registers, line buffer, outputs and (WAYS=1) every input of the six
# memories are equal for all inputs and all answers of the memories, by induction.
#   ./cache.sh [WAYS WCOMB AW]   default: all eight, two at a time;  MUT=<sed expression> plants a fault in the new file
# WAYS = 0: the old file still had tags and ways.  Their answers stay free there and what only they use is gone from the new
# file, so an output that depended on them would remain unproven.  One fact is given: cc_en = 0 (its only writes are rst ? 0 : x && WAYS != 0).
cd "$(dirname "$0")"; B=build/cache; mkdir -p $B; R=../../rtl/sdram
[ $# = 0 ] && { printf '%s\n' "0 0 26" "0 1 26" "1 0 26" "1 1 26" "0 0 28" "0 1 28" "1 0 28" "1 1 28" | xargs -P 2 -I{} bash -c "./cache.sh {}"; exit; }
t=$B/$1$2$3
for v in old new; do
  if [ $v = old ]; then git show d29ce0fc^:rtl/sdram/cpu_cache_new.v; else sed -E "${MUT:-}" $R/cpu_cache_new.v; fi > $t$v.v
  [ $v$1 = old0 ] && sed -i "s/(cc_en && /(1'b0 \&\& /" $t$v.v
  yosys -q -l $t$v.log -p "read_verilog $t$v.v; read_verilog -lib $R/dpram_256x32.v $R/dpram_be_1024x32.v
    chparam -set WAYS $1 -set WCOMB $2 -set AW $3 cpu_cache_new; hierarchy -top cpu_cache_new; proc; flatten; memory_map; opt_clean
    rename cpu_cache_new $v; write_rtlil $t$v.il" > /dev/null 2>&1 || { echo "ERROR: $t$v.log"; exit 1; }
  sed -i 's/g_ways\.//g' $t$v.il
done
yosys -l $t.log -p "read_rtlil ${t}old.il; read_rtlil ${t}new.il; equiv_make old new eq; hierarchy -top eq; opt -share_all; async2sync
  equiv_simple -undef; equiv_induct -undef -seq 2; equiv_status -assert" > /dev/null 2>&1
echo "WAYS=$1 WCOMB=$2 AW=$3: $(grep -E 'Found [0-9]+ .equiv cells in eq|Of those cells|Equivalence success|ERROR|Unproven .equiv' $t.log | tail -4 | sed 's/Of those cells //' | tr '\n' ' ' | cut -c1-400)"
