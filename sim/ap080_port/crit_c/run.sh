#!/usr/bin/env bash
# run.sh build <name> [<fault>=<file>=<sed> ..]   one machine from POST, LINE64, LINEW, B2B (1) in the environment; a fault is planted in a copy: FILE is fast, seq, tg, biu, dcache
# run.sh run <name> <first> <last> [<ops>] [+plusargs]   random programs (gen.py); P=<jobs>
# The critic's bench of DDR3_LINEW: gen.py, crit.svh.  The same needs as ../run.sh.
set -euo pipefail
cd "$(dirname "$0")"; R=$(cd ../../.. && pwd) C=$R/lib/AP68080 VASM=${VASM:-/opt/vbcc/bin/vasmm68k_mot}; mkdir -p build
if [ "$1" = build ]; then
	n=$2; shift 2; B=build/$n; mkdir -p $B
	fast=$R/rtl/ddr3/ddr3_fastram.v seq=$R/rtl/soc/ap040_ram_seq.vhd tg=$R/rtl/soc/TG68K.vhd biu=$C/rtl/ap68080_biu.sv dcache=$C/rtl/ap68080_dcache.sv
	for m; do f=${m%%=*}; s=${m#*=}; o=$B/$(basename "${!f}"); sed "$s" "${!f}" > $o; ! cmp -s "${!f}" $o || { echo "$n: the edit found nothing"; exit 1; }; declare "$f=$o"; done
	python3 -I mk.py ../tb_ap080_port.sv crit.svh $B/tb.sv; python3 -I rules.py ../store_rules.sv $B/store_rules.sv
	ghdl --synth --std=08 -fsynopsys --out=verilog -gap080=1 -gcpu_clk_ratio=1 -gap040_free_core=1 -gap040_has_mmu=0 -gz3ram_stripe=8 -gz3ram3_size_log2=27 -gddr3_extra_boards=3 -ghonig=1 \
		-gddr_post=${POST:-1} -gddr_line64=${LINE64:-1} -gddr_linew=${LINEW:-1} "$seq" $R/rtl/akiko/cornerturn.vhd $R/rtl/akiko/akiko.vhd "$tg" -e TG68K > $B/tg68k.v 2> $B/ghdl.log || { tail $B/ghdl.log; exit 1; }
	CORE=$(cd "$C" && for f in $(bash tools/rtl_files.sh); do echo "$C/$f"; done | sed "s|.*/ap68080_biu.sv$|$biu|;s|.*/ap68080_dcache.sv$|$dcache|")
	L=$R/vm_lib/AP68040/rtl; [ -f $L/ap040_bus16_adapter.v ] || L=$R/lib/AP68040/rtl
	verilator --binary --timing -j ${JOBS:-3} -O3 -Wno-fatal -Wno-lint -Wno-style --top-module tb_ap080_port -GPOST=${POST:-1} -GLINE64=${LINE64:-1} -GLINEW=${LINEW:-1} --Mdir $B/obj -o tb -I$C/rtl -I$C/rtl/fpu -I$C/rtl/gen -CFLAGS -O1 \
		+define+CORE_LONG_LINE=${LINE64:-1} +define+CORE_LINE_WB=${LINEW:-1} +define+CORE_STORE_B2B=${B2B:-1} +define+HONIG_COH +define+EAGA_COH +define+AP080_CHIP8M +define+AP080_V20 +define+CORE_MAP +define+NATTY_COH \
		$R/rtl/honig/honig_regs.v $R/rtl/eaga/eaga_prog.v $CORE $R/rtl/soc/ap68080_minimig.sv $L/ap040_bus16_adapter.v $B/tg68k.v "$fast" $R/rtl/ddr3/ddr3_sched.v $B/store_rules.sv ../tg68k_rules.sv $B/tb.sv \
		> $B/build.log 2>&1 || { grep -A3 "%Error\|error:" $B/build.log | head -20; echo "$n: does not build"; exit 1; }
	exit 0
fi
n=$2 a=$3 b=$4 ops=${5:-3000}; shift 5 || shift $#
rm -f build/$n/r$T.*.log build/$n/sum$T.*
export VASM n ops C PL="$*" T=${T:-}; mkdir -p build/p
seq $a $b | xargs -P ${P:-4} -I{} bash -c 's={}; p=build/p/$s.$ops; exec 7> $p.lock; flock 7
	[ -s $p.hex ] || { python3 -I gen.py $s $ops $p && $VASM -quiet -Fbin -m68040 -no-opt -o $p.bin $p.s && python3 $C/tb/bin2hex.py $p.bin $p.tmp && mv $p.tmp $p.hex; }; exec 7>&-
	l=build/$n/r$T.$s.log; build/$n/obj/tb +prog=$p.hex +exp=$p.exp +turbo=1 +timeout=20000000 +verilator+seed+$s $PL > $l 2>&1; grep -q "^AP080 PORT: PASS" $l && grep -q "^CRIT memory" $l || echo "seed $s: FAIL $(grep -m1 "RULE\|^test\|ERROR\|time limit\|rror" $l)"
	grep -h "^CRIT\|blocks written" $l >> build/$n/sum$T.$s' 
c=$(grep -l "^AP080 PORT: PASS" build/$n/r$T.*.log | wc -l)
echo "$n$T: $c of $((b - a + 1)) pass [$PL]"; cat build/$n/sum$T.* 2>/dev/null | awk '/blocks written/ {w += $1; r += $7; q += $10} /^CRIT mem/ {m += $3; i += $6} /^CRIT sound/ {k += $3; if ($7+0 > am) am = $7; if ($14+0 > fm) fm = $14; o += $(NF-2)} /^CRIT blit/ {bl += $3; if ($7+0 > bm) bm = $7; bo += $(NF-2)} /lw_on up/ {if ($5+0 > lo) lo = $5; if ($NF+0 > un) un = $NF}
	END {printf "   %d blocks, %d lines refused, %d clocks with a store behind; %d bytes compared, %d interrupts; sound %d questions, answer %d, fence %d, over 150: %d; blits %d, fence %d, over 400: %d; lw_on %d, unsent %d\n", w, r, q, m, i, k, am, fm, o, bl, bm, bo, lo, un}'; rm -f build/$n/sum$T.*
