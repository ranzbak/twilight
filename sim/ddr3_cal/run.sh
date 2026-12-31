#!/usr/bin/env bash
# ddr3_top's start-up calibration and its new tries (cal_tb.v), iverilog, some seconds.
#   ./run.sh
#   OLD=<rtl folder> ./run.sh same   with a first try that succeeds, every command, answer and setting comes in the same clock as in that ddr3_top.v
set -e
cd "$(dirname "$0")"; mkdir -p build; R=../../rtl
comp() { iverilog -g2012 -DSOC_SIM -DXILINX_SIMULATOR $3 -o build/$1 -s cal_tb cal_tb.v "$2/ddr3/ddr3_top.v" $R/ddr3/ddr3_sched.v; }
comp cal $R
if [ "$1" = same ]; then
  comp old "$OLD" -DOLD
  for b in cal old; do vvp -n build/$b +trace > build/$b.trc; done
  diff <(grep ^T build/cal.trc) <(grep ^T build/old.trc) > build/same.diff || { head -5 build/same.diff; echo "NOT THE SAME"; exit 1; }
  echo "same: $(grep -c ^T build/cal.trc) clocks with something in them"; exit
fi
rc=0
leg() { # <what must be in both lines> <plusargs>
  local w=$1; shift; vvp -n build/cal "$@" | grep ^CAL > build/leg.log || true; echo "== $*"; cat build/leg.log
  [ "$(grep -c "$w" build/leg.log)" = 2 ] && ! grep -v "early requests 0" build/leg.log || { echo "BAD (not: $w)"; rc=1; }
}
leg "done 1 fail 0 window 51..54, tried again 0, init_done 1 .* P 52, resets 1," 
leg "done 1 fail 0 window 49..52, tried again 1, init_done 1 .* P 50, resets 2, the shortest 31 " +first=49 +bad=1
leg "done 1 fail 0 window 55..56, tried again 3, init_done 1 .* P 55, resets 4," +first=55 +len=2 +bad=3
leg "done 1 fail 1 .* tried again 3, init_done 0 .* resets 4," +stuck
leg "done 1 fail 1 window 51..51, tried again 3, init_done 0" +len=1        # one sample is too little
[ $rc = 0 ] && echo "=== DDR3 CAL OK"; exit $rc
