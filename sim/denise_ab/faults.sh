#!/usr/bin/env bash
# faults.sh [seeds]     each fault of faults.txt in a copy of the new Denise: a scene of the class named must show a dot that no repair explains, or a wrong colour read back
cd "$(dirname "$0")"; bad=0
while IFS='|' read -r n c f; do
	n=${n// /} f=$(echo "$f" | sed 's/^ *//')
	FAULT=$f BIN=build/f_$n ./run.sh build || { echo "$n: no build"; bad=1; continue; }
	BIN=build/f_$n ./run.sh run $c "${1:-300}" 4 > build/f_$n.log
	r=$(grep -E '^( *[0-9]+  |HAM).*(none|not L3|wrong|WRONG|closed before'"$([ $c = 1 ] || echo '|closes')"')' build/f_$n.log | tr -s ' ' | tr '\n' ';'); echo "$n: ${r:-NOT FOUND}"; [ -n "$r" ] || bad=1
done < <(grep -v '^#' faults.txt)
exit $bad
