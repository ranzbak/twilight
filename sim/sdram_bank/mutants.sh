#!/usr/bin/env bash
# C02: a planted fault in every condition of the checks that sdram_ctrl.v keeps in registers, each beside itself (REF), so that only the rules and the data can show it.
#   ./mutants.sh [trials] [jobs]     default 2000 2; the first line, the file as it is, must be PASS or NOT COVERED, every other "found"
cd "$(dirname "$0")"; mkdir -p build; N=${1:-2000}; J=${2:-2}; R=../../rtl/sdram/sdram_ctrl.v
one() {
	TAG=mu_$1 WC=$3 REF=build/mu_$1.v CTRL=build/mu_$1.v ./run.sh pair +n=$N +seed=7 > build/mu_$1.log 2>&1
	if [ $2 = asis ]; then grep -q "PAIR: PASS\|PAIR: NOT COVERED" build/mu_$1.log && echo "$1: right, no rule broken" || echo "$1: WRONG, see build/mu_$1.log"
	else grep -q "PAIR: FAIL" build/mu_$1.log && echo "$1: found, $(grep -m1 "WRONG\|STUCK" build/mu_$1.log)" || echo "$1: NOT FOUND"; fi
}
mut() {  # name, sed expression [WCOMB]
	sed -E "$2" $R > build/mu_$1.v; [ "$2" = "" ] || ! cmp -s $R build/mu_$1.v || { echo "$1: the sed changes nothing"; return; }
	while [ $(jobs -r | wc -l) -ge $J ]; do sleep 0.3; done; one $1 $([ "$2" = "" ] && echo asis || echo mut) ${3:-0} &
}
mut asis ''
mut asis_wc '' 1
# the repair: each of its three checks about the write before, and the two halves of wb_bank
mut w2_before   '/wb_slot2ok <=/,/\? 1/s/wb_bank/writebufferAddr[24:23]/g'
mut w1_before   '/wb_slot1ok <=/s/wb_bank/writebufferAddr[24:23]/'
mut wr_before   '/wb_reservertg <=/s/wb_bank/writebufferAddr[24:23]/'
mut w_port      's/(wire \[1:0\] wb_bank = ).*/\1cpuAddr_r[24:23];/'
# every condition of the write's checks
mut w1_slot2    '/wb_slot1ok <=/s/slot2_bank != wb_bank/1/'
mut w2_zero     '/wb_slot2ok <=/s/\|wb_bank/1/'
mut w2_slot1    '/wb_slot2ok <=/,/\? 1/s/slot1_bank != wb_bank/1/'
mut w2_refresh  '/wb_slot2ok <=/s/!refresh_pending/1/'
mut w1_reader   '/wb_reservertg <=/s/rtgce/0/'
# the CPU's read
mut r1_slot2    '/cpu_slot1ok <=/s/slot2_bank != cpuAddr_r\[24:23\]/1/'
mut r2_zero     '/cpu_slot2ok <=/s/\|cpuAddr_r\[24:23\]/1/'
mut r2_slot1    '/cpu_slot2ok <=/,/\? 1/s/slot1_bank != cpuAddr_r\[24:23\]/1/'
mut r2_refresh  '/cpu_slot2ok <=/s/!refresh_pending/1/'
mut r1_reader   '/cpu_reservertg <=/s/rtgce/0/'
# slot 2's reader, the sound, the OSD's CPU, the refresh
mut rtg_slot1   's/(wire rtg_slot2bank_ok = ).*/\11;/'
mut rtg_refresh 's/rtg_slot2ok <= !refresh_pending;/rtg_slot2ok <= 1;/'
mut refresh     's/if\(refresh_pending \&\& slot2_type == IDLE\)/if(refresh_pending)/'
mut aud_slot2   '/aud_slot1req <=/s/slot2_bank!=\{1.b0, audAddr\[23\]\}/1/'
# a command a clock too early or too late for the SDRAM
mut read_early  's/ph4( : begin)/phX\1/; s/ph3( : begin)/ph4\1/; s/phX( : begin)/ph3\1/'
# the combined line (WCOMB = 1, in no image now; dr_adr is never in bank 0, so a fault in that condition cannot show)
mut d1_slot2    '/dr_slot1ok <=/s/slot2_bank != dr_adr\[24:23\]/1/' 1
mut d2_slot1    '/dr_slot2ok <=/,/\? 1/s/slot1_bank != dr_adr\[24:23\]/1/' 1
mut d2_refresh  '/dr_slot2ok <=/s/!refresh_pending/1/' 1
mut d1_reader   '/dr_reservertg <=/s/rtgce/0/' 1
wait
