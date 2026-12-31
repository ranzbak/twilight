#!/usr/bin/env python3
"""The table of Apollo's screen sizes in rtl/eaga/eaga_raster.v.

  raster_table.py            check the rows in the RTL and print them; exit 1 if one breaks a rule
  raster_table.py pick N     rasters that would do for size N, nearest to the scaler's natural scale first

The rules: all 21 of Apollo's sizes; lines of a multiple of 16 clocks; 0 to 1400 clocks shorter than 312 chipset lines; the scaler's lines gained or lost in
a frame inside its genlock band (pal_to_hd_upsample.sv band_of: then the picture is neither cut nor made smaller; 1080p cannot);
0.6 ms of vertical blank (1080p 0.4), 128 clocks of horizontal blank (the sync ends at 80); vsync after the latest pulse (line 5), its end (line 7) in the blank."""
import re, sys
SIZE = {1: (320, 200), 2: (320, 240), 3: (320, 256), 4: (640, 400), 5: (640, 480), 6: (640, 512), 7: (960, 540),
        8: (480, 270), 9: (304, 224), 10: (1280, 720), 11: (640, 360), 12: (800, 600), 13: (1024, 768),
        14: (720, 576), 15: (848, 480), 16: (640, 400), 17: (1920, 1080), 18: (1280, 1024), 19: (1280, 800),
        20: (1440, 900), 21: (720, 405)}          # 16: 640x200, each row twice
PAL = 312 * 7264


def judge(w, h, cpp, clocks, lines):
    d = max(w / 1280, h / 720)
    drift = 720 * (3022.02 / clocks - d)
    band = 58 if w <= 384 else 44 if w <= 512 else 26 if w <= 816 else 19 if w <= 1024 else 10 if w <= 1664 else 7
    short, blank = PAL - clocks * lines, (lines - h) * clocks
    big = w == 1920
    ok = (clocks % 16 == 0 and 0 <= short <= 1400 and (abs(drift) < band or big) and blank > (0.4 if big else 0.6) * 113437 and
          1 <= cpp <= 16 and clocks - w * cpp >= 128 and lines - h > 7 and 5 * clocks + 16 > 7264 + short)
    return ok, '%4d short, drift %5.1f of %2d lines, blank %.2f ms, %3d clocks' % (short, drift, band, blank / 113437, clocks - w * cpp)


if sys.argv[1:2] == ['pick']:
    w, h = SIZE[int(sys.argv[2])]
    r = []
    for lines in range(h + 8, 2 * h):
        for clocks in (PAL // lines // 16 * 16,):
            cpp = min((clocks - 128) // w, 16)
            ok, s = judge(w, h, cpp, clocks, lines)
            if ok:
                r.append((abs(720 * (3022.02 / clocks - max(w / 1280, h / 720))), clocks, lines, cpp, s))
    for x in sorted(r)[:12]:
        print('%5d x %4d, %2d clocks a pixel:' % x[1:4], x[4])
    sys.exit()
rtl = open(sys.argv[1] if len(sys.argv) > 1 else '../../rtl/eaga/eaga_raster.v').read()
rows = {int(n or 10): tuple(map(int, v)) for n, *v in
        re.findall(r"(?:5'd(\d+)|default): +t = row\( *(\d+), +(\d+), +(\d+), +(\d+), +(\d+)\);", rtl)}
bad = sorted(set(SIZE) ^ set(rows))
for n in sorted(rows):
    ok, s = judge(*rows[n])
    ok = ok and rows[n][:2] == SIZE.get(n)
    bad += [] if ok else [n]
    print('%2d %4dx%-4d %2d clocks a pixel, %5d x %4d: %s%s' % (n, *rows[n], s, '' if ok else '  FAIL'))
print('TABLE: PASS' if not bad else 'TABLE: FAIL %s' % bad)
sys.exit(bool(bad))
