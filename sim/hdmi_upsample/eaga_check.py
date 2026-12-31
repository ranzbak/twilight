#!/usr/bin/env python3
"""The checks of eaga_run.sh: eaga_check.py DIR LEG...  (the legs: see there)."""
import contextlib, io, re, sys
import scl_check

SIZE = {1: (320, 200), 2: (320, 240), 3: (320, 256), 4: (640, 400), 5: (640, 480), 6: (640, 512), 7: (960, 540),
        8: (480, 270), 9: (304, 224), 10: (1280, 720), 11: (640, 360), 12: (800, 600), 13: (1024, 768),
        14: (720, 576), 15: (848, 480), 16: (640, 400), 17: (1920, 1080), 18: (1280, 1024), 19: (1280, 800),
        20: (1440, 900), 21: (720, 405)}
D = sys.argv[1]
fail = 0
pics = {}


def ring(log, frm, lagmax=63):
    s = io.StringIO()
    with contextlib.redirect_stdout(s):
        ok = scl_check.ring(log, frm, 2, lagmax)
    m = re.search(r'lag (\S+) .*in time (\S+), (rd-wr .*?), ratio.*words (\d+)', s.getvalue())
    return ok, 'lag %s in time %s %s words %s' % m.groups() if m else s.getvalue().strip()


for leg in sys.argv[2:]:
    log = '%s/%s.log' % (D, leg)
    T = open(log).read()
    hd = {int(a): int(b) for a, b in re.findall(r'^hd frame (\d+): (\d+) lines', T, re.M)}
    pic = {int(a): b for a, b in re.findall(r'^pic (\d+): (\w+)', T, re.M)}
    wr = re.findall(r'^wr frame: W +(\d+) top +(-?\d+) H +(\d+)', T, re.M)
    m = re.search(r'^wr check: (\d+) writes, (\d+) bad', T, re.M)
    vf = re.search(r'^vsync check: \d+ frames, (\d+) faults', T, re.M)
    fol = re.findall(r'following (\d) at field +(\d+)', T)
    bad = []
    if not vf or vf[1] != '0': bad.append('vsync faults')
    if not m or m[2] != '0' or int(m[1]) < 10000: 
        if leg not in ('pal',): bad.append('wr check ' + (m[0] if m else 'missing'))
    info = ''
    if leg[0] in 'sc' and leg[1].isdigit() or leg.startswith('m_'):
        n = int(re.search(r'_?(\d+)', leg)[1] if leg[0] == 's' else leg.split('_')[1]) if leg[0] in 'sc' else {'m_free': 10, 'm_tap': 18, 'm_stb': 20}[leg]
        kind = leg.split('_')[1] if leg[0] == 's' else '313' if leg == 'm_free' else '312'
        last = max(hd)
        L = [hd[f] for f in range(last - 3, last + 1)]
        want = {'free': (750,), '312': (750,), '313': (752,), 'lace': (750, 752)}[kind]
        if kind == 'lace':
            ok = abs(sum(L) / 4 - 751.2) <= 1 and max(L) - min(L) <= 5 and (L[0] == L[2] or L[1] == L[3])
        else:
            ok = max(L) - min(L) <= 1 and all(abs(x - want[0]) <= 1 for x in L)
        if not ok: bad.append('HD frames of %s lines' % L)
        f = {(int(w), int(h)) for w, _, h in wr[-4:]}
        if f != {SIZE[n]}: bad.append('the scaler measures %s' % sorted(f))
        ok, r = ring(log, last - 2)   # "ring N" closes HD frame N - 1
        if not ok: bad.append('ring: ' + r)
        P = [pic[k] for k in range(max(pic) - 3, max(pic) + 1)]
        if len(set(P)) != 1: bad.append('the picture changes: %d of the last 4 HD frames differ' % len(set(P)))
        elif leg[0] == 's': pics.setdefault(n, {})[kind] = P[0]
        info = '%dx%d, HD %s, %s' % (*SIZE[n], ' '.join(map(str, L)), r)
        if kind == 'free' and fol: bad.append('in step')
        if kind != 'free' and not (fol and fol[-1][0] == '1'): bad.append('not in step')
    elif leg in ('aga', 'pal'):
        P = {pic[k] for k in range(max(pic) - 3, max(pic) + 1)}
        pics[leg] = P
        info = 'HD ' + ' '.join(str(hd[k]) for k in sorted(hd)[3:])
    else:
        info = 'HD ' + ' '.join(str(hd[k]) for k in sorted(hd)[3:])
        ok, r = ring(log, max(hd) - 3)
        if not ok: bad.append('ring: ' + r)
        P = {pic[k] for k in range(max(pic) - 2, max(pic) + 1)}
        if len(P) != 1: bad.append('the picture changes at the end')
        if leg == 'jit' and any(abs(hd[k] - 750) > 1 for k in sorted(hd)[-12:]): bad.append('in and out of step')
        if leg in ('palntsc', 'stop') and not (fol and fol[-1][0] == '1'): bad.append('not back in step')
    if leg in ('m_free', 'm_tap', 'm_stb'):
        print('  %s  %s: the mutant %s' % (('pass', leg, 'fails: ' + '; '.join(bad)) if bad else ('FAIL', leg, 'passes')))
        fail |= not bad
    else:
        print('  %s  %s: %s%s' % ('FAIL' if bad else 'pass', leg, info, ' -- ' + '; '.join(bad) if bad else ''))
        fail |= bool(bad)
for n, p in pics.items():
    if isinstance(n, int) and len(p) > 1:
        same = len(set(p.values())) == 1
        fail |= not same
        print('  %s  size %d: the picture %s in %s' % ('pass' if same else 'FAIL', n, 'is the same' if same else 'DIFFERS', ' '.join(p)))
if 'aga' in pics and 'pal' in pics:
    same = pics['aga'] == pics['pal'] and len(pics['pal']) == 1
    fail |= not same
    print('  %s  aga: the chipset\'s picture afterwards %s leg pal\'s' % (('pass', '=') if same else ('FAIL', 'is not')))
print('FAILURES' if fail else 'ALL TESTS PASSED')
sys.exit(1 if fail else 0)
