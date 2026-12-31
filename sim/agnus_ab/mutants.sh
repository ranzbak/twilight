#!/usr/bin/env bash
# mutants.sh [first] [last]: plants each fault of mutants.txt in a copy of Agnus, builds and runs the usual test against it, with the option for 8 MB
# of chip RAM on and then off; each must be found.
# J (2) at a time; LIST=mutants_g02.txt: the faults in the address bits that the option adds.  Results: build/mut/result.txt; the last line counts them.
set -euo pipefail
cd "$(dirname "$0")"
mapfile -t L < <(grep -v "^#" "${LIST:-mutants.txt}")
one() { # <number> <file> <sed command>
	local d=build/mut/$1 r; mkdir -p "$d/src"
	cp ../../rtl/minimig/agnus*.v "$d/src"
	sed -i -e "$3" "$d/src/$2.v"
	if cmp -s "$d/src/$2.v" "../../rtl/minimig/$2.v"; then r='NOT PLANTED'
	elif ! { SRC=$d/src TAG=mut/$1 OPT=-O1 ./run.sh chip8m=1 && "build/mut/$1_g02/obj/ab"; } > "$d/log" 2>&1 && ! grep -q '^AGNUS_AB' "$d/log"; then r='DOES NOT BUILD'
	else r=$(sed -n 's/^DIFFERENCE in \(test [^,]*\),.*clock \([0-9]*\),.*/found by \1 at clock \2:/p' "$d/log"); fi
	echo "$1 ${r:-SURVIVED} $2 $3"
	rm -rf "${d:?}_g02/obj"
}
export -f one
mkdir -p build/mut
for i in $(seq "${1:-0}" "${2:-$((${#L[@]} - 1))}"); do printf '%s\0%s\0%s\0' "$i" "${L[i]%% *}" "${L[i]#* }"; done \
	| xargs -0 -n 3 -P "${J:-2}" bash -c 'one "$@"' _ | tee build/mut/result.txt
echo "$(grep -c ' found by ' build/mut/result.txt) of $(wc -l < build/mut/result.txt) planted faults found"
! grep -v ' found by ' build/mut/result.txt
