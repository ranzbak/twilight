#!/usr/bin/env bash
# sdram_ctrl side by side with an earlier version (REF, a revision or a file; default: C03's repair), every output at every clock.  Half a minute a leg.
#   ./run.sh [clocks]          the image's parameters, the defaults and the blitter, with and without protocol
#   ./run.sh mutants [clocks]  planted errors in the new one; every one must be found
set -e
cd "$(dirname "$0")"; mkdir -p build
R=../../rtl/sdram; REF=${REF:-4ebaeae7}
{ [ -f "$REF" ] && cat "$REF" || git show "$REF:rtl/sdram/sdram_ctrl.v"; } | sed 's/^module sdram_ctrl /module sdram_ctrl_old /' > build/old.v
grep -q '^module sdram_ctrl_old' build/old.v
comp() {   # name, new controller, WCOMB BLIT WAYS
	iverilog -g2012 -DSOC_SIM -DWCOMB=$3 -DBLIT=$4 -DWAYS=$5 -o build/$1 -s sdram_ctrl_ab_tb sdram_ctrl_ab_tb.v build/old.v $2 \
		$R/cpu_enable_cadence.v $R/cpu_cache_new.v $R/dpram_inf_256x32.v $R/dpram_inf_be_1024x32.v $R/dpram_inf_generic.v
}
rc=0
if [ "$1" != mutants ]; then
	N=${1:-200000}
	for c in "image 0 0 0" "default 1 0 1" "blit 1 1 1"; do set -- $c
		comp $1 $R/sdram_ctrl.v $2 $3 $4
		for m in "" +chaos; do
			vvp -n build/$1 +n=$N +seed=${SEED:-1} $m > build/$1$m.log; echo "== $1 $m"; tail -3 build/$1$m.log
			grep -q '^AB: PASS' build/$1$m.log || rc=1
		done
	done
	exit $rc
fi
N=${2:-200000}
mut() {    # name, sed expression, leg (the parameters)
	sed -E "$2" $R/sdram_ctrl.v > build/m_$1.v
	cmp -s $R/sdram_ctrl.v build/m_$1.v && { echo "$1: the sed changes nothing"; rc=1; return; }
	comp m_$1 build/m_$1.v $3 $4 $5
	for m in +chaos ""; do    # a found error ends its run early
		vvp -n build/m_$1 +n=$N $m > build/m_$1$m.log
		grep -q '^AB: FAIL' build/m_$1$m.log && { echo "$1 $m: found, $(grep -m1 '^DIFF' build/m_$1$m.log)"; return; }
	done
	echo "$1: NOT FOUND"; rc=1
}
mut refresh   's/if\(!chip_rq\) refresh_pending/refresh_pending/' 0 0 0
mut hold      's/if\(!chip_rq\) begin/begin/' 0 0 0
mut noresync  's/at_ph1 <= #1 \(clk7_enD \& ~clk7_en\) \|\| /at_ph1 <= #1 /' 0 0 0
mut noinit    's/at_ph1 \&\& init_done/at_ph1/' 0 0 0
mut rw        's/= !chip_dma \|\| !chipRW;/= !chip_dma;/' 0 0 0
mut addr      's/chipAddr\[22:10\]/{chipAddr[22:11], 1'"'b0"'}/' 0 0 0
mut dqm2      's/slot1_dqm2( +)<= #1 \{chipU2,chipL2\};//' 0 0 0
mut write     's/slot1_write( +)<= #1 !chipRW;//' 0 0 0
mut bank      '/if\(chip_slot\)/,/^end/s/slot1_bank .*//' 0 0 0
mut early     's/^wire chip_rq .*/reg chip_rq; always @(posedge sysclk) chip_rq <= !chip_dma || !chipRW;/' 0 0 0
mut line      's/slot1_line( +)<= #1 !chip_rq/slot1_line <= #1 1/' 1 0 1
mut dr        's/if\(!chip_rq\) slot1_dr/slot1_dr/' 1 0 1
mut blt       's/slot1_blt( +)<= #1 !chip_rq/slot1_blt <= #1 1/' 1 1 1
mut black     's/bl_rd_ack( +)<= #1 !chip_rq/bl_rd_ack <= #1 1/' 1 1 1
exit $rc
