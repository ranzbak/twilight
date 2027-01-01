#!/usr/bin/env bash
# Proof with yosys that sdram_ctrl and an earlier version (REF, as in run.sh) are the same machine: every register and output
# equal for every input, by induction.  ./formal.sh [WAYS WCOMB BLIT], default 0 0 0 (the image).  FILE=<other new version>, CREF=<the earlier cpu_cache_new.v>
#   ./formal.sh all       the six parameter sets that can be built, three at a time
#   ./formal.sh mutants   planted errors in the write data; every proof must fail
set -eo pipefail
cd "$(dirname "$0")"; mkdir -p build
R=../../rtl/sdram; Y=${1:-0}; W=${2:-0}; B=${3:-0}; T=f_$Y$W$B${TAG:+_$TAG}
if [ "$1" = all ]; then
	printf '%s\n' "0 0 0" "1 0 0" "0 1 0" "1 1 0" "0 1 1" "1 1 1" | xargs -P 3 -I{} bash -c './formal.sh {} > build/all_"$(echo {} | tr -d " ")".txt && echo "{}: proven" || { echo "{}: FAILED"; exit 1; }'
	exit
fi
if [ "$1" = mutants ]; then
	mut() {    # name, sed expression
		sed -E "$2" $R/sdram_ctrl.v > build/fm_$1.v
		! cmp -s $R/sdram_ctrl.v build/fm_$1.v || { echo "$1: the sed changes nothing"; return 1; }
		! FILE=build/fm_$1.v TAG=$1 ./formal.sh > build/fm_$1.txt 2>&1 || { echo "$1: NOT FOUND"; return 1; }
		grep -q 'Unproven\|unproven' build/fm_$1.txt || { echo "$1: no verdict, see build/fm_$1.txt"; return 1; }
		echo "$1: found"
	}
	mut oe     's/(sdata_oe_n +<= #1 16.h)0000;/\10001;/'
	mut dq     's/1.bz : sdata_out\[sdi\]/1'"'"'bz : sdata_out[sdi^1]/'
	mut word2  's/sdata_out <= #1 chipWR2;/sdata_out <= #1 chipWR;/'
	mut wbuf   '/if\(!chip_rq\) begin/,/end/{/writebufferWR/d}'
	exit
fi
# the DQ pins: an input here, their data and enables two outputs more
pins() { sed -E "s/^    inout .*sdata,/    input [15:0] sdata, output [15:0] dq_o, output [15:0] dq_t,/; s/assign sdata\\[sdi\\] = (.*) \? 1'bz : (.*);/assign dq_t[sdi] = \\1; assign dq_o[sdi] = \\2;/"; }
# bank 1 for the chipset and the sound port (8 MB of chip RAM) is new: here their bit 23 is 0, as with that option off
bank0() { sed -E 's/^(    input .*)chipAddr,/\1chipAddr_i,/; s/^(    input .*)\[2[23]:0\] audAddr,/\1[22:0] audAddr_i,/; s/^\/\/\/\/ parameters \/\/\/\//wire [23:1] chipAddr = {1'"'"'b0, chipAddr_i[22:1]};\nwire [23:0] audAddr = {1'"'"'b0, audAddr_i};\n&/'; }
{ [ -f "$REF" ] && cat "$REF" || git show "${REF:-4ebaeae7}:rtl/sdram/sdram_ctrl.v"; } | pins | bank0 > build/${T}_old.v
pins < "${FILE:-$R/sdram_ctrl.v}" | bank0 > build/${T}_new.v
grep -q 'chipAddr_i\[22:1\]' build/${T}_new.v
for v in old new; do
	C=$R/cpu_cache_new.v; [ $v = new ] || C=${CREF:-$C}
	yosys -q -l build/${T}_$v.log -p "read_verilog -sv build/${T}_$v.v $R/cpu_enable_cadence.v $C
		read_verilog -sv -lib -DSOC_SIM $R/dpram_256x32.v $R/dpram_be_1024x32.v
		chparam -set WAYS $Y -set WCOMB $W -set BLIT $B sdram_ctrl; hierarchy -top sdram_ctrl; proc; flatten; memory_map; opt_clean
		rename sdram_ctrl $v; write_rtlil build/${T}_$v.il" > /dev/null
done
yosys -l build/$T.log -p "read_rtlil build/${T}_old.il; read_rtlil build/${T}_new.il
	equiv_make old new eq; hierarchy -top eq; opt -share_all; async2sync; equiv_simple -undef; equiv_induct -undef -seq 4; equiv_status -assert" \
	| grep -E 'Found .* \$equiv cells|Of those|Equivalence|ERROR|Unproven' | tail -5
