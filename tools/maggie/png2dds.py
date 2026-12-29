#!/usr/bin/env python3
"""A picture as a DXT1 .dds with all mip levels, for the Maggie unit.
    python3 tools/maggie/png2dds.py picture.png texture.dds [side, 32..1024, default 512]
Proportions are kept: the rest of the square, below or right of the picture, is black.  Colours 2 and 3 of a block are chosen for
Maggie's 5:3 mix (doc/maggie.md), not the 2:1 of a PC.  No see-through texels."""
import struct, sys
import numpy as np
from PIL import Image

def q565(c):
    c = np.rint(c * [31 / 255, 63 / 255, 31 / 255]).astype(int)
    return c[..., 0] << 11 | c[..., 1] << 5 | c[..., 2]

def rgb(q):
    r, g, b = q >> 11, q >> 5 & 63, q & 31
    return np.stack([r << 3 | r >> 2, g << 2 | g >> 4, b << 3 | b >> 2], -1)

def dxt1(a):
    n = a.shape[0]
    if n < 4: a = np.tile(a, (4 // n, 4 // n, 1)); n = 4
    px = a.reshape(n // 4, 4, n // 4, 4, 3).transpose(0, 2, 1, 3, 4).reshape(-1, 16, 3).astype(float)
    out = []
    for p in np.array_split(px, max(1, len(px) // 4096)):
        d = ((p[:, :, None] - p[:, None]) ** 2).sum(-1).reshape(len(p), -1).argmax(1)   # the two colours furthest apart
        k = np.arange(len(p))
        a0, a1 = q565(p[k, d // 16]), q565(p[k, d % 16])
        c0, c1 = np.maximum(a0, a1), np.minimum(a0, a1)                                   # c0 > c1: four opaque colours
        x0, x1 = rgb(c0), rgb(c1)
        pal = np.stack([x0, x1, (5 * x0 + 3 * x1) >> 3, (3 * x0 + 5 * x1) >> 3], 1)
        idx = ((p[:, :, None] - pal[:, None]) ** 2).sum(-1).argmin(2)                     # c0 = c1: the first, index 0
        bits = (idx.astype(np.uint32) << (2 * np.arange(16, dtype=np.uint32))).sum(1).astype(np.uint32)
        r = np.zeros(len(p), dtype=[('c0', '<u2'), ('c1', '<u2'), ('i', '<u4')])
        r['c0'], r['c1'], r['i'] = c0, c1, bits
        out.append(r.tobytes())
    return b''.join(out)

def convert(src, side):
    im = Image.open(src).convert('RGB')
    s = side / max(im.size)
    sq = Image.new('RGB', (side, side))
    sq.paste(im.resize((round(im.width * s), round(im.height * s)), Image.LANCZOS))
    levels = [dxt1(np.asarray(sq.resize((side >> i, side >> i), Image.BOX))) for i in range(side.bit_length())]
    head = struct.pack('<4s7I44x', b'DDS ', 124, 0xA1007, side, side, len(levels[0]), 0, len(levels))
    head += struct.pack('<2I4s5I', 32, 4, b'DXT1', 0, 0, 0, 0, 0) + struct.pack('<5I', 0x401008, 0, 0, 0, 0)
    assert len(head) == 128
    return head + b''.join(levels)

if __name__ == '__main__':
    side = int(sys.argv[3]) if len(sys.argv) > 3 else 512
    if side not in (32, 64, 128, 256, 512, 1024): sys.exit('the side must be 32, 64, 128, 256, 512 or 1024')
    data = convert(sys.argv[1], side)
    open(sys.argv[2], 'wb').write(data)
    print(sys.argv[2], len(data), 'bytes')
