#!/usr/bin/env bash
#-----------------------------------------------------------------------------
# sim/ap040_bridge -- the AP68040 faster core behind rtl/soc/ap68040_minimig.sv
# on a model of TG68K.vhd's master port (Verilator).  Tests the bridge's
# instruction-cacheable window (ICHIP) and the instruction-cache
# invalidations it pushes into the core.  findings/aga-perf/fix.md.
#
#   ./run.sh                 ICHIP=1 (the design): t_ichip must PASS
#   ICHIP=0 ./run.sh         the old bridge (only fast RAM cached): tests 1,
#                            6, 7 and 10 fail (code from chip RAM, the ROM and
#                            slow RAM is fetched every time; nothing pushed)
#   MUTANT=noxinv ./run.sh   ICHIP=1 with the bridge's pushes tied off: must
#                            FAIL.  With the core's 12-word queue the routine of
#                            test 2 is cached before it is first written: the
#                            processor runs off through empty memory to the
#                            time limit (done=0, mask 0)
#   SNGAP=16 ./run.sh        a chipset write every 16 clocks as well, to a page
#                            the program runs from: must PASS (test 10, which
#                            counts the pushes, reports a failure that does not
#                            count).  With the core's old two-entry queue the
#                            processor stood still at 32; at 8 it still does,
#                            faster than the chip bus can write
#
# Needs Verilator 5 and vasmm68k_mot (VASM=..., default /opt/vbcc/bin).
# Takes about two minutes, most of it Verilating the core.
#-----------------------------------------------------------------------------
set -e
D="$(cd "$(dirname "$0")" && pwd)"
R="$(cd "$D/../.." && pwd)"
C="$R/lib/AP68040-faster/rtl"
VASM=${VASM:-/opt/vbcc/bin/vasmm68k_mot}
ICHIP=${ICHIP:-1}
MUTANT=${MUTANT:-}
# PROG=t_ddr3 Z3BLK=16 DDRLAT=20: code and data in a DDR3 board's window
# (Z3BLK: the bridge's z3ram_blk as a number, 16 = $4xxxxxxx cacheable)
PROG=${PROG:-t_ichip}
Z3BLK=${Z3BLK:-0}
DDRLAT=${DDRLAT:-2}
# BURSTM=0: the port answers no line burst (TBI); BGAP: clocks between beats;
# BMUT=1: beats unwrapped, t_ddr3's test 5 must fail (sim/ap040_bridge/tb_bridge.sv)
BURSTM=${BURSTM:-1}
BGAP=${BGAP:-2}
BMUT=${BMUT:-0}
B="$D/build_ichip${ICHIP}${MUTANT:+_$MUTANT}"
[ "$PROG$Z3BLK$DDRLAT" = "t_ichip02" ] || B="${B}_${PROG}_${Z3BLK}_${DDRLAT}"
[ "$BURSTM$BGAP$BMUT" = "120" ] || B="${B}_b${BURSTM}${BGAP}${BMUT}"
mkdir -p "$B"
$VASM -quiet -Fbin -m68040 -no-opt -L "$B/$PROG.lst" -o "$B/$PROG.bin" "$D/asm/$PROG.s"
python3 "$R/lib/AP68040-faster/tb/bin2hex.py" "$B/$PROG.bin" "$B/$PROG.hex"
BRIDGE="$R/rtl/soc/ap68040_minimig.sv"
if [ "$MUTANT" = "noxinv" ]; then
	sed 's/^assign xinv     = self_v || dq_v;/assign xinv     = 1'"'"'b0;/' "$BRIDGE" > "$B/ap68040_minimig.sv"
	grep -q "^assign xinv     = 1'b0;" "$B/ap68040_minimig.sv" || { echo "mutant edit failed"; exit 2; }
	BRIDGE="$B/ap68040_minimig.sv"
elif [ -n "$MUTANT" ]; then
	echo "unknown MUTANT=$MUTANT"; exit 2
fi
(cd "$R/lib/AP68040-faster/tb" && python3 ../tools/ucode.py)
verilator --binary --timing -j 8 --build-jobs 8 -O3 \
	-Wno-fatal -Werror-PINMISSING -Werror-IMPLICIT -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-UNUSEDSIGNAL -Wno-PINCONNECTEMPTY \
	--top-module tb_bridge --Mdir "$B/obj" -o tb_bridge \
	-I"$C" -I"$C/fpu" -CFLAGS "-O2" +define+ICHIP=$ICHIP +define+Z3BLK=$Z3BLK +define+DDRLAT=$DDRLAT \
	+define+BURSTM=$BURSTM +define+BGAP=$BGAP +define+BMUT=$BMUT \
	$C/ap68040_pkg.sv $C/gen/ap68040_upkg.sv $C/ap68040_alu.sv $C/ap68040_alu_slow.sv $C/ap68040_muldiv.sv \
	$C/ap68040_biu.sv $C/ap68040_ram.sv $C/ap68040_atc.sv $C/ap68040_dmu.sv $C/ap68040_predec.sv $C/ap68040_fetch.sv \
	$C/ap68040_decode.sv $C/ap68040_useq.sv $C/fpu/ap040_fpu.v $C/ap68040_fpif.sv $C/ap68040_ammx.sv $C/ap68040_backend.sv \
	$C/ap68040_snoop.sv $C/ap68040.sv "$BRIDGE" "$D/tb_bridge.sv" > "$B/verilator.log" 2>&1 \
	|| { tail -30 "$B/verilator.log"; exit 1; }
"$B/obj/tb_bridge" +prog="$B/$PROG.hex" +sngap=${SNGAP:-0} | tee "$B/run.log" | grep -E "^(PASS|FAIL|test|  fetch|  data)"
