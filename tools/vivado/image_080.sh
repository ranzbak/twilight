#!/usr/bin/env bash
# image_080.sh - the image with the AP68080 (build_ap040.tcl AP080=1).  The bitstream is deleted at the end, but
# with KEEP_BIT=1: for the board only from a core that boots in sim/kick, and with timing met.  Made for a Linux VM fed by tools/cloud/hzsim.sh,
# which copies the worktree without lib/AP68040* and brings <worktree>/build back.
#
#   tools/vivado/image_080.sh prep [<tree>]     here: copy <tree>'s (default ~/build_tree_scaler) project_1 without
#                                               its runs, ip/, lib/AP68040 and lib/AP68040-faster (the project names its
#                                               files, off for this build) into this worktree, in ignored places
#   tools/cloud/hzsim.sh run <worktree> . -- bash tools/vivado/image_080.sh
#                                               on the VM: about 25 minutes; reports and build.log in build/t025
#
# XENV in the environment of the call adds switches of build_ap040.tcl (XENV="OPT_DIRECTIVE=ExploreArea");
# IMG names the report directory.
set -euo pipefail
T=$(cd "$(dirname "$0")/../.." && pwd)
if [ "${1:-}" = prep ]; then
	F=${2:-$HOME/build_tree_scaler}
	mkdir -p "$T/project_1" "$T/ip" "$T/build"
	rsync -a --delete --exclude=/project_1.runs/synth_1/ --exclude=/project_1.runs/impl_1/ --exclude=/vm_lib/ "$F/project_1/" "$T/project_1/"
	rsync -a "$F/ip/" "$T/ip/"
	mkdir -p "$T/project_1/vm_lib"
	rsync -a --delete --exclude=.git --exclude=/obj "$F/lib/AP68040" "$F/lib/AP68040-faster" "$T/project_1/vm_lib/"
	exit 0
fi
[ -f "$T/project_1/vm_lib/AP68040/rtl/ap040_bus16_adapter.v" ] || { echo "image_080.sh: run 'image_080.sh prep' first" >&2; exit 1; }
O=$T/build/${IMG:-t025}
mkdir -p "$O"
for l in AP68040 AP68040-faster; do mkdir -p "$T/lib/$l"; cp -a "$T/project_1/vm_lib/$l/." "$T/lib/$l/"; done
rc=0
# the environment and arguments of the shipping image (qs1), but for the core and its clock
env LD_LIBRARY_PATH=/root/lib/tinfo5 LC_ALL=C LANG=C BOARD=qmtech DDR3_L2=0 AREA_BLOCKS=1 AP080=1 ${XENV:-} \
	"${VIVADO:-/opt/Xilinx/Vivado/2023.2/bin/vivado}" -mode batch -nolog -nojournal -source "$T/tools/vivado/build_ap040.tcl" \
	-tclargs "$O" 0 "$T" 1 10 1024 > "$O/build.log" 2>&1 || rc=$?
R=$T/project_1/project_1.runs
for r in synth_1 impl_1; do [ -f "$R/$r/runme.log" ] && cp "$R/$r/runme.log" "$O/$r.log"; done
D=$(ls -t "$R"/impl_1/*_postroute_physopt.dcp "$R"/impl_1/*_routed.dcp 2>/dev/null | head -1) || true
[ -n "$D" ] && cp "$D" "$O/final.dcp"
# the core of this image as a netlist, for the comparison with the RTL before the board (AP68080 syn/netlist_regress.sh NET=)
[ -n "$D" ] && { LD_LIBRARY_PATH=/root/lib/tinfo5 LC_ALL=C "${VIVADO:-/opt/Xilinx/Vivado/2023.2/bin/vivado}" -mode batch -nojournal -log "$O/core_netlist.log" \
	-source "$T/tools/vivado/core_netlist.tcl" -tclargs "$O/final.dcp" "$O/core_net.v" > /dev/null 2>&1 || true
	grep -q "^CORE NETLIST DONE" "$O/core_netlist.log" || { echo "image_080.sh: no netlist of the core (core_netlist.log)"; rc=1; }; }
[ "${KEEP_BIT:-0}" = 1 ] || rm -f "$O"/*.bit "$O"/*.ltx "$R"/impl_1/*.bit
grep -q "^=== ALL DONE ===" "$O/build.log" || { rc=1; grep -E "^ERROR|^error|build_ap040.tcl:.*(left undriven|WARNING)" "$O/build.log" "$O"/synth_1.log | head -20 || true; }
n=$(grep -cE "g_units.units/[a-z]+ .*AREA_OPTIMIZED" "$O/synth_1.log" || true)   # the CPU units of area_blocks.xdc
[ "$n" = 3 ] || { echo "image_080.sh: $n of 3 CPU units synthesised for area: names in area_blocks.xdc?"; rc=1; }
[ -f "$O/timing_summary.rpt" ] && grep -A 8 "WNS(ns)" "$O/timing_summary.rpt" | sed -n 1,3p || true
[ -f "$O/utilization.rpt" ] && grep -E "^\| (Slice LUTs|Slice |Block RAM Tile|DSPs)" "$O/utilization.rpt" || true
echo "image_080.sh: exit $rc, $(ls "$O" | wc -l) files in $O"
exit $rc
