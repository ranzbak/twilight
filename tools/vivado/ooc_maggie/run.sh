#!/usr/bin/env bash
# The pixel pipeline out of context, with and without the bilinear filter, side by side (run.tcl).  On the VM:
#   tools/cloud/hzsim.sh run . . -- bash tools/vivado/ooc_maggie/run.sh
cd "$(dirname "$0")/../../.."; export PATH=/opt/Xilinx/Vivado/2023.2/bin:$PATH LD_LIBRARY_PATH=/root/lib/tinfo5 LC_ALL=C; O=build/ooc_maggie; mkdir -p $O
run() { local n=$1; shift; vivado -mode batch -nojournal -log $O/$n.log -source tools/vivado/ooc_maggie/run.tcl -tclargs $O/$n "$@" > $O/$n.txt 2>&1; }
run full & run nobil BILINEAR=0 & wait
for n in full nobil; do echo "== $n"; cat $O/$n/summary.txt; grep -E "^ERROR|CRITICAL|8-3848" $O/$n.log | head; done
