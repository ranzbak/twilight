#!/usr/bin/env python3
"""picture.py <out/machine/program> [-p PICTURE.png] [-v] [-c LINE,LINES,DOT,DOTS[,ZOOM]]: our picture against UAE's, dot by dot (super hires dots).
Prints one line: "same", or how many dots differ on how many lines, and the first place.  "Edges": only one dot aside.  -v: the places (only those that are more, if there are any), by line.  -p: UAE's picture, ours, and the difference (white),
below each other; -c only a part of it, ZOOM times larger.  Lines as UAE counts them (26 is the first one shown), dots from the start of UAE's picture.
Exit code 1 when something differs."""
import argparse, sys
import numpy as np
W, H = 1824, 313
UW, UH = 1664, 572
VY, VX = 0, 168                     # vAmiga's first dot in UAE's picture
DY, DX = 26, 225                    # UAE's first line; its first dot, from our first (counter 2); on AGA UAE's whole picture lies one super hires dot further

def uae(p, n):
    """(picture with both fields, header) of the n-th frame"""
    f = np.fromfile(p + '.pix', '<i4').reshape(-1, 8 + UW * UH)[n - 1]
    return f[8:].reshape(UH, UW) & 0xffffff, f[:8]

def ours(p, aga):
    """for each frame: (dots, shown), cut like UAE's; what is behind the end of a line is the start of the next"""
    global frame
    out = []
    for w in np.fromfile(p + '.pic', '<u4').reshape(-1, 4 + W * H):
        frame = w[3]
        w = w[4:].reshape(H, W)[:, 8:]
        w = np.concatenate([w, np.roll(w, -1, 0)[:, :300]], 1)[DY:DY + UH // 2, DX + aga:DX + aga + UW]
        out.append(((w & 0xffffff).astype('i4'), (w >> 24) == 0))
    return out

def pair(p):
    """[(UAE, ours, shown)]: one, or two for an interlaced picture (the later field last)"""
    o = ours(p, '/A1200/' in p); u, h = uae(p, int(frame))
    if not h[6] & 4: return [(u[::2], *o[-1])]
    return min(([(u[(q + i) % 2::2], *o[i]) for i in (0, 1)] for q in (0, 1)), key=lambda r: sum(((a != b) & s).sum() for a, b, s in r))

def vamiga(name, u):
    """(vAmiga's picture in UAE's colours, where it is): 716 x 285 hires dots; its palette is another one, a colour is what UAE mostly has at its dots"""
    v = np.fromfile(name, 'u1').reshape(285, 716, 3).astype('i4'); v = (v[..., 0] << 16 | v[..., 1] << 8 | v[..., 2])
    c, i = np.unique(v, return_inverse=True); i = i.reshape(v.shape)
    r = u[VY:VY + 285, VX:VX + 1432:2]; i = i[:r.shape[0]]
    for k in range(len(c)):
        x, n = np.unique(r[i == k], return_counts=True); c[k] = x[n.argmax()] if len(x) else -1
    out = np.full(u.shape, -1); out[VY:VY + 285, VX:VX + 1432] = np.repeat(c[i], 2, 1)
    return out

def more(u, o, s):
    """where the pictures differ by more than one super hires dot sideways (on AGA UAE's bitplane and window edges are 35 ns apart from ours)"""
    d = (u != o) & s
    for k in (1, -1): d &= (np.roll(u, k, 1) != o)
    return d

def rgb(a): return np.stack([a >> 16 & 255, a >> 8 & 255, a & 255], -1).astype('u1')

if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('name'); p.add_argument('-p'); p.add_argument('-v', action='store_true'); p.add_argument('-c')
    p.add_argument('-a', help='the .raw file of vAmiga for this program: a third opinion, only over 716 of 832 hires dots, and in hires dots')
    a = p.parse_args()
    fields = pair(a.name); bad = False
    if a.a:                         # from here on: the dots where ours and UAE's differ, and who has vAmiga on its side
        u, o, s = fields[-1]; v = vamiga(a.a, u); d = more(u, o, s) & (v >= 0)
        print(f'{a.name.split("/")[-1]}: {d.sum()} dots differ inside; vAmiga has UAE\'s {(d & (v == u)).sum()}, ours {(d & (v == o)).sum()}; elsewhere vAmiga differs at {((u == o) & s & (v >= 0) & (v != u)).sum()}')
    for i, (u, o, s) in enumerate(fields):
        d = (u != o) & s; ln = np.flatnonzero(d.any(1)); bad |= len(ln) > 0
        t = f'{a.name.split("/")[-1]}{f" field {i}" if len(fields) > 1 else ""}: '
        if not len(ln): print(t + 'same'); continue
        x = np.flatnonzero(d.any(0))
        m = more(u, o, s); r = f'{m.sum()} more than edges' if m.any() else 'edges only'
        if m.any(): d = m; ln = np.flatnonzero(d.any(1)); x = np.flatnonzero(d.any(0))
        print(t + f'{((u != o) & s).sum()} dots differ, {r}, on {len(ln)} lines, {ln[0] + DY} to {ln[-1] + DY}, between dots {x[0]} and {x[-1]}')
        seen = None
        for l in ln if a.v else []:
            x = np.flatnonzero(d[l]); k = np.flatnonzero(np.diff(x) > 1); runs = list(zip(np.r_[x[0], x[k + 1]], np.r_[x[k], x[-1]]))
            text = ' '.join(f'{b}-{c} ({u[l, b]:06x} here {o[l, b]:06x})' for b, c in runs[:6]) + (f' and {len(runs) - 6} more' if len(runs) > 6 else '')
            if text != seen: print(f'  line {l + DY}: {text}')
            seen = text
    if a.p:
        from PIL import Image
        rows = []
        for u, o, s in fields:
            d = (u != o) & s
            o = np.where(s, o, 0x202020)
            rows += [rgb(u)] + ([rgb(np.maximum(vamiga(a.a, u), 0))] if a.a else []) + [rgb(o), np.where(d[..., None], 255, rgb(o) // 4)]
        z = 1
        if a.c:
            c = [int(x) for x in a.c.split(',')]; z = c[4] if len(c) > 4 else 1
            rows = [q[c[0] - DY:c[0] - DY + c[1], c[2]:c[2] + c[3]] for q in rows]
        rows = [np.concatenate([q, np.full((2, q.shape[1], 3), 90)]).astype('u1') for q in rows]
        im = Image.fromarray(np.concatenate(rows)); im.resize((im.width * z, im.height * z * (4 if z > 1 else 1)), 0).save(a.p)
    sys.exit(bad)
