#!/usr/bin/env bash
#-----------------------------------------------------------------------------
# sim/ap080_port -- the AP68080 (lib/AP68080) behind rtl/soc/ap68080_minimig.sv
# in the real rtl/soc/TG68K.vhd (ap080 = 1, cpu_clk_ratio = 1), GHDL's Verilog
# of it under Verilator, on models of the SDRAM port and of the chipset bus,
# and on the real ddr3_fastram and ddr3_sched (tb_ap080_port.sv).
#
#   sdram    the core's t_skel through the SDRAM unit port:        must PASS
#   chip16   the same through the 7 MHz bus and 16-bit adapter:    must PASS
#   chip32   the same, long words in one chipset cycle:            must PASS
#   ddr3     t_port: data and code on the DDR3 ports, line bursts: must PASS
#   mixed    t_port, code on the 7 MHz bus, data on the DDR3:      must PASS
#   honig    t_honig: the span unit's registers (TG68K.vhd honig = 1),
#            code on the SDRAM and on the 7 MHz bus:              must PASS
#   eaga     t_eaga: the EAGA screen's registers (eaga = 1), both
#            ways; eagahon: t_honig with eaga = 1 as well:        must PASS
#   board    (also alone: LEGS=board) t_board: the image's memory map, a
#            store where no board is reaches none:                must PASS
#   mut_bd   the card at every 128 MB, as it was until 2027-01-01: MUST FAIL
#   mut_eg   Akiko not told whose address it gets:                MUST FAIL
#   hi32, hi16, hi_sd   t_chip8m: $200000-$7FFFFF as chip RAM (chip8m), code
#            on the chipset bus and on the SDRAM:                 must PASS
#   code32, code16, code_sd   t_c8code: code in that memory, over the
#            2 MB borders, written over by the CPU; not too many
#            chipset cycles, if the core has the port chip8m:      must PASS
#   mut_c8   that port tied to 0: right, but not cached, code32    MUST FAIL
#   mut_hi   TG68K.vhd's sel_chip without it (hi32: no long word
#            goes out in one cycle):                              MUST FAIL
#   mut_mg, mut_dma   its accesses on the chipset too, and its busy not in
#            $DFF002                                              MUST FAIL
#   mut_ph   clkena_r decided on every clock instead of every other one,
#            chip16:                                               MUST FAIL
#   mut_line   the core's line reads not marked as such, ddr3:     MUST FAIL
#   mut_req    the 16-bit adapter without x_req_q; mut_fresh:
#            q_req without x_fresh, chip32: tg68k_rules.sv      MUST FAIL
#   mut_addr   the check that TG68K.vhd's `addr` moves only after ena7WRreg
#              (what cpu_r1.xdc rests on), given the wrong strobe:  MUST FAIL
#
#   post     (LEGS=post: only these) DDR3_POST = 1: t_port; rnd_store.py's
#            random stores and reads, alone and beside a screen and a unit on
#            the DDR3; far: each to other 16 bytes; the CPU reset at any time,
#            by a memory that is held up (+stall).  rnd0: with 0: must PASS
#   rules    store_rules.sv itself: 0 to 2 quiet, 3 to 6 must complain
#   line     (with them) DDR3_LINE64 = 1, alone (p2) and with DDR3_POST (p3):
#            the same; hard: the board's reset too, in the middle of a line
#            rate: t_rate, what stores and lines cost, p0 to p3
#   push, fence   (with a core that has LINE_WB) t_push: long pushes; fence: no fence of Natty's or the blitter's waits longer than 250
#            clocks beside them (300 without line writes: three waits for a busy DDR3, 286 seen);  wfair: room for a line's blocks while one waits:    MUST FAIL
#   xpend    Natty's wait for the stores without the one in the sequencer;
#   xidle    the fence without the combine buffer;  xrst: a reset that does
#            not wait for the store in the sequencer;  xread, xline: the combine
#            buffer not written before a read, a line read;  xsame: a store to
#            another 16 bytes put into it, xhiadr: to the same place in another board;  xoldbe, xbeold: only the last store's bytes
#            of the buffer written, those of the line before too (SEEDS=<n>: random programs a leg, 3):
#                                                              MUST FAIL
#
# B2B=1 in the environment: all of it with the core's STORE_B2B.
# Needs GHDL 5, Verilator 5, vasmm68k_mot (VASM=...), lib/AP68080 and
# lib/AP68040's 16-bit adapter (LIB040=<dir>, default lib/AP68040/rtl, else the
# copy tools/vivado/image_080.sh prep makes).  About two minutes.
#-----------------------------------------------------------------------------
set -euo pipefail
cd "$(dirname "$0")"
R=$(cd ../.. && pwd) C=$R/lib/AP68080
VASM=${VASM:-/opt/vbcc/bin/vasmm68k_mot}
LIB040=${LIB040:-$R/lib/AP68040/rtl}
[ -f "$LIB040/ap040_bus16_adapter.v" ] || LIB040=$R/project_1/vm_lib/AP68040/rtl
[ -f "$LIB040/ap040_bus16_adapter.v" ] || LIB040=$R/vm_lib/AP68040/rtl
mkdir -p build
for t in "$C/tb/asm/t_skel.s" asm/t_port.s asm/t_honig.s asm/t_eaga.s asm/t_chip8m.s asm/t_c8code.s asm/t_board.s; do
	b=build/$(basename "$t" .s)
	"$VASM" -quiet -Fbin -m68040 -no-opt -L "$b.lst" -o "$b.bin" "$t"
	python3 "$C/tb/bin2hex.py" "$b.bin" "$b.hex"
