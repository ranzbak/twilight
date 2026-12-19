#!/usr/bin/env bash
# RTG video memory bench (rtg_vram_tb.v): the scan-out and a CPU writing the
# framebuffer through the real sdram_ctrl, before and after the R4 bank stripe.
#
#   ./run.sh                 STRIPE 0 (before) and the built stripe, 720p16, one frame each
#   ./run.sh 8 12 +rd        these stripe bits, extra plusargs (see rtg_vram_tb.v)
#   WCOMB=0 ./run.sh 8       without R11 write combining (default WCOMB=1)
#   MUT=notmo ./run.sh 8 +lat  R11 mutation: no combining timeout; MUST FAIL
#   LEGS=r11 ./run.sh        the R11 set: built stripe, WCOMB 0 and 1, legs
#                            fb, +z2, +noscan, +lat (eight runs, two at a time)
#   LEGS=r8 ./run.sh         the R8 blitter set: built stripe, WCOMB=1, short
#                            raster (vact 60, vtot 70): bfill, bcopy, ccopy (the
#                            CPU copy baseline) and fb (the CPU write baseline)
#
# The stripe bit of the build is RTG_STRIPE in rtl/soc/minimig_virtual_top.v.
# VideoStream_sim.v is VideoStream.vhd in Verilog, checked against its
# ghdl --synth netlist (GHDL 4.1) by vs_equiv_tb.v first.  Needs ghdl,
# iverilog/vvp.  Runs at nice 19, at most two vvp at once.
set -e
cd "$(dirname "$0")"
mkdir -p build
R=../../rtl
ghdl -a --std=08 --workdir=build $R/rtg/VideoStream.vhd
ghdl --synth --std=08 --workdir=build --out=verilog VideoStream > build/VideoStream.v
# The model's RAS_clk (a 1 ps toggle) times the internal precharge of writes
# with auto-precharge; at 100 ps steps the bench runs some 50 times faster and
# that precharge starts at most 0.1 ns late (the clock period is 8.8 ns).
sed 's/^\( *always RAS_clk = \)#0.5 /\1#100 /' ../../lib/models/AS4C16M16SA.v > build/AS4C16M16SA_fast.v
grep -q "RAS_clk = #100 " build/AS4C16M16SA_fast.v
# VideoStream_sim.v against the ghdl netlist of the real VideoStream.vhd
iverilog -g2012 -o build/vs_equiv vs_equiv_tb.v VideoStream_sim.v build/VideoStream.v
nice -n 19 vvp -n build/vs_equiv | grep "^VS_EQUIV" | tee /dev/stderr | grep -q PASS
CC=$R/sdram/cpu_cache_new.v
if [ "$MUT" = notmo ]; then      # the combining buffer never closes on its timeout
  sed 's/ || &wc_tmo$//' $CC > build/cpu_cache_new_mut.v
  ! cmp -s $CC build/cpu_cache_new_mut.v
  CC=build/cpu_cache_new_mut.v
fi
BUILT=$(sed -n 's/^localparam RTG_STRIPE *= *\([0-9]*\).*/\1/p' $R/soc/minimig_virtual_top.v)
BITS=""
while [ $# -gt 0 ] && [[ $1 =~ ^[0-9]+$ ]]; do BITS="$BITS $1"; shift; done
BITS=${BITS:-"0 ${BUILT:-0}"}
comp() {   # stripe bit, WCOMB
  iverilog -g2012 -gspecify -DSOC_SIM -Dsg7 -DFAST -DSTRIPE=$1 -DWCOMB=$2 -o build/tb_$1_w$2${MUT:+_$MUT} -s rtg_vram_tb \
    rtg_vram_tb.v VideoStream_sim.v build/AS4C16M16SA_fast.v \
    $R/sdram/sdram_ctrl.v $R/sdram/cpu_enable_cadence.v $CC $R/rtg/rtg_blit.v $R/rtg/rtg_blit_sdram.v \
    $R/sdram/dpram_inf_256x32.v $R/sdram/dpram_inf_be_1024x32.v $R/sdram/dpram_inf_generic.v
}
if [ "$LEGS" = r8 ]; then
  comp ${BUILT:-0} 1
  RUNS=""
  for l in bfill bcopy ccopy fb; do RUNS="$RUNS ${BUILT:-0}_w1:$l"; done
  set -- +vact=60 +vtot=70
elif [ "$LEGS" = r11 ]; then
  comp ${BUILT:-0} 0; comp ${BUILT:-0} 1
  RUNS=""
  for w in 0 1; do for l in fb z2 noscan lat; do RUNS="$RUNS ${BUILT:-0}_w$w:$l"; done; done
else
  W=${WCOMB:-1}
  RUNS=""
  for b in $BITS; do comp $b $W; RUNS="$RUNS ${b}_w$W${MUT:+_$MUT}:x"; done
fi
# JOBS: parallel vvp runs (default 1, machine cap is 2 sims machine-wide)
# each run: <tb suffix>:<leg>; leg x = the plusargs given, else +<leg> (fb = none)
echo $RUNS | tr ' ' '\n' | xargs -P ${JOBS:-1} -I{} bash -c 'IFS=: read -r t l <<< "{}"; \
  case $l in x) p="'"$*"'";; fb) p="'"$*"'";; *) p="+$l '"$*"'";; esac; \
  nice -n 19 vvp -n build/tb_$t $p > build/run_${t}_$l.log 2>&1'
rc=0
for r in $RUNS; do
  f=build/run_${r%%:*}_${r##*:}.log
  echo "== ${r%%:*} ${r##*:}"
  grep -h "^RTG_VRAM\|^FAIL\|ERROR" $f | head -20
  grep -q "^RTG_VRAM TB: PASS" $f || rc=1
  ! grep -q "ERROR" $f || rc=1    # the SDRAM model's timing checks
done
exit $rc
