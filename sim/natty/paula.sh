#!/usr/bin/env bash
# Channels 0-3: Natty beside the real Paula and Agnus, wired as in minimig.v (paula_tb.sv).  Verilator, half a minute.
#   ./paula.sh             MUT=<name> ./paula.sh   a planted fault, MUST FAIL             ./paula.sh mutants   all of them
set -e
cd "$(dirname "$0")"
S=$HOME/.cache/simslot.sh; [ ! -x $S ] || [ -n "$INSLOT" ] || INSLOT=1 exec $S "$PWD/${0##*/}" "$@"     # one of this PC's two slots
R=../../rtl; B=build/paula${MUT:+_$MUT}; mkdir -p $B/build
declare -A M=(   # sed-expressions on natty_paula.v and the piece of minimig.v
  [both]="s/d\[3:0\] \& ~sel}/d[3:0]}/"                    # Paula starts too
  [anytime]="s/wire        free = .*/wire        free = 1'b1;/"
  [twice]="s/(rq \& ~rq_ok)/rq/"
  [noreq]="s/c_req(natty_req)/c_req(4'd0)/"
  [keepsel]="s/(sel \& ~(old \& ~old_q))/sel/"
  [level]="s/(sel \& ~(old \& ~old_q))/(sel \& ~old)/"     # a write to \$DFF4nx close behind one of Paula's is lost
  [dat]="s/ \&\& ra\[3:1\] != 3'd5;/;/"                    # the Agnus's own writes to AUDxDAT count as a program's
  [voice]="s/ra\[6:4\] == 3'd3, ra/1'b0, ra/"
  [mask]="s/{4{reg_address == 8'h01}}/4'd0/"
  [ended]="s/(ended | en_ok) \& ~d\[3:0\]/ended | en_ok/"
  [stays]="s/on    <= on \& ~en_ok;/on    <= on;/"         # cannot be started again after once
  [dmaen]="s/on \& {4{dmaen}}/on/"
  [stop]="s/was \& ~play/4'd0/"
  [grab]="s/(on \& ~en_ok \& ~d\[3:0\]) |/(on \& ~en_ok) |/"
  [inten]="s/inten <= d\[15\]/inten <= 1'b1/"
  [id]="s/{14'd0, reg_address == 8'h0B, 1'b0}/16'd0/"
  [answer]="s/paula_reg_address == reg_address ? paula_q : 16'd0/paula_q/"    # Paula's FFFF on the bus in a foreign cycle
  [reset]="s/if (reset) begin on <= 4'd0;/if (reset) begin/"
)
if [ "$1" = mutants ]; then
  rc=0; for m in "${!M[@]}"; do
    if MUT=$m "$PWD/${0##*/}" > build/mut_paula_$m.log 2>&1; then echo "MISSED  $m"; rc=1
    elif grep -q "TB: FAIL" build/mut_paula_$m.log; then echo "found   $m: $(grep -m1 '^FAIL' build/mut_paula_$m.log)"; else echo "BROKEN  $m"; tail -3 build/mut_paula_$m.log; rc=1; fi
  done; exit $rc
fi
sed -n "/^\/\/ what Paula's register inputs see/,/^end endgenerate/p; /^assign custom_data_out/,/;/p" $R/minimig/minimig.v > $B/build/cut.vh; cp $R/natty/natty_paula.v $B/
if [ -n "$MUT" ]; then
  [ -n "${M[$MUT]}" ] || { echo "unknown MUT=$MUT"; exit 2; }
  cat $B/build/cut.vh $B/natty_paula.v > $B/before; sed -i "${M[$MUT]}" $B/build/cut.vh $B/natty_paula.v
  ! cat $B/build/cut.vh $B/natty_paula.v | cmp -s - $B/before || { echo "MUT=$MUT changes nothing"; exit 2; }
fi
verilator --binary --timing -j 2 -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -I$B -I$R/minimig --top-module paula_tb --Mdir $B/v -o tb \
  ../kick/kick.vlt paula_tb.sv $B/natty_paula.v $R/natty/natty.v $R/minimig/agnus*.v $R/minimig/paula*.v > $B/build.log 2>&1 || { grep -A3 "%Error\|error:" $B/build.log | head -30; exit 2; }
$B/v/tb | tee $B/run.log; grep -q "TB: PASS" $B/run.log
