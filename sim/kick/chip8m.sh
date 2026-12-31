#!/usr/bin/env bash
# chip8m.sh [teeth]: amiga_sw/Chip8M itself on the real chipset, wrapper and SDRAM controller (chip8m.s).  Every leg must say KICK PASS:
#   on       AGA, 2 MB, the option on: added             wb       the same, started from the Workbench: added, no text, one reply
#   off      the option off: no memory there             off_z2   the same with a Zorro II board: the blitter does not reach it
#   ecs, m1  the option on, but ECS, or 1 MB of chip RAM: refused; each once more with the Zorro II board
# teeth: without the condition for AGA (aga8) or for 2 MB (mem8) in minimig.v that leg must FAIL.  BUILD=0: the simulators are there.
set -uo pipefail
cd "$(dirname "$0")"
L=../../build/kick rc=0
leg() { # <tag> <PASS|FAIL> <WANTED> <WB> <run.sh arguments>
	local t=c8p_$1 must=$2; export WANTED=$3 WB=$4; shift 4
	./run.sh AP080=1 ROM=chip8m CHIP8M=1 BUILD=0 TAG="$t" +param=1 +beat=100000 +w_total=60 "$@" > /dev/null 2>&1
	local got; got=$(grep "^KICK" "$L/$t.log" || echo "no verdict")
	[[ $got == "KICK $must"* ]] && echo "ok $t: ${got%; first milestone*}" || { echo "BAD $t (must $must): $got"; rc=1; }
}
if [ "${1:-}" = teeth ]; then
	for f in aga8 mem8; do ./run.sh AP080=1 CHIP8M=1 FAULT=$f RUN=0 || exit 1; done
	leg x_aga8 FAIL 2 0 FAULT=aga8 +chip8m=1 +chip=8
	leg x_mem8 FAIL 2 0 FAULT=mem8 +chip8m=1 +chipmem=1
	leg x_mem8_z2 FAIL 3 0 FAULT=mem8 +chip8m=1 +chipmem=1 +fast=3
else
	./run.sh AP080=1 CHIP8M=1 RUN=0 BUILD=${BUILD:-1} || exit 1
	for t in 0 1; do
		leg on_t$t     PASS 1 0 +turbo=$t +chip8m=1
		leg on_z_t$t   PASS 1 0 +turbo=$t +chip8m=1 +fast=3 +slow=3
		leg wb_t$t     PASS 1 1 +turbo=$t +chip8m=1
		leg off_t$t    PASS 2 0 +turbo=$t +chip8m=0
		leg off_z2_t$t PASS 3 0 +turbo=$t +chip8m=0 +fast=3
	done
	for c in "ecs +chip=8" "m1 +chipmem=1"; do
		leg ${c%% *}    PASS 2 0 +chip8m=1 ${c#* }
		leg ${c%% *}_z2 PASS 3 0 +chip8m=1 ${c#* } +fast=3
	done
fi
[ $rc = 0 ] && echo "=== CHIP8M PROGRAM OK" || echo "=== CHIP8M PROGRAM FAILED"
exit $rc
