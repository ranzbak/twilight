#!/usr/bin/env python3
"""Checks of the native-pixel scaler on the cols pattern (findings/hdmi/
native-scaler-plan.md S0; nat_model.py makes the pattern and the model).

  nat_check.py MODE KERNEL PIC
      PIC: an HD frame of MODE's cols pattern, tb_crt_frame +out's
      PREFIX_<n>.hex or a PNG (nat_model.py render).  KERNEL sharp | area.

The pattern's green bands and red stripes are found in the picture itself
(runs of lit rows / columns), so a wrong geometry shows as a failed check,
not as a wrong lookup.  In the middle row of each green band the runs of
lit pixels are its columns, in the middle column of each red stripe the
runs of lit rows are its lines.  Per run: the energy e, the sum of its
linear light ((code / 255)^2.4) in HD px of white, and its centroid.
s = the intended HD px per source px (MODE's dx, dy).
  (a) e against s: Area |e - s| <= 1/64, Sharp <= 0.5
  (b) every source column / line is there: each band and stripe has as
      many runs as the pattern has columns / lines in it (none lost or
      merged; e > 0 follows)
  (c) the centroids in source order are monotonic, and at X0 + (j + 0.5) s
      (X0 fitted) within the ideal kernel's own error + 0.02 px (pos_bound:
      Area max(1/(8 s), (1 - s)/2)); not for Sharp below 1 px per source
      px (superhires: it aliases, Paul's Q3 answer is "use Area")
  (d) the picture's centre (X0 + width s / 2) at MODE's centre, HD x 640,
      y 360 within 0.5 px
A column run that starts at HD x 1 is left out of (a) and (c): HD column 0
is black in every mode (signal_generator, as nat_model.py compare has it),
so a picture 1280 wide loses half its first column there.
Per axis and resolution prints the extremes; exit 1 on any failure.

Tolerances: one Area run has up to two partly lit pixels, each within half
a code step of white in light (2.4 / 255 / 2 = 0.0047 px): 1/64.  Sharp
ramps its edges over half an HD px, so e can be off by up to 0.5 (a source
pixel 1.5 px wide can come out 1.0 or 2.0).  Centroids of a box sampled at
whole pixels are off by up to 1/(8 s) (Area) -- 0.1 px at s = 1.3 (hires)
-- and a little more with Sharp's steeper edges; a scale error drifts far
more (1.45 against 1.5 over 640 pixels: 32 px).  The plan's first figures
(Area 1/256, centroids 0.05 px) are below what quantisation and whole-pixel
sampling allow.
"""
import sys
import numpy as np
from PIL import Image
import nat_model as N

TOL_E = {'sharp': 0.5, 'area': 1 / 64}


def pos_bound(s, kern):
    """the largest centroid error of one source px (s HD px wide) through
    the ideal kernel, sampled at whole pixels, over every phase"""
    t = np.linspace(0, 1, 401)[:, None]
    n = np.arange(-2, int(s) + 3)[None, :]
    lo = n + (0.25 if kern == 'sharp' else 0.0)
    w = 0.5 if kern == 'sharp' else 1.0
    v = np.clip(np.minimum(lo + w, t + s) - np.maximum(lo, t), 0, None) / w
    return float(np.abs((v * (n + 0.5)).sum(1) / v.sum(1) - (t[:, 0] + s / 2)).max())
TOL_CENTRE = 0.5


def load(fn):
    if fn.endswith('.png'):
        return np.array(Image.open(fn).convert('RGB'))
    v = np.array([int(l, 16) for l in open(fn) if l.strip()], np.uint32).reshape(N.OH, N.OW)
    return np.stack([(v >> 16) & 255, (v >> 8) & 255, v & 255], -1).astype(np.uint8)


def runs(lit):
    """[start, end) of each run of True"""
    d = np.diff(np.concatenate([[0], lit.astype(np.int8), [0]]))
    return list(zip(np.nonzero(d == 1)[0], np.nonzero(d == -1)[0]))


