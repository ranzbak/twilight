#!/usr/bin/env bash
# F01 critic: faults of my own for sim/kbd_gate/formal.sh; then its proof with a reset of only 1 clock or more (must fail: what then goes wrong)
cd "$(dirname "$0")/../kbd_gate"; mkdir -p build
sed "/^U=/,\$d; s|cd \"\$(dirname \"\$0\")\"|cd \"$PWD\"|; s|B=build/f\$|B=build/fc|; s|mkdir -p build/f;|mkdir -p build/fc;|" formal.sh > build/part.sh
export INSLOT=1; . build/part.sh; set +e; U=../../$F; echo "unchanged: $(prove $U)"
while IFS='~' read -r n f; do sed -E "$f" $U > $B/bad.v; cmp -s $B/bad.v $U && { echo "$n: changes nothing"; continue; }
	prove $B/bad.v > /dev/null && echo "NOT FOUND: $n" || echo "found: $n ($(grep -hoE 'Assert failed in top' $B/b.log $B/i.log 2>/dev/null | sort -u))"; done <<'E2'
the sweep stops at 127~s/else if \(!sweep\[7\]\)    sweep/else if (sweep[6:0] != 7'd127)    sweep/
a second reset does not clear~s/if \(reset \&\& !reset_d\) sweep/if (reset \&\& !reset_d \&\& !sweep[7]) sweep/
written without clk7_en~s/\(!reset \&\& clk7_en \&\& we\)/(!reset \&\& we)/
b's code for a~s/wire \[7:0\] code  = strobe_a \? code_a : code_b/wire [7:0] code  = strobe_b ? code_b : code_a/
clr beats an event~s/wire \[6:0\] wi = \(pass_a \|\| pass_b\) \? code/wire [6:0] wi = (!clr \&\& (pass_a || pass_b)) ? code/
E2
sed -i 's/held < 130) assume (reset)/held < 2) assume (reset)/' $B/top.v; echo "reset of 2 clocks: $(prove $U)"; grep -h "Assert failed" $B/b.log $B/i.log
