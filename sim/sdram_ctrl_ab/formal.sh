#!/usr/bin/env bash
# Proof with yosys that sdram_ctrl and an earlier version (REF, as in run.sh) are the same machine: every register and output
# equal for every input, by induction.  ./formal.sh [WAYS WCOMB BLIT], default 0 0 0 (the image).  FILE=<other new version>
set -e
cd "$(dirname "$0")"; mkdir -p build
R=../../rtl/sdram; Y=${1:-0}; W=${2:-0}; B=${3:-0}; T=f_$Y$W$B${TAG:+_$TAG}
# the DQ pins: an input here; what drives them (sdata_out, sdata_oe_n) are registers and compared as such
pins() { sed "s/^    inout  /    input  /; /assign sdata\[sdi\]/d"; }
git show "${REF:-48b2545b}:rtl/sdram/sdram_ctrl.v" | pins > build/${T}_old.v
pins < "${FILE:-$R/sdram_ctrl.v}" > build/${T}_new.v
for v in old new; do
	yosys -q -l build/${T}_$v.log -p "read_verilog -sv build/${T}_$v.v $R/cpu_enable_cadence.v $R/cpu_cache_new.v
		read_verilog -sv -lib -DSOC_SIM $R/dpram_256x32.v $R/dpram_be_1024x32.v
		chparam -set WAYS $Y -set WCOMB $W -set BLIT $B sdram_ctrl; hierarchy -top sdram_ctrl; proc; flatten; memory_map; opt_clean
		rename sdram_ctrl $v; write_rtlil build/${T}_$v.il" > /dev/null
done
yosys -l build/$T.log -p "read_rtlil build/${T}_old.il; read_rtlil build/${T}_new.il
	equiv_make old new eq; hierarchy -top eq; opt -share_all; async2sync; equiv_simple -undef; equiv_induct -undef -seq 4; equiv_status -assert" \
	| grep -E 'Found .* \$equiv cells|Of those|Equivalence|ERROR|Unproven' | tail -5
