#!/usr/bin/env bash
# sim/chip8m/proof.sh -- proof with yosys that 8 MB of chip RAM (plan/complete/chip8m.md), while it is off, changes
# nothing: the design before it (REF, a commit) and now are the same machine, every register and output equal for every
# input, by induction (equiv_make by name, equiv_simple, equiv_induct).
#
#   ./proof.sh prep      REF's rtl/ into ref/ (once, needs git; the rest does not)
#   ./proof.sh           all of these, one after the other; exit 0 only if each did what it must
#   ./proof.sh <name>    one of them
#
#   off      minimig.v and all below it, CHIP8M = 0
#   idle     the same, CHIP8M = 1, the option off (minimig.v's chip8m a constant 0, the status bit out of the answer)
#   sdram    sdram_ctrl, chipAddr[23] = 0 and audAddr[23] = 0 (what minimig.v's ram_address[23] and natty_mem's bank are without chip8m)
#   cpu      TG68K.vhd (GHDL's Verilog of it, AP68080, its core a black box), chip8m = 0
#   m_*      a planted error each: must be found
#   b_off, b_sdram, b_cpu   an error at an input of each black box and memory: every one must be found
#   cover    every bit of every input of a black box or memory: is it compared, the same constant, or a wire from a top input? (cover.py)
#   cells    all of minimig.v in gates, carry chains and flip-flops, before LUT mapping (constants gone first, or the order of yosys' steps shows): CHIP8M = 0 must have REF's flip-flops,
#            carry chains, multipliers and memories, and its gates up to 1 in 10,000 (a few come out otherwise: the order of yosys' steps)
#   size     LUTs, LUT memories and flip-flops of the changed modules before and now, CHIP8M = 1
#
# Read the number of $equiv cells too: a comparison of nothing also "succeeds".  And every module needs its ports
# (hierarchy -check), be it a black box: yosys takes all pins of a module it does not know for inputs, what it drives
# becomes undefined, and everything behind that is "equal".  For the same reason black boxes and memories are turned
# inside out (expose -evert): their inputs are outputs of the design, compared like all others.  The b_* legs prove
# that this works: a fault at one input of every box, and each must be found.
set -o pipefail
cd "$(dirname "$0")"; mkdir -p build
REF=${REF:-ef5f6621}
if [ "$1" = prep ]; then rm -rf ref; mkdir ref; git -C ../.. archive "$REF" rtl | tar x -C ref; exit; fi
[ -d ref/rtl ] || { echo "ref/ is missing: ./proof.sh prep"; exit 1; }
N=../../rtl
ADAPTER=${LIB040:-../../lib/AP68040/rtl}/ap040_bus16_adapter.v
cat > build/boxes.v <<'E'
(* blackbox *) module toccata #(parameter CLK_FREQUENCY = 0)(input clk, rst, hsync, input [15:0] data_in, output [15:0] data_out,
	input [15:1] addr, input rd, hwr, lwr, sel, output toc_int, output [15:0] out_left, out_right);
endmodule
(* blackbox *) module rtc_spi_clock #(parameter CLKS_PER_HALF_BIT = 6)(input clk, reset, cs_n, cpu_rd_n, cpu_wr_n, input [3:0] cpu_address, rtc_data_in, output [3:0] rtc_data_out,
	input rtc_clkout, rtc_int_n, output rtc_spi_ce, rtc_spi_clk, rtc_spi_cmd, input rtc_spi_data0);
endmodule
(* blackbox *) module AudioMix(input clk, reset_n, input [15:0] audio_in_l1, audio_in_l2, audio_in_r1, audio_in_r2, output [15:0] audio_l, audio_r);
endmodule
(* blackbox *) module audiofilter(input clk, filter_ena, input signed [15:0] audio_in_left, audio_in_right, output signed [15:0] audio_out_left, audio_out_right);
endmodule
E

