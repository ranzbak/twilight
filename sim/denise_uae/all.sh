#!/usr/bin/env bash
# all.sh <what> <list>      run.sh for every program of a list (lines "<machine> <adf>", ../agnus_uae/list.sh), 40 in one go of $SIM (a queue).
#                           <what>: uae, sim, or both; UAE is not run again for a program that has its record.
# all.sh sum <list>         one line for each: the picture, then what Agnus did ("dma": the engines whose slots differ, ../agnus_uae/compare.py), then CLXDAT
set -euo pipefail
what=$1 l=$(realpath "$2"); cd "$(dirname "$0")"
export OUT=${OUT:-build}
if [ "$what" = sum ]; then
	while read -r m a; do
		n=$(basename "$a" .adf); o=$OUT/$m/$n
		[ -s "$o.pic" ] || { echo "$m $n: not run"; continue; }
		d=$(python3 -I ../agnus_uae/compare.py "$o.uae" "$o.our" 2>&1 | awk '$2 == "DIFFERS" || $2 == "moved" {printf " %s", $1}') || true
		c=$(command grep -c -e '<--' "$o.clx") || true
		echo "$m $(python3 -I picture.py "$o" | tr '\n' ' ')${d:+| dma$d}$([ "$c" = 0 ] || echo " | CLXDAT $c")"
	done < "$l"
	exit
fi
[ "$what" != both ] || what="uae sim"
export what
mapfile -t p < "$l"
for ((i = 0; i < ${#p[@]}; i += 40)); do
	printf '%s\n' "${p[@]:i:40}" | ${SIM:-} bash -c 'while read -r m a; do for w in $what; do SIM= ./run.sh "$w" "$m" "$a" < /dev/null; done; done'
done
