#!/usr/bin/env bash
#-----------------------------------------------------------------------------
# sim/ap080_bridge -- the AP68080 behind rtl/soc/ap68080_minimig.sv on a model
# of TG68K.vhd's master port (Verilator): what it caches, and the chipset's
# writes into cached code.  asm/t_ichip.s lists the tests.
#
#   ./run.sh                 the design: PASS
#   SNGAP=1 ./run.sh         a chipset write at every clock as well (the chipset
#                            writes every 16 at most), to 1 KB of the 4 KB page
#                            the program runs from: PASS, 1 % slower at most
#   SNGAP=16 SNBASE=600 ./run.sh   the same into the program's own lines (their
#                            words stay the same): slow, but it must go on;
#                            also with SNGAP=1
#   IRQ=1 ./run.sh           interrupts of random levels
#   PINS=+rstipl=<n> ./run.sh   level 7 on the interrupt pins from the reset on,
#                            n = 1 to 200 clocks: PASS, no interrupt comes
#   PINS=+rstnmi=300 ./run.sh   level 7 rises: must FAIL (the interrupt comes)
#   MUTANT=nosnoop ./run.sh  the snoop input tied off: must FAIL (tests 3, 12
#                            and 13, old code runs; 10)
#   PROG=t_ddr3 Z3BLK=16 DDRLAT=20 ./run.sh   a DDR3 board's window: PASS;
#                            with Z3BLK=0 tests 2, 3 and 6 fail
#   CORE=<dir> ./run.sh      another checkout of the core.  The one before T022
#                            (5c0eca1) stops for good with SNGAP=1 to 4
#
# The last line but one says how long the processor stood still.
# Needs Verilator 5, Python 3 and vasmm68k_mot (VASM=..., default
# /opt/vbcc/bin).  About two minutes, most of it Verilating the core.
#-----------------------------------------------------------------------------
set -euo pipefail
D="$(cd "$(dirname "$0")" && pwd)"
R="$(cd "$D/../.." && pwd)"
CORE=${CORE:-$R/lib/AP68080}
VASM=${VASM:-/opt/vbcc/bin/vasmm68k_mot}
MUTANT=${MUTANT:-}
PROG=${PROG:-t_ichip}
Z3BLK=${Z3BLK:-0}             # z3ram_blk as a number: 16 = a board in $4xxxxxxx
DDRLAT=${DDRLAT:-2}
BURSTM=${BURSTM:-1}           # 0: the port answers no line with a burst
BGAP=${BGAP:-2}               # clocks between beats
SNGAP=${SNGAP:-0}
SNBASE=${SNBASE:-C00}
IRQ=${IRQ:-0}
PINS=${PINS:-}
[ -f "$CORE/rtl/ap68080.sv" ] || { echo "no core in $CORE: git submodule update --init lib/AP68080, or CORE=<dir>"; exit 2; }
B="$D/build/$(hostname)_${PROG}_${Z3BLK}_${DDRLAT}_${BURSTM}${BGAP}${MUTANT:+_$MUTANT}${TAG:+_$TAG}"
mkdir -p "$B"
P="$B/run_${SNGAP}_${SNBASE}_${IRQ}$PINS"
"$VASM" -quiet -Fbin -m68040 -no-opt -L "$P.lst" -o "$P.bin" "$D/asm/$PROG.s"
python3 "$CORE/tb/bin2hex.py" "$P.bin" "$P.hex"
W="$R/rtl/soc/ap68080_minimig.sv"
case $MUTANT in
"") ;;
nosnoop)
	sed 's/^\t\.snoop_stb    (snoop_stb),/\t.snoop_stb    (1'"'"'b0),/' "$W" > "$B/ap68080_minimig.sv"
	W="$B/ap68080_minimig.sv"
	grep -q "snoop_stb    (1'b0)," "$W" || { echo "mutant edit failed"; exit 2; } ;;
*) echo "unknown MUTANT=$MUTANT"; exit 2 ;;
esac
(	flock 9     # runs that differ in plusargs only share the build
	cd "$CORE"
	verilator --binary --timing -j "${JOBS:-2}" --build-jobs "${JOBS:-2}" -O3 \
		-Wno-fatal -Werror-PINMISSING -Werror-IMPLICIT -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-UNUSEDSIGNAL -Wno-PINCONNECTEMPTY \
		--top-module tb_bridge --Mdir "$B/obj" -o tb_bridge -Irtl -Irtl/fpu -CFLAGS "-O2" \
		$(grep -q EXT_WRITER rtl/ap68080.sv && echo +define+HONIG_COH || true) $(grep -q EXT_SCREEN rtl/ap68080.sv && echo +define+EAGA_COH || true) $(grep -qw chip8m rtl/ap68080.sv && echo +define+AP080_CHIP8M || true) $(grep -q ipl_v20 rtl/ap68080.sv && echo +define+AP080_V20 || true) \
		$(grep -q EXT_MAP rtl/ap68080.sv && echo +define+CORE_MAP +define+NATTY_COH || true) \
		+define+Z3BLK=$Z3BLK +define+DDRLAT=$DDRLAT +define+BURSTM=$BURSTM +define+BGAP=$BGAP \
		$(bash tools/rtl_files.sh) "$W" "$D/tb_bridge.sv" > "$B/verilator.log" 2>&1 || { tail -30 "$B/verilator.log"; exit 1; }
) 9> "$B/lock"
PLUS=()
[ "$IRQ" = 0 ] || PLUS+=(+irq)
[ -z "$PINS" ] || PLUS+=("$PINS")
[ "$SNBASE" = C00 ] || PLUS+=(+slow)
"$B/obj/tb_bridge" +prog="$P.hex" +sngap="$SNGAP" +snbase="$SNBASE" "${PLUS[@]}" > "$P.log" 2>&1 || true
grep -E "^(PASS|FAIL|test|cpu|  fetch|  data|%Err)" "$P.log" | sed "s#$P.hex#$PROG SNGAP=$SNGAP SNBASE=$SNBASE IRQ=$IRQ $PINS#"
grep -q "^PASS" "$P.log"
