#!/usr/bin/env bash
# The chipset's whole bus with Natty beside the same chipset without her, clock for clock (twin_tb.sv).  Verilator.
#   ./twin.sh [+seed=n] [+n=accesses]        MUT=<name> ./twin.sh   a planted fault, MUST FAIL        ./twin.sh mutants   all of them
set -e
cd "$(dirname "$0")"
S=$HOME/.cache/simslot.sh; [ ! -x $S ] || [ -n "$INSLOT" ] || INSLOT=1 exec $S "$PWD/${0##*/}" "$@"
R=../../rtl; B=build/twin${MUT:+_$MUT}; mkdir -p $B/build
declare -A M=(
  [answer]="s/paula_reg_address == reg_address ? paula_q : 16'd0/paula_q/"        # as before 8333e0a2
  [mute]="s/paula_reg_address == reg_address ? paula_q : 16'd0/reg_address[8] ? 16'd0 : paula_q/"      # only from \$100 on
  [late]="s/assign p_ra   = put ?/reg putq = 0; always @(posedge clk) putq <= put; assign p_ra   = put || putq ?/"   # the address stands a clock longer
  [data]="s/{5'b10000, rq28, 7'd0}/{5'b10000, rq28, d[6:0]}/"                       # other requests with it
  [onlyone]="s/rq_ok <= put ? rq28 : 4'd0;/rq_ok <= put ? 4'hF : 4'd0;/"           # a request that comes while another goes in is lost
  [mask]="s/{4{reg_address == 8'h01}}/{4{reg_address[8:2] == 7'h00}}/"            # BLTDDAT too
  [chipid]="s/reg_address == 8'h0B, 1'b0/reg_address[8:2] == 7'h05, 1'b0/"        # POT0DAT .. too
)
if [ "$1" = mutants ]; then rc=0; for m in "${!M[@]}"; do
  if MUT=$m "$PWD/${0##*/}" > build/mut_twin_$m.log 2>&1; then echo "MISSED  $m"; rc=1; elif grep -q "TB: FAIL" build/mut_twin_$m.log; then echo "found   $m: $(grep -m1 '^FAIL' build/mut_twin_$m.log)"; else echo "BROKEN  $m"; tail -3 build/mut_twin_$m.log; rc=1; fi
done; exit $rc; fi
sed -n "/^\/\/ what Paula's register inputs see/,/^end endgenerate/p; /^assign custom_data_out/,/;/p" $R/minimig/minimig.v > $B/build/cut.vh; cp $R/natty/natty_paula.v $B/
if [ -n "$MUT" ]; then [ -n "${M[$MUT]}" ] || exit 2; cat $B/build/cut.vh $B/natty_paula.v > $B/before; sed -i "${M[$MUT]}" $B/build/cut.vh $B/natty_paula.v
  ! cat $B/build/cut.vh $B/natty_paula.v | cmp -s - $B/before || { echo "MUT=$MUT changes nothing"; exit 2; }; fi
# (the two edits of sim/kick/run.sh: "=" that other clocked blocks read)
sed -E 's/^(\s+(copjmp1|copjmp2|strobe1|strobe2|strobe)) = /\1 <= /' $R/minimig/agnus_copper.v > $B/agnus_copper.v; sed -E 's/^(\s+out)=mem/\1<=mem/' $R/minimig/paula_floppy_fifo.v > $B/paula_floppy_fifo.v
verilator --binary --timing -j ${JOBS:-2} -O3 --x-assign fast --x-initial fast -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -I$B -I$R/minimig --top-module twin_tb --Mdir $B/v -o tb \
  ../kick/kick.vlt twin_tb.sv $B/agnus_copper.v $B/paula_floppy_fifo.v $B/natty_paula.v $R/natty/natty.v $R/minimig/gary.v ../../rtl/sdram/dpram_inf_generic.v -y $R/minimig -y $R/sdram -y $R/fifo -y $R/rtg +libext+.v > $B/build.log 2>&1 || { grep -A3 "%Error\|error:" $B/build.log | head -30; exit 2; }
$B/v/tb +n=${N:-60000} "$@" | tee $B/run.log; grep -q "TB: PASS" $B/run.log
