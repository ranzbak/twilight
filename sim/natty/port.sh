#!/usr/bin/env bash
# Natty's memory: every kind of RAM, and CD audio beside it on the SDRAM's sound port (port_tb.sv), iverilog with the vendor's SDRAM.
#   ./port.sh              12 channels at 44 kHz and a real CD with the others as busy as can be; at 60 kHz and a CD 6 times as fast with half of that;
#                          with 8 MB of Chip RAM both again, but the chipset with half of its slots (+chip=50) in the first too: everything below
#                          $01000000 shares the one sound port then, Zorro II RAM's own port is not used (doc/natty.md, "What the sound port gives");
#                          no chipset, and the CPU in the bank that Natty reads
#   ./port.sh mutants      planted faults in natty_mem.v and in sdram_ctrl.v's sound port, each must be found
cd "$(dirname "$0")"; mkdir -p build
S=$HOME/.cache/simslot.sh; [ ! -x $S ] || [ -n "$INSLOT" ] || INSLOT=1 exec $S "$PWD/${0##*/}" "$@"
R=../../rtl
# the model's RAS_clk at 100 ps in place of 1: 50 times as fast (sim/rtg_vram/run.sh says why that is right)
sed 's/^\( *always RAS_clk = \)#0.5 /\1#100 /' ../../lib/models/AS4C16M16SA.v > build/AS4C16M16SA_fast.v; grep -q "RAS_clk = #100 " build/AS4C16M16SA_fast.v || exit 2
comp() { iverilog -g2012 -gspecify -DSOC_SIM -Dsg7 -DFAST -o build/port_$1 -s port_tb port_tb.sv $R/natty/natty.v $2 $R/eaga/eaga_fetch.v ${3:-$R/sdram/sdram_ctrl.v} $R/sdram/cpu_enable_cadence.v \
  $R/sdram/cpu_cache_new.v $R/sdram/dpram_inf_256x32.v $R/sdram/dpram_inf_be_1024x32.v $R/sdram/dpram_inf_generic.v build/AS4C16M16SA_fast.v || exit 2; }
rc=0
run() { nice -n 19 vvp -n build/port_$1 "${@:3}" | grep -v "^VCD" > build/port_$2.log; }
if [ "$1" = mutants ]; then
  # sd_*: in sdram_ctrl.v; *8: with 8 MB of Chip RAM
  mut1() { rc=0; f=natty/natty_mem; [[ $1 != sd_* ]] || f=sdram/sdram_ctrl; sed "$2" $R/$f.v > build/m_$1.v; cmp -s build/m_$1.v $R/$f.v && { echo "$1 changes nothing"; exit 1; }
    if [[ $1 = sd_* ]]; then comp $1 $R/natty/natty_mem.v build/m_$1.v; else comp $1 build/m_$1.v; fi; p=; [[ $1 != *8 ]] || p=+chip8m=1; [ $1 != sd_bank8 ] || p='+chip8m=1 +cpu1 +chip=0 +cpu=100'; run $1 $1 +chip=50 +cpu=50 $p
    if grep -q "^FAIL" build/port_$1.log; then echo "found   $1: $(grep -m1 ^FAIL build/port_$1.log)"; else echo "MISSED  $1"; rc=1; fi; exit $rc; }
  n=0; mut() { mut1 "$@" & n=$((n + 1)); [ $n -lt 2 ] || wait -n || rc=1; }           # two at a time
  mut noturn  "s/aud_fill ? n == 3'd7 : /aud_fill ? 1'b0 : /"          # the port only changes hands when its owner is silent
  mut early   "s/n == 3'd7/n == 3'd5/"                                 # before its burst is over
  mut count   "s/else if (&idle) n <= 3'd0;/ /"                         # a wrong count stays
  mut owner   "s/aud_fill \&\& !mine/aud_fill/"
  mut far     "s/(!bank || chip8m) ? CHIP/1'b1 ? CHIP/"
  mut edge    "s/(!bank || chip8m) ? CHIP/(!bank || chip8m) \&\& !rd_addr[20] ? CHIP/"    # Chip RAM through the rtg port
  mut off8    "s/(!bank || chip8m) ? CHIP/!bank ? CHIP/"               # the new Chip RAM too
  mut zorro8  "s/(!bank || chip8m) ? CHIP/(!bank || (chip8m \&\& !rd_addr[23])) ? CHIP/"  # what is behind it, in the same bank
  mut bank8   "s/{bank \&\& chip8m, /{1'b0, /"
  mut sd_bank8 "s/slot2_bank!={1'b0, audAddr\[23\]}/slot2_bank!=2'b00/"  # opens it while slot 2 ...
  mut sd_ba8  "s/ba                  <= #1 {1'b0, audAddr\[23\]}/ba                  <= #1 2'b00/"
  mut sd_s18  "s/slot1_bank          <= #1 {1'b0, audAddr\[23\]}/slot1_bank          <= #1 2'b00/"
  mut half    "s/{1'b0, !low, bank,/{1'b0, !low, rd_addr[23],/"
  mut board   "s/{1'b0, !low, bank,/{1'b0, 1'b1, bank,/"
  mut longer  "s/go  <= rd_req \&\& !f_last/go  <= rd_req/"           # still asks after the last word
  mut again   "s/ \&\& !asked;/;/"
  mut any     "s/got || (asked \&\& x_valid)/got || asked/"          # does not wait for the line
  mut boards  "s/hit\[1\] ? hi\[1\]/hit[1] ? hi[0]/"
  mut words   "s/line\[{f_idx, 4'd0}/line[{~f_idx, 4'd0}/"
  mut order   "s/rd_addr\[22:4\], 4'd0} :/rd_addr[22:4], 4'd8} :/"
  while [ -n "$(jobs -p)" ]; do wait -n || { [ $? = 127 ] && break; rc=1; }; done
  exit $rc
fi
comp real $R/natty/natty_mem.v
run real 1 +cdrate=1286 +per=80 & run real 2 +cdrate=200 +chip=50 +cpu=50 +seed=3; wait
run real 3 +chip8m=1 +cdrate=1286 +per=80 +chip=50 & run real 4 +chip8m=1 +cdrate=200 +chip=50 +cpu=50 +seed=3; wait
run real 5 +chip8m=1 +cpu1 +chip=0 +cdrate=200
for l in 1 2 3 4 5; do echo "leg $l:"; grep -v finish build/port_$l.log; grep -q "TB: PASS" build/port_$l.log || rc=1; done
exit $rc
