#!/usr/bin/env python3
"""compare.py <vamiga directory> <set>... [-p DIR]: lays the picture of each program (build/<set>/<name>.ppm, run.sh) beside vAmiga's (<name>.tiff there).
One line for each program: for every set the lines (of 285) that are not the same as in vAmiga's picture, and the same against the first set.
-p DIR writes them in one picture: vAmiga's (when there is one), those of the sets, a photo of a real machine.  compare.py --test checks the comparison itself."""
import argparse, os, sys
import numpy as np
from PIL import Image
W, H = 716, 285
DX, DY = 17, 0                      # where vAmiga's picture begins in UAE's; found by fit()
def ref(name): return np.asarray(Image.open(name).convert('RGB')).astype(int) >> 4
def fit(u, r):
    """the offset at which most pixels agree"""
    best = (-1,)
    for dy in range(-10, 30):
        for dx in range(-40, 60):
            a = u[max(0, dy):, max(0, dx):]; b = r[max(0, -dy):, max(0, -dx):]
            h, w = min(a.shape[0], b.shape[0]), min(a.shape[1], b.shape[1])
            best = max(best, ((a[:h:3, :w:2] == b[:h:3, :w:2]).all(2).mean(), dx, dy))
    return best
def cut(u):
    out = np.zeros((H, W, 3), int) - 1
    a = u[DY:DY + H, DX:DX + W]; out[:a.shape[0], :a.shape[1]] = a
    return out
def ours(name):
    u = np.asarray(Image.open(name).convert('RGB')).astype(int) >> 4
    return cut(u[::2])              # UAE draws every line twice
def bad(a, b):
    """lines with a pixel that differs, the part both have"""
    m = (a >= 0).all(2) & (b >= 0).all(2)
    return np.flatnonzero(((a != b).any(2) & m).any(1))
def text(l): return 'same' if len(l) == 0 else f'{len(l)} ({l[0]}-{l[-1]})'
if __name__ == '__main__':
    if sys.argv[1:] == ['--test']:
        a = np.zeros((H, W, 3), int); b = a.copy(); assert text(bad(a, b)) == 'same'
        b[7, 3] = 5; assert text(bad(a, b)) == '1 (7-7)'; b[7, 3] = -1; assert text(bad(a, b)) == 'same'; print('ok'); sys.exit()
    p = argparse.ArgumentParser(description=__doc__); p.add_argument('dir'); p.add_argument('sets', nargs='+'); p.add_argument('-p'); p.add_argument('--fit', action='store_true')
    a = p.parse_args(); here = os.path.dirname(os.path.abspath(__file__)) + '/build/'
    for d, _, fs in sorted(os.walk(a.dir)):
        for f in sorted(fs):
            if not f.endswith('.adf'): continue
            n = f[:-4]; pics = [here + f'{s}/{n}.ppm' for s in a.sets]
            if not all(map(os.path.exists, pics)): continue
            t = [f'{d}/{n}{x}.tiff' for x in ('', '_ecs') if os.path.exists(f'{d}/{n}{x}.tiff')]
            r = ref(t[0]) if t else None
            if r is not None and r.shape != (H, W, 3): r = None     # a few are cut another way
            if a.fit and r is not None: print(n, fit(np.asarray(Image.open(pics[0]).convert('RGB')).astype(int)[::2] >> 4, r))
            u = [ours(x) for x in pics]
            print(f'{n:14}', '  '.join(f'{s}: {"no picture" if r is None else text(bad(x, r))}' for s, x in zip(a.sets, u)), ' | ', '  '.join(f'{s}/{a.sets[0]}: {text(bad(x, u[0]))}' for s, x in zip(a.sets[1:], u[1:])))
            if a.p:
                os.makedirs(a.p, exist_ok=True)
                im = [Image.fromarray((x.clip(0) * 17).astype('uint8')) for x in ([r] if r is not None else []) + u]
                im += [Image.open(f'{d}/{g}').convert('RGB') for g in sorted(fs) if g.startswith(n + '_') and g.lower().endswith('.jpg')][:4 - len(im)]
                out = Image.new('RGB', (2 * W + 8, 2 * H + 90), (60, 60, 60))           # two by two: vAmiga, UAE; ours, the real machine
                for i, x in enumerate(im): x.thumbnail((W, H + 70)); out.paste(x, ((i % 2) * (W + 8), (i // 2) * (H + 8)))
                out.save(f'{a.p}/{n}.png')
