#!/usr/bin/env bash
# C03: proof with yosys and yices that sdram_ctrl + cpu_cache_new (WAYS = 0) carry out every write that was answered exactly once, with its address, data and byte
# enables in an open row, whatever resets of the CPU come and when, and that only a hard reset drops it; and that an SDRAM under initialisation gets no READ, WRITE or ACTIVE.
#   ./reset_proof.sh        the induction for WCOMB and CHIP8M 0 and 1, its base, the time a write can wait, cases that must be reached, and planted faults that it must find
cd "$(dirname "$0")"; mkdir -p build; R=../../rtl/sdram; bad=0
leg() {  # name, wanted result, planted fault, WCOMB, CHIP8M, defines, smtbmc's switches
	local T=rp_$1 Z=; python3 -I reset_proof.py $3 && [[ $7 == *-i* ]] || Z="setundef -init -zero;"
	sed "s/^module sdram_ctrl #(/module sdram_ctrl #( parameter C8=$5,/" build/c_$3.v > build/$T.v
	# the cases start with short initialisations: of the SDRAM, and of the cache's tables
	[[ $6 != *COV* ]] || sed -i "s/&sdr_sm_adr\[9:2\]/\&sdr_sm_adr[3:2]/; s/initstate <= {4{1'b0}}/initstate <= 4'd14/" build/$T.v
	yosys -ql build/$T.ylog -p "read_verilog -formal -sv $6 build/$T.v $R/cpu_enable_cadence.v; read_verilog -sv -lib -DSOC_SIM $R/dpram_256x32.v $R/dpram_be_1024x32.v
		chparam -set WAYS 0 -set WCOMB $4 -set BLIT 0 sdram_ctrl; hierarchy -top sdram_ctrl; proc; flatten; cutpoint */t:dpram*; opt -fast; memory_map; async2sync; dffunmap
		$Z setundef -undriven -anyseq; opt_clean; write_smt2 -wires build/$T.smt2" > /dev/null 2>&1 || { echo "$1: yosys, see build/$T.ylog"; bad=1; return; }
	nice -n 19 yosys-smtbmc -s yices $7 build/$T.smt2 > build/$T.log 2>&1; local g=FAILED; ! grep -q "Status: PASSED" build/$T.log || g=PASSED
	[ $g = $2 ] && echo "$1: $g, as it must be  $(grep -o 'Assert failed.*' build/$T.log)" || { echo "$1: $g, WRONG, see build/$T.log"; bad=1; }
}
for w in 0 1; do for c in 0 1; do leg proof_wc${w}_chip8m$c PASSED "" $w $c "" "-i -t 2"; done; leg base_wc$w PASSED "" $w 0 "" "-t 8"; done
leg wait_chipset PASSED "" 0 0 -DLIVE=100 "-i -t 110"                       # at most 100 clocks, the chipset in every second round
leg wait_osd PASSED "" 0 0 "-DLIVE=100 -DHOST -DNOCHIP" "-i -t 110"         # ... the OSD's CPU without a pause, the chipset silent
leg cases PASSED "" 0 0 -DCOV "-c -t 110"
for m in dropped hard twice hold slot2 addr; do leg fault_$m FAILED $m 0 0 "" "-i -t 2"; done
[ $bad = 0 ] && echo "RESET PROOF: PASS" || echo "RESET PROOF: FAIL"; exit $bad
