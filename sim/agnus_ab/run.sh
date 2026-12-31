#!/usr/bin/env bash
# run.sh [seed=<n>] [random=<n>] [only=<test>] [cover=1] [long] [toggle]: the working tree's Agnus against the one of commit REF, every output on every clock.
#   ./run.sh                  the usual run, about a minute
#   ./run.sh long             SEEDS (10) seeds from SEED0 (101) on, 600 random tests each
#   ./run.sh toggle           with Verilator's line and toggle coverage; prints what the run left untouched in the new copy
#   chip8m=1                  with the option for 8 MB of chip RAM on
#   G02=0 SRC=<folder> ./run.sh  for an Agnus from before the 8 MB: address_out [20:1], no option input.  G02_PORT: the option's port in agnus.v (", .chip8m(chip8m)")
# In the environment: SRC=<folder> another new copy, REF=<commit> another reference, TAG=<name> another build folder, RUN=0 build only.
#   RULES="d1 d4 d5 s09 l5": the repairs of G03 and G06 and the Copper of S09, which the new copy has (ab.sv puts them beside the reference); RULES=none for the reference as it is.
#   RULES="d1 d4 d5 l5" ./run.sh s09=0  FMODE bit 4 off: the new Copper beside the old one as it is
#   EAGA=0 RULES="d1 d4 d5 l5" ./run.sh s09=0   ... and the switch off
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
[ "${G02:-1}" = 0 ] || { V+=(+define+G02 "+define+G02_PORT=${G02_PORT-, .chip8m(chip8m)}"); TAG=${TAG}_g02; }
B=build/$TAG; mkdir -p "$B"
# five registers of the Copper are written with "=" in clocked blocks and read by others on the same edge: hardware sees "<=" (sim/kick/run.sh does the same)
fix() { sed -E 's/^(\s+(copjmp1|copjmp2|strobe1|strobe2|strobe)) = /\1 <= /'; }
# where the rules of ab.sv go into the reference: name, file, sed command
RULE=("d1 agnus_bitplanedma s/^(assign dma = \(ddfrun\)) /\1 \&\& !ab.d1_none /"
	"d4 agnus_blitter s/\.bin\(bltbhold\[15:0\]\)/.bin(ab.d4_b)/"
	"s09 agnus_copper s/(copper_state <= )copper_next;/\1ab.s09_third \&\& copper_next == FETCH2 ? FETCH1 : copper_next;/"
	"s09 agnus_copper s/reg_address_out\[8:1\] = (COPINS|ir2)\[8:1\];/reg_address_out[8:1] = !ab.s09_write ? \1[8:1] : ab.s09_far ? 8'hFF : ab.s09_to[8:1];/"
	"s09 agnus_copper s/illegalreg = 1'b1;/illegalreg = !ab.s09_far;/"
	"l5 agnus_bitplanedma s/vpos\[10:0\]==vdiwstop\[10:0\]/vpos[10:0]=={ab.l5_stop, vdiwstop[7:0]}/; s/vpos\[10:0\]==vdiwstrt\[10:0\]/vpos[10:0]=={ab.l5_strt, vdiwstrt[7:0]}/"
	"d5 agnus_bitplanedma s/\(hardena \|\| harddis\) \&\& softena;/(hardena || harddis) \&\& ab.d5_ena;/")
rule() { # <file>
	local r n f; for r in "${RULE[@]}"; do
		read -r n f r <<< "$r"; [ "$f" = "$1" ] && [[ " ${RULES:-d1 d4 d5 s09 l5} " = *" $n "* ]] || continue
		sed -E "$r" "$B/ref_$1.v" > "$B/ref_$1.new"
		! cmp -s "$B/ref_$1.v" "$B/ref_$1.new" || { echo "run.sh: the reference has no place for the rule $n"; exit 1; }
		mv "$B/ref_$1.new" "$B/ref_$1.v"
	done
}
if git cat-file -e "$REF:rtl/minimig/agnus.v" 2>/dev/null; then from="commit $REF"; get() { git show "$REF:rtl/minimig/$1.v"; }
elif [ -d "$NOGIT" ]; then from="$NOGIT (no commit $REF here)"; get() { cat "$NOGIT/$1.v"; }
else echo "run.sh: neither commit $REF nor $NOGIT is here"; exit 1; fi
for f in $F; do
	get "$f" > "$B/orig_$f"
	fix < "$B/orig_$f" | sed -E 's/\bagnus(_[a-z]+)*\b/ref_&/g' > "$B/ref_$f.v"
	rule "$f"
	fix < "$SRC/$f.v" > "$B/$f.v"
done
sum=$(for f in $F; do cat "$B/orig_$f"; done | sha256sum); sum=${sum%% *}
[ "$REF" != 1e3d2684 ] || [ "$sum" = ccb96af809c53c3623f47e6440862b434f72ee3d559b2885b6f9de77422a7f1a ] || { echo "run.sh: the reference from $from is not the Agnus of 1e3d2684"; exit 1; }
echo "reference: $from, sha256 ${sum:0:16}; new: $SRC"
[ "$(grep -cE '^\s+(copjmp[12]|strobe[12]?) <= ' "$B/ref_agnus_copper.v")" = 9 ] || { echo "run.sh: the edit of agnus_copper.v failed"; exit 1; }
verilator --cc --exe --build -j 2 -GEAGA="${EAGA:-1}" --top-module ab --Mdir "$B/obj" -o ab -O3 --x-assign 0 --x-initial 0 --no-timing "${V[@]}" \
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