done
synth() { # TG68K.vhd, Verilog, more generics
	ghdl --synth --std=08 -fsynopsys --out=verilog -gap080=1 -gcpu_clk_ratio=1 -gap040_free_core=1 -gap040_has_mmu=0 -gz3ram_stripe=8 ${3:-} \
		"${SEQ:-$R/rtl/soc/ap040_ram_seq.vhd}" "$R/rtl/akiko/cornerturn.vhd" "$R/rtl/akiko/akiko.vhd" "$1" -e TG68K \
		> "$2" 2> build/ghdl.log || { tail build/ghdl.log; exit 1; }
}
synth "$R/rtl/soc/TG68K.vhd" build/tg68k.v
CORE=$(cd "$C" && for f in $(bash tools/rtl_files.sh); do echo "$C/$f"; done)
COH="$(grep -q EXT_WRITER "$C/rtl/ap68080.sv" && echo +define+HONIG_COH || true) $(grep -q EXT_SCREEN "$C/rtl/ap68080.sv" && echo +define+EAGA_COH || true) $(grep -qw chip8m "$C/rtl/ap68080.sv" && echo +define+AP080_CHIP8M || true) $(grep -q ipl_v20 "$C/rtl/ap68080.sv" && echo +define+AP080_V20 || true) $(grep -q EXT_MAP "$C/rtl/ap68080.sv" && echo +define+CORE_MAP +define+NATTY_COH || true)"      # a core with the ports for a unit behind its cache gets them connected
build() { # name, tg68k.v, wrapper; POST, LINE64, LINEW, FAST, SCHED and BIU (another ddr3_fastram.v, ddr3_sched.v, ap68080_biu.sv) in the environment
	local L64=; ! grep -qw LONG_LINE "$C/rtl/ap68080.sv" || L64=+define+CORE_LONG_LINE=${LINE64:-0}
	! grep -qw LINE_WB "$C/rtl/ap68080.sv" || L64="$L64 +define+CORE_LINE_WB=${LINEW:-0}"
	[ "${B2B:-0}" = 0 ] || { grep -qw STORE_B2B "$C/rtl/ap68080.sv" || { echo "run.sh: B2B=1 needs a core with STORE_B2B"; exit 1; }; L64="$L64 +define+CORE_STORE_B2B=1"; }
	verilator --binary --timing -j "${JOBS:-2}" -O3 -Wno-fatal -Werror-PINMISSING -Werror-IMPLICIT \
		-Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-UNUSEDSIGNAL -Wno-PINCONNECTEMPTY -Wno-DECLFILENAME \
		--top-module tb_ap080_port -GPOST="${POST:-0}" -GLINE64="${LINE64:-0}" -GLINEW="${LINEW:-0}" $L64 --Mdir "build/obj_$1" -o tb -I"$C/rtl" -I"$C/rtl/fpu" -I"$C/rtl/gen" -CFLAGS -O1 $COH \
		$R/rtl/honig/honig_regs.v $R/rtl/eaga/eaga_prog.v $(sed "s|.*/ap68080_biu.sv$|${BIU:-&}|" <<< "$CORE") "$3" "$LIB040/ap040_bus16_adapter.v" "$2" ${FAST:-$R/rtl/ddr3/ddr3_fastram.v} ${SCHED:-$R/rtl/ddr3/ddr3_sched.v} \
		store_rules.sv tg68k_rules.sv tb_ap080_port.sv > "build/verilate_$1.log" 2>&1 \
		|| { grep -A3 "%Error" "build/verilate_$1.log" | head -30; exit 1; }
}
leg() { # leg, build, must, plusargs
	local n=$1 b=$2 must=$3; shift 3
	"build/obj_$b/tb" "$@" > "build/$n.log" 2>&1 || true
	local got=FAIL; grep -q "^AP080 PORT: PASS" "build/$n.log" && got=PASS
	echo "$n: $got (must $must) $(grep -h "SDRAM units" "build/$n.log")"
	[ $got = $must ] || { rc=1; head -5 "build/$n.log"; }
}
most() { [[ $COH == *CHIP8M* ]] && echo $1 || echo 0; }      # a core without the port: no limit (17,295, 33,389 and 2,774 with it; tied to 0 28,307, 55,405, ..)
rc=0
W=$R/rtl/soc/ap68080_minimig.sv
if [ "${LEGS:-all}" = all ] || [ "$LEGS" = board ]; then
	g="-grtg_ddr3=1 -gz3ram3_size_log2=27 -gddr3_extra_boards=3"
	synth "$R/rtl/soc/TG68K.vhd" build/tg68k_bd.v "$g"; build bd build/tg68k_bd.v "$W"
	for t in 0 1; do leg board$t bd PASS +prog=build/t_board.hex +board +turbo=$t; done
	if [ "${MUT:-1}" = 1 ]; then
		sed -E "s/^(\tsel_z3ram  .*)x_addr\(31 downto 24\) = X\"40\"/\1x_addr(31 downto 30) = \"01\" AND x_addr(26 downto 24) = \"000\"/" "$R/rtl/soc/TG68K.vhd" > build/TG68K_bd.vhd
		cmp -s "$R/rtl/soc/TG68K.vhd" build/TG68K_bd.vhd && { echo "mut_bd: the edit found nothing"; exit 1; }
		synth build/TG68K_bd.vhd build/tg68k_xbd.v "$g"; build xbd build/tg68k_xbd.v "$W"
		leg mut_bd xbd FAIL +prog=build/t_board.hex +board +turbo=1 +timeout=3000000
	fi
	[ "${LEGS:-all}" = all ] || { [ $rc = 0 ] && echo "=== AP080 PORT BENCH OK" || echo "=== AP080 PORT BENCH FAILED"; exit $rc; }
