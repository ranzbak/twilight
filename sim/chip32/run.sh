#!/usr/bin/env bash
# sim/chip32 -- a 32-bit CPU access to chip RAM through the real minimig bus
# path and the real sdram_ctrl + SDRAM model (findings/chip32/plan.md, Task 2),
# and since findings/fastslot the wrapper's two chip-slot modes on it.
#
#   std        Standard master (TG68K.vhd fastchip = 0): must PASS, and T1-T7
#              must be bit-identical to the bench before fastslot (STD_REF_*)
#   fast       Fast master (+fast): must PASS, incl. the T8 rate gate (every
#              CPU chip cycle 2 CCK after the last, no DMA, CPU latency 0-24)
#   std_gated  Standard master under the T8 rate gate:            MUST FAIL
#   mut_word2  word 2 of a read taken from the wrong chip48 word:  MUST FAIL
#   mut_nowr2  word 2 of a write never enabled:                    MUST FAIL
#   mut_steal  (Fast) the bridge never sees dbr, so the CPU takes DMA CCKs: MUST FAIL
#   mut_early  (Fast) the cycle ends a round early, before its slot: MUST FAIL
#   hi         Standard with 8 MB of chip RAM (+hi; plan/complete/chip8m.md), the
#              CPU and DMA addresses spread over it:               must PASS
#   hi_fast    the same with the Fast master and the T8 rate gate: must PASS
#   hi_dbs     gary does not slow the CPU down above 2 MB:         MUST FAIL
#   hi_bank    sdram_ctrl puts all chip RAM in bank 0:             MUST FAIL
#   hi_snoop   sdram_ctrl's snoop has the SDRAM bank in it:        MUST FAIL
#
# Every leg also checks, over the whole run, that the CPU never takes a CCK
# whose DMA half was used and never takes two CCKs in a row (the AGA chip bus
# gives the CPU at most every other one).  T9 runs 2048 CCKs of CPU-independent
# DMA under random CPU traffic (CPU latency +lat=12, where the two masters run
# at different speeds) and writes every DMA slot to a file; the std and fast
# files must be identical.  T10 has DMA read a word in the CCK after each CPU
# write of it, and checks the DMA sees the write.
#
# SIM=vl runs it with Verilator and a cycle model of the SDRAM (no pin timing):
# seconds a leg, against an hour and more with iverilog and the vendor's model.
#
# vvp is single-core: at most four runs at once (JOBS=n for fewer).  Exit status 0 only when
# every leg did what it must.
set -e
cd "$(dirname "$0")"
mkdir -p build
R=../../rtl
# The Standard leg's T1-T7, from the bench as it was before fastslot (9f969de
# plus the checksum monitor alone): the slot histogram, the check count and the
# fold of every SDRAM pin and CPU strobe through T7.
STD_REF_T17="CHIP32 T1-T7 slots per CPU access: 0:0 1:1079 2:0 3+:0, 2083 checks, 0 errors"
STD_REF_SUM="CHIP32 trace checksum through T7: c140f8a19ea7e96d"
SIM=${SIM:-iverilog}
if [ "$SIM" = vl ]; then     # the same bench (9f969de's T1-T7) under Verilator
  STD_REF_SUM="CHIP32 trace checksum through T7: 43b36796ce792cdd"
fi
# Order matters for `timescale: the tb (1ps) first, the minimig files inherit
# it, sdram_ctrl.v sets 1ns for itself and what follows it.
SRC="chip32_tb.v \
  $R/minimig/minimig_m68k_bridge.v $R/minimig/gary.v $R/minimig/minimig_bankmapper.v \
  $R/minimig/minimig_sram_bridge.v \
  $R/sdram/sdram_ctrl.v $R/sdram/cpu_enable_cadence.v $R/sdram/cpu_cache_new.v \
  $R/sdram/dpram_inf_256x32.v $R/sdram/dpram_inf_be_1024x32.v $R/sdram/dpram_inf_generic.v \
  ../../lib/models/AS4C16M16SA.v"