tree() { # name, file, sed expression: rtl/minimig of now with that one file changed
	rm -rf "build/$1"; mkdir -p "build/$1"; cp -r $N/minimig "build/$1/"
	[ -z "$2" ] || edit "build/$1/minimig/$2" "$3"
}
edit() { cp "$1" "$1.o"; sed -i -E "$2" "$1"; ! cmp -s "$1" "$1.o" || { echo "$1: the edit changes nothing"; exit 1; }; rm "$1.o"; }
IDLE='s/^  chip8m <= CHIP8M .*;/  chip8m <= 1'"'"'b0;/'
# Agnus's register banks: 22 bits wide now, 20 before, so as registers, and Agnus's nets bit by bit: the common bits are compared
PTR='c:AGNUS1.* t:\$mem_v2 %i'
# and its sums as gates: for yosys one undefined bit, such as the two new ones before the first write, makes a whole $add undefined
SUM='t:\$add t:\$sub %u c:*AGNUS1* %i'
# the parameters of the image (minimig_openaars_top.v, minimig_virtual_top.v)
IMAGE="-set Z3RAM3 1'b1 -set Z3RAM3_DDR3 1'b1 -set Z3RAM3_DDR3_LOG2 27 -set RTG_DDR3 1'b1 -set Z3RAM3_EXTRA 3 -set NET_A2065 1'b1 -set CORE_CAPS 8'h95 -set SD_ENGINE 1'b1 -set SD_CLK_RATIO 4"
mm() { # il name, directory, CHIP8M or - : minimig.v as one module; the new outputs are no ports in it
	local p="chparam $IMAGE minimig;"; [ "$3" = - ] || p="$p chparam -set CHIP8M $3 minimig;"
	yosys -q -p "read_verilog -sv -I$2/minimig -I../../fpga/openaars $(echo $2/minimig/*.v) $(echo ref/rtl/net/*.v) $N/sdram/dpram_inf_generic.v $N/fifo/sync_fifo.v build/boxes.v; $p
		hierarchy -check -top minimig; proc -norom; flatten; splitnets -ports w:ram_address; delete -port w:chip8m w:ram_address?23?; memory_collect; memory_map $PTR; techmap $SUM; opt_clean; splitnets w:AGNUS1.*; expose -evert t:toccata t:rtc_spi_clock t:AudioMix t:audiofilter t:\$mem_v2; rename minimig $1; delete =A:blackbox; write_rtlil build/$1.il" > "build/$1.log" 2>&1 \
		|| { echo "$1: yosys failed"; tail -n 4 "build/$1.log"; exit 1; }
}
eq() { # leg, old il, new il, must (same|differ)
	yosys -p "read_rtlil build/$2.il; read_rtlil build/$3.il; equiv_make $2 $3 eq; hierarchy -top eq; opt -share_all; async2sync
		equiv_simple -undef; equiv_induct -undef -seq 4; equiv_status" > "build/eq_$1.log" 2>&1
	local n u got; n=$(grep -oE 'Found [0-9]+ .equiv cells in eq' "build/eq_$1.log" | tail -n 1 | grep -oE '[0-9]+'); u=$(grep -oE '[0-9]+ are unproven' "build/eq_$1.log" | grep -oE '[0-9]+')
	case $u in "") got="NO VERDICT" ;; 0) got=same ;; *) got=differ ;; esac
	echo "$1: $got (must be $4), ${n:-no} \$equiv cells, ${u:-?} unproven"
	[ "$got" = "$4" ] && [ "${n:-0}" -gt 1000 ] || { rc=1; tail -n 3 "build/eq_$1.log"; }
}
old_mm() { [ -f build/old_mm.il ] || mm old_mm ref/rtl -; }
sd() { # il name, file: sdram_ctrl with chipAddr[23] = 0 and audAddr[23] = 0
	sed -E 's/^(    input .*)chipAddr,/\1chipAddr_i,/; s/^(    input .*)\[2[23]:0\] audAddr,/\1[22:0] audAddr_i,/; s/^\/\/\/\/ parameters \/\/\/\//wire [23:1] chipAddr = {1'"'"'b0, chipAddr_i[22:1]};\nwire [23:0] audAddr = {1'"'"'b0, audAddr_i};\n&/' "$2" > "build/$1.v"
	[ "$(grep -c "chipAddr_i\|audAddr_i" "build/$1.v")" = 4 ] || { echo "$1: the edit of the port failed"; exit 1; }
	yosys -q -p "read_verilog -sv build/$1.v $N/sdram/cpu_enable_cadence.v $N/sdram/cpu_cache_new.v; read_verilog -sv -lib -DSOC_SIM $N/sdram/dpram_256x32.v $N/sdram/dpram_be_1024x32.v
		chparam -set WAYS 0 -set WCOMB 0 -set BLIT 0 sdram_ctrl; hierarchy -check -top sdram_ctrl; proc; flatten; memory_map; opt_clean; expose -evert t:dpram_*; rename sdram_ctrl $1; delete =A:blackbox; write_rtlil build/$1.il" > "build/$1.log" 2>&1 \
		|| { echo "$1: yosys failed"; tail -n 4 "build/$1.log"; exit 1; }
}
cpu() { # il name, TG68K.vhd, 1: tie chip8m to 0; GHDL numbers its nets n<n>_o: numbers that shift, so no names to compare by
	ghdl --synth --std=08 -fsynopsys --out=verilog -gap080=1 -gcpu_clk_ratio=1 -gap040_free_core=1 -gap040_has_mmu=0 -gz3ram_stripe=0 -gchip32=1 -ghaveddr3=true -gz3ram3_size_log2=27 -gddr3_extra_boards=3 -grtg_ddr3=1 -ghonig=1 \
		$N/soc/ap040_ram_seq.vhd $N/akiko/cornerturn.vhd $N/akiko/akiko.vhd "$2" -e TG68K > "build/$1.v" 2> "build/$1.ghdl" || { echo "$1: ghdl failed"; tail -n 4 "build/$1.ghdl"; exit 1; }
	local t=""; [ "$3" = 1 ] && t="connect -set chip8m 1'b0; delete -port chip8m;"
	yosys -q -p "read_verilog -sv -lib $N/soc/ap68080_minimig.sv; read_verilog -sv -I$(dirname $ADAPTER) $ADAPTER; read_verilog -sv build/$1.v; hierarchy -check -top TG68K; proc -norom; flatten; memory_collect; cd TG68K; $t cd ..; rename TG68K $1; write_rtlil build/$1.raw" > "build/$1.log" 2>&1 &&
	sed -E 's/\\(([A-Za-z_0-9]+\.)*n[0-9]+_[a-z0-9]+)/$h\\\1/g' "build/$1.raw" > "build/$1.raw2" && yosys -q -p "read_rtlil build/$1.raw2; opt_clean; expose -evert t:ap68080_minimig t:\$mem_v2; delete =A:blackbox; write_rtlil build/$1.il" >> "build/$1.log" 2>&1 \
		|| { echo "$1: yosys failed"; tail -n 4 "build/$1.log"; exit 1; }
}
old_sd()  { [ -f build/old_sd.il ]  || sd old_sd ref/rtl/sdram/sdram_ctrl.v; }
old_cpu() { [ -f build/old_cpu.il ] || cpu old_cpu ref/rtl/soc/TG68K.vhd 0; }
idle_tree() { tree "$1" "$2" "$3"; edit "build/$1/minimig/minimig.v" "$IDLE"; edit "build/$1/minimig/userio_osd.v" "s/\{6'd0, CHIP8M, rtg_ena\}/{7'd0, rtg_ena}/"; }

