#!/usr/bin/env bash
# natty.sh [cop [<fault>]|chip8m|wait|fill [<fault>]|judge ..|<fault>|teeth]: the audio unit in the whole machine (natty.c, README.md): every sample of every memory comes out, in order, and its interrupts
# chip8m: with 8 MB of chip RAM and a sample above 2 MB there; <fault>: must be found; teeth: every fault.  nt8: natty_mem.v does not know of the 8 MB, so two
# slots of the SDRAM get one bank
set -uo pipefail
cd "$(dirname "$0")"
if [ "${1:-}" = teeth ]; then rc=0; for f in ntaddr ntv20 ntfirst nthide6 nt8; do "./${0##*/}" $f || rc=1; done; exit $rc; fi
# wait, fill: with NATTY_COH; needs a core with T089 to pass, CORE080=<folder>.  wait (nattyco.c): how long the core's answers take, at most MAX clocks (MORE: the steps that may
# take longer: in 16 the CPU's own stores to the chipset go first), how long the stores under way then need, and no sound waits for them; its faults: ntpush, and nthurry with a core
# without T089 only: later ones always answer in time (sim/natty/coh.sh has that fault too)
# fill (nattyfill.c): samples in Fast RAM that change while they play, no flush: none is wrong, none read without an answer (LIMIT).  Its faults: ntask, ntfence, and
# noask, the machine without NATTY_COH.  Found is a fault only in a step that has more wrong samples than its lines without an answer explain, 4 each: no
# healthy run has that, whatever its LIMIT.  ./natty.sh judge fill|wait <log> [<fault>]: only the verdict
MAX=${MAX:-750} MORE=${MORE-16=1000} MAXFENCE=150
judge() { awk -v wait=$([ $1 = wait ]; echo $((!$?))) -v fault="${3:-}" -v m=$MAX -v more="$MORE" -v mf=$MAXFENCE '
	BEGIN {split(more, l, " "); for (i in l) {split(l[i], x, "="); own[x[1]] = x[2]}}
	$1 == "KICK" && $2 ~ /^PASS/ {pass = 1}
	/ test [0-9a-f]+$/ {step = $NF}
	$1 == "ASK" {
		if (asks) late += $NF
		asks += $3; lim = $(NF - 2); limit += lim; if ($7 > max) max = $7                                # (16 first lines at once are late)
		if ($7 > (step in own ? own[step] : m)) {slow = 1; if (wait) print "step " step ": an answer after " $7 " clocks"}
		if ($12 > mf) {stuck = 1; print "step " step ": the stores under way took " $12 " clocks"}
		if ($NF > 99 && asks > $3) stop = 1}
	$1 == "FILL" && $4 == "samples" {
		n += $5; bad += $7; steps++
		if ($7 > 4 * lim) {old = 1; print "step " $3 ": " $7 " wrong samples, " lim + 0 " lines without an answer"}
		lim = 0}
	END {
		printf "%d questions, longest %d clocks; %d lines read without an answer; %d samples late by a pass; %d samples in %d steps, %d wrong\n", asks, max, limit, late, n, steps, bad
		if (fault == "ntpush") ok = stuck; else if (fault == "nthurry") ok = stop; else if (fault != "") ok = steps == 12 && old
		else ok = wait ? asks && !slow && !stuck && !limit && late <= 10 : steps == 12 && !bad && !limit
		exit !(pass && ok)}' "$2"; }
if [ "${1:-}" = judge ]; then judge "$2" "$3" "${4:-}"; exit; fi
if [ "${1:-}" = wait ] || [ "${1:-}" = fill ]; then
	t=natty_$1${2:+_$2} n=1 f=; case ${2:-} in "") ;; noask) n=0 ;; *) f=FAULT=$2 ;; esac
	[ $1 = wait ] && r=nattyco || r=nattyfill
	L=../../build/kick/$t.log; rm -f "$L"
	./run.sh AP080=1 DDR3=1 HONIG=1 COH=1 ECOH=1 CMAP=1 NATTY=1 NCOH=$n ROM=$r TAG=$t $f +fast=3 +slow=3 +turbo=3 +beat=100000 | grep "test\|KICK\|ASK\|FILL\|FAIL\|rror"
	judge $1 "$L" "${2:-}" && echo "=== NATTY OK${2:+: $2 found}" || { echo "=== NATTY FAILED${2:+: $2}"; exit 1; }
	exit 0
fi
# cop (copnatty.c): the Copper writes the registers and starts the channels.  COH=1: with NATTY_COH, the last samples unflushed; that finds ntask.  Faults: ntxhit, ntxhi, ntxa
if [ "${1:-}" = cop ]; then
	t=natty_cop${COH:+coh}${2:+_$2} L=../../build/kick/natty_cop${COH:+coh}${2:+_$2}.log; rm -f "$L"
	./run.sh AP080=1 DDR3=1 HONIG=1 NATTY=1 ${COH:+COH=1 ECOH=1 CMAP=1 NCOH=1} ROM=copnatty TAG=$t ${2:+FAULT=$2} +fast=3 +slow=3 +turbo=3 +beat=100000 | grep "test\|KICK\|FAIL\|rror"
	awk -v want=${COH:+8} '/^KICK PASS/ {pass = 1} /^NATTY/ && $2 != 0 {if ($3 != -$2 || $2 != (int(k / 40) + 1) * 256 + k % 40) bad++; k++}
		END {want += 13; printf "%d samples, %d wrong\n", k, bad; exit !(pass && k == 40 * want && !bad)}' "$L"
	r=$?; [ -z "${2:-}" ] || { grep -q "^KICK " "$L" && r=$((!r)) || r=1; }
	[ $r = 0 ] && echo "=== NATTY OK: cop${2:+, $2 found}" || { echo "=== NATTY FAILED: cop ${2:-}"; exit 1; }
	exit 0
fi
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
