#!/usr/bin/env bash
# wr_push loses, splits or reorders no store of the CPU's (push_tb.sv): the real sdram_ctrl with the vendor's SDRAM (iverilog), the real ddr3_fastram (Verilator).
#   ./push.sh     MUT=<name> ./push.sh   a planted fault, MUST FAIL       ./push.sh mutants   all of them
set -e
cd "$(dirname "$0")"
S=$HOME/.cache/simslot.sh; [ ! -x $S ] || [ -n "$INSLOT" ] || INSLOT=1 exec $S "$PWD/${0##*/}" "$@"
R=../../rtl; B=build/push${MUT:+_$MUT}; mkdir -p $B; U=${US:-1000}
declare -A M=(   # on cpu_cache_new.v, sdram_ctrl.v, ddr3_fastram.v
  [lose]="s/if (wc_valid \&\& !wc_req \&\& !wc_ack \&\& !wc_take \&\& wc_close)/if (wc_valid \&\& !wc_req \&\& !wc_ack \&\& wc_close)/;s/end else if (wc_take) begin/end else if (wc_take \&\& !wc_push) begin/"   # a store in the clock of the push
  [late]="s/wire          wc_ok    = .*/wire          wc_ok    = !wc_valid || wc_same;/"             # a closed line still takes bytes
  [pass]="s/wire          wc_alias = .*/wire          wc_alias = 1'b0;/"                             # a read does not wait for the open line
  [open]="s/assign wr_took     = .*/assign wr_took     = 1'b1;/"
  [drain]="s/assign wr_sent     = .*/assign wr_sent     = 1'b1;/"
  [d_first]="s/^        if (wc_take) begin/        if (wc_take \&\& !wr_push) begin/;s/assign wr_took = .*/assign wr_took = 1'b1;/"
  [d_card]="s/bstate != B_WRITE \&\& !wc_v;\$/bstate != B_WRITE;/"
  [d_twice]="s/wc_v            <= #1 1'b0;/wc_v            <= #1 !wr_push;/"                           # the line stays open behind the push
  [d_lose]="s/writebuffer_ack <= #1 1'b1;\$/&/;s/(wc_v ? wc_be : 16'h0000) | wr_be/(wc_v \&\& !wr_push ? wc_be : 16'h0000) | wr_be/"  # a push takes the bytes that are there
)
if [ "$1" = mutants ]; then rc=0; for m in "${!M[@]}"; do
  if MUT=$m "$PWD/${0##*/}" > build/mut_push_$m.log 2>&1; then echo "MISSED  $m"; rc=1; elif grep -q "TB: FAIL" build/mut_push_$m.log; then echo "found   $m: $(grep -m1 '^FAIL' build/mut_push_$m.log)"; else echo "BROKEN  $m"; tail -3 build/mut_push_$m.log; rc=1; fi
done; exit $rc; fi
F="$R/sdram/cpu_cache_new.v $R/sdram/sdram_ctrl.v $R/ddr3/ddr3_fastram.v"; cp $F $B/
if [ -n "$MUT" ]; then sed -i "${M[$MUT]}" $B/*.v; n=0; for f in $F; do cmp -s $f $B/${f##*/} || n=1; done; [ $n = 1 ] || { echo "MUT=$MUT changes nothing"; exit 2; }; fi
P="$R/sdram/dpram_inf_256x32.v $R/sdram/dpram_inf_be_1024x32.v $R/sdram/dpram_inf_generic.v"; rc=0
sed 's/^\( *always RAS_clk = \)#0.5 /\1#100 /' ../../lib/models/AS4C16M16SA.v > $B/sdram_model.sv
run() { "$@" | grep -v "^VCD\|^- \|finish called" | tee $B/run.log; grep -q "TB: PASS" $B/run.log || rc=1; }
for l in 0 1; do
  if [[ $MUT != d_* ]]; then
    iverilog -g2012 -gspecify -DSOC_SIM -Dsg7 -DFAST -Ppush_tb.L2=$l -o $B/sd$l -s push_tb push_tb.sv $R/natty/natty_mem.v $B/sdram_ctrl.v $R/sdram/cpu_enable_cadence.v $B/cpu_cache_new.v $P $B/sdram_model.sv > $B/build.log 2>&1 || { tail -20 $B/build.log; exit 2; }
    for p in 0 1 2; do echo "SDRAM, ways $l, push $p"; run vvp -n $B/sd$l +push=$p +seed=$((p + 1)) +us=$U; done
  fi
  if [[ -z $MUT || $MUT = d_* ]]; then
    verilator --binary -y ../../rtl/sdram --timing -j ${JOBS:-2} -O3 -DDDR -GL2=$l -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN --top-module push_tb --Mdir $B/d$l -o tb push_tb.sv $R/natty/natty_mem.v $B/ddr3_fastram.v $B/cpu_cache_new.v $P > $B/build.log 2>&1 || { grep -A3 "%Error\|error:" $B/build.log | head -20; exit 2; }
    for p in 0 1 2; do echo "DDR3, L2 $l, push $p"; run $B/d$l/tb +push=$p +seed=$((p + 1)) +us=$((U * 3)); done
  fi
done
exit $rc
