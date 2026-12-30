#!/usr/bin/env bash
# paula_floppy against an older version of itself: the same random disk reads,
# writes, aborts and resets into both, every output compared on every clock;
# and the registered lenzero / fifo_full against what they stand for.
#   ./run.sh            seeds 1..4 (iverilog, git)
#   REF=<commit>        the version to compare with (default: before the two became registers)
#   MUT=full|len|rst ./run.sh   planted errors, MUST FAIL
set -e
cd "$(dirname "$0")"; mkdir -p build; R=../../rtl/minimig; REF=${REF:-83e50892}; B=build/${MUT:-ok}
for f in paula_floppy paula_floppy_fifo; do
  git show "$REF:rtl/minimig/$f.v" | sed 's/\bpaula_floppy_fifo\b/old_floppy_fifo/;s/\bpaula_floppy\b/old_floppy/' > "${B}_old_$f.v"
  cp $R/$f.v "${B}_new_$f.v"
done
case "$MUT" in
  full) sed -i "s/== 12'd2048/== 12'd2047/" "${B}_new_paula_floppy_fifo.v" ;;
  len)  sed -i "s/dsklen\[13:0\]==14'd1;/dsklen[13:0]==14'd2;/" "${B}_new_paula_floppy.v" ;;
  rst)  sed -i "s/full <= 1'b0;/full <= full;/" "${B}_new_paula_floppy_fifo.v" ;;
esac
[ -z "$MUT" ] || ! cat $R/paula_floppy.v $R/paula_floppy_fifo.v | cmp -s - <(cat "${B}_new_paula_floppy.v" "${B}_new_paula_floppy_fifo.v")
iverilog -g2012 -o "$B.vvp" -s tb tb.v "${B}"_{old,new}_paula_floppy{,_fifo}.v
rc=0
for s in ${SEEDS:-1 2 3 4}; do echo $s; done | xargs -P "${JOBS:-2}" -I{} sh -c "nice -n 19 vvp -n $B.vvp +seed={} > ${B}_{}.log 2>&1"
for s in ${SEEDS:-1 2 3 4}; do grep -hE "PASS|FAIL" "${B}_$s.log" | head -3; grep -q "^PASS" "${B}_$s.log" || rc=1; done
exit $rc
