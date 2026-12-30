#!/usr/bin/env bash
# amiga_sw/Chip8M/test.sh -- Chip8M in FS-UAE (no window): $RUN is the run.py of our FS-UAE branch, AMIGA_ROM another
# Kickstart than its 3.1.
#   refuse   chip RAM 2 MB, nothing above it:                          "no chip RAM above 2 MB", 5; Avail: 2 MB
#   fast     chip RAM 2 MB, Zorro II fast RAM at $200000:              "Fast RAM", 5
#   blitter  the same taken out of exec's list: memory that the        "blitter does not reach", 5
#            blitter cannot see, like a core with a 2 MB Agnus
#   there    chip RAM 8 MB, in the list by UAE itself:                 "there already", 0
#   add      the same taken out of the list, as on the core:           "6 MB added", 0; the second time "there already";
#            Avail shows 8 MB of chip RAM and one piece of 6 MB
#   warm     added, a reset with exec's base kept, added again
set -u
cd "$(dirname "$0")"
RUN=${RUN:-$HOME/work/fsuae-openaars/openaars/run.py}
rc=0
leg() { # name, UAE options (separated by /), pattern that must be in the output, in this order, commands
	local n=$1 want=$3 o=() out; IFS=/ read -ra opts <<< "$2"; shift 3
	for c in "${opts[@]}"; do o+=(-c "$c"); done
	out=$(python3 "$RUN" -s "${SECS:-120}" "${o[@]}" "$@" 2>&1)
	if tr '\n' ' ' <<< "$out" | grep -qE "$want"; then echo "$n: PASS"; else echo "$n: FAIL, want: $want"; echo "$out"; rc=1; fi
}
C2='chip_memory = 2048' C8='chip_memory = 8192' F0='fast_memory = 0' F8='fast_memory = 8192'
leg refuse  "$C2/$F0" 'There is no chip RAM above 2 MB.* rc 5 .*chip +[0-9]+ +[0-9]+ +20[0-9]{5} ' ./Chip8M C:Avail
leg fast    "$C2/$F8" 'Fast RAM lies at .200000.* rc 5' ./Chip8M
leg blitter "$C2/$F8" 'rc 0 .*does not reach.* rc 5' ./MemOut ./Chip8M
leg there   "$C8/$F0" 'there already.* rc 0' ./Chip8M
leg add     "$C8/$F0" 'rc 0 .*6 MB added.* rc 0 .*there already.* rc 0 .*chip +[0-9]+ +[0-9]+ +83[78][0-9]{4} +629[0-9]+' ./MemOut ./Chip8M ./Chip8M C:Avail
leg warm    "$C8/$F0" 'rc 0 .*6 MB added.* rc 0 .*chip +[0-9]+ +[0-9]+ +83[78][0-9]{4} +629[0-9]+.*after a warm start.* rc 0' ./MemOut ./Chip8M C:Avail ./Warm
[ $rc = 0 ] && echo "=== Chip8M OK" || echo "=== Chip8M FAILED"
exit $rc
