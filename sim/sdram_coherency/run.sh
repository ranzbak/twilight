#!/usr/bin/env bash
# Chip-RAM coherency simulation: CPU and chipset both hitting chip RAM through
# the real rtl/sdram/sdram_ctrl.v.
#
#   ./run.sh                      fast corner, sg7, background load ON
#   ./run.sh fast sg7 +nobg       BENCH VALIDATION: no contention, must pass
#   ./run.sh fast sg7 +rounds=50  shorter run
#   WCOMB=0 ./run.sh ...          without R11 write combining; MUT=noalias|rstdrop
#                                 the R11 mutants; RUNTAG=x names the log
#
# Use the FAST corner for coherency work: at the slow corner the read path is
# one word late all by itself (findings/constraints/sdram-sim-results.md) and
# every chipset read fails for a reason that is not coherency.
set -e
cd "$(dirname "$0")"
mkdir -p build
CORNER=${1:-fast}; GRADE=${2:-sg7}; shift 2 2>/dev/null || true
DEF="-DSOC_SIM -D$GRADE";[ "$CORNER" = fast ] && DEF="$DEF -DFAST"
R=../../rtl/sdram
# R11: WCOMB=0 builds the controller without write combining (default 1);
# MUT=noalias (a read does not wait for its combined line) and MUT=rstdrop (a
# CPU reset drops the open line) are mutants: the F1-F5 count MUST go up.
W=${WCOMB:-1}; T=${CORNER}_${GRADE}_w$W${MUT:+_$MUT}${RUNTAG:+_$RUNTAG}
CC=$R/cpu_cache_new.v
case "$MUT" in
  noalias) sed 's/ \&\& !wc_alias)/)/' $CC > build/cc_$MUT.v ;;
  rstdrop) sed 's/if (wc_rst) begin/if (wc_rst || rst) begin/' $CC > build/cc_$MUT.v ;;
esac
if [ -n "$MUT" ]; then ! cmp -s $CC build/cc_$MUT.v; CC=build/cc_$MUT.v; fi
iverilog -g2012 -gspecify $DEF -DWCOMB=$W -o build/tb_$T -s sdram_coherency_tb \
  sdram_coherency_tb.v ../../lib/models/AS4C16M16SA.v \
  $R/sdram_ctrl.v $R/cpu_enable_cadence.v $CC \
  $R/dpram_inf_256x32.v $R/dpram_inf_be_1024x32.v $R/dpram_inf_generic.v
set -o pipefail; nice -n 19 vvp -n build/tb_$T "$@" | grep -v "^VCD" > build/$T.log
grep -v "^at time" build/$T.log | grep -v "^ *$" | tail -16
