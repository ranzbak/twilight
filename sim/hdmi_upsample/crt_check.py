#!/usr/bin/env python3
"""Measurements for the CRT gates (crt_run.sh).  Pictures are tb_crt_frame
dumps: 1280x720, one RRGGBB hex word per line, raster order.

crt_check.py flat X.hex
    The left border (COLOR00 $05A, BORDER below), blue channel
    in linear light (gamma 2.4): light relative to the source colour, and the
    low-frequency beat (spectral content below 0.3 cycles per HD row, RMS /
    mean): the scanline structure the eye does not blur away.
crt_check.py lace PHASEFILE FIELD_A FIELD_B
    Source position shift (cur line + fraction of y) between two fields of
    an interlaced run (tb +lace), in input lines modulo 1: mean |shift|
    over HD lines 100..700.
crt_check.py split X.hex
    tb +split picture with the H filters on (scanlines off): every HD row
    with stripes must show exactly one horizontal kernel -- edge values
    {63, 191} = [1 2 1]/4 (lowres) or {31, 223} = [1 6 1]/8 (hires) -- and
    the one for its input line: green stripes lowres, red stripes hires,
    blue C8 (switched to hires before the mid-line sample) hires, blue 64
    (switched after it) lowres.
crt_check.py mask X.hex PERIOD
    Phosphor mask, scanlines off: in the left border (COLOR00 $05A,
    BORDER below) green and blue each repeat with PERIOD HD
    pixels and no shorter period, lit columns at least 1.15x the dimmed
    ones (linear), green and blue lit in different columns, and the mean
    light of each within 3 % of the source (the LUT's compensation).
crt_check.py bloom X.hex REF.hex [MAXRATIO [BORDER]]
    Bloom against the same picture without it: on the white colour bar
    (WHITE below) the scanline modulation (linear light,
    (max - min) / mean over rows) is at most MAXRATIO (default 0.5) of
    REF's; the dark grey ramp steps (RAMP below, values
    below the bloom threshold) are bit-identical to REF; the blue border
    ($A blue, 0.38 light: bloom high lifts it a little) changes by less
    than BORDER (default 0.03) in light.
"""
import sys, math, collections, statistics
import numpy as np

# The regions, in the source (crt_mkframe.py: lowres hpos, lines), mapped
# onto the HD picture by the chipset geometry (nat_model.py chip50, PAL),
# rounded inwards: the same picture content whatever the scale.
def _region(h0, h1, v0, v1):
    import nat_model as N
    m = N.mode('chip50')
    return np.s_[math.ceil(N.hd_y(m, v0)):int(N.hd_y(m, v1)), math.ceil(N.hd_x(m, 4 * h0)):int(N.hd_x(m, 4 * h1))]
BORDER = _region(95, 120, 31, 298)          # the left border, COLOR00 $05A
WHITE  = _region(132.5, 165, 45.5, 73.5)    # the white colour bar
RAMP   = _region(151, 188.5, 78, 88)        # the dark grey ramp steps

def load(fn):
    a = np.array([int(l, 16) for l in open(fn)], dtype=np.uint32).reshape(720, 1280)
    return np.stack([(a >> 16) & 255, (a >> 8) & 255, a & 255], -1).astype(np.int32)

def flat(fn):
    a = load(fn).astype(float)
    col = (a[BORDER][..., 2] / 255) ** 2.4
    r = col.mean(1); m = r.mean()
    F = np.fft.rfft(r - m); f = np.fft.rfftfreq(len(r))
    low = np.sqrt((np.abs(F[(f > 0) & (f < 0.3)]) ** 2).sum() * 2) / len(r)
    light = m / (170 / 255) ** 2.4
    print('%s: light %.4f  beat %.3f%%' % (fn, light, 100 * low / m))
    return light, 100 * low / m

def lace(fn, a, b):
    ph = collections.defaultdict(dict)
    for l in open(fn):
        f = [int(x) for x in l.split()]
        ph[f[0]][f[1]] = f[7] + (f[6] & 0xFFFFF) / 2 ** 20   # "frame line ... y cur": the row's source position
    d = [(ph[b][h] - ph[a][h] + 0.5) % 1 - 0.5 for h in range(100, 700)]
    v = statistics.mean(abs(x) for x in d)
    print('source position, field %d -> %d: mean |shift| %.4f input line (min %.3f, max %.3f)' % (a, b, v, min(d), max(d)))
    return v

