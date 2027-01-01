#!/bin/bash
# HRTmon freeze on the 68040 (cart.v), the PS/2 Pause key (ciaa_ps2keyboard_map.v)
# and the held-key releases before a freeze (amiga_keyboard.v, kbd_freeze_tb.v).
# ./run.sh: the current RTL (expects PASS); ./run.sh old: the RTL before the
# fixes, from git (expects FAIL); kbd_freeze also runs two mutants (expect FAIL):
# norel (freeze without the releases) and norescan (no scan after a key event).
set -e
HERE=$(cd "$(dirname "$0")" && pwd); ROOT=$(cd "$HERE/../.." && pwd)
B=$HERE/build; mkdir -p $B
BASE=d5f8f489   # openaars-040-56mhz before the fixes
rc=0
for mode in ${*:-new old}; do
  cart=$ROOT/rtl/minimig/cart.v; kmap=$ROOT/rtl/minimig/ciaa_ps2keyboard_map.v; want=PASS
  if [ "$mode" = old ]; then
    git -C $ROOT show $BASE:rtl/minimig/cart.v > $B/cart_old.v
    git -C $ROOT show $BASE:rtl/minimig/ciaa_ps2keyboard_map.v > $B/kmap_old.v
    cart=$B/cart_old.v; kmap=$B/kmap_old.v; want=FAIL
  fi
  for t in cart:$cart kbd_pause:$kmap; do
    tb=${t%%:*}; src=${t#*:}
    iverilog -g2012 -o $B/${tb}_$mode.vvp $HERE/${tb}_tb.v $src 2>&1 | grep -v -i warning || true
    out=$(vvp -n $B/${tb}_$mode.vvp | grep -E '(PASS|FAIL) \(')
    echo "$mode $tb: $out (want $want)"
    echo "$out" | grep -q "$want" || rc=1
  done
done
K=$ROOT/rtl/minimig/amiga_keyboard.v
sed 's/      SCAN: if (down\[idx\]) begin/      SCAN: if (1'"'"'b0) begin/' $K > $B/kbd_norel.v
sed 's/              if (again || busy) begin/              if (1'"'"'b0) begin/' $K > $B/kbd_norescan.v
for m in new:$K:PASS norel:$B/kbd_norel.v:FAIL norescan:$B/kbd_norescan.v:FAIL; do
  IFS=: read mode src want <<< "$m"
  if [ $mode != new ] && cmp -s $src $K; then echo "$mode kbd_freeze: the mutant did not apply"; rc=1; continue; fi
  for s in 0 1; do     # CHIPSET_LUTRAM
  iverilog -g2012 -DCHIPSET_LUTRAM=$s -s kbd_freeze_tb -o $B/kbd_freeze_$mode.vvp $HERE/kbd_freeze_tb.v $src 2>&1 | grep -v -i warning || true
  out=$(vvp -n $B/kbd_freeze_$mode.vvp | grep -E '^(PASS|FAIL) \(')
  echo "$mode kbd_freeze, CHIPSET_LUTRAM=$s: $out (want $want)"
  echo "$out" | grep -q "$want" || rc=1
  done
done
exit $rc
