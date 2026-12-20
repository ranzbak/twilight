#!/usr/bin/env bash
# RTG video memory on the DDR3 (rtg_ddr3_tb.v): ddr3_sched + a DFI memory
# model, the CPU through ddr3_fastram, the scan-out through rtg_fetch_ddr3,
# the blitter through rtg_blit_ddr3.  iverilog; one frame per leg.
#
#   ./run.sh                 legs 720p32 (default) and wide
#   ./run.sh 720p16 noscan   these legs
#   MUT=nol2 ./run.sh 720p32   ddr3_fastram caches the window: C1 MUST FAIL
#   MUT=nofence ./run.sh 720p32  the blitter does not wait for CPU writes: C2 MUST FAIL
#   MUT=norl ./run.sh 720p32     the held read line survives blitter writes: C1 MUST FAIL
#   JOBS=2 ./run.sh          two vvp at a time (machine cap: 2 sims)
#   SIMWRAP="flock <lock>"   prefix for each vvp
#
# Legs (plusargs, see the bench):
#   720p32  1280x720 32 bit at 56.72 MHz, 1504x754 (227 MB/s in the line)
#   720p16  the same, 16 bit
#   wide    1920 words of 16 bit at one word a clock in a 2200-clock line
#           (the load of a 1920-wide line at 113 MHz, 227 MB/s, 13 % blank)
#   noscan  no scan-out
set -e
cd "$(dirname "$0")"
mkdir -p build
R=../../rtl
FA=$R/ddr3/ddr3_fastram.v; BD=$R/rtg/rtg_blit_ddr3.v; DEFS=""
case "$MUT" in
  "") ;;
  nol2)    DEFS="-DRTGWIN=4'h0" ;;
  nofence) sed 's/^assign fence_ok  = cpu_wr_idle;/assign fence_ok  = 1\x27b1;/' $BD > build/rtg_blit_ddr3_mut.v
           ! cmp -s $BD build/rtg_blit_ddr3_mut.v; BD=build/rtg_blit_ddr3_mut.v ;;
  norl)    sed 's/if (writebuffer_req || rtg_wr) begin/if (writebuffer_req) begin/' $FA > build/ddr3_fastram_mut.v
           ! cmp -s $FA build/ddr3_fastram_mut.v; FA=build/ddr3_fastram_mut.v ;;
  *) echo "unknown MUT=$MUT"; exit 1 ;;
esac
T=build/tb${MUT:+_$MUT}
iverilog -g2012 -DSOC_SIM -DXILINX_SIMULATOR -DDDR3_SCHED_ASSERT $DEFS -o $T -s rtg_ddr3_tb rtg_ddr3_tb.v \
  $R/ddr3/ddr3_sched.v $FA $R/sdram/cpu_cache_new.v $R/sdram/dpram_inf_256x32.v \
  $R/sdram/dpram_inf_be_1024x32.v $R/sdram/dpram_inf_generic.v \
  $R/rtg/rtg_linegen.v $R/rtg/rtg_fetch_ddr3.v $R/rtg/rtg_fifo.v $R/rtg/rtg_blit.v $BD
declare -A L=(
  [720p32]="+bpp32"
  [720p16]=""
  [wide]="+htot=2200 +act=1920 +cpw=1 +vact=720 +vtot=754"
  [noscan]="+noscan"
)
LEGS=${*:-720p32 wide}
for l in $LEGS; do [ -n "${L[$l]+x}" ] || { echo "unknown leg $l"; exit 1; }; done
export T
for l in $LEGS; do echo "$l" ${L[$l]}; done | xargs -P ${JOBS:-1} -L 1 bash -c \
  'l=$0; nice -n 19 '"$SIMWRAP"' vvp -n $T "$@" > ${T}_$l.log 2>&1 || true'
rc=0
for l in $LEGS; do
  f=${T}_$l.log
  echo "== $l${MUT:+ (MUT=$MUT)}"
  grep -h "^RTG_DDR3\|^FAIL\|ERROR" $f | head -40
  grep -q "^RTG_DDR3 TB: PASS" $f || rc=1
  ! grep -q "ERROR" $f || rc=1
done
exit $rc
