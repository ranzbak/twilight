#!/usr/bin/env bash
# C02: the SDRAM controller and a write to another bank than the write before, WCOMB = 0 as on the board.
#   ./run.sh keep|vendor [+v]   the case by itself (bank_tb.sv), with an SDRAM that goes on and shows where the data went, or with the vendor's, which reports what the
#                               datasheet forbids.  The last line is BANK: PASS or FAIL
#   ./run.sh pair [+n=<trials>] [+seed=<n>] [+grid] [+v]   beside the version REF (a revision or a file, default: before the repair), all masters at random (pair_tb.sv)
#                               WC=1: with write combining (the rules only, give REF=../../rtl/sdram/sdram_ctrl.v)
#   ./run.sh reset              the CPU's reset and the hard one behind a write that it has been told is done (C03)
#   ./run.sh clear              CINV beside reads, writes and the chipset's writes, with the cache's ways (WAYS = 1, C05); WC=1 with write combining
#   CTRL=<file>, CACHE=<file>   another sdram_ctrl.v or cpu_cache_new.v, for the faults of mutants.sh and reset_mutants.sh
set -e
cd "$(dirname "$0")"; mkdir -p build; R=../../rtl; M=${1:-keep}; C=${CTRL:-$R/sdram/sdram_ctrl.v}; T=${TAG:-$M}
REST="$R/sdram/cpu_enable_cadence.v ${CACHE:-$R/sdram/cpu_cache_new.v} $(echo $R/sdram/dpram_inf_{256x32,be_1024x32,generic}.v)"
case $M in
vendor) sed 's/^\( *always RAS_clk = \)#0.5 /\1#100 /' ../../lib/models/AS4C16M16SA.v > build/vendor.v; S="bank_tb.sv build/vendor.v" D=-DVENDOR;;      # (sim/natty/port.sh)
keep|reset) S="bank_tb.sv sdram_keep.v" D=;;
clear) S="bank_tb.sv sdram_keep.v" D="-DWY=1 -DWC=${WC:-0}";;
pair) REF=${REF:-1229d700}; { [ -f "$REF" ] && cat "$REF" || git show "$REF:rtl/sdram/sdram_ctrl.v"; } | sed 's/^module sdram_ctrl /module sdram_ctrl_old /' > build/old_$T.v
	S="pair_tb.sv sdram_keep.v build/old_$T.v" D=-DWC=${WC:-0};;
esac
iverilog -g2012 -gspecify -DSOC_SIM -Dsg7 $D -o build/$T -s ${S%%.sv*} $S $C $REST
nice -n 19 vvp -n build/$T "+$M" "${@:2}" | grep --line-buffered -v "^VCD"
