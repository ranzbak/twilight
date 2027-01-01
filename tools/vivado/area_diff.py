#!/usr/bin/env python3
"""Size of each block synthesised for area, before and after.

area_diff.py <before util_hier.rpt> <after util_hier.rpt> [list.xdc ...]
Default list: area_blocks_more.xdc.  Both reports from the same stage and with the same depth:
  report_utilization -hierarchical -hierarchical_depth 12 -file util_hier.rpt
"rest" is everything outside the listed blocks: a block that shrinks by pushing logic over its border shows there.
"""
import re, sys
from pathlib import Path

def load(f):
    t, path = {}, []
    for l in open(f):
        c = l.split('|')
        if len(c) < 11 or not c[3].strip().isdigit():
            continue
        name = c[1].strip()
        if name.startswith('('):        # a level's own part, in its total already
            continue
        d = (len(c[1]) - len(c[1].lstrip()) - 1) // 2
        path[d:] = [re.sub(r'__\d+$', '', name)]
        v = [int(x) for x in c[3:11]]   # LUTs, logic, LUTRAM, SRL, FFs, RAMB36, RAMB18, DSP
        t['/'.join(path[1:])] = v[0], v[4], v[5] + v[6] / 2, v[7]
    return t

if len(sys.argv) < 3:
    sys.exit(__doc__)
old, new = load(sys.argv[1]), load(sys.argv[2])
lists = sys.argv[3:] or [Path(__file__).parents[2] / 'fpga/openaars/aars_v5.0/xc7a100t/area_blocks_more.xdc']
cells = [m for f in lists for m in re.findall(r'^set_property BLOCK_SYNTH.*get_cells (?:-quiet )?([^]]+)]', Path(f).read_text(), re.M)]
rows = [(c, old.get(c), new.get(c)) for c in cells]
top = [c for c in cells if not any(c.startswith(o + '/') for o in cells)]
both = [c for c in top if c in old and c in new]
rest = [tuple(t[''][i] - sum(t[c][i] for c in both) for i in range(4)) for t in (old, new)]
print(f"{'block':60} {'LUTs':>6} {'after':>6} {'diff':>6} {'FFs':>6} {'RAM':>5} {'DSP':>4}")
for c, a, b in rows + [('rest', *rest), ('whole design', old[''], new[''])]:
    if a and b:
        print(f"{c[-60:]:60} {a[0]:6} {b[0]:6} {b[0]-a[0]:+6} {b[1]-a[1]:+6} {b[2]-a[2]:+5.1f} {b[3]-a[3]:+4}")
    else:
        print(f"{c[-60:]:60} not in {'the first' if not a else 'the second'} report")
