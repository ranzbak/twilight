#!/usr/bin/env bash
# The whole Maggie unit (rtl/maggie/maggie.v, plan/maggie M06): register writes in, memory compared with tools/maggie/model.c, on the real DDR3
# controller with its model, the display, the blitter and the CPU of sim/rtg_ddr3.  Work: unit/gen.c, bench: unit/mg_mem.vh.
#   ./run.sh                    random work in 4 legs and the scene of 2,000 triangles (JOBS=4: a minute)
#   ./run.sh full               16 random legs
#   ./run.sh speed              speed and clocks a job, four displays (doc/maggie-memory.md)
#   ./run.sh mutants            planted errors, at least one a block; each must be found
#   ./run.sh <leg> ..           legs by name
# RTL=<directory> (default rtl/maggie), NAME=<build>: another version of the unit beside it
# JOBS (default 1).  SIM=vl (Verilator, the default) or iv (iverilog: sees X; slow)
cd "$(dirname "$0")"
export SIM=${SIM:-vl} JOBS=${JOBS:-1}
R=$(cd ../.. && pwd)/rtl; G=../rtg_ddr3; mkdir -p build
gcc -std=gnu11 -O2 -Wall unit/gen.c ../../tools/maggie/model.c -lm -o build/gen || exit 1
build() {    # name, directory of the RTL
  local src="$G/rtg_ddr3_tb.v $(echo $2/maggie{,_regs,_span,_lod,_draw,_tex,_pix,_line,_fifo,_mem}.v) $R/ddr3/ddr3_sched.v $R/ddr3/ddr3_fastram.v
    $R/sdram/cpu_cache_new.v $R/sdram/dpram_inf_256x32.v $R/sdram/dpram_inf_be_1024x32.v $R/sdram/dpram_inf_generic.v
    $R/rtg/rtg_linegen.v $R/rtg/rtg_fetch_ddr3.v $R/rtg/rtg_fifo.v $R/rtg/rtg_blit2.v"
  local def="-DMAGGIE -DSOC_SIM -DXILINX_SIMULATOR -DDDR3_SCHED_ASSERT $XDEFS -Iunit"
  if [ $SIM = iv ]; then iverilog -g2012 $def -o build/tb_$1 -s rtg_ddr3_tb $src
  else
    nice -n 19 verilator --binary --timing -j ${J:-$JOBS} -O3 -Wno-fatal -Wno-lint -Wno-MULTIDRIVEN $def \
      --top-module rtg_ddr3_tb --Mdir build/vl_$1 $src > build/verilator_$1.log 2>&1 && cp --remove-destination build/vl_$1/Vrtg_ddr3_tb build/tb_$1 ||
      { tail -20 build/verilator_$1.log; return 1; }
  fi
}
D16="+vact=40 +vtot=44"                                    # the displays: ../mem/run.sh
D32="+bpp32 $D16"
D360="+htot=6016 +act=5120 +cpw=8 +vact=40 +vtot=44"
NO="+noscan $D16"
declare -A L W
for i in $(seq 1 16); do
  case $((i % 4)) in 0) d=$NO;; 1) d=$D16;; 2) d="$D360 +cpu";; 3) d=$D32;; esac
  L[r$i]="$d +mgseed=$i$([ $((i % 3)) = 0 ] || echo " +lazy")"; W[r$i]="rnd 400 $i"
