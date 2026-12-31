#!/usr/bin/env bash
# natty.sh [chip8m|<fault>|teeth]: the audio unit in the whole machine (natty.c, README.md): every sample of every memory comes out, in order, and its interrupts
# chip8m: with 8 MB of chip RAM and a sample above 2 MB there; <fault>: must be found; teeth: every fault.  nt8: natty_mem.v does not know of the 8 MB, so two
# slots of the SDRAM get one bank
set -uo pipefail
cd "$(dirname "$0")"
if [ "${1:-}" = teeth ]; then rc=0; for f in ntaddr ntv20 ntfirst nthide6 nt8; do "./${0##*/}" $f || rc=1; done; exit $rc; fi
t=natty${1:+_$1} f=${1:+FAULT=$1}
case ${1:-} in chip8m) f="CHIP8M=1 +chip8m=1" ;; nt8) f+=" CHIP8M=1 +chip8m=1" ;; esac
L=../../build/kick/$t.log; rm -f "$L"
./run.sh AP080=1 DDR3=1 HONIG=1 NATTY=1 ROM=natty TAG=$t $f ${KICK:-} +fast=3 +slow=3 +turbo=3 +beat=100000 +w_total=60 | grep "test\|KICK\|FAIL\|rror"
grep -q "^KICK PASS" "$L" && awk '
	/test 1[0-9a-f]/ {n++}                                       # memories
	/^NATTY/ && $2 != 0 {if ($3 != -$2) bad++; got[++k] = $2}
	END {for (m = 1; m <= n + 2; m++) for (i = 0; i < 40; i++) if (got[++j] != (m > n ? 32 + n - m : m) * 256 + i) bad++
		printf "%d memories, %d samples, %d wrong\n", n, k, bad; exit !(n >= 5 && k == j && !bad)}' "$L"
r=$?
if [[ $f = FAULT=* ]]; then
	grep -q "^KICK " "$L" && r=$((!r)) || r=1                 # (a machine that did not build or run has found nothing)
	[ $1 != nt8 ] || grep -q "opens bank 1, which slot 2" "$L" || r=1
	f=": $1 found"
else f=; fi
[ $r = 0 ] && echo "=== NATTY OK$f" || { echo "=== NATTY FAILED${f:+: $1}"; exit 1; }