def split(fn):
    a = load(fn)
    LO, HI = {63, 191}, {31, 223}
    seen = collections.Counter(); bad = 0
    for y in range(720):
        row = a[y]
        r, g, bl = row[:, 0], row[:, 1], row[:, 2]
        if r.max() == 0 and g.max() == 0:
            continue
        mid = set(int(v) for v in np.concatenate([r[(r > 0) & (r < 255)], g[(g > 0) & (g < 255)]]))
        bvals = collections.Counter(int(v) for v in bl if v != 0)
        mark = bvals.most_common(1)[0][0] if bvals else 0
        if mark == 0xC8:   kind, want = 'switch-early', 'hires'
        elif mark == 0x64: kind, want = 'switch-late', 'lowres'
        elif r.max() > 0 and g.max() == 0: kind, want = 'hires', 'hires'
        elif g.max() > 0 and r.max() == 0: kind, want = 'lowres', 'lowres'
        else:
            # a marked row also has the blur of its blue marker against the
            # black border in blue only; anything else mixed is an error
            kind, want = 'mixed', None
        got = 'lowres' if mid and mid <= LO else 'hires' if mid and mid <= HI else ('none' if not mid else 'both:%s' % sorted(mid))
        ok = (want is not None and got == want)
        if not ok:
            bad += 1
            if bad <= 10: print('row %d: %s line, edge values %s -> %s (want %s)' % (y, kind, sorted(mid), got, want))
        seen[kind] += 1
    print('split: rows checked %s, wrong %d' % (dict(seen), bad))
    return bad == 0 and all(seen[k] > 0 for k in ('lowres', 'hires', 'switch-early', 'switch-late'))

def mask(fn, period):
    a = load(fn).astype(float)
    ok = True
    lit = {}
    for ch, name, src in ((1, 'green', 0x55), (2, 'blue', 0xAA)):
        L = ((a[BORDER][..., ch] / 255) ** 2.4).mean(0)      # column profile
        rows = (a[BORDER][..., ch] != a[BORDER][..., ch][0:1]).any(1).sum()
        def same(p): return np.abs(L[p:] - L[:-p]).max() <= 0.002 * L.max() + 1e-9
        per = next((p for p in range(1, 7) if same(p)), 0)
        hi, lo = L.max(), L.min()
        light = L.mean() / (src / 255) ** 2.4
        lit[name] = int(np.argmax(L[:per])) if per else -1
        print('mask %s: period %d, lit/dim %.3f, light %.4f, rows unlike row 0: %d' % (name, per, hi / max(lo, 1e-9), light, rows))
        ok &= (per == period) and hi / max(lo, 1e-9) >= 1.15 and abs(light - 1) <= 0.03 and rows == 0
    print('mask: lit column green %d, blue %d' % (lit['green'], lit['blue']))
    return ok and lit['green'] != lit['blue']

def bloom(fn, ref, maxratio=0.5, border=0.03):
    a, r = load(fn).astype(float), load(ref).astype(float)
    def mod(x):
        p = ((x[WHITE] / 255) ** 2.4).mean((1, 2))
        return (p.max() - p.min()) / p.mean()
    ma, mr = mod(a), mod(r)
    dark = (a[RAMP] != r[RAMP]).any(-1).sum()
    lb = lambda x: ((x[BORDER][..., 2] / 255) ** 2.4).mean()
    bl = lb(a) / lb(r)
    print('bloom: white bar modulation %.4f (without %.4f, ratio %.3f), dark ramp pixels changed %d, border light x%.4f'
          % (ma, mr, ma / mr, dark, bl))
    return ma <= maxratio * mr and dark == 0 and abs(bl - 1) < border

if __name__ == '__main__':
    cmd = sys.argv[1]
    if cmd == 'flat':
        flat(sys.argv[2])
    elif cmd == 'lace':
        lace(sys.argv[2], int(sys.argv[3]), int(sys.argv[4]))
    elif cmd == 'split':
        sys.exit(0 if split(sys.argv[2]) else 1)
    elif cmd == 'mask':
        sys.exit(0 if mask(sys.argv[2], int(sys.argv[3])) else 1)
    elif cmd == 'bloom':
        sys.exit(0 if bloom(sys.argv[2], sys.argv[3], *map(float, sys.argv[4:6])) else 1)
