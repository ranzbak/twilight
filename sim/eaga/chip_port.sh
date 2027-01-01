#!/usr/bin/env bash
# S08: EAGA's picture in chip RAM on the SDRAM's sound port (chip_tb.sv), iverilog with the vendor's SDRAM: chipset, refresh, CPU and OSD CPU get clock for clock what
# they get without it, a sound waits for one line of it at most, and every word of the picture is the memory's.
#   ./chip_port.sh           chipset in half of its slots; in four of five; no chipset, and the CPU and the sounds almost without a pause; 8 MB of chip RAM; and the OSD CPU
#                            asking in every clock: in one of 16 slot 1 has just been given to the sound port, as for a sound today: then it waits one round, not two
#   ./chip_port.sh mutants   planted faults, each must be found
cd "$(dirname "$0")"; B=build/chip; mkdir -p $B
S=$HOME/.cache/simslot.sh; [ ! -x "$S" ] || [ -n "$INSLOT" ] || INSLOT=1 exec "$S" "$PWD/${0##*/}" "$@"
R=../../rtl; rc=0
sed 's/^\( *always RAS_clk = \)#0.5 /\1#100 /' ../../lib/models/AS4C16M16SA.v > $B/sdram_fast.v; grep -q "RAS_clk = #100 " $B/sdram_fast.v || exit 2      # (sim/natty/port.sh)
comp() { # name, [eaga_fetch.v, natty_mem.v, sdram_ctrl.v]
  iverilog -g2012 -gspecify -DSOC_SIM -Dsg7 -DFAST -o $B/$1 -s chip_tb chip_tb.sv ${2:-$R/eaga/eaga_fetch.v} ${3:-$R/natty/natty_mem.v} ${4:-$R/sdram/sdram_ctrl.v} $R/sdram/cpu_enable_cadence.v \
    $R/sdram/cpu_cache_new.v $R/sdram/dpram_inf_256x32.v $R/sdram/dpram_inf_be_1024x32.v $R/sdram/dpram_inf_generic.v $B/sdram_fast.v || exit 2; }
run() { nice -n 19 vvp -n $B/$1 "${@:3}" | grep -v "^VCD" > $B/port_$2.log; }
if [ "$1" = mutants ]; then
  comp real
  mut() { # name, file, edit, [plusargs]
    sed "$3" $R/$2.v > $B/m_$1.v; cmp -s $R/$2.v $B/m_$1.v && { echo "MISSED  $1 changes nothing"; rc=1; return; }
    case $2 in eaga*) comp $1 $B/m_$1.v ;; natty*) comp $1 "" $B/m_$1.v ;; *) comp $1 "" "" $B/m_$1.v ;; esac; run $1 $1 "${@:4}"
    if grep -q "^FAIL\|^ERROR" $B/port_$1.log; then echo "found   $1: $(grep -m1 "^FAIL\|^ERROR" $B/port_$1.log)"; else echo "MISSED  $1"; rc=1; fi; }
  mut first   natty/natty_mem  's/pic_r <= pic ? !(cd_req || chip) :/pic_r <= pic ? pic_req :/'          # the picture keeps the port as long as it likes
  mut early   natty/natty_mem  "s/aud_fill ? n == 3'd7 :/aud_fill ? n == 3'd5 :/"                       # hands over inside a burst
  mut noidle  natty/natty_mem  's/&idle && !ask)/!ask)/'                                                  # takes the port from one whose burst may still come
  mut owner   natty/natty_mem  's/aud_fill && !mine && !pic;/aud_fill \&\& !mine;/'
  mut nowner  natty/natty_mem  's/aud_fill && mine && !pic)/aud_fill \&\& mine)/'
  mut bank    natty/natty_mem  "s/{pic_hi && chip8m, /{1'b0, /" +chip8m=1
  mut stale   eaga/eaga_fetch  "s/cn <= reset_n ? cn + {2'd0, c_fill} : 3'd0;/cn <= ^cn === 1'bx ? 3'd0 : cn + {2'd0, c_fill \&\& reset_n};/"      # half a line from before a picture's start counts
  mut next    eaga/eaga_fetch  "s/c_fill && cn == 3'd7/c_fill \&\& cn == 3'd6/"
  mut mark    eaga/eaga_fetch  "s/in_chip ? cn == 3'd0 : vvalid/in_chip ? cn == 3'd7 : vvalid/"
  mut words   eaga/eaga_fetch  's/cw <= {cw\[15:0\], c_d}/cw <= {c_d, cw[31:16]}/'
  # and in the controller, which S08 leaves as it is: would it show if the port were not behind all others?
  mut cpu     sdram/sdram_ctrl 's/else if(cache_req && cpu_slot1ok/else if(cache_req \&\& !aud_slot1req \&\& cpu_slot1ok/'
  mut refresh sdram/sdram_ctrl 's/if(refresh_pending && slot2_type == IDLE)/if(refresh_pending \&\& !aud_slot1req \&\& slot2_type == IDLE)/'
  mut osd     sdram/sdram_ctrl 's/audce && !zatn &&/audce \&\&/'
  exit $rc
fi
comp real
run real 1 & run real 2 +seed=2 +chip=80; wait
run real 3 +seed=3 +chip=0 +cpu=60 +gap=100 & run real 4 +seed=4 +chip8m=1; wait
run real 5 +seed=5 +cpu=0 +hostany
for l in 1 2 3 4 5; do echo "leg $l: $(grep -v finish $B/port_$l.log)"; grep -q "TB: PASS" $B/port_$l.log && ! grep -q "^ERROR\|Error" $B/port_$l.log || rc=1; done
exit $rc
