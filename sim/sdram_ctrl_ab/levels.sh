#!/usr/bin/env bash
# Logic levels from the chipset inputs to every register of sdram_ctrl, and LUTs, with yosys (a first look; Vivado decides).
#   ./levels.sh <git revision|file> [l2 wcomb]     e.g. ./levels.sh core-complete 0 0 ; ./levels.sh ../../rtl/sdram/sdram_ctrl.v
# "0 0" is the image: no L2, no write combining, and RTG, blitter and chipAddr[23] tied off as in minimig_virtual_top.v.
# Three ways to map, for yosys does not know that the chipset's inputs come last:
#   (default)                        the chipset's inputs 12 ns late, with abc9: what a mapper that knows can do
#   LATE=0                           yosys' own: all inputs equally early
#   LATE=0 SCRIPT='strash;if,{D}'    the gates as the RTL has them, not reordered: the nearest to what Vivado made of m6a
set -e
cd "$(dirname "$0")"; mkdir -p build
R=../../rtl/sdram; Y=${2:-1}; W=${3:-1}
if [ -f "$1" ]; then N=file; cp "$1" build/lv_$N.v; else N=${1//\//_}; git show "$1:rtl/sdram/sdram_ctrl.v" > build/lv_$N.v; fi
T=${N}_y${Y}_w$W
# LATE=ps (default 12000): a box of that delay before every chipset input, as Agnus is; without it (LATE=0) ABC takes all inputs
# as equally early and spreads the levels.
L=${LATE:-12000}; T=${T}_l$L; abc=""
if [ $L != 0 ]; then
	abc=-abc9
	sed -Ei 's/^(    input  wire +(\[23:1\])? *)(chipAddr|chipL|chipU|chipL2|chipU2|chipRW|chip_dma),/\1\3_i,/
		s/^localparam REFRESHSCHEDULE.*/&\nwire [23:1] chipAddr; wire chipL, chipU, chipL2, chipU2, chipRW, chip_dma;\nlv_late lv [28:0] ({chipAddr_i, chipL_i, chipU_i, chipL2_i, chipU2_i, chipRW_i, chip_dma_i}, {chipAddr, chipL, chipU, chipL2, chipU2, chipRW, chip_dma});/' build/lv_$N.v
	echo "(* abc9_box, blackbox *) module lv_late(input d, output q); specify (d => q) = $L; endspecify endmodule" >> build/lv_$N.v
fi
tie=""; [ "$Y$W" != 00 ] || tie="cd sdram_ctrl
$(for p in rtgce:1 rtgAddr:26 bl_rd_req:1 bl_wr_req:1 bl_fence:1; do echo "delete -input ${p%:*}"; echo "connect -set ${p%:*} ${p#*:}'b$(printf "%0${p#*:}d" 0)"; done)
cd .."
cat > build/lv_$T.ys <<YS
read_verilog -sv -specify -DSOC_SIM build/lv_$N.v $R/cpu_enable_cadence.v $R/cpu_cache_new.v $R/dpram_inf_256x32.v $R/dpram_inf_be_1024x32.v $R/dpram_inf_generic.v
chparam -set WAYS $Y -set WCOMB $W sdram_ctrl
hierarchy -top sdram_ctrl
proc
$tie
${SCRIPT:+scratchpad -set abc.script "+$SCRIPT"}
synth_xilinx -family xc7 -flatten -noclkbuf -top sdram_ctrl $abc
stat
write_json build/lv_$T.json
YS
yosys -q -l build/lv_$T.log build/lv_$T.ys > /dev/null
python3 levels.py build/lv_$T.json
