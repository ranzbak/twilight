#!/usr/bin/env python3
"""Frame periods of amiga_sw/rtg/Picasso96Settings.txt's modes (R9).

  frames.py Picasso96Settings.txt          modes.vh lines for tb_rtg_crtc.v
  frames.py --table Picasso96Settings.txt  per mode: the CRTC frame (SetCrtc's
      integer arithmetic) and the DUAL path's (colour clocks, SetGC) in clk_114,
      Hz, and the HD frame it makes (P / 3022.02 lines); 'ok' = 750 +- 1 lines.
      Use it to check a retune: every mode the HDMI path shows must be 'ok'.
"""
import re, sys

CLK = 113437500            # clk_114
HD_FRAME = 2266516         # one 750-line CEA 720p50 frame in clk_114


def modes(path):
    for l in open(path):
        if not l.strip().startswith('mode '):
            continue
        m = {k: int(v, 0) for k, v in re.findall(r'(\w+)=(-?\w+)', l)}
        clut = m['depth'] == 8
        # the control word minimig.card's ResolvePixelClock picks
        pw = round((2 if clut else 1) * 113440000 / m['pixelclock']) - 1
        m['cw'] = (0x8000 if clut else 0) | pw
        k2 = (pw + 1) * (1 if clut else 2)          # 2 x clk_114 per pixel
        m['crtc'] = m['htotal'] * k2 // 2 * (m['vtotal'] - 1)
        m['cc'] = m['htotal'] * 100 // (m['pixelclock'] // 35450)
        m['dual'] = m['cc'] * 32 * (m['vtotal'] - 1)
        yield m


def main():
    table = sys.argv[1] == '--table'
    path = sys.argv[-1]
    if table:
        print('%-4s %-22s %10s %8s %9s %10s  %s' % ('n', 'mode', 'crtc', 'Hz', 'HD lines', 'dual', ''))
    bad = 0
    for n, m in enumerate(modes(path)):
        if not table:
            print('    mode(%d, %d, %d, %d, %d, %d, %d, %d, %d, 32\'h%x, %d, %d, %d);' % (
                n, m['width'], m['height'], m['htotal'], m['hsyncstart'], m['hsyncsize'],
                m['vtotal'], m['vsyncstart'], m['vsyncsize'], m['cw'], m['crtc'], m['dual'], m['cc']))
            continue
        hd = m['crtc'] * 750 / HD_FRAME
        ok = abs(hd - 750) <= 1
        bad += not ok
        print('%-4d %-22s %10d %8.3f %9.1f %10d  %s' % (
            n, '%dx%dx%d %dx%d' % (m['width'], m['height'], m['depth'], m['htotal'], m['vtotal']),
            m['crtc'], CLK / m['crtc'], hd, m['dual'],
            ('ok' if ok else 'OFF') + ('' if m['crtc'] == m['dual'] else '  (dual differs)')))
    if table:
        print('%d of %d modes off the 750-line frame' % (bad, n + 1))


main()
