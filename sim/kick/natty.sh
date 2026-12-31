#!/usr/bin/env bash
# natty.sh [chip8m|wait|fill [<fault>]|<fault>|teeth]: the audio unit in the whole machine (natty.c, README.md): every sample of every memory comes out, in order, and its interrupts
# chip8m: with 8 MB of chip RAM and a sample above 2 MB there; <fault>: must be found; teeth: every fault.  nt8: natty_mem.v does not know of the 8 MB, so two
# slots of the SDRAM get one bank
set -uo pipefail
cd "$(dirname "$0")"
if [ "${1:-}" = teeth ]; then rc=0; for f in ntaddr ntv20 ntfirst nthide6 nt8; do "./${0##*/}" $f || rc=1; done; exit $rc; fi
# wait, fill: with NATTY_COH, needs CORE080=<a core with EXT_SOUND> while lib/AP68080 has none.  wait (nattyco.c): how long the core's answers take, at most 750 clocks, and no sound waits for them;
# fill (nattyfill.c): samples in Fast RAM that change while they play, no flush: none is wrong, none read without an answer (LIMIT).  Its faults: ntask, ntfence, and
# noask, the machine without NATTY_COH; one of wait: nthurry
if [ "${1:-}" = wait ] || [ "${1:-}" = fill ]; then
	t=natty_$1${2:+_$2} n=1 f=; case ${2:-} in "") ;; noask) n=0 ;; *) f=FAULT=$2 ;; esac
	[ $1 = wait ] && r=nattyco || r=nattyfill
	L=../../build/kick/$t.log; rm -f "$L"
	./run.sh AP080=1 DDR3=1 HONIG=1 COH=1 ECOH=1 CMAP=1 NATTY=1 NCOH=$n ROM=$r TAG=$t $f +fast=3 +slow=3 +turbo=3 +beat=100000 | grep "test\|KICK\|ASK\|FILL\|FAIL\|rror"
	awk -v wait=$([ $1 = wait ]; echo $((!$?))) '
		$1 == "KICK" && $2 == "PASS" {pass = 1}
		$1 == "ASK" {if (asks) late += $NF; asks += $3; if ($7 > max) max = $7; limit += $(NF - 2)}      # (16 first lines at once are late)
		$1 == "FILL" && $4 == "samples" {n += $5; bad += $7; steps++}
		END {printf "%d questions, longest %d clocks; %d lines read without an answer; %d samples late by a pass; %d samples in %d steps, %d wrong\n", asks, max, limit, late, n, steps, bad
			exit !(pass && (wait ? asks && max <= 750 && late <= 10 : steps == 12 && !bad && !limit))}' "$L"
	r=$?
	if [ -n "${2:-}" ]; then { grep -q "^FILL step \([12][0-2]\|30\) samples .* wrong [1-9]" "$L" || { [ $1 = wait ] && [ "$(grep -c "^ASK.*LATE [1-9][0-9][0-9]" "$L")" -gt 1 ]; }; } && { echo "=== NATTY OK: $2 found"; exit 0; }; echo "=== NATTY FAILED: $2"; exit 1; fi
	[ $r = 0 ] && echo "=== NATTY OK" || { echo "=== NATTY FAILED"; exit 1; }
	exit 0
fi
t=natty${1:+_$1} f=${1:+FAULT=$1}
case ${1:-} in chip8m) f="CHIP8M=1 +chip8m=1" ;; nt8) f+=" CHIP8M=1 +chip8m=1" ;; esac
L=../../build/kick/$t.log; rm -f "$L"
./run.sh AP080=1 DDR3=1 HONIG=1 NATTY=1 ROM=natty TAG=$t $f +fast=3 +slow=3 +turbo=3 +beat=100000 +w_total=60 | grep "test\|KICK\|FAIL\|rror"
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