def measure(L):
    """energy and centroid (pixel n's centre at n + 0.5) of each lit run of L"""
    out = []
    for a, b in runs(L > 0):
        e = L[a:b].sum()
        out.append((e, (np.arange(a, b) + 0.5) @ L[a:b] / e, a))
    return out


def judge(name, js, ms, s, width, want, kern, fails):
    """js: source indices, ms: (e, centroid) per run; width: the picture in
    source px; want: its centre in HD px"""
    e = np.array([m[0] for m in ms]); c = np.array([m[1] for m in ms]); j = np.array(js) + 0.5
    o = np.argsort(j)
    x0 = np.mean(c - j * s)
    res = c - x0 - j * s
    cen = x0 + width * s / 2
    tol = pos_bound(s, kern) + 0.02
    mono = bool(np.all(np.diff(c[o]) > 0))
    # Q3: superhires through Sharp aliases (its box is smaller than a sample); use Area
    ok = {'a': np.abs(e - s).max() <= TOL_E[kern], 'c': (mono and np.abs(res).max() <= tol) or (kern == 'sharp' and s < 1),
          'd': abs(cen - want) <= TOL_CENTRE}
    fails += ['%s (%s)' % (k, name) for k, v in ok.items() if not v]
    print('  %-8s %4d px, s %.4f: e - s %+.3f..%+.3f (a %s), centroid off the fit %.3f (tol %.3f), monotonic %s (c %s), centre %.2f want %d (d %s)'
          % (name, len(e), s, (e - s).min(), (e - s).max(), 'ok' if ok['a'] else 'FAIL', np.abs(res).max(), tol,
             'yes' if mono else 'NO', ('n/a, Q3' if s < 1 and kern == 'sharp' else 'ok') if ok['c'] else 'FAIL', cen, want, 'ok' if ok['d'] else 'FAIL'))


def check(mname, kern, fn):
    m = N.mode(mname)
    pic = load(fn)
    L = (pic / 255.0) ** 2.4
    green, red = N.layout(m)
    fails = []
    print('%s %s %s' % (mname, kern, fn))
    # columns: the green bands, top to bottom
    bands = runs(L[..., 1].max(1) > 0)
    if len(bands) != len(green):
        fails.append('b: %d green bands, want %d' % (len(bands), len(green)))
    else:
        per = {}
        for (r0, r1), (_, _, r, p, xs) in zip(bands, green):
            ms = measure(L[(r0 + r1) // 2, :, 1])
            if len(ms) != len(xs):
                fails.append('b: res %d band %d: %d columns, want %d' % (r, p, len(ms), len(xs)))
                continue
            keep = [i for i, (_, _, a) in enumerate(ms) if a != 1]   # HD column 0 (docstring)
            per.setdefault(r, ([], []))
            per[r][0].extend(xs[i] for i in keep); per[r][1].extend(ms[i] for i in keep)
        for r, (js, ms) in sorted(per.items()):
            name = {1: 'x', 2: 'x hires', 4: 'x shres'}[r] if m['chip'] else 'x'
            judge(name, js, ms, float(m['px'] / r / m['dx']), m['npx'] * r, m['centre'][0], kern, fails)
    # lines: the red stripes, left to right
    stripes = runs(L[..., 0].max(0) > 0)
    if len(stripes) != len(red):
        fails.append('b: %d red stripes, want %d' % (len(stripes), len(red)))
    else:
        js, ms = [], []
        for (c0, c1), (_, _, q, ls) in zip(stripes, red):
            mq = measure(L[:, (c0 + c1) // 2, 0])
            if len(mq) != len(ls):
                fails.append('b: stripe %d: %d lines, want %d' % (q, len(mq), len(ls)))
                continue
            js.extend(l - m['top'] for l in ls); ms.extend(mq)
        if ms:
            judge('y', js, ms, float(1 / m['dy']), m['pich'], m['centre'][1], kern, fails)
    print('  ' + ('PASS' if not fails else 'FAIL: ' + '; '.join(fails[:8])))
    return not fails


if __name__ == '__main__':
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    sys.exit(0 if check(*sys.argv[1:]) else 1)
