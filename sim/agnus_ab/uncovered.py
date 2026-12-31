#!/usr/bin/env python3
"""uncovered.py <coverage.dat>: what a run left untouched in the new copy of Agnus: lines never reached, bits that never changed."""
import collections, re, sys
n = collections.Counter()
for line in open(sys.argv[1], encoding='latin1'):
    m = re.match(r"C '(.*)' (\d+)$", line)
    if not m: continue
    k = dict(x.split('\x02', 1) for x in m[1].split('\x01') if '\x02' in x)
    if '.ab.n.' not in k.get('h', '') + '.': continue
    kind = k['page'].split('/')[0]
    n[kind, k['f'].split('/')[-1], int(k['l']), k.get('o', '')] += int(m[2])
total = collections.Counter(); bad = collections.defaultdict(list)
for (kind, f, l, o), c in n.items():
    total[kind, c > 0] += 1
    if not c: bad[kind, f].append((l, o))
for (kind, f), v in sorted(bad.items()):
    print(f'{kind} {f}: ' + ', '.join(f'{l} {o}'.strip() for l, o in sorted(v)))
for kind in sorted({k for k, _ in total}):
    print(f'{kind}: {total[kind, True]} of {total[kind, True] + total[kind, False]} reached')