fi
if [ "${LEGS:-all}" = all ] || [ "$LEGS" = post ]; then
	SEEDS=${SEEDS:-3}
	"$VASM" -quiet -Fbin -m68040 -no-opt -o build/t_rate.bin asm/t_rate.s; python3 "$C/tb/bin2hex.py" build/t_rate.bin build/t_rate.hex
	"$VASM" -quiet -Fbin -m68040 -no-opt -o build/t_push.bin asm/t_push.s; python3 "$C/tb/bin2hex.py" build/t_push.bin build/t_push.hex
	for s in $(seq $SEEDS); do for f in rnd far; do python3 rnd_store.py $s 6000 $f > build/$f$s.s
		"$VASM" -quiet -Fbin -m68040 -no-opt -o build/$f$s.bin build/$f$s.s; python3 "$C/tb/bin2hex.py" build/$f$s.bin build/$f$s.hex; done; done
	"$VASM" -quiet -Fbin -m68040 -no-opt -o build/lrst1.bin asm/t_lrst.s; python3 "$C/tb/bin2hex.py" build/lrst1.bin build/lrst1.hex; cp build/lrst1.hex build/lrst2.hex
	rnd() { # leg, build, must, plusargs: every program; one that fails is enough for a mutant
		local n=$1 b=$2 must=$3 s got=PASS; shift 3
		for s in $(seq $SEEDS); do "build/obj_$b/tb" +prog=build/${P:-rnd}$s.hex +turbo=1 +verilator+seed+$s "$@" > build/$n$s.log 2>&1 || true
			grep -q "^AP080 PORT: PASS" build/$n$s.log || { got=FAIL; break; }; done
		echo "$n: $got (must $must) $(grep -h "RULE\|^test\|ERROR" build/$n$s.log | head -n 1)$([ $got = FAIL ] || grep -h "store rules\|held up\|with their line" build/$n$s.log | paste -sd " ")"
		[ $got = $must ] || rc=1
	}
	BOARDS="-gz3ram3_size_log2=27 -gddr3_extra_boards=3"     # 128, 64, 32 and 16 MB
	synth "$R/rtl/soc/TG68K.vhd" build/tg68k_p0.v "$BOARDS -ghonig=1"
	synth "$R/rtl/soc/TG68K.vhd" build/tg68k_p1.v "$BOARDS -ghonig=1 -gddr_post=1"
	POST=0 build p0 build/tg68k_p0.v "$W"
	POST=1 build p1 build/tg68k_p1.v "$W"
	verilator --binary --timing -Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC --top-module tb_store_rules --Mdir build/obj_rules -o tb store_rules.sv tb_store_rules.sv > build/verilate_rules.log 2>&1 || { grep -A3 "%Error" build/verilate_rules.log; exit 1; }
	for i in 0 1 2 3 4 5 6; do got=FAIL; build/obj_rules/tb +case=$i > build/rules$i.log 2>&1 && grep -q "RULES QUIET" build/rules$i.log && got=PASS
		must=$([ $i -lt 3 ] && echo PASS || echo FAIL); echo "rules$i: $got (must $must) $(grep -h RULE build/rules$i.log | head -n 1)"; [ $got = $must ] || rc=1; done
	COMB=$(grep -qw LONG_LINE "$C/rtl/ap68080.sv" && echo 0 1 2 3 || echo 0 1)       # (an older core: without LINE64)
	if [ "$COMB" != "0 1" ]; then
		synth "$R/rtl/soc/TG68K.vhd" build/tg68k_p2.v "$BOARDS -ghonig=1 -gddr_line64=1"
		synth "$R/rtl/soc/TG68K.vhd" build/tg68k_p3.v "$BOARDS -ghonig=1 -gddr_post=1 -gddr_line64=1"
		LINE64=1 build p2 build/tg68k_p2.v "$W"
		POST=1 LINE64=1 build p3 build/tg68k_p3.v "$W"
	fi
	LP="2 3"
	if grep -qw LINE_WB "$C/rtl/ap68080.sv"; then
		COMB="$COMB 4 7"; LP="$LP 4 7"
		synth "$R/rtl/soc/TG68K.vhd" build/tg68k_p4.v "$BOARDS -ghonig=1 -gddr_linew=1"
		synth "$R/rtl/soc/TG68K.vhd" build/tg68k_p7.v "$BOARDS -ghonig=1 -gddr_post=1 -gddr_line64=1 -gddr_linew=1"
		LINEW=1 build p4 build/tg68k_p4.v "$W"
		POST=1 LINE64=1 LINEW=1 build p7 build/tg68k_p7.v "$W"
	fi
	push() { echo "   clocks for 1024 lines of one dirty block, of four: $(cat build/{push,fence}$1.log 2>/dev/null | awk '/^mark [13]:/ {printf "%s ", $3}') $(grep -h fences build/fence$1.log 2>/dev/null)"; }
	lw() { [ $p -lt 4 ] || echo +minlw=${1:-100}; }          # (the legs that have to write lines)
	for p in $COMB; do for a in "" +scan; do
		leg rate$p$a p$p PASS +prog=build/t_rate.hex +turbo=1 $a
		awk '/^mark/ {k = $2 + 0; if (k == 10 || k >= 13) m = m " " int($3 / 102.4) / 10} END {print "   clocks a store; a line read, .. and written, .. with four dirty blocks out, a store that does so, a read with one block out:" m}' build/rate$p$a.log
	done; done
	leg post_port p1 PASS +prog=build/t_port.hex +turbo=1 +minline=100
	leg post_mix  p1 PASS +prog=build/t_port.hex +turbo=0 +aga=0 +minline=100
	[ "$COMB" = "0 1" ] || for p in $LP; do
		leg line_port$p p$p PASS +prog=build/t_port.hex +turbo=1 +minline=100
		leg line_mix$p  p$p PASS +prog=build/t_port.hex +turbo=0 +aga=0 +minline=100
		leg line_sd$p   p$p PASS +prog=build/t_skel.hex +turbo=1
		rnd rnd$p     p$p PASS $(lw)
		rnd rnd${p}load p$p PASS +scan +eng
		P=far rnd far$p     p$p PASS +scan +eng $(lw)
		P=far rnd rnd${p}rst p$p PASS +resets=200 +eng +stall
		P=lrst SEEDS=2 rnd line_rst$p p$p PASS +resets=60 +eng +stall +hard
		leg push$p p$p PASS +prog=build/t_push.hex +turbo=1 $(lw); push $p
		for a in "" "+scan +eng"; do leg fence$p${a:+load} p$p PASS +prog=build/t_push.hex +turbo=1 +fence +maxfence=$([ $p -lt 4 ] && echo 300 || echo 250) $a $(lw); push $p${a:+load}; done
		leg line_full$p p$p PASS +prog=build/t_rate.hex +turbo=1 +scan +eng +engfull +maxwait=${MAXWAIT:-95}
	done
	# a core with LONG_LINE where nothing takes 64 bytes: the SDRAM, the 7 MHz bus, 8 MB of chip RAM, the units' registers
	[ "$COMB" = "0 1" ] || for p in $LP; do
		leg ref_chip32_$p p$p PASS +prog=build/t_skel.hex +turbo=0 +aga=1
		leg ref_chip16_$p p$p PASS +prog=build/t_skel.hex +turbo=0 +aga=0
		leg ref_hi32_$p   p$p PASS +prog=build/t_chip8m.hex +chip8m +turbo=0 +aga=1 +minhi=400
		leg ref_hi16_$p   p$p PASS +prog=build/t_chip8m.hex +chip8m +turbo=0 +aga=0
		leg ref_hi_sd_$p  p$p PASS +prog=build/t_chip8m.hex +chip8m +turbo=1 +aga=1 +minhi=400
		leg ref_c8_32_$p  p$p PASS +prog=build/t_c8code.hex +chip8m +turbo=0 +aga=1 +maxchip=$(most 20000)
		leg ref_c8_16_$p  p$p PASS +prog=build/t_c8code.hex +chip8m +turbo=0 +aga=0 +maxchip=$(most 40000)
		leg ref_c8_sd_$p  p$p PASS +prog=build/t_c8code.hex +chip8m +turbo=1 +aga=1 +maxchip=$(most 4000)
		leg ref_honig_$p  p$p PASS +prog=build/t_honig.hex +honig +turbo=0 +aga=1
	done
	rnd rnd0     p0 PASS
	rnd rnd1     p1 PASS
	rnd rnd1load p1 PASS +scan +eng
	P=far rnd far1     p1 PASS +scan +eng
	P=far rnd rnd0rst  p0 PASS +resets=200 +eng +stall
	P=far rnd rnd1rst  p1 PASS +resets=200 +eng +stall
	if [ "${MUT:-1}" = 1 ]; then
		plant() { # name, file, sed: build/<name>_<file>
			sed "$3" "$2" > "build/$1_$(basename "$2")"; ! cmp -s "$2" "build/$1_$(basename "$2")" || { echo "$1: the edit found nothing"; exit 1; }; }
		F=$R/rtl/ddr3/ddr3_fastram.v
		# (the fence without wr_pend is not found: a store in the sequencer has one in ddr3_fastram before it, or is there in the
		# clock behind its answer.  Natty's own wait, natty_mem.v, does need it)
		P=far rnd xpend p1 FAIL +eng +stall +nopend
		plant xrst "$R/rtl/soc/TG68K.vhd" "s/c_rst_ack AND NOT rd_wpend/c_rst_ack/"
		synth build/xrst_TG68K.vhd build/tg68k_xrst.v "$BOARDS -ghonig=1 -gddr_post=1"; POST=1 build xrst build/tg68k_xrst.v "$W"; P=far rnd xrst xrst FAIL +resets=200 +eng +stall
		plant xidle "$F" "s/ && bstate != B_WRITE && !wc_v/ \&\& bstate != B_WRITE/"
		plant xread "$F" "s/wb_new || cache_req || line_req/wb_new || line_req/"
		plant xline "$F" "s/wb_new || cache_req || line_req/wb_new || cache_req/"
		plant xhiadr "$F" "s/wc_la == writebufferAddr\[27:4\]/wc_la[23:4] == writebufferAddr[23:4]/"
		plant xoldbe "$F" "s/(wc_v ? wc_be : 16'h0000) | wr_be/wr_be/"
		plant xbeold "$F" "s/(wc_v ? wc_be : 16'h0000) | wr_be/wc_be | wr_be/"
		plant xsame "$F" "s/(!wc_v || wc_la == writebufferAddr\[27:4\])/1'b1/"
		for m in xidle xread xline xhiadr xoldbe xbeold xsame; do FAST=build/${m}_ddr3_fastram.v POST=1 build $m build/tg68k_p1.v "$W"; rnd $m $m FAIL; done
		if [ "$COMB" != "0 1" ]; then
			T=$R/rtl/soc/TG68K.vhd Q=$R/rtl/soc/ap040_ram_seq.vhd S=$R/rtl/ddr3/ddr3_sched.v
			plant lall   "$Q" "s/nblk   <= (OTHERS => blk(0));/nblk   <= (OTHERS => '1');/"
			plant learly "$Q" "s/^\t*v1   <= '1';/& done_r <= '1';/"
			plant lburst "$T" "s/^\t*x_rdata_r <= rs_rdata;/& x_burst_r <= '1';/"
			plant lorder "$F" "s/cdc_addr\[5:4\] + 2'd1/cdc_addr[5:4] - 2'd1/"
			# (inflight cleared by the first answer, resp_valid without last_ans, shows no longer: the board's reset clears the controller too, and B_READ waits for the last answer itself)
			plant lstale "$F" "s/if (!cache_rst) ln_rd /if (1'b0) ln_rd /"
			plant lage   "$F" "s/ || more_age\[5\]//"
			plant lturn  "$S" "s/^assign p0_go_o = .*/assign p0_go_o = 2'b11;/"
			# (the critic's: ../ddr3_line64 has them too, at the ports of ddr3_fastram)
			plant lwait  "$F" "s/ \&\& !cdc_req \&\& !req_wait;/ \&\& !cdc_req;/"
			plant lkeep  "$F" "s/if (LINE64 != 0) ln_rd <= #1 1'b0;     .*//"
			plant lcarry "$F" "s/cdc_addr\[5:4\] <= #1 cdc_addr\[5:4\] + 2'd1;/cdc_addr[6:4] <= #1 cdc_addr[6:4] + 3'd1;/"
			plant lheld  "$F" "s/rl_la     <= #1 cdc_addr\[27:4\];/if (rl_la[27:6] != cdc_addr[27:6]) rl_la <= #1 cdc_addr[27:4];/"
			B=$C/rtl/ap68080_biu.sv
			plant lunc   "$B" "s/l64 <= fill \&\& left == 4'd15;/l64 <= fill;/"                      # 64 bytes for code that is not cached
			plant lshort "$B" "s/ \&\& (!l64 || left\[3:2\] == 2'd0);/;/"                             # the core stops after 16 bytes of 64
			g="$BOARDS -ghonig=1 -gddr_post=1 -gddr_line64=1"; export POST=1 LINE64=1
			for m in lall learly; do SEQ=build/${m}_ap040_ram_seq.vhd synth "$T" build/tg68k_$m.v "$g"; build $m build/tg68k_$m.v "$W"; done
			synth build/lburst_TG68K.vhd build/tg68k_lburst.v "$g"; build lburst build/tg68k_lburst.v "$W"
			for m in lorder lage; do FAST=build/${m}_ddr3_fastram.v build $m build/tg68k_p3.v "$W"; done
			for m in lstale; do POST=0 FAST=build/${m}_ddr3_fastram.v build $m build/tg68k_p2.v "$W"; done
			SCHED=build/lturn_ddr3_sched.v build lturn build/tg68k_p3.v "$W"
			for m in lwait lkeep lcarry lheld; do FAST=build/${m}_ddr3_fastram.v build $m build/tg68k_p3.v "$W"; done
			for m in lunc lshort; do BIU=build/${m}_ap68080_biu.sv build $m build/tg68k_p3.v "$W"; done
			unset POST LINE64
			for m in lwait lkeep lcarry lheld; do rnd $m $m FAIL +scan +eng; done
			leg lunc    lunc   FAIL +prog=build/t_port.hex +turbo=1 +timeout=3000000
			leg lshort  lshort FAIL +prog=build/t_port.hex +turbo=1 +timeout=3000000
			leg lall    lall   FAIL +prog=build/t_port.hex +turbo=1 +timeout=3000000
			leg learly  learly FAIL +prog=build/t_port.hex +turbo=1 +timeout=3000000
			leg lburst  lburst FAIL +prog=build/t_skel.hex +turbo=1 +timeout=3000000
			rnd lorder  lorder FAIL
			P=lrst SEEDS=2 rnd lstale lstale FAIL +resets=60 +eng +stall +hard
			leg lage    lage   FAIL +prog=build/t_rate.hex +turbo=1 +scan +eng +engfull +timeout=6000000
			leg lturn   lturn  FAIL +prog=build/t_rate.hex +turbo=1 +scan +eng +engfull +maxwait=${MAXWAIT:-95}
		fi
		if [[ $COMB == *7 ]]; then      # LINEW
			# (two terms with lw_on are a margin only, no fault without them shows: in wb_new, for the front end is idle beside an open line only with its block there and no store waiting;
			# in TG68K's rst_ack, for a whole block outlives a reset of the CPU, and the last one is whole two clocks before that comes)
			plant wfence "$F" "/^assign wr_idle/s/ \&\& !lw_on;/;/"
			plant wmix   "$F" "s/(lw_n == 2'd0 \&\& bstate == B_IDLE .*!wc_v)/lw_n == 2'd0/"
			plant wover  "$F" "s/!writebuffer_req \&\& (lw_n == 2'd1 || (/(lw_n == 2'd1 || (!writebuffer_req \&\& /"
			plant wthree "$F" "s/(lw_n == 2'd1 ||/(lw_n == 2'd1 || lw_n == 2'd2 ||/"
			plant wgap   "$F" "s/lw_gap  <= #1 3'd4;/lw_gap  <= #1 3'd1;/"
			plant wfair  "$F" "s/if (lw_req \&\& !wr_push \&\& /if (lw_req \&\& /"
			plant whalf  "$F" "s/(lw_on ? lw_full :/(lw_on ? 1'b1 :/"
			plant wfield "$Q" "s/(req = '1' AND done_r = '0') OR lw = '1' THEN/req = '1' AND done_r = '0' THEN/"
			g="$BOARDS -ghonig=1 -gddr_post=1 -gddr_line64=1 -gddr_linew=1"; export POST=1 LINE64=1 LINEW=1
			SEQ=build/wfield_ap040_ram_seq.vhd synth "$T" build/tg68k_wfield.v "$g"; build wfield build/tg68k_wfield.v "$W"
			for m in wfence wmix wover wthree wgap wfair whalf; do FAST=build/${m}_ddr3_fastram.v build $m build/tg68k_p7.v "$W"; done
			unset POST LINE64 LINEW
			for m in wfence wmix wgap whalf wfield; do rnd $m $m FAIL +scan +eng; done
			P=far rnd wover wover FAIL +scan +eng +stall
			P=far rnd wthree wthree FAIL +scan +eng +stall
			leg wfair wfair FAIL +prog=build/t_push.hex +turbo=1 +fence +maxfence=250 +scan +eng      # (without that load the fence finds its gaps: 42 clocks)
		fi
	fi
