#!/usr/bin/env bash
# maggie_draw against the model (tools/maggie/model.c), Verilator.
#   run.sh [batches]      every build of the unit, then clocks per pixel
#   run.sh mutants        errors planted in the RTL; each must be found
# JOBS=2: processes at a time (default 1)
set -euo pipefail
cd "$(dirname "$0")"; root=$(cd ../../.. && pwd); mkdir -p build; JOBS=${JOBS:-1}
build() { # directory of the RTL, name, BILINEAR BLEND MIP
  nice -n 19 verilator --cc --exe --build -j "${J:-$JOBS}" -O3 --x-assign unique --x-initial unique -Wall -Wno-fatal -Wno-UNUSEDSIGNAL -Wno-DECLFILENAME -Wno-UNUSEDPARAM \
    --top-module tb_top -GBILINEAR="$3" -GBLEND="$4" -GMIP="$5" -CFLAGS "-O2 -DBILINEAR=$3 -DBLEND=$4 -DMIP=$5" \
    --Mdir "$PWD/build/$2" -o tb "$PWD/tb_top.v" "$1"/maggie_{fifo,lod,tex,line,pix,draw}.v "$PWD/tb.cpp" "$PWD/build/model.o" > "build/$2.log" 2>&1 \
    || { tail -30 "build/$2.log"; exit 1; }
  if grep -q '%Warning' "build/$2.log"; then grep '%Warning' "build/$2.log"; exit 1; fi
}
gcc -std=gnu11 -O2 -Wall -c "$root/tools/maggie/model.c" -o build/model.o
if [ "${1:-}" != mutants ]; then
  n=${1:-400}
  for c in "1 1 1" "0 1 1" "1 0 1" "0 0 0"; do
    read -r a b m <<< "$c"; build "$root/rtl/maggie" "v$a$b$m" "$a" "$b" "$m"
    echo "BILINEAR=$a BLEND=$b MIP=$m"
    for s in 1 2 3 4; do echo "$s"; done | xargs -P "$JOBS" -I{} nice -n 19 "build/v$a$b$m/tb" "$n" {}
  done
  build/v111/tb 0 1 speed
  exit
fi
rm -f build/mut.*.txt; k=0
mut1() { # number, name, file, sed expression
  local d="$PWD/build/mut_rtl$1"
  rm -rf "$d"; mkdir -p "$d"; cp "$root"/rtl/maggie/*.v "$d/"
  sed -i -E "$4" "$d/$3"
  if cmp -s "$root/rtl/maggie/$3" "$d/$3"; then echo "MUTANT $2: the expression changes nothing"; return; fi
  J=1 build "$d" "mut$1" 1 1 1 || { echo "MUTANT $2: does not build"; return; }
  if "build/mut$1/tb" 400 1 > "build/mut$1.out" 2>&1; then echo "MUTANT $2: NOT FOUND"
  else echo "mutant $2: found ($(grep -m1 FAIL "build/mut$1.out" || tail -1 "build/mut$1.out"))"; fi
}
mut() {
  k=$((k + 1)); while [ "$(jobs -rp | wc -l)" -ge "$JOBS" ]; do wait -n || true; done
  mut1 "$k" "$@" > "build/mut.$(printf %02d $k).txt" &
}
mut "depth compare turned round"          maggie_pix.v  's/r1_z <= zold/r1_z > zold/'
mut "depth: equal does not pass"          maggie_pix.v  's/r1_z <= zold/r1_z < zold/'
mut "a line buffer flush left out"        maggie_line.v 's/leave = \(w_take \|\| drain\)/leave = (w_take)/'
mut "a see-through texel drawn"           maggie_tex.v  's/p2_o <= .*/p2_o <= 1;/'
mut "texel: 5 and 3 eighths swapped"      maggie_tex.v  's/i\[0\] \? 4.d3 : 4.d5/i[0] ? 4'"'"'d5 : 4'"'"'d3/'
mut "light: rounding"                     maggie_pix.v  's/p  <= m \+ \{8.d0, a2\}/p  <= m + 16'"'"'d128/'
mut "565 to 888 without the low bits"     maggie_pix.v  's/d16\[15:11\], d16\[15:13\]/d16[15:11], 3'"'"'d0/'
mut "add does not stop at 255"            maggie_pix.v  's/a1\[7:0\] \| \{8\{a1\[8\]\}\}/a1[7:0]/'
mut "line under way ignored"              maggie_line.v 's/busy = va != vb/busy = 1'"'"'b0/'
mut "not fetched again after a drain"     maggie_line.v 's/rst \|\| drain\) force_new/rst) force_new/'
mut "drain in the clock a pixel goes"     maggie_pix.v  's/ \&\& a_wait \&\& !a_go/ \&\& a_wait/'
mut "a new job keeps the old line"        maggie_pix.v  's/a_znew <= px_first \|\|/a_znew <=/'
mut "cache not emptied"                   maggie_tex.v  's/gen \+ 4.d1/gen/'
mut "tag without the level"               maggie_tex.v  's/tag_q == \{1.b1, gen, s_tag\}/{tag_q[14:10], tag_q[6:0]} == {1'"'"'b1, gen, s_tag[6:0]}/'
mut "line below the last row"             maggie_tex.v  's/fh_ly1 = \(fh_ly \+ 8.d1\) \& .*/fh_ly1 = (fh_ly + 8'"'"'d1);/'
mut "neighbour line not looked up"        maggie_tex.v  's/fh_cy \&\& 1|fh_all = \{fh_cx \&\& fh_cy, /fh_all = {1'"'"'b0, /'
mut "clamp: last texel filtered"          maggie_tex.v  's/ \|\| \(b_clamp \&\& \(\&\(f3_u.*/;/'
mut "mip offset of the smallest level"    maggie_tex.v  's/m_s < 3.d1 \&\& top >= 3.d1/1'"'"'b0/'
mut "mip level at an exact power"         maggie_lod.v  's/, du\[31\] \&\& \(\&xu\[14:0\]\)/, 1'"'"'b0/'
mut "write passes a held read"            maggie_line.v 's/lock_r <= .*/lock_r <= 1'"'"'b0;/'
wait
cat build/mut.*.txt
[ "$(grep -c '^mutant' build/mut.*.txt | wc -l)" = "$k" ] && ! grep -q '^MUTANT' build/mut.*.txt
