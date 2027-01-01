#!/usr/bin/env bash
# faults.sh [<name> ..]: the critic's planted faults of DDR3_LINEW: each against the critic's programs and against the author's (../rnd_store.py, as ../run.sh runs them).  JOBS, P
cd "$(dirname "$0")"; C=../../../lib/AP68080 VASM=${VASM:-/opt/vbcc/bin/vasmm68k_mot}; ONLY="$*"; mkdir -p build/p
for s in 1 2 3; do for f in rnd far; do p=build/p/$f$s; [ -s $p.hex ] || { python3 -I ../rnd_store.py $s 6000 $f > $p.s; $VASM -quiet -Fbin -m68040 -no-opt -o $p.bin $p.s; python3 $C/tb/bin2hex.py $p.bin $p.hex; }; done; done
p=build/p/held; python3 -I held.py $p.s; $VASM -quiet -Fbin -m68040 -no-opt -o $p.bin $p.s; python3 $C/tb/bin2hex.py $p.bin $p.hex
L='none|
rdpass|fast=s/end else if (cdc_ready \&\& !lw_on) begin/end else if (cdc_ready) begin/
held|fast=s/ || !cache_rst || lw_on) begin/ || !cache_rst) begin/
beside|fast=/^wire          wb_new/s/ \&\& !lw_on;/;/
full2|fast=s/lw_full <= #1 writebufferAddr\[3:2\] == 2.d3;/lw_full <= #1 writebufferAddr[3:2] == 2'"'"'d2;/
gap3|fast=s/lw_gap  <= #1 3.d4;/lw_gap  <= #1 3'"'"'d3;/
sent|fast=/^assign wr_sent/s/ \&\& !lw_on;/;/
out|fast=s/- {1.b0, bstate == B_WRITE \&\& port_done \&\& lw_out}/- {1'"'"'b0, cdc_req \&\& lw_out}/
count|fast=s/(lw_n == 2.d1 || (lw_n == 2.d0/(lw_n != 2'"'"'d3 || (lw_n == 2'"'"'d0/
late|fast=s/!writebuffer_req \&\& (lw_n == 2.d1/!writebuffer_ack \&\& (lw_n == 2'"'"'d1/
idle|tg=s/ AND ddr_ready AND rd_idle;/ AND ddr_ready;/
rstack|tg=s/ AND NOT ddr_lw_on;/;/
drop|fast=s/if (lw_on \&\& !lw_full) wc_v <= #1 1.b0;//
keep|fast=s/^        lw_n <= #1 2.d0; lw_room <= #1 1.b0; lw_gap <= #1 3.d0; lw_full <= #1 1.b0; lw_out <= #1 1.b0;$//
half|dcache=s/(EXT_SOUND \&\& ins \&\& dw_bus)/1'"'"'b0/
busy|dcache=s/ \&\& !(snd \&\& dw_busy);/;/
mark|dcache=s/if (!kref) begin ks <= K_SEL;/if (1'"'"'b1) begin ks <= K_SEL;/
dirt|dcache=s/if (kl == 2.d3) kd\[kb\] <= 1.b0;$/if (kl == 2'"'"'d3) kd <= kd \& (kd - 4'"'"'d1) \& ~4'"'"'d8;/
addr|biu=s/mem_addr\[5:2\] <= ld\[5\]\[3:0\];/mem_addr[5:2] <= {ld[5][3:2] \& {2{!ld[5][3] || ld[5][2] || ld[5][1:0] != 2'"'"'d3}}, ld[5][1:0]};/'
while IFS='|' read -r n f; do
	[ -z "$ONLY" ] || [[ " $ONLY " = *" $n "* ]] || continue
	bash run.sh build f_$n ${f:+"$f"} 7>/dev/null || continue
	A="+snd +blt +irqp=3000"; N=${N:-3}
	r=$(T=x bash run.sh run f_$n 1 $N 3000 $A +scan +eng; T=z bash run.sh run f_$n 21 $((20 + N)) 3000 $A +scan +eng +stall)
	q=$(T=r bash run.sh run f_$n 31 $((30 + N)) 3000 +eng +stall +resets=40)
	c=$(T=c bash run.sh run f_$n 41 $((40 + N)) 2000 +scan +eng +hard +resets=60 +cutlw)
	b=build/f_$n; rm -f $b/a.*.log
	w=$(for s in 1 2 3; do for x in "rnd" "rnd +scan +eng" "far +scan +eng" "far +scan +eng +stall" "far +resets=200 +eng +stall"; do echo "$s $x"; done; done | xargs -P ${P:-4} -I{} bash -c 'set -- {}; l='$b'/a.$(echo "$*" | tr " +=" "___").log; '$b'/obj/tb +prog=build/p/$2$1.hex +turbo=1 +verilator+seed+$1 "${@:3}" > $l 2>&1; grep -q "^AP080 PORT: PASS" $l || echo "$* $(grep -m1 "RULE\|^test\|ERROR\|time limit" $l)"' 2>/dev/null)
	$b/obj/tb +prog=build/p/held.hex +turbo=1 > $b/held.log 2>&1; grep -q "^AP080 PORT: PASS" $b/held.log && echo "$n held.py: pass" || echo "$n held.py: FAIL $(grep -m1 "RULE\|^test\|ERROR\|time limit\|FAIL" $b/held.log)"
	echo "== $n: author's 15 runs: $(grep -c . <<< "$w") fail $(head -1 <<< "$w" | cut -c1-170)"
	grep " pass " <<< "$r"; grep " pass " <<< "$q$c"; grep -m2 FAIL <<< "$r"; grep -m1 FAIL <<< "$q"; grep -m1 FAIL <<< "$c"
done <<< "$L"
