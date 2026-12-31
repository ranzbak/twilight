#!/usr/bin/env bash
# run.sh build                          the loader, and sim/kick's whole chipset with tap.sv in it
# run.sh uae <A500|A500+|A1200> <adf>...  the DMA record of each program on UAE, twice: with the machine's own CPU and with the other one (68000 or 68020); says "cpu"
#                                       when the other engines' slots depend on it (left out of the comparison) and "ok" when not
# run.sh sim <A500|A500+|A1200> <adf>...  the record on our chipset in simulation (about a minute each) and the comparison
# FAULT='<file> <sed command>' KICK=build/kick_fault run.sh build     the same with a fault planted in an Agnus file (a line of ../agnus_ab/mutants.txt; not agnus_copper)
# Records and logs in build/<machine>/; results are printed, one block for each program.  In the environment: UAE (uae.py), KICK=<binary> another build,
# SIM=<command> that starts a simulation (a queue), V=-v the slots that differ.
set -euo pipefail
cd "$(dirname "$0")"
K=${KICK:-build/kick}
what=${1:-}; [ $# = 0 ] || shift
if [ "$what" = build ]; then
	mkdir -p build
	"${VASM:-/opt/vbcc/bin/vasmm68k_mot}" -quiet -Fbin -m68000 -no-opt -o build/loader.bin loader.s
	[ "${1:-}" = loader ] && exit
	if [ -n "${FAULT:-}" ]; then
		f=${FAULT%% *}; sed -e "${FAULT#* }" "../../rtl/minimig/$f.v" > "build/$f.v"; EXTRA="${EXTRA:-} $PWD/build/$f.v"
		! cmp -s "build/$f.v" "../../rtl/minimig/$f.v" || { echo "run.sh: FAULT changed nothing"; exit 1; }
	fi
	EXTRA="$PWD/tap.sv ${EXTRA:-}" ../kick/run.sh RUN=0
	cp ../kick/build/ap080_0_ddr3_0_t1/obj/kick "$K.new"; mv "$K.new" "$K"; exit
fi
m=${1:?machine}; shift
case $m in A500) chip=0 other=68020;; A500+) chip=8 other=68020;; A1200) chip=24 other=68000;; *) sed -n '2,12s/^# //p' "$0"; exit 2;; esac
D=build/$m; mkdir -p "$D"
for a; do
	n=$(basename "$a" .adf); o=$D/$n
	python3 -I mkrom.py build/loader.bin "$a" "$o.rom" || { echo "$n: skipped"; continue; }
	case $what in
	uae)	[ -s "$o.uae" ] || ./uae.py "$m" "$o.rom" "$o.uae" ${PNG:+-p "$o.png"} || { echo "$n: no record"; continue; }
		./uae.py "$m" "$o.rom" "$o.fast" -c "uae_cpu_model = $other" || { echo "$n: no record"; continue; }
		python3 -I compare.py --cpu "$o.uae" "$o.fast" | sed "s/^/$n: /"; rm "$o.fast" ;;
	sim)	${SIM:-} "$K" +rom="$o.rom" +ring="$o.ring" +chip=$chip +dma="$o.our" +w_total=1000 > "$o.log" 2>&1 || true
		echo "$n"; python3 -I compare.py ${V:-} "$o.uae" "$o.our" || true ;;
	*)	exit 2 ;;
	esac
done
