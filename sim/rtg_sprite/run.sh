#!/bin/bash
# rtg_sprite bench (rtl/rtg/rtg_sprite.v, the RTG mouse sprite): bash sim/rtg_sprite/run.sh [leg...]
# Legs: hc2 hc3 hc4 (HiColor, 2 / 3 / 4 clk_114 per pixel: 56.72 / 37.81 / 28.36 MHz),
# cl1 cl15 cl2 cl4 (CLUT, 1 / 1.5 / 2 / 4: 113.44 / 75.62 / 56.72 / 28.36 MHz).
set -e
cd "$(dirname "$0")"
B=${TMPDIR:-/tmp}/rtg_sprite_tb.vvp
iverilog -g2012 -o "$B" tb.v ../../rtl/rtg/rtg_sprite.v
declare -A LEG=([hc2]="+cpp=2" [hc3]="+cpp=3 +w=640" [hc4]="+cpp=4" \
                [cl1]="+clut +cpp=1" [cl15]="+clut +pw=2" [cl2]="+clut +cpp=2" [cl4]="+clut +cpp=4")
legs=${*:-hc2 hc3 hc4 cl1 cl15 cl2 cl4}
fail=0
for l in $legs; do
    echo "== $l"
    vvp -n "$B" ${LEG[$l]} > "${B%.vvp}_$l.log"
    grep -E "^(rtg_sprite|FAIL|PASS)" "${B%.vvp}_$l.log" | head -12
    grep -q "^PASS" "${B%.vvp}_$l.log" || fail=1
done
[ $fail = 0 ] && echo "ALL PASS" || { echo "SOME FAILED"; exit 1; }
