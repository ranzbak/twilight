#!/usr/bin/env bash
# run.sh build                             the loader, and Agnus with Denise as a program (seconds)
# run.sh uae <A500|A500+|A1200> <adf>...   the picture of each program on UAE, its DMA record, and the state that "sim" goes on from
# run.sh sim <A500|A500+|A1200> <adf>...   our picture (seconds each) and the comparison
# FAULT='<file> <sed command>' BIN=build/chips_fault run.sh build     the same with a fault planted in a copy of a Denise or Agnus file (faults.sh)
# CHIPSET_LUTRAM=1 run.sh build            Denise with its registers in LUT RAM (F01)
# (STATIC=1 MARCH=x86-64-v3 for a binary that is built on another machine)
# Results in $OUT/<machine>/<program>.*  In the environment: UAE=<the FS-UAE with uae_pic.patch>, OUT, BIN=<binary>, SIM=<command> that starts UAE and the build (a queue).
set -euo pipefail
cd "$(dirname "$0")"
A=../agnus_uae M=../../rtl/minimig BIN=${BIN:-build/chips} OUT=${OUT:-build}
export UAE=${UAE:-$HOME/.cache/g04/fsuae/fs-uae}
what=${1:-}; [ $# = 0 ] || shift
if [ "$what" = build ]; then
	B=$BIN.d; rm -rf "$B"; mkdir -p "$B"; cp $M/agnus*.v $M/denise*.v "$B/"
	[ "${CHIPSET_LUTRAM:-0}" = 0 ] || sed -i 's/CHIPSET_LUTRAM = 0/CHIPSET_LUTRAM = 1/' "$B"/denise*.v
	"${VASM:-/opt/vbcc/bin/vasmm68k_mot}" -quiet -Fbin -m68000 -no-opt -o build/loader.bin $A/loader.s
	# as in sim/agnus_ab/run.sh: hardware sees "<=" here
	sed -E -i 's/^(\s+(copjmp1|copjmp2|strobe1|strobe2|strobe)) = /\1 <= /' "$B/agnus_copper.v"
	if [ -n "${FAULT:-}" ]; then
		f=${FAULT%% *}; cp "$B/$f.v" "$B/was"; sed -E -i -e "${FAULT#* }" "$B/$f.v"
		! cmp -s "$B/$f.v" "$B/was" || { echo "run.sh: FAULT changed nothing"; exit 1; }
	fi
	${SIM:-} verilator --cc --exe --build -j 2 --top-module chips --Mdir "$B/obj" -o chips -O3 --x-assign fast --x-initial fast --no-timing \
		-Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-STMTDLY -Werror-IMPLICIT -CFLAGS "-I$PWD" ${STATIC:+-LDFLAGS -static} -MAKEFLAGS "OPT_FAST='-O2 -march=${MARCH:-native}' OPT_SLOW=-O0" \
		../agnus_ab/ab.vlt chips.sv pic.sv "$B"/agnus*.v "$B"/denise*.v ../../rtl/sdram/dpram_inf_generic.v chips.cpp pic.cpp > "$B/log" 2>&1 || { grep -A4 "%Error\|error:" "$B/log" | head -40; exit 1; }
	cp "$B/obj/chips" "$BIN.new"; mv "$BIN.new" "$BIN"; exit
fi
m=${1:?machine}; shift
case $m in A500|A500+|A1200) ;; *) sed -n '2,10s/^# //p' "$0"; exit 2;; esac
D=$OUT/$m; mkdir -p "$D"
for a; do
	n=$(basename "$a" .adf); o=$D/$n
	case $what in
	uae)	python3 -I $A/mkrom.py build/loader.bin "$a" "$o.rom" || { echo "$n: skipped"; continue; }
		[ -s "$o.uae" ] || G04_OUT=$(realpath -m "$o") ${SIM:-} $A/uae.py "$m" "$o.rom" "$o.uae" -t 102 -c "uae_gfx_resolution = superhires" || { echo "$n: no record"; continue; } ;;
	sim)	"$BIN" "$o" "$o" "$m" > "$o.clx" || { echo "$n: ended with $?"; continue; }
		python3 -I picture.py "$o" ${V:-} || true ;;
	*)	exit 2 ;;
	esac
done