fi
if [ "${LEGS:-all}" = all ]; then
build pass build/tg68k.v "$W"
leg sdram  pass PASS +prog=build/t_skel.hex +turbo=1
leg chip32 pass PASS +prog=build/t_skel.hex +turbo=0 +aga=1
leg chip16 pass PASS +prog=build/t_skel.hex +turbo=0 +aga=0
leg ddr3   pass PASS +prog=build/t_port.hex +turbo=1 +minline=100
leg mixed  pass PASS +prog=build/t_port.hex +turbo=0 +aga=0 +minline=100
leg hi32   pass PASS +prog=build/t_chip8m.hex +chip8m +turbo=0 +aga=1 +minhi=400
leg hi16   pass PASS +prog=build/t_chip8m.hex +chip8m +turbo=0 +aga=0
leg hi_sd  pass PASS +prog=build/t_chip8m.hex +chip8m +turbo=1 +aga=1 +minhi=400
leg code32 pass PASS +prog=build/t_c8code.hex +chip8m +turbo=0 +aga=1 +maxchip=$(most 20000)
leg code16 pass PASS +prog=build/t_c8code.hex +chip8m +turbo=0 +aga=0 +maxchip=$(most 40000)
leg code_sd pass PASS +prog=build/t_c8code.hex +chip8m +turbo=1 +aga=1 +maxchip=$(most 4000)
fi
[ "${LEGS:-all}" = post ] && { [ $rc = 0 ] && echo "=== AP080 PORT BENCH OK (post)" || echo "=== AP080 PORT BENCH FAILED"; exit $rc; }
# LEGS=honig in the environment: only these
synth "$R/rtl/soc/TG68K.vhd" build/tg68k_mg.v -ghonig=1
build mg build/tg68k_mg.v "$W"
leg honig   mg PASS +prog=build/t_honig.hex +honig +turbo=1 +aga=1
leg honig16 mg PASS +prog=build/t_honig.hex +honig +turbo=0 +aga=0
synth "$R/rtl/soc/TG68K.vhd" build/tg68k_eg.v "-ghonig=1 -geaga=1"
build eg build/tg68k_eg.v "$W"
leg eaga    eg PASS +prog=build/t_eaga.hex +eaga +turbo=1 +aga=1
leg eaga16  eg PASS +prog=build/t_eaga.hex +eaga +turbo=0 +aga=0
leg eagahon eg PASS +prog=build/t_honig.hex +honig +turbo=0 +aga=1
if [ "${MUT:-1}" = 1 ]; then
	sed 's/x_a16 AND NOT x_mg;/x_a16;/' "$R/rtl/soc/TG68K.vhd" > build/TG68K_mg.vhd
	cmp -s "$R/rtl/soc/TG68K.vhd" build/TG68K_mg.vhd && { echo "mut_mg: the edit found nothing"; exit 1; }
	sed 's/ OR mg_dmaconr;/;/' "$R/rtl/soc/TG68K.vhd" > build/TG68K_dma.vhd
	cmp -s "$R/rtl/soc/TG68K.vhd" build/TG68K_dma.vhd && { echo "mut_dma: the edit found nothing"; exit 1; }
	sed 's/ak_eg      <= x_eak_r;/NULL;/' "$R/rtl/soc/TG68K.vhd" > build/TG68K_eg.vhd
	cmp -s "$R/rtl/soc/TG68K.vhd" build/TG68K_eg.vhd && { echo "mut_eg: the edit found nothing"; exit 1; }
	synth build/TG68K_eg.vhd build/tg68k_xeg.v "-ghonig=1 -geaga=1"; build xeg build/tg68k_xeg.v "$W"
	leg mut_eg xeg FAIL +prog=build/t_eaga.hex +eaga +turbo=1 +timeout=3000000
	for m in mg dma; do synth build/TG68K_$m.vhd build/tg68k_x$m.v -ghonig=1; build x$m build/tg68k_x$m.v "$W"
		leg mut_$m x$m FAIL +prog=build/t_honig.hex +honig +turbo=1 +timeout=3000000; done
