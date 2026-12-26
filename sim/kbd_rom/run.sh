#!/bin/bash
# The PS/2 key table must be a block RAM and hold what the RTL says: Vivado synthesis of the module alone,
# its netlist against the RTL in xsim.  On the VM: tools/cloud/hzsim.sh run . . -- bash sim/kbd_rom/run.sh
# Then one bit of the netlist's table is changed: that run must FAIL.
set -e
R=$(cd "$(dirname "$0")/../.." && pwd); V=${VIVADO_BIN:-/opt/Xilinx/Vivado/2023.2/bin}
[ -d /root/lib/tinfo5 ] && export LD_LIBRARY_PATH=/root/lib/tinfo5
B=$R/build/kbd_rom; mkdir -p "$B"; cd "$B"
cat > s.tcl <<T
read_verilog $R/rtl/minimig/ciaa_ps2keyboard_map.v
synth_design -top ciaa_ps2keyboard_map -part xc7a100tfgg676-2 -mode out_of_context
report_utilization -file util.rpt
write_verilog -force -mode funcsim net0.v
T
"$V/vivado" -mode batch -nojournal -log synth.log -source s.tcl > synth.out 2>&1 || { tail synth.out; exit 1; }
grep -E '^\| (Slice LUTs|  RAMB18|Slice Registers)' util.rpt
grep -q '^  RAMB18E1' net0.v || { echo "FAIL (no block RAM)"; exit 1; }
sed -e '/^`timescale/!b' net0.v | sed 's/ciaa_ps2keyboard_map/kmap_net/' > net.v
# the first digit of the table that is not 0 becomes 0
awk '!d && /\.INIT_0[0-9A-F]\(256/ {if (match($0, /h0*[1-9A-F]/)) {p = RSTART + RLENGTH - 1; $0 = substr($0, 1, p - 1) "0" substr($0, p + 1); d = 1}} {print}' net.v > bad.v
cmp -s net.v bad.v && { echo "FAIL (the planted fault did not apply)"; exit 1; }
rc=0
for t in net:PASS bad:FAIL; do
	n=${t%:*}; mkdir -p x_$n; cd x_$n
	{ "$V/xvlog" ../$n.v "$R/rtl/minimig/ciaa_ps2keyboard_map.v" "$R/sim/kbd_rom/kbd_rom_tb.v" /opt/Xilinx/Vivado/2023.2/data/verilog/src/glbl.v &&
	"$V/xelab" -L unisims_ver kbd_rom_tb glbl -s t && "$V/xsim" t -R; } > log 2>&1 || tail -5 log
	o=$(grep -E '^(PASS|FAIL) \(' log || echo "no result"); echo "$n: $o (want ${t#*:})"
	[[ $o == ${t#*:}* ]] || rc=1
	cd ..
done
exit $rc
