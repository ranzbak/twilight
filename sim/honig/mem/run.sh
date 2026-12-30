#!/usr/bin/env bash
# rtl/honig/honig_mem.v (plan/honig M04) in sim/rtg_ddr3's bench: the real
# controller, its DDR3 model, the display, the CPU and the blitter.
#
#   ./run.sh                    the quick set (about a minute at JOBS=4)
#   ./run.sh full               a million random requests in 8 legs, and the blitter's own tests
#   ./run.sh speed              the speed table (doc/honig.md)
#   ./run.sh <leg> ..           legs by name, see below; the span legs fail under 10 MB/s of spans or of blits
#   MUT=<name> ./run.sh <leg>   a planted error, MUST FAIL:
#     swap    rand1    t gets z's answers and z gets t's
#     pass    rand1    a read does not look for a queued write of its line
#     nohold  rand1    hold ignored (it is on at the start of every picture)
#     board   rand1    the third board's place off by one block
#     drop    rand1    a write outside the DDR3 goes out
#     zero    rand1    a read outside the DDR3 gives what was read
#     back    rand1    the blitter gets every write's acknowledge at once
#     flush   reset1   after a reset nothing waits for the old answers
#     row     rand1    t's answer comes twice, two clocks in a row
#   ./run.sh mutants            all of these
# EAGA=1 ./run.sh ..          EAGA's pixel path (rtl/eaga) shows the picture instead of rtl/rtg's; it also has these legs:
#     sxga24 wxga24 hd16 hd720x32   a whole picture (1280x1024, 1440x900, 1920x1080, all at a pixel a clock, and 1280x720)
#                              with spans, the CPU and the blitter all the time: the FIFO must never be empty
#     sxga32 wxga32            32 bit at a pixel a clock: must be black, and hold up neither the spans nor the blitter
#     sxga32s wxga32s          the same, shown all the same: the FIFO RUNS DRY (why it is black)
# JOBS (default 1).  SIM=vl (default: Verilator, 13 times faster) or iv (iverilog: sees X; the mutants' default,
# they stop early)
cd "$(dirname "$0")"
[ "$EAGA" != 0 ] || unset EAGA
if [ -n "$MUT" ] || [ "$1" = mutants ]; then : ${SIM:=iv}; fi
export SIM=${SIM:-vl}
mkdir -p build
R=../../../rtl; G=../../rtg_ddr3; M=$R/honig/honig_mem.v
mutant() {   # name -> the changed source
  local e
  case "$1" in
    swap)   e='s/id\[1:0\] == T;/id[1:0] == Q;/; s/id\[1:0\] == Z;/id[1:0] == T;/; s/id\[1:0\] == Q;/id[1:0] == Z;/' ;;
    pass)   e='s/^wire         queued = .*/wire         queued = 1\x27b0;/' ;;
    nohold) e='s/m_rdy  = !hold \&\& /m_rdy  = /' ;;
    board)  e='s/assign hi\[g\]  = OFF\[3:0\]/assign hi[g]  = (OFF[3:0] ^ {3\x27d0, g == 2})/' ;;
    drop)   e='s/ a_wr \&\& ok \&\& !full \&\& st/ a_wr \&\& !full \&\& st/; s/a_v \&\& a_wr \&\& !ok;/1\x27b0;/' ;;
    zero)   e='s/if (id\[2\]) rdat/if (1\x27b0) rdat/' ;;
    back)   e='s/: wr_b \&\& !(o_v \&\& !o_rd \&\& o_id == B));/: wr_b);/' ;;
    row)    e='s/t_resp_valid <= rans/t_resp_valid <= (rans || (t_resp_valid \&\& !twice))/; s/^reg  \[127:0\] rdat;/reg twice = 1\x27b0; always @(posedge clk) twice <= t_resp_valid; reg [127:0] rdat;/' ;;
    flush)  e='s/flush    <= 1.b1;/flush    <= 1\x27b0;/' ;;
    *) echo "unknown MUT=$1" >&2; return 1 ;;
  esac
  sed "$e" $M > build/honig_mem_$1.v
  ! cmp -s $M build/honig_mem_$1.v || { echo "MUT=$1 changes nothing" >&2; return 1; }
  echo build/honig_mem_$1.v
}
build() {    # mutant or nothing
  local m=$M; [ -z "$1" ] || m=$(mutant $1) || exit 1
  local src="$G/rtg_ddr3_tb.v mg_client.v mg_span.v $m $R/ddr3/ddr3_sched.v $R/ddr3/ddr3_fastram.v
    $R/sdram/cpu_cache_new.v $R/sdram/dpram_inf_256x32.v $R/sdram/dpram_inf_be_1024x32.v $R/sdram/dpram_inf_generic.v
    $R/rtg/rtg_blit2.v"
  if [ -n "$EAGA" ]; then src="$src $(echo $R/eaga/*.v)"; XDEFS="$XDEFS -DEAGA"
  else src="$src $R/rtg/rtg_linegen.v $R/rtg/rtg_fetch_ddr3.v $R/rtg/rtg_fifo.v"; fi
  local def="-DHONIG -DSOC_SIM -DXILINX_SIMULATOR -DDDR3_SCHED_ASSERT $XDEFS -I."
  if [ $SIM = iv ]; then
    iverilog -g2012 $def -o build/tb${1:+_$1} -s rtg_ddr3_tb $src
  else
    nice -n 19 verilator --binary --timing -j ${JOBS:-1} -Wno-fatal -Wno-lint -Wno-MULTIDRIVEN $def --top-module rtg_ddr3_tb \
      --Mdir build/vl${1:+_$1} $src > build/verilator${1:+_$1}.log 2>&1 && cp --remove-destination build/vl${1:+_$1}/Vrtg_ddr3_tb build/tb${1:+_$1}
  fi
}
D16="+vact=40 +vtot=44"                                    # 1280x720x16, the first lines (the blank comes round)
D32="+bpp32 $D16"
D360="+htot=6016 +act=5120 +cpw=8 +vact=40 +vtot=44"       # 640x360x16 shown at 1280x720
WIDE="+htot=2200 +act=1920 +cpw=1 +vact=40 +vtot=44"       # sim/rtg_ddr3's: a word a clock, 13 % blank
NO="+noscan $D16"
ALL="+span +tl=2 +cpu +blits +far"
declare -A L=(
  [rand1]="$D16 +mgonly +mgn=20000 +mgseed=1"
  [rand2]="$D32 +mgonly +mgn=20000 +mgseed=2 +mgcfg=1"
  [reset1]="$D16 +mgonly +mgn=20000 +mgseed=3 +mgreset"
  [show]="$WIDE +span +tl=2 +same +cpu"                    # all of it and the CPU against the widest display
  [sxga32s]="+bpp32 +htot=2126 +act=1280 +cpw=1 +vact=1024 +vtot=1066 $ALL +clocks=2260000"
  [wxga32s]="+bpp32 +htot=2426 +act=1440 +cpw=1 +vact=900 +vtot=934 $ALL +clocks=2260000"
  [sxga32]="+dense +bpp32 +htot=2126 +act=1280 +cpw=1 +vact=100 +vtot=140 $ALL +clocks=600000"
  [wxga32]="+dense +bpp32 +htot=2426 +act=1440 +cpw=1 +vact=100 +vtot=140 $ALL +clocks=700000"
  [sxga24]="+efmt=4 +htot=2126 +act=1280 +cpw=1 +vact=1024 +vtot=1066 $ALL +clocks=2260000"
  [wxga24]="+efmt=4 +htot=2426 +act=1440 +cpw=1 +vact=900 +vtot=934 $ALL +clocks=2260000"
  [hd16]="+htot=2014 +act=1920 +cpw=1 +vact=1080 +vtot=1125 $ALL +clocks=2260000"
  [hd720x32]="+bpp32 +vact=720 +vtot=754 $ALL +clocks=2260000"
  [blit]="$NO +nostress +mgn=0"                            # the blitter's and the CPU's tests under random traffic
  [blitidle]="+bpp32 +nostress +mgidle"                    # the same with the clients idle, against sim/rtg_ddr3's own
)
for i in 1 2 3 4 5 6 7 8; do
  d=$D16; [ $((i % 2)) = 0 ] && d=$D32
  L[m$i]="$d +mgonly +mgn=125000 +mgseed=$((10 + i)) +mgcfg=$((i % 3))$([ $i -gt 6 ] && echo " +mgreset")"   # no blank at the end: xargs -L would join the lines
