#!/bin/sh
# go.sh <outdir> <clk114 1|0> -- run.tcl under nice 19 with tools/vivado/viv.
# ONE Vivado on the machine: check `pgrep -af vivado` first.
H=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$1"; cd "$1" || exit 1
exec nice -n 19 "$H/../viv" -mode batch -nojournal -source "$H/run.tcl" -tclargs "$1" "$2" > vivado.log 2>&1
