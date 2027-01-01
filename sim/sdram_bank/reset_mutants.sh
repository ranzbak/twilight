#!/usr/bin/env bash
# C03: planted faults in what cpu_cache_new.v does with a write that waits at a reset.  ./reset_mutants.sh [jobs]: the first line must be PASS, every other "found"
#      ./reset_mutants.sh <jobs> clear: the same for a clear of the tables beside accesses (C05); WC=1 with write combining
cd "$(dirname "$0")"; mkdir -p build; J=${1:-2} M=${2:-reset}; R=../../rtl/sdram/cpu_cache_new.v
mut() {  # name, sed expression [the file]
	local f=${3:-$R}; sed -E "$2" $f > build/rm_$1.v; [ "$2" = "" ] || ! cmp -s $f build/rm_$1.v || { echo "$1: the sed changes nothing"; return; }
	while [ $(jobs -r | wc -l) -ge $J ]; do sleep 0.3; done
	{ env TAG=rm_$1 $([ -z "$3" ] && echo CACHE || echo CTRL)=build/rm_$1.v ./run.sh $M > build/rm_$1.log 2>&1; v=$(grep -a "^BANK:\|^STUCK" build/rm_$1.log)
	case "$1 $v" in "asis BANK: PASS"*) echo "asis: $v";; asis*) echo "asis: WRONG, see build/rm_$1.log";; *FAIL*|*STUCK*) echo "$1: found, $(grep -am1 "WRONG\|STUCK" build/rm_$1.log)";; *) echo "$1: NOT FOUND ($v)";; esac; } &
}
K="if \(wc_rst \|\| sdr_write_ack\) sdr_write_req"
mut asis ''
if [ $M = clear ]; then
mut nowait   "s/WAYS != 0 \&\& \(cc_clr \|\| !cache_init_done\)/0/"                         # an access does not wait for the clear
mut pulse    "s/\(cc_clr \|\| !cache_init_done\)/cc_clr/"                               # ... only for its start
mut start    "s/\(cc_clr \|\| !cache_init_done\)/!cache_init_done/"                     # ... not for its start
mut late     "s/if \(WAYS != 0\) cache_init_done <= #1 1'b0;//"                         # the sign that it runs comes a clock late
mut lost     "s/\|\| \(cc_clr \&\& sdr_sm_state != SDR_SM_IDLE\)//"                     # lost when a snoop is there first
mut frozen   "s/if \(WAYS != 0\) cc_clr <= /if (0) cc_clr <= /"                          # held by the request that waits for it
wait; exit
fi
mut dropped  "s/$K/sdr_write_req/"                                                        # as it was: the reset drops it
mut hard     "s/$K/if (sdr_write_ack) sdr_write_req/; s/(output reg +sdr_write_req),/\1 = 1'b0,/"                                     # a hard reset leaves it
mut twice    "s/$K/if (wc_rst) sdr_write_req/"                                            # taken in the reset, and it stays
mut address  "s/($K.*)/\1 if (!wc_rst) sdr_adr <= cpu_wadr[AW-1:1];/"                     # from the CPU's port, in the reset
mut data     "s/($K.*)/\1 if (!wc_rst) sdr_dat_w <= {cpu_wdat[15:0], cpu_wdat[31:16]};/"
mut bytes    "s/($K.*)/\1 if (!wc_rst) sdr_dqm_w <= ~{cpu_bs[1:0], cpu_bs[3:2]};/"
mut over     "s/write_ena <= #1 !sdr_write_req.*/write_ena <= #1 1'b1;/"                  # the next write does not wait for it
mut answer   "s/^( *)cpu_cache_ack     <= #1 1'b0;/\1cpu_cache_ack <= #1 sdr_write_req \&\& !wc_rst;/"      # the write that waits is answered again
mut hold     "/a write that had its slot never comes/d" ../../rtl/sdram/sdram_ctrl.v
mut slot2    "/slot 1's goes in ph1/d" ../../rtl/sdram/sdram_ctrl.v
wait
