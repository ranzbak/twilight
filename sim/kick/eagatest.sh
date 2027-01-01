#!/usr/bin/env bash
# eagatest.sh [leg]...: amiga_sw/EagaTest's pictures, registers and flips on the whole machine (eagatest.c), every pixel compared with the PC's own (look.py).
# Legs: 1 formats, over a P96 screen, the pointer; 2 flips; 4 sizes 1 to 10; 8 sizes 11 to 21; 16 the flip in the RTG driver's raster of 480 and of 360 lines; 64 the
# Copper's part; 192 without FMODE bit 4, where nothing may change (48: as
# EagaTest 0.1 laid it out, not one of the usual legs: it must FAIL).  "look" before them: only compare the pictures that are there.
# 256, 1024 and 2048 pictures in chip RAM (S08), 768 and 1536 with 8 MB of it: with ECHIP=1 in the environment, which builds EAGA_CHIP in
# CORE080=<core with EXT_SCREEN>, or vm_lib/AP68080.  A machine without the m68k compiler (the VM) takes the ROM from vm_lib/: make it here first, `ROMONLY=1 ./eagatest.sh`.
set -uo pipefail
cd "$(dirname "$0")"
A="AP080=1 DDR3=1 HONIG=1 COH=1 ECOH=1 NATTY=1 ROM=eagatest"; [ "${ECHIP:-0}" = 0 ] || A="$A ECHIP=1 CHIP8M=1 L2=0 WC=0"
mkdir -p build/eagatest
[ -z "${ROMONLY:-}" ] || { mkdir -p build/rom; ./run.sh $A BUILD=0 RUN=0; exit; }
gcc -std=gnu11 -O2 ../../amiga_sw/EagaTest/host.c ../../amiga_sw/EagaTest/pic.c -o build/eagatest/host || exit 1
declare -A N=([1]=16 [2]=16 [4]=10 [8]=11 [16]=12 [48]=12 [64]=4 [192]=0 [256]=6 [768]=6 [1024]=9 [1536]=12 [2048]=4)
only=; [ "${1:-}" != look ] || { only=1; shift; }
[ $# -gt 0 ] || set -- 1 2 4 8 16 64 192
if [ -z "$only" ]; then
	./run.sh $A RUN=0 || exit 1
	for l in "$@"; do
		mkdir -p build/eagatest/"$l"; rm -f build/eagatest/"$l"/shot_*.ppm
		./run.sh $A BUILD=0 TAG=eagatest_$l +param=$l $([ $((l & 512)) = 0 ] || echo +chip8m=1) +shots=build/eagatest/$l +fast=3 +slow=3 +turbo=3 +w_total=9000 +beat=300 > build/eagatest/$l.log 2>&1 &
	done
	wait
fi
r=0
for l in "$@"; do
	grep "^KICK\|clk_114 cycles" build/eagatest/$l.log
	grep -q "^KICK PASS" build/eagatest/$l.log || r=1
	python3 -I ../../amiga_sw/EagaTest/look.py build/eagatest/host build/eagatest/$l ${N[$l]} || r=1
done
[ $r = 0 ] && echo "EAGATEST PASS" || { echo "EAGATEST FAIL"; exit 1; }
