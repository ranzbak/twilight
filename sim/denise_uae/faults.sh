#!/usr/bin/env bash
# faults.sh build        a binary for each fault of faults.txt, build/f_<name> (about half a minute each)
# faults.sh run          each one runs its program and the picture (or CLXDAT) is compared with the one of the unchanged files: every fault must be found
set -euo pipefail
cd "$(dirname "$0")"; mkdir -p build
export OUT=${OUT:-build}
bad=0
while IFS='|' read -r n m p f; do
	n=${n// /} m=${m// /} p=${p// /} f=$(echo "$f" | sed 's/^ *//')
	if [ "$1" = build ]; then FAULT=$f BIN=build/f_$n ./run.sh build || { echo "$n: no build"; bad=1; }; continue; fi
	o=$OUT/$m/$p; [ -s "$o.uae" ] && [ -s "$o.pic" ] && [ -e "$o.clx" ] || { echo "$n: $p has not been run on $m"; bad=1; continue; }
	build/f_$n "$o" build/fault "$m" > build/fault.clx
	if cmp -s build/fault.pic "$o.pic" && cmp -s build/fault.clx "$o.clx"; then echo "$n: NOT FOUND by $p"; bad=1; else echo "$n: found by $p"; fi
done < <(command grep -v '^#' faults.txt)
exit $bad
