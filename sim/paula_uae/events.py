#!/usr/bin/env python3
"""events.py <set> <name>...: the interrupt requests of each program (the log of run.sh) in <set> beside those of UAE alone.  For every INTREQ bit: how many were
set in both, how much later in <set> (colour clocks: times seen), and how many only one side has (within a line).  events.py --test checks itself."""
import collections, os, sys
B = 'TBE DSKBLK SOFT PORTS COPER VERTB BLIT AUD0 AUD1 AUD2 AUD3 RBF DSKSYN EXTER INTEN X'.split()
LINE, LINES = 227, 313
def sets(lines):
    """bit -> times at which it was set"""
    old, out = None, collections.defaultdict(list)
    for l in lines:
        p = l.split()
        if len(p) != 6 or p[3] != 'I': continue
        v = int(p[5], 16); t = (int(p[0]) * LINES + int(p[1])) * LINE + int(p[2])
        if old is not None:
            for b in range(16):
                if v & ~old & 1 << b: out[b].append(t)
        old = v
    return out
def match(a, b, near=LINE):
    """pairs in order of time: (differences, only in a, only in b)"""
    d, x, y, i, j = collections.Counter(), 0, 0, 0, 0
    while i < len(a) and j < len(b):
        if abs(b[j] - a[i]) <= near and not (j + 1 < len(b) and abs(b[j + 1] - a[i]) < abs(b[j] - a[i])): d[b[j] - a[i]] += 1; i += 1; j += 1
        elif b[j] < a[i]: y += 1; j += 1
        else: x += 1; i += 1
    return d, x + len(a) - i, y + len(b) - j
if __name__ == '__main__':
    if sys.argv[1:] == ['--test']:
        assert match([10, 1000, 3000], [13, 3003, 5000]) == ({3: 2}, 1, 1)
        assert sets(['1 0 0 I 0 0', '1 0 5 I 0 80', '1 0 9 I 0 0']) == {7: [LINES * LINE + 5]}; print('ok'); sys.exit()
    here = os.path.dirname(os.path.abspath(__file__)) + '/build/'
    for n in sys.argv[2:]:
        u, c = (sets(open(f'{here}{s}/{n}.log')) for s in ('uae', sys.argv[1]))
        for b in sorted(set(u) | set(c)):
            d, x, y = match(u[b], c[b])
            print(f'{n:12} {B[b]:6} both {sum(d.values()):4}  later by', ' '.join(f'{k}:{v}' for k, v in sorted(d.items(), key=lambda q: -q[1])[:8]), f' only UAE {x}' if x else '', f' only {sys.argv[1]} {y}' if y else '')
