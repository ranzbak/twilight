#!/usr/bin/env bash
# Scheduler parameter sweep over run.sh (findings/rtg-review/sched-tuning.md).
#   ./sweep.sh <configs> [legs]     configs: lines "tag  -DSCHED_X=.. -DSCHED_Y=..", # comments
#   P=3 ./sweep.sh ...              configs at once (each runs its legs one after the other)
# One line per config and leg in build/sweep_<configs basename>.txt.
cd "$(dirname "$0")"
cfg=$(readlink -f "$1"); shift
LEGS=${*:-720p32 720p16}
out=build/sweep_$(basename "$cfg" .txt).txt
mkdir -p build; : > "$out"
grep -v '^\s*#' "$cfg" | grep -v '^\s*$' | xargs -P ${P:-3} -L 1 bash -c '
  tag=$0; x="$*"
  RUNTAG=$tag XDEFS="$x" ./run.sh '"$LEGS"' > build/run_$tag.txt 2>&1
  for l in '"$LEGS"'; do
    f=build/tb_${tag}_$l.log
    s=$(grep -h SUMMARY $f | sed "s/.*SUMMARY //;s/, blit errors.*//")
    st=$(grep -h STATS $f | sed "s/RTG_DDR3 STATS //" | tr "\n" " ")
    u=$(grep -h "scan-out:" $f | sed "s/.*words, //")
    echo "$tag [$x] $l: $s | $st| $u | $(grep -h "TB:" $f)"
  done' >> "$out"
sort "$out"