boxes() { # leg, old il, new il: for each box one design with an error at it.  equiv_simple alone, so a few points stay open without any error too
	local base=$(open_points $2 $3) n=0 k=0 i p u
	mkdir -p build; python3 -I boxfault.py build $3 > "build/$1.ports" || exit 1
	while read -r i p; do
		if [ "$i" = - ]; then echo "$1: no input to plant an error at: $p"; continue; fi
		n=$((n + 1)); u=$(open_points $2 f_$i); rm "build/f_$i.il"
		if [ "${u:-0}" -gt "$base" ]; then k=$((k + 1)); else echo "$1: NOT FOUND at $p"; rc=1; fi
	done < "build/$1.ports"
	echo "$1: $k of $n found"; [ $n -gt 0 ] || rc=1
}
open_points() { # old il, file of the new: the number of points that equiv_simple leaves open
	local m; m=$(grep -oE '^module .*' "build/$2.il" | tail -n 1 | cut -c9-)
	yosys -p "read_rtlil build/$1.il; read_rtlil build/$2.il; equiv_make $1 ${m#\\} eq; hierarchy -top eq; opt -share_all; async2sync; equiv_simple -undef; equiv_status" | grep -oE '[0-9]+ are unproven' | grep -oE '[0-9]+'
}
cover() { # old il, new il
	local m; m=$(grep -oE '^module .*' "build/$2.il" | tail -n 1 | cut -c9-)
	yosys -q -p "read_rtlil build/$1.il; read_rtlil build/$2.il; equiv_make $1 ${m#\\} eq; hierarchy -top eq; splitnets -ports; opt_clean; write_json build/cover.json" > build/cover.log 2>&1 && python3 -I cover.py $2 || rc=1
}
leg() {
	case $1 in
	b_off)   old_mm; [ -f build/new_off.il ] || mm new_off $N -; boxes $1 old_mm new_off ;;
	b_sdram) old_sd; [ -f build/new_sd.il ] || sd new_sd $N/sdram/sdram_ctrl.v; boxes $1 old_sd new_sd ;;
	b_cpu)   old_cpu; [ -f build/new_cpu.il ] || cpu new_cpu $N/soc/TG68K.vhd 1; boxes $1 old_cpu new_cpu ;;
	cover)   old_mm; mm new_off $N -; cover old_mm new_off; old_sd; sd new_sd $N/sdram/sdram_ctrl.v; cover old_sd new_sd; old_cpu; cpu new_cpu $N/soc/TG68K.vhd 1; cover old_cpu new_cpu ;;
	off)     old_mm; mm new_off $N -; eq off old_mm new_off same ;;
	idle)    old_mm; idle_tree t_idle; mm new_idle build/t_idle 1; eq idle old_mm new_idle same ;;
	m_gary)  old_mm; idle_tree $1 gary.v 's/^assign dbs = cpu_chiphi \|\| /assign dbs = cpu_address_in[23:21]==3'"'"'b010 || /'; mm $1 build/$1 1; eq $1 old_mm $1 differ ;;
	m_agnus) old_mm; idle_tree $1 agnus.v 's/\{2\{chip8m\}\}, address_mux\[20:1\]\}/{2{chip8m}}, address_mux[20] \& chip8m, address_mux[19:1]}/'; mm $1 build/$1 1; eq $1 old_mm $1 differ ;; # not the mask itself: gary has it too
	m_blt)   old_mm; idle_tree $1 agnus_blitter_adrgen.v 's/t_newptr - \{\{7\{bltmod_out\[15\]\}\}/t_newptr - {{7{bltmod_out[14]}}/'; mm $1 build/$1 1; eq $1 old_mm $1 differ ;;
	m_acfg)  old_mm; idle_tree $1 minimig_autoconfig.v 's/else if \(chip8m\)/else if (!chip8m)/'; mm $1 build/$1 1; eq $1 old_mm $1 differ ;;
	m_uio)   old_mm; idle_tree $1 userio_osd.v 's/(if \(dat_cnt == 1\) t_z3ram_rtg <= #1 wrdat)\[0\]/\1[1]/'; mm $1 build/$1 1; eq $1 old_mm $1 differ ;;
	sdram)   old_sd; sd new_sd $N/sdram/sdram_ctrl.v; eq sdram old_sd new_sd same ;;
	m_bank)  old_sd; cp $N/sdram/sdram_ctrl.v build/x_$1.v; edit build/x_$1.v 's/\{1.b0, chipAddr\[23\]\}/{1'"'"'b0, chipAddr[22]}/'; sd $1 build/x_$1.v; eq $1 old_sd $1 differ ;;
	m_aud)   old_sd; cp $N/sdram/sdram_ctrl.v build/x_$1.v; edit build/x_$1.v 's/\{1.b0, audAddr\[23\]\}/{1'"'"'b0, audAddr[22]}/'; sd $1 build/x_$1.v; eq $1 old_sd $1 differ ;;
	m_snoop) old_sd; cp $N/sdram/sdram_ctrl.v build/x_$1.v; edit build/x_$1.v "s/\{3'b000, chipAddr\[22:1\], 1'b0\}/{4'b0000, chipAddr[21:1], 1'b0}/"; sd $1 build/x_$1.v; eq $1 old_sd $1 differ ;;
	cpu)     old_cpu; cpu new_cpu $N/soc/TG68K.vhd 1; eq cpu old_cpu new_cpu same ;;
	m_cpu)   old_cpu; cp $N/soc/TG68K.vhd build/$1.vhd; edit build/$1.vhd "s/\(chip8m = '1' AND x_addr\(23\) = '0'\)/(x_addr(23 downto 21) = \"011\")/"; cpu $1 build/$1.vhd 1; eq $1 old_cpu $1 differ ;;
	cells)   GATE='^[$]_(AND|OR|XOR|XNOR|NOT|MUX)_'; for d in "ref/rtl -" "$N 0" "$N 1"; do set -- $d; p=; [ $2 = - ] || p="chparam -set CHIP8M $2 minimig;"
	           yosys -p "read_verilog -sv -I$1/minimig -I../../fpga/openaars $(echo $1/minimig/*.v) $(echo ref/rtl/net/*.v) $N/sdram/dpram_inf_generic.v $N/fifo/sync_fifo.v build/boxes.v; $p
	             hierarchy -top minimig; proc; flatten; opt -full; synth_xilinx -flatten -top minimig -noiopad -noclkbuf -run begin:map_memory; memory_map; opt -full; techmap -map +/techmap.v -map +/xilinx/arith_map.v -D LUT_SIZE=6; opt -full; opt_clean -purge; stat" > build/cells.log 2>&1 || { tail -n 3 build/cells.log; rc=1; }
	           awk '/=== / {t = ""} /^ +(\$|CARRY|MUX|XORCY|DSP|FD)/ {t = t $1 " " $2 "\n"} END {printf "%s", t}' build/cells.log | sort > build/cells_$([ $2 = - ] && echo old || echo $2).txt
	         done
	         [ $(wc -l < build/cells_old.txt) -gt 10 ] && cmp <(grep -vE "$GATE" build/cells_old.txt) <(grep -vE "$GATE" build/cells_0.txt) &&
	           awk -v g="$GATE" '$1 ~ g {if (FNR == NR) a[$1] = $2; else {n += $2; d += $2 > a[$1] ? $2 - a[$1] : a[$1] - $2}} END {print "cells: " n " gates, " d " more or less"; exit !(n > 10000 && d < n / 10000)}' build/cells_old.txt build/cells_0.txt && echo "cells: CHIP8M = 0 as before" || { rc=1; echo "cells: DIFFERENT"; }
	         diff build/cells_old.txt build/cells_0.txt; echo "CHIP8M = 1:"; diff build/cells_old.txt build/cells_1.txt ;;
	size)    for v in ref/rtl $N; do for t in agnus gary minimig_bankmapper minimig_sram_bridge minimig_autoconfig userio_osd; do
	           p=; [ $v = $N ] && grep -q "CHIP8M" $v/minimig/$t.v && p="chparam -set CHIP8M 1 $t;"
	           yosys -p "read_verilog -sv -I$v/minimig -I../../fpga/openaars $(echo $v/minimig/{agnus*,gary,minimig_bankmapper,minimig_sram_bridge,minimig_autoconfig,minimig_autoconfig_rom,userio_osd,userio_osd_spi}.v) $N/fifo/sync_fifo.v; $p synth_xilinx -flatten -top $t -noiopad -noclkbuf; stat" > build/size.log 2>&1 \
	             || { tail -n 3 build/size.log; rc=1; }
	           awk -v t=$t -v v=$v '/^ +(FD|LUT|RAM)/ {n=($1 ~ /^[0-9]+$/) ? $1 : $2; k=($1 ~ /^[0-9]+$/) ? $2 : $1; if (k ~ /^LUT/) l+=n; else if (k ~ /^RAM/) m+=n; else f+=n} /=== .* ===/ {l=0; f=0; m=0} END {printf "%-22s %-10s LUT %d RAM32M %d FF %d\n", t, v ~ /ref/ ? "before" : "now", l, m, f}' build/size.log
	         done; done ;;
	*) echo "no such leg: $1"; exit 1 ;;
	esac
}
rm -f build/old_*.il build/new_*.il
rc=0
for l in ${@:-off b_off idle sdram b_sdram cpu b_cpu cover m_agnus m_blt m_gary m_acfg m_uio m_bank m_aud m_snoop m_cpu cells size}; do ( rc=0; leg $l; exit $rc ) || rc=1; done
[ $rc = 0 ] && echo "=== CHIP8M PROOF OK" || echo "=== CHIP8M PROOF FAILED"
exit $rc
