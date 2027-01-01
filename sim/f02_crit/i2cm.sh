#!/bin/bash
# Critic's check of 8edf6679 (i2cm_tb.sv).  The same calls in the old and the new module must give the same transfers, byte by byte, acknowledges too, and the
# same read results: plain, +stretch (slow devices), +reset (bus recoveries among them).  +other: with a second master the new module's transfers must be those of
# the run without it; how many the old one spoils is printed.
# Two STARTs within 5 clocks (BOTH) nobody can avoid: such a run is DIFFERENT and no fault.  MUT=<sed>: a planted fault in the new one
cd "$(dirname "$0")"; B=build/i2cm; mkdir -p $B; rc=0; R=8edf6679^
[ -f $B/old.sv ] || { git show $R:rtl/host/i2c_master_mmio.sv | sed '/\$monitor/d' > $B/old.sv; git show $R:rtl/openaars/adv7511/i2c_master.v > $B/core.v; }
ghdl --synth --std=08 --workdir=$B --out=verilog ../../rtl/openaars/adv7511/i2c_sender.vhd -e i2c_sender > $B/snd.v 2> $B/snd.log
sed -E "${MUT:-}" ../../rtl/host/i2c_master_mmio.sv > $B/new.sv
for v in old new; do [ $v = old ] && [ $B/old/Vi2cm_tb -nt i2cm_tb.sv ] && continue
	verilator --binary --timing -O3 -j 2 -Wno-fatal -Wno-lint -Wno-style --top-module i2cm_tb --Mdir $B/$v $B/$v.sv $([ $v = old ] && echo $B/core.v) $B/snd.v i2cm_tb.sv > $B/$v.log 2>&1 || { tail $B/$v.log; exit 1; }; done
go() { timeout 60 $B/$1/Vi2cm_tb +s=$s +ops=${OPS:-150} $2 | grep "BOTH\|BUS\|READ\|END\|device\|TIM\|STILL" > $B/$1$2.txt; }
t() { grep -v "BOTH\|TIMING\|S aan *P" $1 > $1.t; echo $1.t; }
for s in ${SEEDS:-1 2 3}; do
	for o in "" +stretch +reset +other; do go old $o; go new $o
		a=old$o; b=new$o; [ "$o" = +other ] && a=new
		if diff $(t $B/$a.txt) $(t $B/$b.txt) > $B/diff.txt && [ $(wc -l < $B/$b.txt) -gt 200 ]; then echo "same      seed $s $o: $(grep -c BUS $B/$b.txt) transfers, $(grep -c READ $B/$b.txt) reads; $(grep END $B/$b.txt)"
		else echo "DIFFERENT seed $s $o: $(grep -c '^[<>]' $B/diff.txt) lines"; head -${SHOW:-6} $B/diff.txt; rc=1; fi
		[ "$o" = +other ] && echo "          (the old module with another master: $(diff $(t $B/old.txt) $(t $B/old+other.txt) | grep -c '^[<>]') lines other than without)"; grep -h BOTH $B/new+other.txt
	done; grep -h TIMING $B/old.txt $B/new.txt
done
[ -n "$QUICK" ] && exit $rc     # planted faults: these legs are enough
for v in old new; do for s in 1 2; do echo "$v: $(timeout 100 $B/$v/Vi2cm_tb +cut +s=$s +ops=400 | grep "CUT\|TIMEOUT" | tail -1)"; done; done
# both real masters at once: what goes to 7E must be the firmware's, in order, and all the rest the table
for v in old new; do for s in 1 2 3 4; do
	$B/$v/Vi2cm_tb +sender +s=$s +ops=400 > $B/snd_$v.txt; grep BUS $B/snd_$v.txt | grep -v "S 7ea" > $B/rest.txt
	echo "both, $v, seed $s: $(grep -c 'S 7ea' $B/snd_$v.txt) transfers of the firmware, $(wc -l < $B/rest.txt) others, $(grep -c ' ? ' $B/snd_$v.txt) broken, STARTs $(grep NEAR $B/snd_$v.txt | sort | uniq -c | tr -s ' \n' ' ') apart, reads wrong $(awk '$1=="BUS" && $2=="S" && $3=="7ea" && $5!="Sr" && NF==6 {w=substr($5,1,2)} $1=="READ" && $5!=w {n++} END {print n+0}' $B/snd_$v.txt); others' sum $(md5sum < $B/rest.txt | cut -c1-8)"
done; done
exit $rc
