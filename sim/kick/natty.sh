#!/usr/bin/env bash
# natty.sh [teeth|chip8m|teeth8]: the audio unit in the whole machine (natty.c, README.md): every sample of every memory comes out, in order;
# chip8m: with 8 MB of chip RAM and a sample above 2 MB there; teeth8: natty_mem.v does not know of them, so two slots of the SDRAM get one bank
set -uo pipefail
cd "$(dirname "$0")"
t=natty f=; [ "${1:-}" != teeth ] || { t=natty_x f=FAULT=ntaddr; }; [ "${1:-}" != chip8m ] || { t=natty_c8 f="CHIP8M=1 +chip8m=1"; }; [ "${1:-}" != teeth8 ] || { t=natty_x8 f="CHIP8M=1 +chip8m=1 FAULT=nt8"; }
./run.sh AP080=1 DDR3=1 HONIG=1 NATTY=1 ROM=natty TAG=$t $f +fast=3 +slow=3 +turbo=3 +beat=100000 | grep "test\|KICK\|FAIL\|rror"
L=../../build/kick/$t.log
grep -q "^KICK PASS" "$L" && awk '
	/test 1[0-9a-f]/ {n++}                                       # memories
	/^NATTY/ && $2 != 0 {if ($3 != -$2) bad++; got[++k] = $2}
	END {for (m = 1; m <= n + 1; m++) for (i = 0; i < 40; i++) if (got[++j] != (m > n ? 31 : m) * 256 + i) bad++
		printf "%d memories, %d samples, %d wrong\n", n, k, bad; exit !(n >= 5 && k == j && !bad)}' "$L"
r=$?
[[ ${1:-} != teeth* ]] || r=$((!r))
[ "${1:-}" != teeth8 ] || grep -q "opens bank 1, which slot 2" "$L" || r=1
[ $r = 0 ] && echo "=== NATTY OK" || { echo "=== NATTY FAILED"; exit 1; }
