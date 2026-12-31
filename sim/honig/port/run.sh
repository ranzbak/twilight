#!/usr/bin/env bash
# The CPU side of the Honig registers alone: honig_port, cut out of rtl/soc/TG68K.vhd, against rtl/honig/honig_regs.v
# (tb_port.sv).  Then planted errors, each of which must be found.  Half a minute.  Needs GHDL 5 and Verilator 5.
set -euo pipefail
cd "$(dirname "$0")"; mkdir -p build
R=../../..
sed -n '/^-- BEGIN honig_port/,/^-- END honig_port/p' $R/rtl/soc/TG68K.vhd > build/ok.vhd
leg() { # name, must
	ghdl --synth --std=08 -gnatty=${NATTY:-0} --out=verilog "build/$1.vhd" -e honig_port > "build/$1.v" 2> "build/$1.ghdl" || { cat "build/$1.ghdl"; exit 1; }
	verilator --binary --timing +define+NATTY=${NATTY:-0} -j 2 -Wno-fatal -Wno-lint -Wno-style --top-module tb_port --Mdir "build/$1" -o tb "build/$1.v" $R/rtl/honig/honig_regs.v tb_port.sv > "build/$1.vl" 2>&1 \
		|| { grep -A3 %Error "build/$1.vl"; exit 1; }
	"build/$1/tb" > "build/$1.log" || true
	local got=FAIL; grep -q "^HONIG PORT: PASS" "build/$1.log" && got=PASS
	echo "$1: $got (must $2) $(grep -m1 -E 'ERROR|accesses' "build/$1.log")"
	[ $got = "$2" ] || rc=1
}
mut() { sed -E "$2" build/ok.vhd > "build/$1.vhd"; ! cmp -s build/ok.vhd "build/$1.vhd" || { echo "$1: the edit found nothing"; exit 1; }; leg "$1" FAIL; }
rc=0
leg ok PASS
mut fence    "s/\(start = '0' OR wr_idle = '1'\)/true/"
mut fence25c "s/ AND \(whole = '1' OR p\(1\) = '1'\)/ AND p(1) = '1'/"
mut busy     "s/reg_busy = '0' AND/true AND/"
mut half     's/X"0000" & wsh\(31 DOWNTO 24\) & wsh/X"0000" \& X"00" \& wsh/'
mut bit1     "s/left = 4 AND p\(1 DOWNTO 0\) = \"00\"/left = 4 AND p(0) = '0'/"
mut top      's/first <= 16#8F#/first <= 16#8D#/'
mut bottom   's/last >= 16#50#/first >= 16#50#/'
mut mirror   's/addr\(31 DOWNTO 9\) = X"00DFF" \& "001"/addr(23 DOWNTO 9) = X"DFF" \& "001"/'
mut fc       's/ OR \(last >= 16#FC# AND first <= 16#FD#\)//'
mut level    "s/^(\t\t\tIF req = '0' THEN done_r <= '0'; END IF;)/\t\t\tIF done_r = '1' THEN done_r <= '0'; END IF;/"
NATTY=1                                                   # the audio unit's registers on the same port
cp build/ok.vhd build/natty.vhd; leg natty PASS
mut ntfence "s/nt_busy = '0' AND wr_idle = '1'/nt_busy = '0'/"
mut ntbusy  "s/nt_busy = '0' AND wr_idle = '1'/wr_idle = '1'/"
mut ntlong  "s/ AND \(in_nt = '0' OR p\(10\) = '1'\)//"
mut ntread  's/p\(7 DOWNTO 2\) = 16#1C#/p(7 DOWNTO 1) = 16#1C#/'
mut nttop   's/first <= 16#9F#/first <= 16#9D#/'
[ $rc = 0 ] && echo "=== HONIG PORT OK" || echo "=== HONIG PORT FAILED"
exit $rc
