#!/bin/bash
# Proof with ghdl and yosys, by induction, that ap040_ram_seq.vhd and the version REF that walked the operand byte by byte do the
# same at every clock: every output, u_wdat in the lanes that u_bs selects, rdata when a read is answered.  FILE=<another new version> ./proof.sh
# ./proof.sh mutants: planted faults, that every one of them must fail.  Three builds: the SDRAM's, the DDR3's (line bursts of 64 bytes, posted writes), the DDR3's with the line port alone.
set -e
cd "$(dirname "$0")"; mkdir -p build; rc=0
if [ "$1" = mutants ]; then
	mut() {    # name, sed expression
		sed "$2" ../../rtl/soc/ap040_ram_seq.vhd > build/m_$1.vhd
		! cmp -s ../../rtl/soc/ap040_ram_seq.vhd build/m_$1.vhd || { echo "$1: the sed changes nothing"; rc=1; return; }
		if FILE=build/m_$1.vhd ./proof.sh > build/m_$1.txt; then echo "$1: NOT FOUND"; rc=1; else echo "$1: found in $(grep -c NOT build/m_$1.txt) of 3 builds"; fi
		grep -q "model found\|Reached" build/proof*.log || { echo "$1: no verdict, see build/proof1.log"; rc=1; }
	}
	mut step  's/THEN step := "01"/THEN step := "10"/'
	mut swap  's/u_wdat_r(15 downto 0) & u_wdat_r(31 downto 16)/u_wdat_r/'
	mut byte4 's/rbuf(31 downto 24) <= u_rdat(15 downto 8)/rbuf(31 downto 24) <= u_rdat(7 downto 0)/'
	mut more  's/more   <= m(2 to 4)/more   <= m(2 to 3) \& "0"/'
	mut odd   's/odd      <= addr(0);/odd      <= addr(0) AND size(1);/'
	mut blk   's/nblk <= nblk - 1/nblk <= nblk - 2/'
	exit $rc
fi
git show "${REF:-80296510}:rtl/soc/ap040_ram_seq.vhd" > build/old.vhd
cat "${FILE:-../../rtl/soc/ap040_ram_seq.vhd}" > build/new.vhd
ghdl -s --std=93c build/new.vhd || { echo "not VHDL-93, as Vivado reads it"; exit 1; }
n=0
for g in "" "-gaw=28 -gline_burst=1 -gpost=1 -gline64=1" "-gaw=28 -gline_burst=1"; do
	n=$((n+1)); aw=$([ $n = 1 ] && echo 26 || echo 28)
	for v in old new; do ghdl --synth --std=08 --workdir=build --out=verilog $g build/$v.vhd -e ap040_ram_seq 2> build/$v.log | sed "s/^module ap040_ram_seq[^ (]*/module $v/" > build/$v$n.v; done
	yosys -l build/proof$n.log -p "
		read_verilog build/old$n.v; cd old; expose w:st w:armed w:cur w:left w:pos w:wsh w:rbuf w:sz_r w:v1 w:bcnt w:bidx w:nblk; cd ..
		read_verilog build/new$n.v; cd new; expose w:st w:armed w:odd w:last w:second w:more w:rbuf w:sz_r w:v1 w:bcnt w:bidx w:nblk; cd ..
		read_verilog -sv -formal proof.sv; chparam -set AW $aw -set N $n top; hierarchy -top top; proc; flatten; async2sync; opt -fast; memory_map; opt -fast
		sat -tempinduct -prove-asserts -set-assumes -seq 1 -maxsteps 12 -verify top" > /dev/null 2>&1 \
		&& echo "build $n: proven" || { echo "build $n: NOT PROVEN, see sim/ram_seq/build/proof$n.log"; rc=1; }
done
exit $rc
