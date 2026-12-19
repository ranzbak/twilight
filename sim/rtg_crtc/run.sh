#!/bin/bash
# sim/rtg_crtc: rtl/rtg/rtg_crtc.v (R9) against every mode of
# amiga_sw/rtg/Picasso96Settings.txt, beside the AGA beam counter
# (tb_rtg_crtc.v has the checks).  Needs iverilog and Python 3.
#   bash sim/rtg_crtc/run.sh            the bench, then its two mutants:
#     mutant   -DRTG_CRTC_MUTANT (the RTL's line one clock long): must FAIL
#     dual     +dualdriver (the DUAL path's per-frame beam writes): the
#              chipset check must FAIL
set -e
cd "$(dirname "$0")"
mkdir -p build
# the modes and their frames (frames.py; --table for the HD-frame check)
python3 frames.py ../../amiga_sw/rtg/Picasso96Settings.txt > build/modes.vh
SRC="tb_rtg_crtc.v ../../rtl/rtg/rtg_crtc.v ../../rtl/minimig/agnus_beamcounter.v"
iverilog -g2012 -I build -o build/tb.vvp $SRC
iverilog -g2012 -I build -DRTG_CRTC_MUTANT -o build/tb_mut.vvp $SRC
fail=0
# the three runs at once; SIM: a prefix for each (e.g. a slot lock and nice)
$SIM vvp -n build/tb.vvp > build/bench.log &
$SIM vvp -n build/tb_mut.vvp > build/mutant.log &
$SIM vvp -n build/tb.vvp +dualdriver > build/dual.log &
wait
grep -E "^(ok|FAIL|chipset|modes|PASS|FAILED)" build/bench.log
grep -q "^PASS" build/bench.log && echo "  pass  bench" || { echo "  FAIL  bench"; fail=1; }
grep -q "^FAIL mode" build/mutant.log && echo "  pass  mutant (line one clock long) fails: $(grep -c '^FAIL mode' build/mutant.log) modes" \
	|| { echo "  FAIL  the mutant passed"; fail=1; }
grep -qE '^chipset: .*( [1-9][0-9]* not PAL|DUAL SET)' build/dual.log && echo "  pass  dual (DUAL path's beam writes) fails: $(grep '^chipset' build/dual.log)" \
	|| { echo "  FAIL  the dual mutant passed"; fail=1; }
[ $fail -eq 0 ] && echo "ALL TESTS PASSED" || { echo "FAILURES"; exit 1; }
