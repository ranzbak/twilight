#!/usr/bin/env bash
# RTG video memory on the DDR3 (rtg_ddr3_tb.v): ddr3_sched + a DFI memory
# model, the CPU through ddr3_fastram, the scan-out through rtg_fetch_ddr3,
# the blitter through rtg_blit_ddr3.  iverilog; one frame per leg.
#
#   ./run.sh                 legs 720p32 (default), wide and line
#   ./run.sh 720p16 noscan   these legs
#   MUT=nol2 ./run.sh 720p32   ddr3_fastram caches the window: C1 MUST FAIL
#   MUT=nofence ./run.sh 720p32  the blitter does not wait for CPU writes: C2 MUST FAIL
#   MUT=early ./run.sh 720p32    rtg_blit2 writes a row before all of its source is in: MUST FAIL
#   MUT=norl ./run.sh 720p32     the held read line survives blitter writes: C1 MUST FAIL
#   MUT=boff ./run.sh boards     the 16 MB DDR3 board's offset lands on the RTG window: MUST FAIL
#   MUT=nolflush ./run.sh line   a line-port read does not flush the combine buffer first: C3 MUST FAIL
#   MUT=tinv ./run.sh hooks      template: INVERSVID ignored: MUST FAIL
#   MUT=prot ./run.sh hooks      pattern: the per-row lead left out of the rotation: MUST FAIL
#   MUT=p2chalf ./run.sh hooks   planar to chunky: the plane long's halves swapped: MUST FAIL
#   MUT=lzero ./run.sh hooks     line: a zero work variable steps major only: MUST FAIL
#   EAGA=1 ./run.sh          EAGA's pixel path (rtl/eaga) as the scan-out, every pixel's colour checked;
#                            it also has the legs sxga32 and wxga32
#   SIM=vl ./run.sh          Verilator, many times faster (default iv: iverilog, which sees X)
#   OLD=1 ./run.sh           the old engine (rtg_blit + rtg_blit_ddr3) instead of rtg_blit2
#   JOBS=2 ./run.sh          two vvp at a time (machine cap: 2 sims)
#   SIMWRAP="flock <lock>"   prefix for each vvp
#   XDEFS="-DSCHED_WB_MAX=16" RUNTAG=wb16 ./run.sh   scheduler parameters (SCHED_<param>, see the
#                            defparams in the bench); give such a run its own RUNTAG
#
# Legs (plusargs, see the bench):
#   720p32  1280x720 32 bit at 56.72 MHz, 1504x754 (227 MB/s in the line)
#   720p16  the same, 16 bit
#   wide    1920 words of 16 bit at one word a clock in a 2200-clock line
#           (the load of a 1920-wide line at 113 MHz, 227 MB/s, 13 % blank)
#   sxga32  1280x1024 32 bit at a pixel a clock, 2126x1066: 4 bytes a clock in the
#           line, more than the DDR3 gives beside other traffic
#   wxga32  1440x900 32 bit, the same, 2426x934
#   noscan  no scan-out
#   line    720p32 with every CPU read through ddr3_fastram's line port (ddr_burst)
#   hooks   the hardware hooks alone (template, pattern, planar to chunky,
#           lines; findings/rtg-review/hw-hooks.md), no scan-out; every other
#           leg runs them too (+nohooks: not)
#   boards  the DDR3 map instead (TG68K.vhd z3_ddr3_decode through ghdl --synth,
#           128 MB board + 3 extra, a whole-256 MB model): the four fast RAM
#           boards and the RTG window, no aliasing
set -e
cd "$(dirname "$0")"
mkdir -p build
R=../../rtl
FA=$R/ddr3/ddr3_fastram.v; BD=$R/rtg/rtg_blit_ddr3.v; B2=$R/rtg/rtg_blit2.v; DEFS=""
case "$MUT" in
  "") ;;
  nol2)    DEFS="-DRTGWIN=4'h0" ;;
  nofence) sed 's/^assign fence_ok  = cpu_wr_idle;/assign fence_ok  = 1\x27b1;/' $BD > build/rtg_blit_ddr3_mut.v
           ! cmp -s $BD build/rtg_blit_ddr3_mut.v; BD=build/rtg_blit_ddr3_mut.v
           sed 's/^wire fence_ok = cpu_wr_idle;/wire fence_ok = 1\x27b1;/' $B2 > build/rtg_blit2_mut.v
           ! cmp -s $B2 build/rtg_blit2_mut.v; B2=build/rtg_blit2_mut.v ;;
  early)   sed 's/if (ret == 9.d0 \&\& !hi_wr) begin/if (iss == 9\x27d0) begin/' $B2 > build/rtg_blit2_mut.v
           ! cmp -s $B2 build/rtg_blit2_mut.v; B2=build/rtg_blit2_mut.v ;;
  boff) ;;
  norl)    sed 's/if (writebuffer_req || rtg_wr) begin/if (writebuffer_req) begin/' $FA > build/ddr3_fastram_mut.v
           ! cmp -s $FA build/ddr3_fastram_mut.v; FA=build/ddr3_fastram_mut.v ;;
  nolflush) sed 's/(wb_new || cache_req || line_req || wc_age/(wb_new || cache_req || wc_age/' $FA > build/ddr3_fastram_mut.v
           ! cmp -s $FA build/ddr3_fastram_mut.v; FA=build/ddr3_fastram_mut.v ;;
  tinv|prot|p2chalf|lzero)
           case "$MUT" in
             tinv)    e='s/tb\[15 - (p >> c_lb)\] ^ c_invb;/tb[15 - (p >> c_lb)];/' ;;
             prot)    e='s/pcol  <= r_pxo - (drow\[3:0\] >> c_lb);/pcol  <= r_pxo;/' ;;
             p2chalf) e='s/pl\[grk\] <= jl\[0\] ? tq\[15:0\] : tq\[31:16\];/pl[grk] <= jl[0] ? tq[31:16] : tq[15:0];/' ;;
             lzero)   e='s/if (!le\[17\]) begin/if (!le[17] \&\& le != 18\x27d0) begin/' ;;
           esac
           sed "$e" $B2 > build/rtg_blit2_mut.v
           ! cmp -s $B2 build/rtg_blit2_mut.v; B2=build/rtg_blit2_mut.v ;;
  *) echo "unknown MUT=$MUT"; exit 1 ;;
