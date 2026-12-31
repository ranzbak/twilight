#!/usr/bin/env bash
# Natty's memory: every kind of RAM, and CD audio beside it on the SDRAM's sound port (port_tb.sv), iverilog with the vendor's SDRAM.
#   ./port.sh              12 channels at 44 kHz and a real CD with the others as busy as can be; at 60 kHz and a CD 6 times as fast with half of that
#   ./port.sh mutants      planted faults in natty_mem.v, each must be found
cd "$(dirname "$0")"; mkdir -p build
S=$HOME/.cache/simslot.sh; [ ! -x $S ] || [ -n "$INSLOT" ] || INSLOT=1 exec $S "$PWD/${0##*/}" "$@"
R=../../rtl
# the model's RAS_clk at 100 ps in place of 1: 50 times as fast (sim/rtg_vram/run.sh says why that is right)
sed 's/^\( *always RAS_clk = \)#0.5 /\1#100 /' ../../lib/models/AS4C16M16SA.v > build/AS4C16M16SA_fast.v; grep -q "RAS_clk = #100 " build/AS4C16M16SA_fast.v || exit 2
comp() { iverilog -g2012 -gspecify -DSOC_SIM -Dsg7 -DFAST -o build/port_$1 -s port_tb port_tb.sv $R/natty/natty.v $2 $R/eaga/eaga_fetch.v $R/sdram/sdram_ctrl.v $R/sdram/cpu_enable_cadence.v \
  $R/sdram/cpu_cache_new.v $R/sdram/dpram_inf_256x32.v $R/sdram/dpram_inf_be_1024x32.v $R/sdram/dpram_inf_generic.v build/AS4C16M16SA_fast.v || exit 2; }
rc=0
run() { nice -n 19 vvp -n build/port_$1 "${@:3}" | grep -v "^VCD" > build/port_$2.log; }
if [ "$1" = mutants ]; then
  mut1() { rc=0; sed "$2" $R/natty/natty_mem.v > build/m_$1.v; cmp -s build/m_$1.v $R/natty/natty_mem.v && { echo "$1 changes nothing"; exit 1; }
    comp $1 build/m_$1.v; run $1 $1 +chip=50 +cpu=50
    if grep -q "^FAIL" build/port_$1.log; then echo "found   $1: $(grep -m1 ^FAIL build/port_$1.log)"; else echo "MISSED  $1"; rc=1; fi; exit $rc; }
  n=0; mut() { mut1 "$@" & n=$((n + 1)); [ $n -lt 2 ] || wait -n || rc=1; }           # two at a time
  mut noturn  "s/aud_fill ? n == 3'd7 : /aud_fill ? 1'b0 : /"          # the port only changes hands when its owner is silent
  mut early   "s/n == 3'd7/n == 3'd5/"                                 # before its burst is over
  mut count   "s/else if (&idle) n <= 3'd0;/ /"                         # a wrong count stays
  mut owner   "s/aud_fill \&\& !mine/aud_fill/"
  mut far     "s/low \&\& !bank ? CHIP/low ? CHIP/"
  mut edge    "s/low \&\& !bank ? CHIP/low \&\& !bank \&\& !rd_addr[20] ? CHIP/"    # Chip RAM through the rtg port
  mut half    "s/{1'b0, !low, bank,/{1'b0, !low, rd_addr[23],/"
  mut board   "s/{1'b0, !low, bank,/{1'b0, 1'b1, bank,/"
  mut longer  "s/go  <= rd_req \&\& !f_last/go  <= rd_req/"           # still asks after the last word
  mut again   "s/ \&\& !asked;/;/"
  mut any     "s/got || (asked \&\& x_valid)/got || asked/"          # does not wait for the line
  mut boards  "s/hit\[1\] ? hi\[1\]/hit[1] ? hi[0]/"
  mut words   "s/line\[{f_idx, 4'd0}/line[{~f_idx, 4'd0}/"
  mut order   "s/{rd_addr\[22:4\], 4'd0}/{rd_addr[22:4], 4'd8}/"
  while [ -n "$(jobs -p)" ]; do wait -n || { [ $? = 127 ] && break; rc=1; }; done
  exit $rc
fi
comp real $R/natty/natty_mem.v
run real 1 +cdrate=1286 +per=80 & run real 2 +cdrate=200 +chip=50 +cpu=50 +seed=3; wait
for l in 1 2; do echo "leg $l:"; grep -v finish build/port_$l.log; grep -q "TB: PASS" build/port_$l.log || rc=1; done
exit $rc
