#!/usr/bin/env bash
# Chip-RAM coherency simulation: CPU and chipset both hitting chip RAM through
# the real rtl/sdram/sdram_ctrl.v.
#
#   ./run.sh                      fast corner, sg7, background load ON
#   ./run.sh fast sg7 +nobg       BENCH VALIDATION: no contention, must pass
#   ./run.sh fast sg7 +rounds=50  shorter run
#   WCOMB=0 ./run.sh ...          without R11 write combining; MUT=noalias|rstdrop
#                                 the R11 mutants; RUNTAG=x names the log
#   WAYS=0 ./run.sh ...           cpu_cache_new without its storage (MUT=nosnoop
#                                 cannot fail then: nothing is left to snoop)
#   MUT=nosnoop|noclr|nofence     the R8 blitter mutants (B1-B5 must fail);
#                                 +noblit skips the blitter checks
#   MUT=rstwrite                  a CPU reset drops the write that waits for its slot (C03; F5 must fail, WCOMB=0)
#   MUT=keepline                  a CPU write into the buffered line does not drop it (must fail)
#
# PASS counts what Turbo chip RAM is known to do apart ("expected failures": P2C
# late, and with +nobg the line buffer): no image has it, minimig.v ties
# turbochipram to 0, and nothing else that the CPU has through this port can be
# read by the chipset (slowcells.v).  Anything else is an error.  The parameters of the image: WCOMB=0 WAYS=0, +noblit.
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
# CPU reset drops the open line) and MUT=nodrbank (slot 2 may read a bank whose
# line is not written yet) are mutants: the F1-F5 count MUST go up.
W=${WCOMB:-1}; Y=${WAYS:-1}; T=${CORNER}_${GRADE}_w${W}_y$Y${MUT:+_$MUT}${RUNTAG:+_$RUNTAG}
CC=${CACHE:-$R/cpu_cache_new.v}   # CACHE=<file>: another version of the cache, to compare
# R8 mutants (sdram_ctrl): nosnoop (blitter lines not written into the ways),
# noclr (the line buffer not cleared), nofence (the blit does not wait for the
# CPU's open line): the B1-B5 count MUST go up.
# snpadr (the snoop port gives the other slot's address): the snoop port count.
SC=$R/sdram_ctrl.v
case "$MUT" in
  noalias) sed 's/ \&\& !wc_alias)/)/' $CC > build/cc_$MUT.v ;;
  keepline) sed '/if (cpu_cacheline_match) cpu_cacheline_dirty/d' $CC > build/cc_$MUT.v ;;
  rstdrop) sed 's/if (wc_rst) begin/if (wc_rst || rst) begin/' $CC > build/cc_$MUT.v ;;
  rstwrite) sed 's/if (wc_rst || sdr_write_ack) sdr_write_req/sdr_write_req/' $CC > build/cc_$MUT.v ;;
  nodrbank) sed 's/!refresh_pending \&\& !cpu_drbank/!refresh_pending/' $SC > build/sc_$MUT.v ;;
  nosnoop) sed 's/(snoop_act || snp_act)/(snoop_act)/' $SC > build/sc_$MUT.v ;;
  noclr)   sed 's/(cacheline_clr || bl_clr)/(cacheline_clr)/' $SC > build/sc_$MUT.v ;;
  snpadr)  sed 's/{6.d0, slot1_addr}/{6'"'"'d0, slot2_addr}/' $SC > build/sc_$MUT.v ;;
  nofence) sed 's/^assign bl_fence_ok = .*/assign bl_fence_ok = 1;/' $SC > build/sc_$MUT.v ;;
esac
if [ -n "$MUT" ] && [ -f build/cc_$MUT.v ]; then cmp -s $CC build/cc_$MUT.v && exit 1; CC=build/cc_$MUT.v; fi
if [ -n "$MUT" ] && [ -f build/sc_$MUT.v ]; then cmp -s $SC build/sc_$MUT.v && exit 1; SC=build/sc_$MUT.v; fi
iverilog -g2012 -gspecify $DEF -DWCOMB=$W -DWAYS=$Y -o build/tb_$T -s sdram_coherency_tb \
  sdram_coherency_tb.v ../../lib/models/AS4C16M16SA.v \
  $SC $R/cpu_enable_cadence.v $CC ../../rtl/rtg/rtg_blit.v ../../rtl/rtg/rtg_blit_sdram.v \
  $R/dpram_inf_256x32.v $R/dpram_inf_be_1024x32.v $R/dpram_inf_generic.v
set -o pipefail; nice -n 19 vvp -n build/tb_$T "$@" | grep -v "^VCD" > build/$T.log
grep -v "^at time" build/$T.log | grep -v "^ *$" | tail -16
grep -q "^=== PASS" build/$T.log
