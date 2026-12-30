#!/usr/bin/env bash
# all.sh <list>     every program of a list (lines "<machine> <adf>", from list.sh): UAE, then ours when UAE calls it independent of the CPU.
#                   Results in build/res/<machine>-<program>.  What has been run is not run again (remove its folder in build/claim), so it can be
#                   stopped and started; start it twice for two at a time.  SIM=<command> as in run.sh.
# all.sh sum <list> one line for each finished program: the engines that are not "same"; nothing behind the name: all slots the same
set -euo pipefail
l=$(realpath "${@: -1}"); cd "$(dirname "$0")"; mkdir -p build/claim build/res
while read -r m a; do
	n=$(basename "$a" .adf); r=build/res/$m-$n; o=build/$m/$n
	if [ "$1" = sum ]; then
		! grep -qs "^end" "$o.our" || echo "$m $n $(python3 -I compare.py "$o.uae" "$o.our" | awk '$2 != "same"' | tr -s ' ' | tr '\n' ';')"
		continue
	fi
	mkdir "build/claim/$m-$n" 2>/dev/null || continue
	./run.sh uae "$m" "$a" < /dev/null > "$r" 2>&1 || true
	! grep -q "^$n: ok" "$r" || ./run.sh sim "$m" "$a" < /dev/null >> "$r" 2>&1
done < "$l"
