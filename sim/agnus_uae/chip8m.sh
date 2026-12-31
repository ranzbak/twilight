#!/usr/bin/env bash
# chip8m.sh [uae|sim|cmp]: chip8m.s, all DMA above 2 MB and over the borders, on UAE with 8 MB of chip RAM and on our chipset with the option on.  As control the same
# program below 2 MB (UAE with 2 MB, our option off): what differs there is not the 8 MB's doing.  FMODE 0 and 3.  Without an argument uae and sim; cmp: the comparison alone.
# The simulation is sim/kick's with the AP68080 and CHIP8M=1.  In the environment: as in run.sh, and KICK=<binary>, J=<simulations at a time> (2),
# FAULT='<file> <sed command>': a fault planted in a file of rtl/minimig, as in run.sh; give KICK another name then.
set -euo pipefail
i=0
cd "$(dirname "$0")"
K=${KICK:-build/kick_c8} D=build/chip8m; mkdir -p $D
[ $# = 0 ] && set -- uae sim
for low in 0 1; do for fm in 0 3; do
	n=$D/$([ $low = 1 ] && echo low || echo high)$fm
	"${VASM:-/opt/vbcc/bin/vasmm68k_mot}" -quiet -Fbin -m68000 -no-opt -DLOW=$low -DFM=$fm -o $n.bin chip8m.s
	"${VASM:-/opt/vbcc/bin/vasmm68k_mot}" -quiet -Fbin -m68000 -no-opt -o build/loader.bin loader.s
	python3 -I - build/loader.bin $n.bin $n.rom <<-'P'
		import struct, sys
		rom, prog = (open(f, 'rb').read() for f in sys.argv[1:3])
		rom = rom[:-4] + struct.pack('>I', len(prog)) + prog
		open(sys.argv[3], 'wb').write(rom.ljust(0x7FFF0, b'\0') + struct.pack('>8H', *range(24, 32)))
	P
done; done
for what; do case $what in
uae)	for n in high0 high3 low0 low3; do
		m=$([[ $n == low* ]] && echo 2048 || echo 8192)
		./uae.py A1200 $D/$n.rom $D/$n.uae -c "chip_memory = $m" -c 'fast_memory = 0' ${PNG:+-p "$D/$n.png"}
		./uae.py A1200 $D/$n.rom $D/$n.fast -c "chip_memory = $m" -c 'fast_memory = 0' -c 'uae_cpu_model = 68000'
		# UAE writes down the whole pointer; its memory takes the bits below the chip RAM's size (memory.cpp, chipmem_agnus_wget)
		python3 -I - $D/$n.uae $D/$n.fast $m <<-'P'
			import sys
			for f in sys.argv[1:3]:
			    l = [x.split() for x in open(f)]
			    for w in l: w[5] = f'{int(w[5], 16) & int(sys.argv[3]) * 1024 - 1:06x}'
			    open(f, 'w').writelines(' '.join(w) + '\n' for w in l)
		P
		echo "$n: UAE with another CPU: $(python3 -I compare.py --cpu $D/$n.uae $D/$n.fast)"
	done ;;
sim)	[ -x "$K" ] || { E=$PWD/tap.sv
		if [ -n "${FAULT:-}" ]; then
			f=${FAULT%% *}; sed -e "${FAULT#* }" "../../rtl/minimig/$f.v" > "build/$f.v"; E="$E $PWD/build/$f.v"
			! cmp -s "build/$f.v" "../../rtl/minimig/$f.v" || { echo "chip8m.sh: FAULT changed nothing"; exit 1; }
		fi
		EXTRA=$E ../kick/run.sh AP080=1 CHIP8M=1 RUN=0; cp ../kick/build/ap080_1_ddr3_0_t1_c8/obj/kick "$K"; }
	for n in high0 high3 low0 low3; do
		"$K" +rom=$D/$n.rom +ring=/dev/null +chip=24 +chip8m=$([[ $n == low* ]] && echo 0 || echo 1) +dma=$D/$n.our +w_total=1000 > $D/$n.log 2>&1 &
		(( ++i % ${J:-2} )) || wait
	done; wait ;;&
sim|cmp) for n in high0 high3 low0 low3; do
		echo "$n"; python3 -I compare.py ${V:-} $D/$n.uae $D/$n.our || true
		# the list of blits, before the frames that compare.py looks at: every slot in its order
		python3 -I - $D/$n.uae $D/$n.our <<-'P' || true
			import sys
			a, b = ([l.split()[4:] for l in open(f) if l.split()[3:4] in (['BLT'], ['blt'])] for f in sys.argv[1:])
			n = min(len(a), len(b)); bad = [i for i in range(n) if a[i] != b[i]]
			print(f'  all blits from the start on: {n} slots, {len(bad)} not alike' + (f', first {bad[0]}: {" ".join(a[bad[0]])} here {" ".join(b[bad[0]])}' if bad else ''))
		P
	done
	# our own two records, engine by engine: the same slots, at the same distance from the border, whatever UAE does
	for f in 0 3; do python3 -I - $D/high$f.our $D/low$f.our <<-'P' || true
			import sys
			X = [(0x200000, 0x100000), (0x400000, 0x140000), (0x600000, 0x180000), (0x800000, 0x200000)]
			def low(a):
			    for h, l in X:
			        if -0x11000 <= a - h < 0x20000: return a - h + l & 0x1FFFFF
			    return a
			h, l = ([x.split() for x in open(f) if x[0] != 'e'] for f in sys.argv[1:])
			bad = [(a, b) for a, b in zip(h, l) if a[:5] != b[:5] or f'{low(int(a[5], 16)):06x}' != b[5]]
			print(f'above and below 2 MB: {len(h)} and {len(l)} slots, {len(bad)} not alike' + (f', first {" ".join(bad[0][0])} and {" ".join(bad[0][1])}' if bad else ''))
		P
	done ;;
esac; done
