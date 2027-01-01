#!/usr/bin/env bash
# image_080.sh - the image with the AP68080.  The bitstream is deleted at the end, but
# with KEEP_BIT=1: for the board only from a core that boots in sim/kick, and with timing met.  Made for a Linux VM fed by tools/cloud/hzsim.sh,
# which copies the worktree and brings <worktree>/build back; it runs on any PC with Vivado 2023.2 (VIVADO=<path>).
#
#   tools/vivado/image_080.sh prep              only make project_1 from rebuild.tcl (rebuild.sh, about a minute) and stop
#   tools/vivado/image_080.sh                   the image; makes project_1 first when there is none
#   tools/cloud/hzsim.sh run <worktree> . -- bash tools/vivado/image_080.sh
#                                               on the VM: about 25 minutes; reports and build.log in build/t025
#
# XENV in the environment of the call adds switches of build_ap040.tcl (XENV="OPT_DIRECTIVE=ExploreArea");
# IMG names the report directory.
set -euo pipefail
T=$(cd "$(dirname "$0")/../.." && pwd)
P=$T/project_1/project_1.xpr
# Vivado's libtinfo.so.5, which build_ap040.tcl's runs need as well (doc/building.md)
[ -e "$HOME/lib/tinfo5/libtinfo.so.5" ] || { mkdir -p "$HOME/lib/tinfo5"; ln -s /lib/x86_64-linux-gnu/libtinfo.so.6 "$HOME/lib/tinfo5/libtinfo.so.5"; }
if [ ! -f "$P" ]; then
	"$T/rebuild.sh"
elif grep -q AP68040 "$P"; then
	echo "image_080.sh: $T/project_1 is an old one that names the 68040's files: move it away" >&2; exit 1
fi
[ "${1:-}" != prep ] || exit 0
O=$T/build/${IMG:-t025}
mkdir -p "$O"
rc=0
env LD_LIBRARY_PATH="$HOME/lib/tinfo5" LC_ALL=C LANG=C BOARD=qmtech DDR3_L2=0 AREA_BLOCKS=1 ${XENV:-} \
	"${VIVADO:-/opt/Xilinx/Vivado/2023.2/bin/vivado}" -mode batch -nolog -nojournal -source "$T/tools/vivado/build_ap040.tcl" \
	-tclargs "$O" 0 "$T" 1 10 1024 > "$O/build.log" 2>&1 || rc=$?
R=$T/project_1/project_1.runs
for r in synth_1 impl_1; do [ -f "$R/$r/runme.log" ] && cp "$R/$r/runme.log" "$O/$r.log"; done
D=$(ls -t "$R"/impl_1/*_postroute_physopt.dcp "$R"/impl_1/*_routed.dcp 2>/dev/null | head -1) || true
[ -n "$D" ] && cp "$D" "$O/final.dcp"
# the core of this image as a netlist, for the comparison with the RTL before the board (AP68080 syn/netlist_regress.sh NET=)
[ -n "$D" ] && { LD_LIBRARY_PATH="$HOME/lib/tinfo5" LC_ALL=C "${VIVADO:-/opt/Xilinx/Vivado/2023.2/bin/vivado}" -mode batch -nojournal -log "$O/core_netlist.log" \
	-source "$T/tools/vivado/core_netlist.tcl" -tclargs "$O/final.dcp" "$O/core_net.v" > /dev/null 2>&1 || true
	grep -q "^CORE NETLIST DONE" "$O/core_netlist.log" || { echo "image_080.sh: no netlist of the core (core_netlist.log)"; rc=1; }; }
[ "${KEEP_BIT:-0}" = 1 ] || rm -f "$O"/*.bit "$O"/*.ltx "$R"/impl_1/*.bit
grep -q "^=== ALL DONE ===" "$O/build.log" || { rc=1; grep -E "^ERROR|^error|build_ap040.tcl:.*(left undriven|WARNING)" "$O/build.log" "$O"/synth_1.log | head -20 || true; }
grep -q "^T AT THE PADS OK" "$O/ddr3_te.rpt" 2>/dev/null || { echo "image_080.sh: the DDR3 pads' output enable: $(grep "^T AT" "$O/ddr3_te.rpt" 2>/dev/null || echo "no ddr3_te.rpt")"; rc=1; }
n=$(grep -cE "g_units.units/(ammx|g_am.ammx|bf|md) .*AREA_OPTIMIZED" "$O/synth_1.log" || true)   # the CPU units of area_blocks.xdc
[ "$n" = 3 ] || { echo "image_080.sh: $n of 3 CPU units synthesised for area: names in area_blocks.xdc?"; rc=1; }
[ -f "$O/timing_summary.rpt" ] && grep -A 8 "WNS(ns)" "$O/timing_summary.rpt" | sed -n 1,3p || true
[ -f "$O/utilization.rpt" ] && grep -E "^\| (Slice LUTs|Slice |Block RAM Tile|DSPs)" "$O/utilization.rpt" || true
echo "image_080.sh: exit $rc, $(ls "$O" | wc -l) files in $O"
exit $rc
