#!/usr/bin/env bash
# mutants.sh [model.c]: plants errors in the model; at least one test's sum must change with each.  build/host's inputs must be there (make test)
cd "$(dirname "$0")"; model=${1:-../../tools/maggie/model.c}; rc=0
while IFS='~' read -r name from to; do
  python3 - "$model" "$from" "$to" > build/mut.c <<'P' || { echo "$name: the line is not in the model"; rc=1; continue; }
import sys
s = open(sys.argv[1]).read(); assert s.count(sys.argv[2]) == 1; print(s.replace(sys.argv[2], sys.argv[3]))
P
  gcc -std=gnu11 -O2 -w -DHOST -I../../tools/maggie host.c flag.c build/mut.c -o build/host_mut || exit 1
  hit=$(paste -d' ' <(build/host_mut expect build/flag.dds | grep -oE '0x[0-9a-f]{8}') <(grep -oE '0x[0-9a-f]{8}' expect.h) | awk '$1 != $2 { l = l " " NR - 1 } END { print l }')
  [ -n "$hit" ] && echo "found by test$hit: $name" || { echo "NOT FOUND: $name"; rc=1; }
done <<'M'
depth always written~if (draw && !(m->mode & MAG_NOZWRITE))~if (draw)
2:1 instead of 5:3~{8, 0, 5, 3}~{8, 0, 6, 2}
add without limit~s + t > 255 ? 255 : s + t~(s + t) & 255
multiply without + 1~t * (s + 1) >> 8~t * s >> 8
every level one off~int l = 24;~int l = 25;
the smallest level is never used~l < 5 ? 5 : l~l < 6 ? 6 : l
no smallest level~l < 5 ? 5 : l~l < 4 ? 4 : l
no clamp~clamp = m->mode & MAG_CLAMP~clamp = 0
see-through texels drawn~return c0 > c1 || i != 3~return 1
light not stepped~m->run.light += m->dlight;~
continue starts again~!(m->len & MAG_CONTINUE)~1
bilinear off~bil = m->mode & MAG_BILINEAR~bil = 0
light colour lost~m->col >> (16 - 8 * k)~0xffffff >> (16 - 8 * k)
depth not stepped~m->run.z += m->dz;~
16 bit target as 15 bit~(rgb >> 5 & 0x07e0)~(rgb >> 5 & 0x07c0)
M
exit $rc
