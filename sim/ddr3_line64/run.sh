#!/usr/bin/env bash
# run.sh [legs|mutants|fair]: tb_line64.sv (its head says what it does).  Needs GHDL 5, Verilator 5.  J=<n> jobs, N=<requests> a leg, SEEDS=<n>
set -uo pipefail
cd "$(dirname "$0")"; R=$(cd ../.. && pwd); mkdir -p build
build() { # name, LINE64, POST, [SEQ FAST SCHED in the environment, GAP]
	ghdl --synth --std=08 -fsynopsys --out=verilog -gaw=28 -gline_burst=1 -gline64=$2 -gpost=$3 "${SEQ:-$R/rtl/soc/ap040_ram_seq.vhd}" -e ap040_ram_seq > build/seq_$1.v 2> build/ghdl_$1.log || { cat build/ghdl_$1.log; exit 1; }
	verilator --binary --timing --assert -j 2 -O3 -Wno-fatal -Wno-lint -Wno-style -GLINE64=$2 -GPOST=$3 -GLGAP=${GAP:-3} --top-module tb --Mdir build/obj_$1 -o tb -CFLAGS -O1 -DDDR3_SCHED_ASSERT \
		build/seq_$1.v ${FAST:-$R/rtl/ddr3/ddr3_fastram.v} ${SCHED:-$R/rtl/ddr3/ddr3_sched.v} tb_line64.sv > build/v_$1.log 2>&1 || { grep -A3 %Error build/v_$1.log | head -20; exit 1; }
}
rc=0
leg() { # name, build, must, plusargs
	local n=$1 b=$2 must=$3 got=PASS s; shift 3
	for s in $(seq ${SEEDS:-3}); do timeout 900 build/obj_$b/tb +verilator+seed+$s "$@" > build/$n.$s.log 2>&1; grep -q "TB: PASS" build/$n.$s.log && ! grep -q ERROR build/$n.$s.log || { got=FAIL; break; }; done
	echo "$([ $got = $must ] && echo ok || echo BAD) $n: $got  $(grep -hm1 ERROR build/$n.$s.log || grep -h lines, build/$n.$s.log)" | tee build/$n.res
}
free() { while (( $(jobs -rp | wc -l) >= ${J:-2} )); do wait -n; done; }
N=${N:-200000}
case ${1:-legs} in
legs)      # FAST=<another ddr3_fastram.v> ./run.sh legs tries a change
	for c in 11 10 01 00; do build b$c ${c:0:1} ${c:1:1}; done
	for c in 11 10 01 00; do
		leg rnd$c b$c PASS +n=$N & free
		leg stall$c b$c PASS +n=$N +stall +dlat=5 & free
		leg busy$c b$c PASS +n=$N +p1=2 +w2=0 +dlat=12 & free
		leg rst$c b$c PASS +n=$N +rst=400 +stall & free
		leg hard$c b$c PASS +n=$N +rst=600 +hard & free
	done ;;
fair)      # the screen's and port 2's waits: lines without a pause, 0 to 4 dirty blocks written before each, port 2 without a pause
	for c in 11 01 00; do build b$c ${c:0:1} ${c:1:1}; done
	for c in 11 01 00; do for d in 0 1 4; do for p in 0 1 2 3; do SEEDS=1 leg fair$c.d$d.p$p b$c PASS +n=$((N / 10)) +lines=$d +p2=$p +w2=0 +minfifo=90 & free; done;
		for p in 1 3; do SEEDS=1 leg bank$c.d$d.p$p b$c PASS +n=$((N / 10)) +lines=$d +p2=$p +w2=0 +minfifo=90 +bank & free; done; done; done ;;
mutants)
	plant() { sed "$3" "$2" > build/$1_$(basename $2); ! cmp -s $2 build/$1_$(basename $2) || { echo "$1: the edit found nothing"; exit 1; }; }
	F=$R/rtl/ddr3/ddr3_fastram.v S=$R/rtl/ddr3/ddr3_sched.v Q=$R/rtl/soc/ap040_ram_seq.vhd
	f() { plant $1 $F "$2"; FAST=build/$1_ddr3_fastram.v build $1 1 ${P:-1}; leg m_$1 $1 FAIL +n=$N ${3:-}; }
	q() { plant $1 $Q "$2"; SEQ=build/$1_ap040_ram_seq.vhd build $1 1 ${P:-1}; leg m_$1 $1 FAIL +n=$N ${3:-}; }
	f nowait "s/ \&\& !cdc_req \&\& !req_wait;/ \&\& !cdc_req;/" +stall & free
	f early  "s/(more == 2'd0 \&\& !cdc_req \&\& last_ans)/(more == 2'd0 \&\& !cdc_req)/" & free
	f lnkeep "s/if (LINE64 != 0) ln_rd <= #1 1'b0;     .*//" & free
	f carry  "s/cdc_addr\[5:4\] <= #1 cdc_addr\[5:4\] + 2'd1;/cdc_addr[6:4] <= #1 cdc_addr[6:4] + 3'd1;/" & free
	f three  "s/more <= #1 {2{line_all}};/more <= #1 {line_all, 1'b0};/" & free
	f moreset "s/^      more         <= #1 2'd0;//" "+rst=600 +hard" & free
	f rlany  "s/rl_v  <= #1 1'b0;/;/" & free
	f rlla   "s/rl_la     <= #1 cdc_addr\[27:4\];/if (rl_la[27:6] != cdc_addr[27:6]) rl_la <= #1 cdc_addr[27:4];/" & free
	f lnlate "s/if (!cache_rst) ln_rd <= #1 1'b0;/;/" "+rst=400 +stall" & free
	f heldrst "s/ || !cache_rst) begin /) begin /" "+rst=400 +stall" & free      # a line's late block, after the CPU's reset, answers the new CPU
	P=0 f heldrst0 "s/ || !cache_rst) begin /) begin /" "+rst=400 +stall" & free
	f flykeep "s/inflight <= #1 1'b0; fly <= #1 3'd0; end/inflight <= #1 1'b0; end/" "+rst=600 +hard" & free
	q nbk    "s/nblk   <= (OTHERS => blk(0));/nblk   <= blk(0) \& '0';/" & free
	( plant lturn $S "s/^assign p0_go_o = .*/assign p0_go_o = 2'b11;/"; SCHED=build/lturn_ddr3_sched.v build lturn 1 1; leg m_lturn lturn FAIL +n=20000 +lines=0 +p2=3 +w2=0 +minfifo=90 ) & free
	for g in 2 1; do ( GAP=$g build gap$g 1 1; leg m_gap$g gap$g PASS +n=$N ) & free; done ;;       # the core's three clocks between two lines are more than these parts need
esac
wait; ! grep -l ^BAD build/*.res
