#!/usr/bin/env bash
# run.sh [seed=<n>] [random=<n>] [only=<test>] [cover=1] [long] [toggle]: the working tree's Agnus against the one of commit REF, every output on every clock.
#   ./run.sh                  the usual run, about a minute
#   ./run.sh long             SEEDS (10) seeds from SEED0 (101) on, 600 random tests each
#   ./run.sh toggle           with Verilator's line and toggle coverage; prints what the run left untouched in the new copy
#   G02=1 ./run.sh [chip8m=1] for the 8 MB chip RAM: address_out is [22:1], G02_PORT the option's port in agnus.v (", .chip8m(chip8m)")
# In the environment: SRC=<folder> another new copy, REF=<commit> another reference, TAG=<name> another build folder, RUN=0 build only.
set -euo pipefail
cd "$(dirname "$0")"
REF=${REF:-1e3d2684}                 # the Agnus that G01 found (2026-12-30)
F="agnus agnus_audiodma agnus_beamcounter agnus_bitplanedma agnus_blitter agnus_blitter_adrgen agnus_blitter_barrelshifter agnus_blitter_fill agnus_blitter_minterm
   agnus_copper agnus_diskdma agnus_refresh agnus_spritedma"
SRC=${SRC:-../../rtl/minimig} TAG=${TAG:-run} NOGIT=../../vm_lib/agnus_$REF V=()     # NOGIT: the reference's files where git is missing (the VM)
A=() LONG=0 TOGGLE=0
for a in "$@"; do case $a in
	long) LONG=1 ;;
	toggle) TOGGLE=1 TAG=toggle; V+=(--coverage-line --coverage-toggle) ;;
	*=*) A+=("+$a") ;;
	*) echo "run.sh: unknown argument $a"; exit 2 ;;
esac; done
[ "${G02:-0}" = 0 ] || { V+=(+define+G02 "+define+G02_PORT=${G02_PORT-, .chip8m(chip8m)}"); TAG=${TAG}_g02; }
B=build/$TAG; mkdir -p "$B"
# five registers of the Copper are written with "=" in clocked blocks and read by others on the same edge: hardware sees "<=" (sim/kick/run.sh does the same)
fix() { sed -E 's/^(\s+(copjmp1|copjmp2|strobe1|strobe2|strobe)) = /\1 <= /'; }
for f in $F; do
	{ git show "$REF:rtl/minimig/$f.v" 2>/dev/null || cat "$NOGIT/$f.v"; } | fix | sed -E 's/\bagnus(_[a-z]+)*\b/ref_&/g' > "$B/ref_$f.v"
	fix < "$SRC/$f.v" > "$B/$f.v"
done
[ "$(grep -cE '^\s+(copjmp[12]|strobe[12]?) <= ' "$B/ref_agnus_copper.v")" = 9 ] || { echo "run.sh: the edit of agnus_copper.v failed"; exit 1; }
verilator --cc --exe --build -j 2 --top-module ab --Mdir "$B/obj" -o ab -O3 --x-assign 0 --x-initial 0 --no-timing "${V[@]}" \
	-Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-STMTDLY -Werror-PINMISSING -Werror-IMPLICIT \
	-MAKEFLAGS "OPT_FAST='${OPT:--O2 -march=native}' OPT_SLOW=-O0" ab.vlt ab.sv $(for f in $F; do echo "$B/ref_$f.v" "$B/$f.v"; done) ab.cpp > "$B/verilate.log" 2>&1 \
	|| { grep -A4 "%Error\|error:" "$B/verilate.log" | head -40; exit 1; }
[ "${RUN:-1}" = 1 ] || exit 0
if [ $LONG = 1 ]; then
	bad=0
	for ((s = ${SEED0:-101}; s < ${SEED0:-101} + ${SEEDS:-10}; s++)); do
		"$B/obj/ab" "+seed=$s" +random=600 "${A[@]}" > "$B/long_$s.log" || bad=1
		echo "seed $s: $(tail -2 "$B/long_$s.log" | tr '\n' ' ')"
	done
	exit $bad
fi
(cd "$B" && obj/ab "${A[@]}") | tee "$B/run.log"
[ $TOGGLE = 0 ] || python3 -I uncovered.py "$B/coverage.dat"
