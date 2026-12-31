#!/usr/bin/env bash
# natty.sh [teeth]: the audio unit in the whole machine (natty.c, README.md): every sample of every memory comes out, in order, and its interrupts
set -uo pipefail
cd "$(dirname "$0")"
if [ "${1:-}" = teeth ]; then rc=0; for f in ntaddr ntv20 ntfirst nthide6; do "./${0##*/}" $f || rc=1; done; exit $rc; fi
t=natty${1:+_$1} f=${1:+FAULT=$1}
L=../../build/kick/$t.log; rm -f "$L"
./run.sh AP080=1 DDR3=1 HONIG=1 NATTY=1 ROM=natty TAG=$t $f +fast=3 +slow=3 +turbo=3 +beat=100000 +w_total=60 | grep "test\|KICK\|FAIL\|rror"
grep -q "^KICK PASS" "$L" && awk '
	/test 1[0-9a-f]/ {n++}                                       # memories
	/^NATTY/ && $2 != 0 {if ($3 != -$2) bad++; got[++k] = $2}
	END {for (m = 1; m <= n + 2; m++) for (i = 0; i < 40; i++) if (got[++j] != (m > n ? 32 + n - m : m) * 256 + i) bad++
		printf "%d memories, %d samples, %d wrong\n", n, k, bad; exit !(n >= 5 && k == j && !bad)}' "$L"
r=$?
[ -z "$f" ] || { grep -q "^KICK " "$L" && r=$((!r)); }          # (a machine that did not build or run has found nothing)
[ $r = 0 ] && echo "=== NATTY OK${f:+: $f found}" || { echo "=== NATTY FAILED${f:+: $f}"; exit 1; }
