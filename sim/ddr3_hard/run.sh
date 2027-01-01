#!/usr/bin/env bash
# hard_tb.v: the DDR3's users over hard resets and CPU resets with the real controller and calibration, iverilog.
#   ./run.sh            two scan-outs, three seeds each
#   ./run.sh pll        the DDR3's own PLL loses its lock.  EXPECTED TO FAIL: ports stay dead or give wrong lines, a known limit (minimig_virtual_top.v, ddr3_rst)
#   ./run.sh mutants    planted faults (JOBS=3 at a time, ten minutes).  MISSED is right for: honigov (the request waits and goes out later), fasthold, late, lateend
#                       (the reset is long and quiet at its ends), early (a request is taken once the controller is ready), short, stale and phyno (../ddr3_cal has them)
cd "$(dirname "$0")"; mkdir -p build; R=../../rtl
comp() { # <name> <folder with changed files> [defines]
  local n=$1 m=$2 f s=; shift 2
  for f in ddr3/ddr3_top ddr3/ddr3_sched ddr3/ddr3_fastram ddr3/ddr3_cdc eaga/eaga_fetch rtg/rtg_fetch_ddr3 rtg/rtg_blit2 honig/honig_mem; do
    if [ -f "$m/$(basename $f).v" ]; then s="$s $m/$(basename $f).v"; else s="$s $R/$f.v"; fi; done
  # the DRAM's start in 0.03 ms, only for the bench
  mkdir -p build/$n; sed 's/localparam START_DELAY = .*/localparam START_DELAY = 3000;/' $R/ddr3/ddr3_sched.v > build/$n/s.v; s=${s/$R\/ddr3\/ddr3_sched.v/build/$n/s.v}
  sed -n '/^module ap68080_reset/,/^endmodule/p' $R/soc/ap68080_minimig.sv > build/$n/r.sv
  iverilog -g2012 -DL64=${L64:-0} -DSOC_SIM -DDDR3_SCHED_ASSERT "$@" -o build/$n/tb -s hard_tb hard_tb.v build/$n/r.sv $s $R/sdram/{cpu_cache_new,dpram_inf_256x32,dpram_inf_be_1024x32,dpram_inf_generic}.v || exit 2
}
rc=0
if [ "$1" = mutants ]; then
  mut() { # <name> <file or -> <sed or define>
    local m=build/mut_$1; mkdir -p $m
    if [ "$2" = - ]; then comp m_$1 none $3; else sed "$3" $R/$2 > $m/$(basename $2); cmp -s $R/$2 $m/$(basename $2) && { echo "$1 changes nothing"; return; }; comp m_$1 $m $4; fi
    vvp -n build/m_$1/tb +rounds=${ROUNDS:-60} | grep -v finish > build/m_$1.log; tail -1 build/m_$1.log | grep -q FAIL && echo "found  $1: $(grep -m1 'HANG\|ACCOUNT\|^[A-Zt]*.*:' build/m_$1.log)" || echo "MISSED $1: $(tail -1 build/m_$1.log)"; }
  n=0; go() { [ -z "$ONLY" ] || [[ " $ONLY " = *" $1 "* ]] || return 0; mut "$@" & n=$((n+1)); [ $n -lt ${JOBS:-3} ] || wait -n; }
  go eaga eaga/eaga_fetch.v "s/if (mem_rst)/if (1'b0)/"
  go fetch rtg/rtg_fetch_ddr3.v "s/if (mem_rst)/if (1'b0)/" -DVID_RTG
  go blit2 rtg/rtg_blit2.v "s/if (mem_rst)/if (1'b0)/"
  go honigov honig/honig_mem.v "s/if (mem_rst) o_v/if (1'b0) o_v/"
  go honigid honig/honig_mem.v "s/if (mem_rst) begin/if (1'b0) begin/"
  go fast ddr3/ddr3_fastram.v "s/if (!reset_in) begin req_hold/if (1'b0) begin req_hold/"
  go fasthold ddr3/ddr3_fastram.v "s/begin req_hold <= #1 1'b0; inflight/begin inflight/"
  go late - -DM_LATE
  go flykeep ddr3/ddr3_fastram.v "s/inflight <= #1 1'b0; fly <= #1 3'd0; end/inflight <= #1 1'b0; end/"
  go flyinfl ddr3/ddr3_fastram.v "s/if (!reset_in) begin req_hold <= #1 1'b0; inflight <= #1 1'b0; fly/if (!reset_in) begin req_hold <= #1 1'b0; fly/"
  go lnstale ddr3/ddr3_fastram.v "s/if (!cache_rst) ln_rd <= #1 1'b0;/;/"
  go lateend - -DM_LATEEND
  go cpu - -DM_CPU
  go cpuonly - -DM_CPUONLY
  go early ddr3/ddr3_top.v "s/ \&\& cal_rst_q == 5'd0 \&\& !core_rst_q//"
  go short ddr3/ddr3_top.v "s/cal_rst_q    <= 5'd31/cal_rst_q    <= 5'd1/"
  go keep ddr3/ddr3_top.v "s/cal_p_q      <= CAL_P_FIRST;\$/;/"
  go stale ddr3/ddr3_top.v "s/^                 best_len_q   <= 7'd0;/;/"
  go ctlno ddr3/ddr3_top.v "/^ddr3_sched/,/^);/ s/rst_i(core_rst_q)/rst_i(rst100_w)/"      # a new try resets the DRAM, but the controller does not start it again
  go phyno ddr3/ddr3_top.v "/^ddr3_dfi_phy/,\$ s/rst_i(core_rst_q)/rst_i(rst100_w)/"
  wait; exit
fi
comp eaga none; comp rtg none -DVID_RTG
x=; [ "$1" != pll ] || x=+pll
for s in 1 2 3; do for v in eaga rtg; do ( vvp -n build/$v/tb +seed=$s +rounds=${ROUNDS:-100} $x | grep -v finish > build/$v$s.log ) & done; wait; done
for v in eaga rtg; do for s in 1 2 3; do echo "== $v seed $s"; grep -v "^HANG\|^[A-Z]*:" build/$v$s.log; grep -v "^HARD" build/$v$s.log | grep -m6 "^HANG\|^[A-Z t]*:" build/$v$s.log; done; done
