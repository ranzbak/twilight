#!/usr/bin/env python3
"""look.py: the pictures of the simulation (sim/kick ROM=eagatest) against pic.c's, decoded here, not there.
  look.py <host> <directory of shots> <number of shots>    shot_<name>_<i>.ppm: the picture <name> as host makes it;
      1000000 + 1000 x number + n: picture n + i of the flip; 300000x: the driver's screen of eagatest.c (2: from Fast RAM); 2000000 + 1000 x lines + n:
      the flip as RiVA does it, YUV in the driver's raster of so many lines, black beneath the picture; 400000x: 112 with the pointer;
      6000000 + number: one that the memory is too slow for, so it must not be right; 7000000 + 1000 x rows + number: only so many rows of it;
      500000x: the Copper's part (cop.c): the rainbow, the two squares, the old and the new pointer in their boxes
  look.py <host> png <number> <file>                       one picture as a PNG, to look at (needs Pillow)"""
import subprocess, sys, glob, re
W = [0,320,320,320,640,640,640,960,480,304,1280,640,800,1024,720,848,640,1920,1280,1280,1440,720]
H = [0,200,240,256,400,480,512,540,270,224,720,360,600,768,576,480,200,1080,1024,800,900,405]
def clip(v): return 0 if v < 0 else 255 if v > 255 else v
def decode(m, nr):                       # Apollo's formats, big endian, to RGB
    w, h, f = W[nr // 10], H[nr // 10], nr % 10
    fmt = 2 if f > 6 else f; b = (0, 1, 2, 2, 3, 4, 2)[fmt]; row = w * b + (64 if f == 7 else 0); out = bytearray()
    for y in range(h):
        r = m[(h - 1 - y if f == 8 else y) * row:][:w * b]
        for x in range(w):
            p = r[x * b:x * b + b]
            if fmt == 1:
                v = (p[0] & 63) * 255 // 63; out += bytes(((v, 0, 0), (0, v, 0), (0, 0, v), (v, v, v))[p[0] >> 6])
            elif fmt in (2, 3):
                v = p[0] << 8 | p[1]; g = v >> 5 & 63; q = v >> 11 if fmt == 2 else v >> 10 & 31
                out += bytes((q << 3 | q >> 2, g << 2 | g >> 4 if fmt == 2 else (g & 31) << 3 | (g & 31) >> 2, (v & 31) << 3 | (v & 31) >> 2))
            elif fmt == 4: out += p
            elif fmt == 5: out += p[1:]
            else:                        # Y0 U Y1 V, BT.601, 16 to 235
                e = x // 2 * 4; c, u, v = 298 * (p[0] - 16), r[e + 1] - 128, r[e + 3] - 128
                out += bytes(map(clip, ((c + 409 * v + 128) >> 8, (c - 100 * u - 208 * v + 128) >> 8, (c + 516 * u + 128) >> 8)))
    if nr // 10 == 16:                   # 640x200: the unit shows each row twice, else it would be half as high as it should
        out = b''.join(bytes(out[y * w * 3:(y + 1) * w * 3]) * 2 for y in range(h)); h *= 2
    return w, h, bytes(out)
def want(host, name):
    if name >= 4000000:
        w, h, d = want(host, 112); d = bytearray(d)
        if name < 4000002:
            px, py = ((20, 10), (604, 324))[name - 4000000]
            for y in range(16):
                for x in range(16):
                    c = (255, 255, 255) if x in (0, 15) or y in (0, 15) else (0, 255, 0) if 6 <= x < 10 and 6 <= y < 10 else (255, 0, 0) if x in (y, 15 - y) else None
                    if c: k = ((py + y) * w + px + x) * 3; d[k:k + 3] = bytes(c)
        return w, h, bytes(d)
    if name >= 3000000:
        out = bytearray(); salt = 0x5a5a5a5a if name == 3000002 else 0
        for y in range(40):
            for x in range(320):
                i = y * 800 + 2 * x; l = ((i & ~3) * 0x10001 + salt) & 0xffffffff; v = l & 0xffff if i & 2 else l >> 16
                out += bytes(((v >> 11) << 3 | v >> 13, (v >> 5 & 63) << 2 | v >> 9 & 3, (v & 31) << 3 | v >> 2 & 7))
        return 320, 40, bytes(out)
    if name >= 2000000:
        w, h, d = decode(subprocess.run([host, 'flip', '116', str(name % 1000)], capture_output=True, check=True).stdout, 116); lines = name // 1000 % 1000
        return w, lines, d + bytes(w * 3 * (lines - h))
    if name >= 1000000: nr = (name - 1000000) // 1000; a = ['flip', str(nr), str(name % 1000)]
    else: nr = name % 1000; a = [str(nr), 'NR ' + str(nr)]            # (thousands: eagatest.c's own count)
    return decode(subprocess.run([host] + a, capture_output=True, check=True).stdout, nr)
def hue(y):
    t = y * 1536 // 312; u = (t & 255) * 3 // 4; d = 191 - u
    return ((191, u, 0), (d, 191, 0), (0, 191, u), (0, d, 191), (u, 0, 191), (191, 0, d))[t >> 8]
def copper(name, w, h, d):               # wrong pixels, or -1
    if (w, h) != (640, 360): return -1
    at = lambda x, y: tuple(d[(y * w + x) * 3:][:3])
    if name == 5000000:
        line = {hue(y): y for y in range(4, 312)}; bad = sum(at(x, y) != (255, 255, 255) and at(x, y) not in line for y in range(h) for x in range(w))
        rows = [line.get(at(2, y), -1) for y in range(h)]          # one step a row at most, but where the raster begins anew
        jumps = sum((b - a) % 308 > 2 for a, b in zip(rows, rows[1:]))
        return bad + jumps + (len(set(rows)) < 280) * 1000
    if name == 5000001:
        sq = [[at(x + i, 200 + j) for j in range(64) for i in range(64)] for x in (200, 376)]
        return sum(a != b for a, b in zip(*sq)) + (sum(any(p) for p in sq[0]) < 3072) * 1000 + (len(set(sq[0])) < 64) * 1000
    n = 32 if name == 5000003 else 16; bad = 0
    for y in range(-3, n + 3):
        for x in range(-3, n + 3):
            under = (255, 255, 255) if min(x, y) < -1 or max(x, y) > n else (0, 0, 255) if 0 <= x < n and n // 2 <= y < n else (0, 0, 0); want = under
            if 0 <= x < n and 0 <= y < n:
                if n == 32:
                    if x < 3 or y < 3 or x > 28 or y > 28: want = (0, 224, 32)
                    elif not (12 <= x < 20 and 12 <= y < 20): want = tuple((a + b) // 2 for a, b in zip(under, (255, 0, 0)))
                elif x in (0, 15) or y in (0, 15): want = (255, 255, 0)
                elif 6 <= x < 10 and 6 <= y < 10: want = (255, 0, 255)
                elif x in (y, 15 - y): want = (0, 255, 255)
            bad += at(300 + x, 220 + y) != want
    return bad
def main():
    host, where = sys.argv[1:3]
    if where == 'png':
        from PIL import Image
        w, h, d = want(host, int(sys.argv[3])); Image.frombytes('RGB', (w, h), d).save(sys.argv[4]); return 0
    bad = 0; shots = sorted(glob.glob(where + '/shot_*.ppm'))
    for f in shots:
        name, i = map(int, re.search(r'shot_(\d+)_(\d+)', f).groups())
        if 1000000 <= name < 3000000: name += i        # each picture is the next one of the flip
        d = open(f, 'rb').read(); t = d.split(b'\n', 3); w, h = map(int, t[1].split()); d = t[3]
        if name >= 6000000:
            ww, wh, wd = want(host, name % 1000); n = -1 if (w, h) != (ww, wh) else sum(d[k:k + 3] != wd[k:k + 3] for k in range(0, 3 * w * (h if name < 7000000 else name // 1000 % 1000), 3))
            good = n > 1000 if name < 7000000 else n == 0
            bad += not good; print(f'{f.split("/")[-1]}: {w}x{h}, {n} pixels wrong, ' + ('as it must be' if good else 'WRONG')); continue
        if name >= 5000000:
            n = copper(name + i, w, h, d); bad += n != 0; print(f'{f.split("/")[-1]}: {w}x{h}, ' + ('right' if n == 0 else f'WRONG, {n}')); continue
        ww, wh, wd = want(host, name)
        # YUV: the unit's constants may differ from these by one step
        off = 1 if name < 1000000 and name % 10 == 6 or 2000000 <= name < 3000000 else 0
        n = -1 if (w, h) != (ww, wh) or len(d) != len(wd) else 0 if d == wd else sum(any(abs(a - b) > off for a, b in zip(d[k:k + 3], wd[k:k + 3])) for k in range(0, len(d), 3))
        print(f'{f.split("/")[-1]}: {w}x{h}, ' + ('right' if n == 0 else 'another size, %dx%d expected' % (ww, wh) if n < 0 else f'WRONG, {n} pixels'))
        bad += n != 0
    if len(shots) != int(sys.argv[3]): print(f'{len(shots)} pictures, not {sys.argv[3]}'); bad += 1
    print('LOOK ' + ('FAIL' if bad else 'PASS')); return bad != 0
sys.exit(main())