esac
if [ -n "$OLD" ]; then BL="$R/rtg/rtg_blit.v $BD"; DEFS="$DEFS -DOLDBLIT"; else BL=$B2; fi
if [ -n "$EAGA" ]; then SO=$(ls $R/eaga/*.v); DEFS="$DEFS -DEAGA"; else SO="$R/rtg/rtg_linegen.v $R/rtg/rtg_fetch_ddr3.v $R/rtg/rtg_fifo.v"; fi
compile() {   # output, defines and files..
  local o=$1; shift
  if [ "$SIM" = vl ]; then
    $SIMWRAP nice -n 19 verilator --binary --timing -j 2 -Wno-fatal -Wno-lint -Wno-MULTIDRIVEN -Werror-IMPLICIT --top-module rtg_ddr3_tb --Mdir ${o}_vl "$@" > $o.build.log 2>&1 \
      && cp --remove-destination ${o}_vl/Vrtg_ddr3_tb $o || { grep -A3 "%Error" $o.build.log | head -20; return 1; }
  else iverilog -g2012 -o $o -s rtg_ddr3_tb "$@"; fi
}
T=build/tb${OLD:+_old}${EAGA:+_eaga}$([ "$SIM" != vl ] || echo _v)${MUT:+_$MUT}${RUNTAG:+_$RUNTAG}
DEFS="$DEFS $XDEFS"
compile $T -DSOC_SIM -DXILINX_SIMULATOR -DDDR3_SCHED_ASSERT $DEFS rtg_ddr3_tb.v \
  $R/ddr3/ddr3_sched.v $FA $R/sdram/cpu_cache_new.v $R/sdram/dpram_inf_256x32.v \
  $R/sdram/dpram_inf_be_1024x32.v $R/sdram/dpram_inf_generic.v \
  $SO $BL
declare -A L=(
  [720p32]="+bpp32"
  [720p16]=""
  [wide]="+htot=2200 +act=1920 +cpw=1 +vact=720 +vtot=754"
  [sxga32]="+bpp32 +htot=2126 +act=1280 +cpw=1 +vact=1024 +vtot=1066"
  [wxga32]="+bpp32 +htot=2426 +act=1440 +cpw=1 +vact=900 +vtot=934"
  [noscan]="+noscan"
  [line]="+bpp32 +lineport"
  [boards]="+boards +noscan"
  [hooks]="+noscan +hooksonly"
)
LEGS=${*:-720p32 wide line}
for l in $LEGS; do [ -n "${L[$l]+x}" ] || { echo "unknown leg $l"; exit 1; }; done
if [[ " $LEGS " == *" boards "* ]]; then
  sed -n '/^-- BEGIN z3_ddr3_decode/,/^-- END z3_ddr3_decode/p' $R/soc/TG68K.vhd > build/z3_ddr3_decode.vhd
  if [ "$MUT" = boff ]; then   # board 3 (k = 3) 16 MB higher: on the RTG window
    sed -i 's/2\*\*(lk + 1);/2**(lk + 1) + 2**lk * (k \/ 3);/' build/z3_ddr3_decode.vhd
    grep -q "(k / 3)" build/z3_ddr3_decode.vhd
  fi
  ghdl -a --std=08 --workdir=build build/z3_ddr3_decode.vhd
  ghdl --synth --std=08 --workdir=build -gsize_log2=27 -gextra=3 --out=verilog z3_ddr3_decode > build/z3_ddr3_decode.v
  compile ${T}_boards -DSOC_SIM -DXILINX_SIMULATOR -DDDR3_SCHED_ASSERT -DBOARDS $DEFS rtg_ddr3_tb.v \
    build/z3_ddr3_decode.v $R/ddr3/ddr3_sched.v $FA $R/sdram/cpu_cache_new.v $R/sdram/dpram_inf_256x32.v \
    $R/sdram/dpram_inf_be_1024x32.v $R/sdram/dpram_inf_generic.v \
    $SO $BL
fi
export T
for l in $LEGS; do echo "$l" ${L[$l]}; done | xargs -P ${JOBS:-1} -L 1 bash -c \
  'l=$0; b=$T; [ "$l" = boards ] && b=${T}_boards; nice -n 19  '"$SIMWRAP $([ "$SIM" = vl ] || echo vvp -n)"' ./$b "$@" > ${T}_$l.log 2>&1 || true'
rc=0
for l in $LEGS; do
  f=${T}_$l.log
  echo "== $l${MUT:+ (MUT=$MUT)}"
  grep -h "^RTG_DDR3\|^FAIL\|ERROR" $f | grep -v "fill dst +b00000" | head -60
  grep -q "^RTG_DDR3 TB: PASS" $f || rc=1
  ! grep -q "ERROR" $f || rc=1
done
exit $rc