done
SPEED=""
for d in none 360 720x16 720x32; do
  case $d in none) x=$NO;; 360) x=$D360;; 720x16) x=$D16;; 720x32) x=$D32;; esac
  L[tex_$d]="$x +span +zl=0 +dl=0 +pix=1 +ahead=16"
  L[zd_$d]="$x +span +tl=0"
  L[all_$d]="$x +span +tl=2"
  L[all32_$d]="$x +span +tl=2 +dl=2"
  SPEED="$SPEED tex_$d zd_$d all_$d all32_$d"
done
for a in 1 2 4 16; do L[ahead$a]="$D360 +span +tl=2 +ahead=$a"; SPEED="$SPEED ahead$a"; done
L[samebank]="$D360 +span +tl=2 +same"; L[blend]="$D360 +span +tl=2 +blend"; L[mag]="$D360 +span +tl=1"
SPEED="$SPEED samebank blend mag"
one() {      # leg mutant plusargs: one line, the log in build/
  local f=build/$1${2:+_$2}.log
  nice -n 19 $([ $SIM = iv ] && echo vvp -n) ./build/tb${2:+_$2} ${@:3} > $f 2>&1
  if grep -q "TB: PASS" $f && ! grep -q "ERROR" $f; then r=pass; else r=FAIL; fi
  echo "$r $1${2:+ (MUT=$2)}: $(grep -h "^HONIG span\|^HONIG random" $f | sed 's/^HONIG //') $(grep -h "scan-out: " $f | sed 's/.*words, //;q') $(grep -hm1 "^FAIL\|ERROR" $f)"
}
export -f one
go() { xargs -P ${JOBS:-1} -L 1 bash -c 'one "$@"' _; }
case "$1" in
  "")      set -- rand1 rand2 reset1 show ;;
  full)    set -- blitidle m7 m8 m1 m2 m3 m4 m5 m6 blit show ;;
  speed)   set -- $SPEED ;;
esac
rc=0
if [ "$1" = mutants ]; then
  P="swap:rand1 pass:rand1 nohold:rand1 board:rand1 drop:rand1 zero:rand1 back:rand1 flush:reset1 row:rand1"
  for p in $P; do build ${p%:*} || exit 1; done
  for p in $P; do echo "${p#*:} ${p%:*} ${L[${p#*:}]}"; done | go | tee build/mutants.txt
  ! grep -q "^pass" build/mutants.txt || { echo "a planted error was not seen"; rc=1; }
else
  build $MUT || exit 1
  for l; do [ -n "${L[$l]+x}" ] || { echo "unknown leg $l"; exit 1; }; done
  for l; do echo "$l ${MUT:-''} ${L[$l]}"; done | go | tee build/result.txt
  ! grep -q "^FAIL" build/result.txt || rc=1
fi
exit $rc
