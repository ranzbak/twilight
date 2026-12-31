#!/bin/bash
# rtg_sprite bench (rtl/rtg/rtg_sprite.v, the RTG mouse sprite): bash sim/rtg_sprite/run.sh [leg...]
# Legs: hc2 hc3 hc4 (HiColor, 2 / 3 / 4 clk_114 per pixel: 56.72 / 37.81 / 28.36 MHz),
# cl1 cl15 cl2 cl4 (CLUT, 1 / 1.5 / 2 / 4: 113.44 / 75.62 / 56.72 / 28.36 MHz);
# run.sh mutants: planted faults in it, each must be found.
# d_<leg>: with EAGA = 1 and after it Apollo's old pointer through its own door.
set -e
cd "$(dirname "$0")"
B=${TMPDIR:-/tmp}/rtg_sprite_tb.vvp
iverilog -g2012 -o "$B" tb.v ../../rtl/rtg/rtg_sprite.v
iverilog -g2012 -P tb.EAGA=1 -o "$B.door" tb.v ../../rtl/rtg/rtg_sprite.v
declare -A LEG=([hc2]="+cpp=2" [hc3]="+cpp=3 +w=640" [hc4]="+cpp=4" \
                [cl1]="+clut +cpp=1" [cl15]="+clut +pw=2" [cl2]="+clut +cpp=2" [cl4]="+clut +cpp=4")
if [ "$1" = mutants ]; then      # planted faults in Apollo's door, each must fail in leg d_hc2
    declare -A M=([x16]='s/lrst \& asl, 3.d0/1'"'"'b0, 3'"'"'d0/' [y8]='s/\{8.d0, as, 3.d1\}/12'"'"'d1/' [wide]='s/rx_d\[11:5\] == 7.d0 && !\(apl && rx_d\[4\]\)/rx_d[11:5] == 7'"'"'d0/' \
        [high]='s/ryn\[11:5\] == 7.d0 && !\(apl && ryn\[4\]\)/ryn[11:5] == 7'"'"'d0/' [zoom]='s/zoom && !ap && !np/zoom/' [app]='s/EAGA != 0 && app/1'"'"'b0/' [ena]='s/\(as \|\| /(1'"'"'b0 || /' [hid]='s/ && !hid//')
    rc=0
    for m in "${!M[@]}"; do
        sed -E "${M[$m]}" ../../rtl/rtg/rtg_sprite.v > "$B.$m.v"
        ! cmp -s "$B.$m.v" ../../rtl/rtg/rtg_sprite.v || { echo "$m: the edit found nothing"; rc=1; continue; }
        iverilog -g2012 -P tb.EAGA=1 -o "$B.mut" tb.v "$B.$m.v"
        vvp -n "$B.mut" +door +cpp=2 > "$B.log"
        if grep -q "^PASS" "$B.log"; then echo "MISSED $m"; rc=1; else echo "found $m: $(grep -m1 ^FAIL "$B.log")"; fi
    done
    exit $rc
fi
legs=${*:-hc2 hc3 hc4 cl1 cl15 cl2 cl4 d_hc2 d_hc3 d_hc4 d_cl1 d_cl15 d_cl2 d_cl4}
fail=0
for l in $legs; do
    echo "== $l"
    case $l in d_*) X="$B.door"; O="+door ${LEG[${l#d_}]}";; *) X=$B; O=${LEG[$l]};; esac
    vvp -n "$X" $O > "${B%.vvp}_$l.log"
    grep -E "^(rtg_sprite|FAIL|PASS)" "${B%.vvp}_$l.log" | head -12
    grep -q "^PASS" "${B%.vvp}_$l.log" || fail=1
done
[ $fail = 0 ] && echo "ALL PASS" || { echo "SOME FAILED"; exit 1; }