done
L[scene]=$D360; W[scene]="scene 2000 1"
SPEED=""
for d in none:"$NO" 360:"$D360" 720x16:"$D16" 720x32:"$D32"; do L[speed_${d%%:*}]=${d#*:}; W[speed_${d%%:*}]="speed 0"; SPEED="$SPEED speed_${d%%:*}"; done
L[cpu]="$D360 +cpu"; W[cpu]="speed 0"                      # the CPU reads and writes DDR3 without a pause
L[think]=$D360;      W[think]="speed 60"                   # the CPU has 60 clocks of other work in every job
L[batch]=$D360;      W[batch]="batch"
SPEED="$SPEED scene batch think cpu"
one() {      # leg, build, work, plusargs: one line; the log in build/
  local f=build/$1_$2.log s=build/$1_$2.txt r=FAIL
  build/gen $3 > $s 2> build/$1_$2.gen
  nice -n 19 $([ $SIM = iv ] && echo vvp -n) build/tb_$2 $4 +stream=$s > $f 2>&1
  grep -q "TB: PASS" $f && ! grep -q "ERROR\|FAIL" $f && r=pass
  echo "$r $1: $(grep -h "^MAGGIE unit" $f | sed 's/^MAGGIE //') $(grep -h "scan-out: " $f | sed 's/.*words, //;q') $(grep -hm1 "^FAIL\|ERROR" $f)"
  [ $r = FAIL ] || rm $s
}
export -f one
legs() { local b=$1 l; shift; for l; do printf '%s\0%s\0%s\0%s\0' "$l" "$b" "${W[$l]}" "${L[$l]}"; done; }
go() { xargs -0 -n 4 -P $JOBS bash -c 'one "$@"' _; }

# name | leg | file | sed -E expression
MUTANTS='regs: the write behind a waiting job is lost|r1|regs|s/w_v <= reg_we \|\| \(w_v && job\)/w_v <= reg_we/
regs: a new texture address does not count|r1|regs|s/w_a\[5:2\] == TEXTPT \|\| //
span: depth pointer not carried on|r1|span|s/step \|\| k == 4.d7\),/step || k == 4'"'d7 || k == 4'd12"'),/
tex: a line asked for one place off|r1|tex|s/t_req_line <= b_tex \+/t_req_line <= 28'"'d1 + b_tex +"'/
pix: depth compare turned round|r1|pix|s/r1_z < zold/r1_z > zold/
line: a line under way ignored|r1|line|s/busy = va != vb/busy = 1'"'b0"'/
mem: a read does not look for a queued write|r1|mem|s/^wire         queued = .*/wire         queued = 1'"'b0"';/
mem: after a reset nothing waits for the old answers|r1|mem|s/flush    <= 1.b1;/flush    <= 1'"'b0"';/
unit: the status does not wait for the queues|r1|unit|s/draw_idle && z_idle && d_idle/draw_idle/
unit: depth and target answers swapped|r1|unit|s/(\.t_resp_valid.*)//; s/\.z_resp_valid\(z_resp_valid\), \.z_resp_rdata\(z_resp_rdata\), \.z_idle/.z_resp_valid(d_resp_valid), .z_resp_rdata(z_resp_rdata), .z_idle/; s/\.d_resp_valid\(d_resp_valid\), \.d_resp_rdata\(d_resp_rdata\), \.d_idle/.d_resp_valid(z_resp_valid), .d_resp_rdata(d_resp_rdata), .d_idle/'
mutant() {   # number, the line above
  local name leg file expr d=build/mut_rtl$1; IFS='|' read -r name leg file expr <<< "$2"
  rm -rf $d; mkdir -p $d; cp $R/maggie/*.v $d/
  [ $file = unit ] && file=maggie.v || file=maggie_$file.v
  sed -i -E "$expr" $d/$file
  ! cmp -s $R/maggie/$file $d/$file || { echo "MUTANT $name: the expression changes nothing"; return; }
  J=1 build mut$1 $d || { echo "MUTANT $name: does not build"; return; }
  local r; r=$(legs mut$1 $leg | xargs -0 -n 4 bash -c 'one "$@"' _)
  case "$r" in pass*) echo "MUTANT $name: NOT FOUND";; *) echo "mutant $name: found ($(sed 's/.* FAIL/FAIL/' <<< "$r"))";; esac
}
case "$1" in
  mutants)
    k=0
    while IFS= read -r m; do k=$((k + 1)); while [ $(jobs -rp | wc -l) -ge $JOBS ]; do wait -n; done; mutant $k "$m" & done <<< "$MUTANTS" > build/mutants.txt
    wait; cat build/mutants.txt
    [ $(grep -c '^mutant' build/mutants.txt) = $(wc -l <<< "$MUTANTS") ]; exit ;;
  "") set -- r1 r2 r3 r4 scene ;;
  full) set -- $(printf 'r%d ' $(seq 1 16)) scene ;;
  speed) set -- $SPEED ;;
esac
for l; do [ -n "${W[$l]+x}" ] || { echo "unknown leg $l"; exit 1; }; done
NAME=${NAME:-dut}
build $NAME ${RTL:-$R/maggie} || exit 1
legs $NAME "$@" | go | tee build/$NAME.result.txt
! grep -q "^FAIL" build/$NAME.result.txt