# the hi_* mutants are of the RTL itself: a changed copy in build/
mut() {  # name, file, sed expression
  sed "$3" $R/$2 > build/$1_${2##*/}
  ! cmp -s $R/$2 build/$1_${2##*/} || { echo "$1: the sed changed nothing"; exit 1; }
}
mut hi_dbs   minimig/gary.v     's/^assign dbs = cpu_chiphi || /assign dbs = /'
mut hi_bank  sdram/sdram_ctrl.v "s/{1'b0, chipAddr\[23\]}/2'b00/"
mut hi_snoop sdram/sdram_ctrl.v "s/{3'b000, chipAddr\[22:1\], 1'b0}/{2'b00, chipAddr, 1'b0}/"
for b in pass mut_word2 mut_nowr2 mut_steal mut_early hi_dbs hi_bank hi_snoop; do
  s=$SRC
  case $b in
    pass)      D="" ;;
    mut_word2) D="-DMUT_WORD2" ;;
    mut_nowr2) D="-DMUT_NOWR2" ;;
    mut_steal) D="-DMUT_STEAL" ;;
    mut_early) D="-DMUT_EARLY" ;;
    hi_dbs)    D=""; s=${SRC/"$R/minimig/gary.v"/build/hi_dbs_gary.v} ;;
    hi_bank|hi_snoop) D=""; s=${SRC/"$R/sdram/sdram_ctrl.v"/build/${b}_sdram_ctrl.v} ;;
  esac
  if [ "$SIM" = vl ]; then
    verilator --binary --timing -j 2 -O3 --x-initial fast -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN \
      -DVL -DSOC_SIM -Dsg7 -DFAST $D --top-module chip32_tb --Mdir build/vl_$b -o tb ${s/"../../lib/models/AS4C16M16SA.v"/} \
      > build/vl_$b.log 2>&1 || { tail -20 build/vl_$b.log; exit 1; }
    ln -sf vl_$b/tb build/tb_$b
  else
    rm -f build/tb_$b
    iverilog -g2012 -gspecify -DSOC_SIM -Dsg7 -DFAST $D -o build/tb_$b -s chip32_tb $s
  fi
done
# leg  build  plusargs
LEGS="std:pass:+lat=12 +t9file=build/t9_std.txt
fast:pass:+fast +gate_fast +lat=12 +t9file=build/t9_fast.txt
std_gated:pass:+gate_fast +t9file=build/t9_std_gated.txt
mut_word2:mut_word2:+fast +stopfail +t9file=build/t9_mut_word2.txt
mut_nowr2:mut_nowr2:+stopfail +t9file=build/t9_mut_nowr2.txt
mut_steal:mut_steal:+fast +stopfail +t9file=build/t9_mut_steal.txt
mut_early:mut_early:+fast +stopfail +t9file=build/t9_mut_early.txt
hi:pass:+hi +lat=12 +t9file=build/t9_hi.txt
hi_fast:pass:+hi +fast +gate_fast +lat=12 +t9file=build/t9_hi_fast.txt
hi_dbs:hi_dbs:+hi +fast +gate_fast +stopfail +t9file=build/t9_hi_dbs.txt
hi_bank:hi_bank:+hi +fast +t9file=build/t9_hi_bank.txt
hi_snoop:hi_snoop:+hi +fast +stopfail +t9file=build/t9_hi_snoop.txt"
[ -z "$ONLY" ] || LEGS=$(echo "$LEGS" | grep -E "^($ONLY):")   # ONLY='hi|hi_dbs': a quick look, no verdict
VVP="vvp -n"; [ "$SIM" != vl ] || VVP=""
echo "$LEGS" | xargs -P ${JOBS:-4} -I{} bash -c 'IFS=: read -r l b p <<< "{}"; '"$VVP"' build/tb_$b $p '"$*"' > build/$l.log 2>&1'
[ -z "$ONLY" ] || exit 0
rc=0
for l in std fast hi hi_fast; do
  grep -h "^CHIP32" build/$l.log | grep -v progress | sed "s/^/$l: /"
  if grep -q "^CHIP32 TB: PASS" build/$l.log; then echo "$l: PASS"; else echo "$l: FAILED"; rc=1; fi
done
if grep -qxF "$STD_REF_T17" build/std.log && grep -qxF "$STD_REF_SUM" build/std.log; then
  echo "std: T1-T7 identical to the bench before fastslot"
else
  echo "std: T1-T7 DIFFER from the bench before fastslot"; rc=1
fi
if [ -s build/t9_std.txt ] && cmp -s build/t9_std.txt build/t9_fast.txt; then
  echo "T9: Standard and Fast DMA traces identical ($(wc -l < build/t9_std.txt) DMA slots)"
else
  echo "T9: Standard and Fast DMA traces DIFFER (or are empty)"; rc=1
fi
if [ -s build/t9_hi.txt ] && cmp -s build/t9_hi.txt build/t9_hi_fast.txt; then
  echo "T9: the same with 8 MB of chip RAM"
else
  echo "T9: Standard and Fast DMA traces with 8 MB DIFFER (or are empty)"; rc=1
fi
for l in std_gated mut_word2 mut_nowr2 mut_steal mut_early hi_dbs hi_bank hi_snoop; do
  if grep -q "^CHIP32 TB: PASS" build/$l.log; then
    echo "$l: MUTANT DID NOT FAIL -- the bench has no teeth"; rc=1
  else
    echo "$l: failed as required ($(grep -c '^FAIL' build/$l.log) FAIL lines: $(grep '^FAIL' build/$l.log | awk '{print $2}' | sort | uniq -c | tr -s ' ' | tr '\n' ' '))"
  fi
done
exit $rc
