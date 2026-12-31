"""cover.py <new>: every bit of every black box's and memory's input in build/cover.json (proof.sh cover): compared by an $equiv of two different nets,
the same constant, or a wire from an input of the top.  Anything else, and a port that is not in the comparison at all, is an error."""
import json, re, sys
new = sys.argv[1]
eq = json.load(open('build/cover.json'))['modules']['eq']
pair = {c['connections']['Y'][0]: (c['connections']['A'][0], c['connections']['B'][0]) for c in eq['cells'].values() if c['type'] == '$equiv'}
top = {x for p in eq['ports'].values() if p['direction'] == 'input' for x in p['bits']}
want = {}
for l in open(f'build/{new}.il'):
    if r := re.match(r'  wire (?:width (\d+) )?output \d+ \\(\S+\.\w+)$', l): want[r[2]] = int(r[1] or 1)
count, bad, seen = {}, {}, {}
for p, v in eq['ports'].items():
    b = re.sub(r'\[\d+\]$', '', p)
    for x in v['bits'] if b in want else ():
        seen[b] = seen.get(b, 0) + 1
        a, g = pair.get(x, (x, x))
        t = 'compared' if a != g else 'clock of a read without one' if a == 'x' and b.endswith('.RD_CLK') else 'undefined' if a == 'x' else 'constant' if isinstance(a, str) else 'top input' if a in top else 'other'
        count[t] = count.get(t, 0) + 1
        if t in ('undefined', 'other'): bad[b, t] = bad.get((b, t), 0) + 1
miss = [b for b in want if seen.get(b, 0) < want[b]]
print(f'cover {new}: {len(want)} inputs, {sum(want.values())} bits: {count}; missing: {miss}; look at: {bad}')
sys.exit(bool(miss or bad) or not count.get('compared'))