fi
if [ "${MUT:-1}" = 1 ] && [ "${LEGS:-all}" = all ]; then
	sed "s/= ~cpu_ph;/= 1'b1;/" build/tg68k.v > build/tg68k_ph.v
	cmp -s build/tg68k.v build/tg68k_ph.v && { echo "mut_ph: the edit found nothing"; exit 1; }
	sed 's/\.mem_line *(mem_line)/.mem_line()/' "$W" > build/ap68080_minimig_line.sv
	cmp -s "$W" build/ap68080_minimig_line.sv && { echo "mut_line: the edit found nothing"; exit 1; }
	sed -E 's/= x_req & x_req_q;/= x_req;/' build/tg68k.v > build/tg68k_req.v
	cmp -s build/tg68k.v build/tg68k_req.v && { echo "mut_req: the edit found nothing"; exit 1; }
	sed "s/^\(\tq_req .*\) AND NOT x_fresh;/\1;/" "$R/rtl/soc/TG68K.vhd" > build/TG68K_fresh.vhd
	cmp -s "$R/rtl/soc/TG68K.vhd" build/TG68K_fresh.vhd && { echo "mut_fresh: the edit found nothing"; exit 1; }
	synth build/TG68K_fresh.vhd build/tg68k_fresh.v
	build req build/tg68k_req.v "$W"
	build fresh build/tg68k_fresh.v "$W"
	leg mut_req   req   FAIL +prog=build/t_skel.hex +turbo=0 +aga=1 +timeout=3000000
	leg mut_fresh fresh FAIL +prog=build/t_skel.hex +turbo=0 +aga=1 +timeout=3000000
	sed "s/ OR (chip8m = '1' AND x_addr(23) = '0'))/)/" "$R/rtl/soc/TG68K.vhd" > build/TG68K_hi.vhd
	cmp -s "$R/rtl/soc/TG68K.vhd" build/TG68K_hi.vhd && { echo "mut_hi: the edit found nothing"; exit 1; }
	synth build/TG68K_hi.vhd build/tg68k_hi.v
	build hi build/tg68k_hi.v "$W"
	leg mut_hi    hi    FAIL +prog=build/t_chip8m.hex +chip8m +turbo=0 +aga=1 +minhi=400 +timeout=3000000
	if [[ $COH == *CHIP8M* ]]; then
		sed "s/\.chip8m *(chip8m)/.chip8m(1'b0)/" "$W" > build/ap68080_minimig_c8.sv
		cmp -s "$W" build/ap68080_minimig_c8.sv && { echo "mut_c8: the edit found nothing"; exit 1; }
		build c8 build/tg68k.v build/ap68080_minimig_c8.sv
		leg mut_c8 c8   FAIL +prog=build/t_c8code.hex +chip8m +turbo=0 +aga=1 +maxchip=20000
	fi
	build ph build/tg68k_ph.v "$W"
	build line build/tg68k.v build/ap68080_minimig_line.sv
	leg mut_ph    ph    FAIL +prog=build/t_skel.hex +turbo=0 +aga=0 +timeout=3000000
	leg mut_line  line  FAIL +prog=build/t_port.hex +turbo=1 +timeout=3000000 +minline=100
	leg mut_addr  pass  FAIL +prog=build/t_skel.hex +turbo=0 +aga=0 +monrd
fi
[ $rc = 0 ] && echo "=== AP080 PORT BENCH OK" || echo "=== AP080 PORT BENCH FAILED"
exit $rc
