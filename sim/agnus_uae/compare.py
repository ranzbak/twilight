#!/usr/bin/env python3
"""compare.py <uae.dma> <ours.dma> [-v] [-n LINES]: what every DMA slot did on UAE and on our chipset, one line for each engine:
  same      same work in the same slots
  moved     same work (register, address, data) in the same order on every line, some of it in other slots
  DIFFERS   other work
The CPU's slots are left out.  -v lists the slots that differ.  Exit code 1 when an engine DIFFERS or moved."""
import argparse, collections, sys

ENG = ['ref', 'dsk', 'aud', 'spr', 'cop', 'bpl', 'blt']

once = {}                 # every blitter slot of the whole record, in order
def load(name):
    """{frame: {engine: {(line, colour clock): (register, address, data)}}} without the CPU"""
    out, end = {}, None
    once[name] = []
    for l in open(name):
        w = l.split()
        if w[0] == 'end': end = int(w[1]); continue
        if len(w) != 7 or w[3] == 'cpu': continue
        if w[3] in ('blt', 'BLT'): once[name].append((w[4], w[5], w[6]))
        if w[3] == 'BLT': continue
        out.setdefault(int(w[0]), {e: {} for e in ENG})[w[3]][int(w[1]), int(w[2])] = (w[4], w[5], w[6])
    return out, end

def clean(e, frame, loose):
    """Without what the two sides write down differently: the refresh's address, registers of dummy cycles, addresses that move on from frame to frame."""
    r = {}
    for p, (reg, addr, data) in frame[e].items():
        if e == 'cop' and reg == '1fe' and p[1] == 0xE0: continue      # the Copper keeps this slot and does nothing in it; UAE does not write that down
        if e == 'ref': reg = addr = data = ''
        if e in loose: addr = data = ''
        r[p] = (reg, addr, data)
    return r

def lines(r):
    d = collections.defaultdict(list)
    for (v, h), x in sorted(r.items()): d[v].append((h, x))
    return d

def engine(e, u, o):
    """(verdict, text, details)"""
    if u == o: return 'same', f'{len(u)} slots', []
    a, b, bad = lines(u), lines(o), []
    shifts = collections.Counter()
    for v in sorted(set(a) | set(b)):
        x, y = a.get(v, []), b.get(v, [])
        if [i[1] for i in x] == [i[1] for i in y]: shifts.update(j[0] - i[0] for i, j in zip(x, y))
        else: bad.append(v)
    if e == 'blt' and bad:        # a blit runs over many lines: its order counts, not the line
        if [i[1] for i in sorted(u.items())] == [i[1] for i in sorted(o.items())]:
            return 'moved', f'{len(u)} slots, same order, first {min(u)} here {min(o)}, last {max(u)} here {max(o)}', []
    if not bad: return 'moved', f'{len(u)} slots, by colour clocks: ' + ', '.join(f'{k:+d} ({n})' for k, n in shifts.most_common(6)), \
        [f'line {v}: ' + ' '.join(f'{i[1][0]}@{i[0]:02x}>{j[0]:02x}' for i, j in zip(a[v], b[v]) if i[0] != j[0]) for v in a if a[v] != b[v]]
    det = []
    for v in bad:
        x, y = dict(a.get(v, [])), dict(b.get(v, []))
        det.append(f'line {v}: ' + '; '.join(f'{h:02x}: {" ".join(x[h]) if h in x else "-"} here {" ".join(y[h]) if h in y else "-"}' for h in sorted(set(x) | set(y)) if x.get(h) != y.get(h)))
    return 'DIFFERS', f'{len(u)} slots, here {len(o)}; {len(bad)} lines from {bad[0]} to {bad[-1]}', det

def cpu(slow, fast):
    """Do the other engines' slots depend on the CPU?"""
    u, _ = load(slow); w, _ = load(fast)
    if not any(x[1] >= '010000' for f in u.values() for x in f['cop'].values()): return 'no Copper list of its own: it needs more of the library than loader.s has'
    loose = moving(u) | moving(w)
    last = clean_all(u[max(u)], loose)
    if any(clean_all(w[f], loose) == last for f in w): return 'ok' if steady(u, loose) else 'ok, frames differ'
    f = clean_all(w[max(w)], loose)
    return 'cpu ' + ' '.join(e for e in ENG if f[e] != last[e])

def moving(u): return {'spr'} if any(f['spr'] != u[max(u)]['spr'] for f in u.values()) else set()
def clean_all(f, loose): return {e: clean(e, f, loose) for e in ENG}
def steady(u, loose): return any(clean_all(u[f], loose) == clean_all(u[max(u)], loose) for f in list(u)[:-1])

def compare(uae, ours):
    u, _ = load(uae); o, end = load(ours)
    if not u or not o: return None
    fu = sorted(u)
    loose = moving(u)
    best = None
    for fo in sorted(o)[-2:] if len(o) > 1 else sorted(o):          # the two fields of an interlaced picture
        r = [(e, *engine(e, clean(e, u[fu[-1]], loose), clean(e, o[fo], loose))) for e in ENG]
        score = sum({'same': 0, 'moved': 1, 'DIFFERS': 100}[x[1]] for x in r)
        if best is None or score < best[0]: best = (score, fo, r)
    if not any(x[0] == 'blt' and x[2] != '0 slots' for x in best[2]):       # blits only at the start: compare those, in their order
        a, b = once[uae], once[ours]
        n = min(len(a), len(b)); bad = [i for i in range(n) if a[i] != b[i]]
        if len(a) != len(b) or bad:
            best = best[0] + 100, best[1], best[2] + [('blt', 'DIFFERS', f'{len(a)} slots at the start, here {len(b)}; {len(bad)} not alike', [f'slot {i}: {" ".join(a[i])} here {" ".join(b[i])}' for i in bad])]
        elif n: best[2].append(('blt', 'same', f'{n} slots at the start, in their order', []))
    return steady(u, loose), best

if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--cpu', action='store_true', help='both records are from UAE, with two CPUs')
    p.add_argument('uae'); p.add_argument('ours'); p.add_argument('-v', action='store_true'); p.add_argument('-n', type=int, default=12)
    a = p.parse_args()
    if a.cpu: print(cpu(a.uae, a.ours)); sys.exit()
    c = compare(a.uae, a.ours)
    if c is None: sys.exit('empty record')
    if load(a.ours)[1] is None: sys.exit('our record is not finished: the simulation ended too early')
    still, (score, fo, r) = c
    if not still: print('UAE: no two frames alike')
    for e, verdict, text, det in r:
        if text == '0 slots': continue
        print(f'  {e} {verdict:8}{text}')
        if a.v: print('\n'.join('      ' + d[:1000] for d in det[:a.n]))
    sys.exit(score > 0)
