#!/usr/bin/env python3
"""The native-pixel scaler's reference model and its test patterns
(findings/hdmi/native-scaler-plan.md 2.3-2.5, stage S0).

  nat_model.py pattern MODE OUT.hex [desktop|wide]   the cols pattern of MODE
                     (or rtg*: the Workbench desktop, frames.rtg_frame; wide:
                     every sample of the pattern's lines white) as
                     bench input: chip*: tb_crt_frame +frame= (312 x 1816
                     superhires samples), rtg*: +rtgimg= (W x H pixels)
  nat_model.py render MODE KERNEL SRC OUT.png   the model's HD frame of SRC
                     (cols: the pattern; a .hex in the bench's format)
  nat_model.py compare MODE KERNEL SRC RTL.hex [TOL]   a tb_crt_frame
                     dump of SRC (the RTL's HD frame) against the model's:
                     every pixel and channel within +-TOL codes (default 1)
  nat_model.py selftest               the vertical weights = crt_swrom.mem's
                     (scl_mkroms.qweights) at 2.5x / 3x, the fixed-point
                     model = the float study model (scaler/scale.py, linear
                     light) within +-1 code away from the picture's edges
                     (up to 3 near black, code <= 4; the chipset's 8-bit
                     phase buckets: 2)
  nat_model.py pngs OUTDIR [NAME=HEX ...]   the PNGs for the eye (risk 3):
                     per source (chip50: build/scaler_pal.hex, the study's
                     frame; rtg640/rtg800: the Workbench desktop) the model's
                     Sharp and Area frames, and a sheet of crops: Sharp and
                     Area in linear light (the model) and in gamma (the float
                     study model, for comparison); NAME=HEX: a tb_crt_frame
                     dump (today's RTL) as today_NAME.png

Source coordinates: sample k covers [k, k+1), line l covers [l, l+1).
Chipset samples are superhires (4 clk_114, the bench frame's words); an RTG
sample is one pixel.  HD pixel n covers [n, n+1).

Modes: chip50 / chip60 (PAL / NTSC 15 kHz, Aspect 4:3, Edges CRT), with
f: Aspect Fill (dx 5/4 PAL, 9/8 NTSC: the old scaler's 3.2 / 3.56 HD px
per lowres pixel), w: Edges Full (chip50f, chip60fw, ...); rtgWxH[_tT];
c31_WxH_nN_tT[_vV] the chipset at 31 kHz (S4, the sequencer's d = q; its
source the writer's view, tb_crt_frame +wrdump).

Geometry (2.3), per mode: dx samples per HD px, c0 = the sample position of
HD pixel 0's centre, dy lines per HD row, yc0 = the line position of HD row
0's centre.  Chipset: Paul's true PAR (2.6 HD px per lowres pixel PAL, dx
20/13; 2.571 NTSC, dx 14/9), the standard window DIW lowres 129..448
(samples 516..1795) centred at HD x 640; vertically today's steps and line
phases (2/5, 1/3; crt_swrom.mem) with the whole window, lines 24..311 /
22..261 (overscan included), on HD rows 0..719: row 0's centre at line
24.2 / 22.1667, every window line its full 2.5 / 3 rows, no black rows
(Paul 2026-12-18).  The study's geometry sat one HD row lower (23.8 /
21.8333, the last line cut by a row) -- the same line phases, one row on.
The S0 RTL had the study's centre at frame line 0, but the picture starts
at frame line 15 (PAL_VT_TOP): it showed lines 29.6.. / 26.67.., the last
16 rows black.  RTG: square pixels, the fit max(W/1280, H/720), centred.

Arithmetic (2.4-2.5), the definition the RTL is to match:
  horizontal  positions Q24 samples (Q16 leaves faint seams: see below):
              lo = c0 + n dx - b/2 (b = dx/2 Sharp, dx Area; bq = dxq >> 1
              or dxq), i0 = floor(lo), G = 1/b in Q16 rounded;
              w0 = min(1, (i0 + 1 - lo) G), w2 = max(0, lo + b - (i0 + 2)) G
              (at most 1 - w0), w1 = 1 - w0 - w2, weights Q15
              rounded; taps i0..i0+2 decoded by crt_sdec (18-bit linear),
              0 outside the source; h = s1 + (w0 (s0 - s1) + w2 (s2 - s1))
              >> 15 (rounded), clipped to 18 bits
  vertical    y = yc0 - 0.5 + j dy (row j), a = floor(y), the phase y's
              top fraction bits: chipset 2^-20 lines and 8 bits (today's,
              crt_swrom.mem's entries bit for bit), RTG 2^-24 and 16 bits;
              weights of lines a, a + 1 as crt_swrom.mem kernels 0/1
              (scl_mkroms.weights, box k dy at the phase bucket's centre);
              lines outside the source are 0;
              (h_a q0 + h_a+1 q1) >> 15 rounded, crt_senc to the code
              (scl_mkroms.rtl_blend)

Precision: steps like 2/3 or 5/6 put a box edge exactly on a source edge.
With Q16 x positions the accumulated rounding (0.0065 samples over a line)
leaves a sliver weight there: a seam of code 35 on black next to white
(rtg640 Area); an 8-bit vertical phase (bucket centre 1/512 line off) does
the same, code 13 (rtg800 Area).  Q24 and a 16-bit phase leave <= code 4.

cols pattern: two independent single-channel tests on black.
  green       1-px columns every 7 source pixels, in bands of lines; band p
              of a resolution has its columns at x = p mod 7, so the 7 bands
              cover every column.  Chipset: a lowres, a hires and a
              superhires set (21 bands), across the DIW
  red         1-px rows every 5 lines, in 5 stripes of columns; stripe q
              has its rows at (line - top) = q mod 5
Bands and stripes are separated by 3 black lines / 4 black pixels, so
nat_check.py finds them in any picture without knowing its geometry.
"""
import os, sys
from fractions import Fraction as F
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, 'scaler'))
import scl_mkroms as R
import nat_seq as S

WONE, OW, OH = R.WONE, 1280, 720
K = {'sharp': 0.5, 'area': 1.0}


CX = 1156                       # pal_to_hd_upsample.sv CX: the standard window's centre (bench samples)
WR0, WLINE = 282, 1684          # the writer's sample 0 (bench samples), the 15 kHz line's samples


def mode(name):
    """the geometry and source layout of a mode (see the docstring)"""
    import re
    c = re.fullmatch(r'chip(50|60)(f?)(w?)', name)
    if c:
        ntsc = c[1] == '60'
        fill, full = c[2] == 'f', c[3] == 'w'
        m = dict(chip=True, W=1816, H=312, dx=F(14, 9) if ntsc else F(20, 13),
                 dy=F(1, 3) if ntsc else F(2, 5), yc0=F(133, 6) if ntsc else F(121, 5),
                 px=4, x0=516, npx=320, res=(1, 2, 4), top=22 if ntsc else 24,
                 pich=240 if ntsc else 288, lines=(22, 261) if ntsc else (26, 311),
                 # lines: the pattern's; the window's first lines are Agnus' blank (PAL)
                 centre=(640, 360),
                 yb=20, pb=8)                # today's y and crt_swrom.mem phase
        m['nlines'] = 262 if ntsc else 312   # the field's lines: line 262 of NTSC is the next field's 0, black here
        if fill:                             # Aspect Fill: the old width, 3.2 / 3.56 HD px per lowres px
            m['dx'] = F(9, 8) if ntsc else F(5, 4)
        # the samples shown: Edges CRT, 1408 around CX; Full, the writer's line
        m['win'] = (WR0, WR0 + WLINE) if full else (CX - 704, CX + 704)
        m['c0'] = m['x0'] + F(m['npx'] * m['px'], 2) - F(1279, 2) * m['dx']
        return m
    # the chipset at 31 kHz (S4): c31_WxH_nN_tT[_vV], its source the
    # writer's view (lines from the field's vsync line, samples from the
    # hsync's end; tb_crt_frame +wrdump), W x H as measured, N lines a
    # field, T clk_114 per line, V its Video Pos; the sequencer's geometry
    # (d = q)
    c = re.fullmatch(r'c31_(\d+)x(\d+)_n(\d+)_t(\d+)(?:_v(-?\d+))?', name)
    if c:
        W, H, N, T, v = int(c[1]), int(c[2]), int(c[3]), int(c[4]), int(c[5] or 0)
        g = S.rtg(W, H, 0, T, 0, vpos=v, c31=(N, N))
        return seqmode(W, H, g)
    # RTG: rtgWxH (rtg640 / rtg800: 640x480 / 800x600), optionally _tT: the
    # source line's clk_114 (the genlock band; without, the square fit)
    name, _, t = {'rtg640': 'rtg640x480', 'rtg800': 'rtg800x600'}.get(name, name).partition('_t')
    W, H = (int(v) for v in name[3:].split('x'))
    return seqmode(W, H, S.rtg(W, H, 0, int(t) if t else None, 0))


def seqmode(W, H, g):
    """a mode with the sequencer's geometry g (RTG, the chipset at 31 kHz)"""
    d = F(g['d'], S.Q)
    c0q = ((W >> 1) << 24) - ((1279 * g['d']) >> 1)
    # the sequencer's integers (the RTL's, bit for bit): dq, c0q, y0q (row
    # 0's y - 1/2), the gains
    return dict(chip=False, W=W, H=H, dx=d, dy=d, c0=F(c0q, S.Q), yc0=F(g['ypic'], S.Q) + F(1, 2),
                dq=g['d'], c0q=c0q, y0q=g['ypic'], g={'sharp': g['gs'], 'area': g['ga']},
                px=1, x0=0, npx=W, res=(1,), top=0, pich=H, lines=(0, H),
                centre=(640, 360), yb=24, pb=16)


def hd_x(m, s):
    """HD x of source sample position s"""
    return float((s - m['c0']) / m['dx']) + 0.5


def hd_y(m, l):
    return float((l - m['yc0']) / m['dy']) + 0.5


# ---------------------------------------------------------------- pattern
def layout(m):
    """green bands [(l0, l1, r, p, [x...])], red stripes [(s0, s1, q, [line...])]
    (lines and samples of the source; x in pixels of resolution r)"""
    l0, l1 = m['lines']
    nb = 7 * len(m['res'])
    bh = (l1 - l0) // nb
    green = []
    for i, r in enumerate(m['res']):
        n = m['npx'] * r
        for p in range(7):
            b = l0 + (i * 7 + p) * bh
            green.append((b, b + bh - 3, r, p, list(range(p, n, 7))))
    sw = m['npx'] // 5
    red = []
    for q in range(5):
        s0 = m['x0'] + q * sw * m['px']
        red.append((s0, s0 + (sw - 4) * m['px'], q,
                    [l for l in range(l0, l1) if (l - m['top']) % 5 == q]))
    return green, red


def pattern(m):
    a = np.zeros((m['H'], m['W'], 3), np.uint8)
    green, red = layout(m)
    for b0, b1, r, p, xs in green:
        w = m['px'] // r
        for x in xs:
            a[b0:b1, m['x0'] + x * w:m['x0'] + (x + 1) * w, 1] = 255
    for s0, s1, q, ls in red:
        a[ls, s0:s1, 0] = 255
    return a


def load_hex(fn, H, W):
    v = np.array([int(l, 16) for l in open(fn) if l.strip()], np.uint32)[:H * W].reshape(H, W)
    return np.stack([(v >> 16) & 255, (v >> 8) & 255, v & 255], -1).astype(np.uint8)


def write_hex(a, fn):
    v = (a[..., 0].astype(np.uint32) << 16) | (a[..., 1].astype(np.uint32) << 8) | a[..., 2]
    with open(fn, 'w') as f:
        f.write('\n'.join('%06x' % x for x in v.ravel()) + '\n')


# ---------------------------------------------------------------- model
def q24(x):
    return int(round(x * (1 << 24)))


def hweights(m, kern):
    """per HD column: i0 and the Q15 weights of taps i0, i0+1, i0+2"""
    dxq = m.get('dq', q24(m['dx']))
    bq = dxq >> 1 if kern == 'sharp' else dxq
    g = S.gain(bq)                                   # G = 1/b, Q16
    lo = m.get('c0q', q24(m['c0'])) + np.arange(OW, dtype=np.int64) * dxq - (bq >> 1)
    i0 = lo >> 24
    w = lambda ov: (ov * g + (1 << 24)) >> 25        # Q24 x Q16 -> Q15, rounded
    w0 = np.minimum(WONE, w(((i0 + 1) << 24) - lo))
    w2 = np.minimum(WONE - w0, w(np.maximum(0, lo + bq - ((i0 + 2) << 24))))
    return i0, w0, WONE - w0 - w2, w2


def vweights(m, kern, phase, exact=False):
    """scl_mkroms.weights / qweights for kernels 0/1 at the mode's dy and
    phase bits (exact: floats); RTG: the RTL's run-time weights at the
    sequencer's Gy (scl_mkroms.rtl_vweights)"""
    if 'g' in m and not exact:
        return R.rtl_vweights(2 * phase + 1, m['g'][kern])
    d0 = (phase + 0.5) / (1 << m['pb'])
    w = K[kern] * float(m['dy'])
    w1 = max(0.0, min(d0 + w / 2, 1.5) - max(d0 - w / 2, 0.5)) / w
    if exact:
        return 1 - w1, w1
    q1 = int(round(WONE * w1))
    return WONE - q1, q1


def rows(m):
    """per HD row: the line a and the phase"""
    yb = m['yb']
    if 'y0q' in m:
        y = m['y0q'] + np.arange(OH, dtype=np.int64) * m['dq']
    else:
        y = int(round((m['yc0'] - F(1, 2)) * (1 << yb))) + np.arange(OH, dtype=np.int64) * int(round(m['dy'] * (1 << yb)))
    return y >> yb, (y >> (yb - m['pb'])) & ((1 << m['pb']) - 1)


def render(src, m, kern):
    """src: H x W x 3 codes (lines x samples) -> 720 x 1280 x 3 codes"""
    DEC, ENC = np.array(R.DEC, np.int64), np.array(R.ENC)
    L = DEC[src]
    i0, w0, w1, w2 = hweights(m, kern)
    e0, e1 = m.get('win', (0, m['W']))
    if e1 > m['W']:
        # the writer's line runs past the bench line's end into the next
        # line's first samples (the bench line wraps before the next hsync;
        # the field's last line into the next field's line 0)
        nxt = L[(np.arange(m['H']) + 1) % m.get('nlines', m['H'])]
        L = np.concatenate([L, nxt[:, :e1 - m['W']]], 1)
    tap = lambda k: np.where(((k >= e0) & (k < e1))[None, :, None], L[:, np.clip(k, 0, L.shape[1] - 1)], 0)
    s0, s1, s2 = tap(i0), tap(i0 + 1), tap(i0 + 2)
    h = s1 + ((w0[None, :, None] * (s0 - s1) + w2[None, :, None] * (s2 - s1) + (1 << 14)) >> 15)
    h = np.clip(h, 0, R.LMAX)
    h = np.concatenate([h, np.zeros((1,) + h.shape[1:], np.int64)])   # line H: black
    a, ph = rows(m)
    line = lambda k: np.where((k >= 0) & (k < m.get('nlines', m['H'])), k, m['H'])
    q = np.array([vweights(m, kern, p) for p in ph], np.int64)
    y = (h[line(a)] * q[:, 0, None, None] + h[line(a + 1)] * q[:, 1, None, None] + (1 << 14)) >> 15
    y = np.clip(y, 0, R.LMAX)
    return ENC[np.where(y < 2048, y, 2032 + (y >> 7))].astype(np.uint8)


def render_float(src, m, kern, space='linear'):
    """the study model (scaler/scale.py, float) at the same geometry"""
    import scale
    rh, rv = 1 / float(m['dx']), 1 / float(m['dy'])
    return scale.render(src, OW, OH, rv, 0.5 - float(m['yc0']) * rv, rh, 0.5 - float(m['c0']) * rh,
                        dict(kind='x', w_src_v=K[kern] * float(m['dy']), w_src_h=K[kern] * float(m['dx']),
                             space=space))


def source(m, fn):
    if fn == 'cols':
        return pattern(m)
    if fn == 'wide':
        # every sample of the pattern's lines lit (white): the Edges legs
        a = np.zeros((m['H'], m['W'], 3), np.uint8)
        a[m['lines'][0]:m['lines'][1]] = 255
        return a
    if fn == 'desktop':
        import frames
        return frames.rtg_frame(m['W'], m['H'])[0]
    return load_hex(fn, m['H'], m['W'])


def selftest():
    ok = True
    for hz60, name in ((0, 'chip50'), (1, 'chip60')):
        m = mode(name)
        assert m['dy'] == 1 / F(R.RATIO[hz60])
        for k, kern in enumerate(('sharp', 'area')):
            bad = [p for p in range(256) if vweights(m, kern, p) != R.qweights(hz60, k, p)]
            ok &= not bad
            print('%s %s: vertical weights %s crt_swrom.mem' % (name, kern, 'equal' if not bad else '%d phases differ from' % len(bad)))
    for name in ('chip50', 'rtg640', 'rtg800'):
        m = mode(name)
        g = hd_x(m, m['x0'] + m['npx'] * m['px'] / 2), hd_y(m, m['top'] + m['pich'] / 2)
        ok &= abs(g[0] - m['centre'][0]) < 1e-4 and abs(g[1] - m['centre'][1]) < 1e-4   # RTG: d in Q24
        src = source(m, 'desktop' if not m['chip'] else os.path.join(HERE, 'build/scaler_pal.hex'))
        x0, x1 = (0, OW) if m['chip'] else (int(hd_x(m, 0)) + 2, int(hd_x(m, m['W'])) - 2)
        y0, y1 = (0, OH) if m['chip'] else (int(hd_y(m, 0)) + 2, int(hd_y(m, m['H'])) - 2)
        for kern in ('sharp', 'area'):
            a, b = render(src, m, kern).astype(int)[y0:y1, x0:x1], render_float(src, m, kern).astype(int)[y0:y1, x0:x1]
            d = np.abs(a - b)
            # more than 1 code only near black: one Q15 weight LSB of white is code 3
            dark = np.maximum(a, b) <= 4
            ok &= ((d <= (1 if m['pb'] > 8 else 2)) | dark).all()   # chipset: 8-bit phase buckets, 1/512 line off
            print('%s %s: picture centre at HD (%.3f, %.3f); fixed point - float model: max %d code above code 4, '
                  '%d near black, %.3f%% off by 1' % (name, kern, g[0], g[1], d[~dark].max(), d.max(), 100 * (d == 1).mean()))
    print('selftest', 'passed' if ok else 'FAILED')
    return ok


# ---------------------------------------------------------------- PNGs
def pngs(out, today=()):
    from PIL import Image, ImageDraw
    import frames, scl_png
    os.makedirs(out, exist_ok=True)
    for a in today:
        name, fn = a.split('=')
        Image.fromarray(load_hex(fn, OH, OW)).save(os.path.join(out, 'today_%s.png' % name), optimize=True)
    pal = mode('chip50')
    _, reg_pal = frames.native_frame(288)
    cases = [('chip50', pal, source(pal, os.path.join(HERE, 'build/scaler_pal.hex')),
              # native_frame regions -> samples (mkframes.py: hires px 2 samples from sample 368, line 24)
              {k: (368 + 2 * reg_pal[k][4], 24 + reg_pal[k][5]) for k in ('gui_hires', 'gui_lowres', 'pixelart')})]
    for name in ('rtg640', 'rtg800'):
        m = mode(name)
        img, reg = frames.rtg_frame(m['W'], m['H'])
        cases.append((name, m, img, {k: reg[k][4:6] for k in ('shell', 'gui', 'pixelart')}))
    cols = [('sharp', 'linear', 'Sharp, linear light (the model)'), ('sharp', 'gamma', 'Sharp, gamma (float, for comparison)'),
            ('area', 'linear', 'Area, linear light (the model)'), ('area', 'gamma', 'Area, gamma (float, for comparison)')]
    for name, m, src, regs in cases:
        pics = {}
        for kern, space, _ in cols:
            pics[kern, space] = render(src, m, kern) if space == 'linear' else render_float(src, m, kern, 'gamma')
            if space == 'linear':
                Image.fromarray(pics[kern, space]).save(os.path.join(out, '%s_%s.png' % (name, kern)), optimize=True)
        Z, gap, lab, head = 4, 14, 24, 54
        tw, th = scl_png.CW * Z, scl_png.CH * Z
        sh = Image.new('RGB', (4 * tw + 5 * gap, head + len(regs) * (th + lab + gap)), (128, 128, 128))
        d = ImageDraw.Draw(sh)
        d.text((gap, 8), '%s: dx %.4f samples / HD px, dy %.4f lines / HD row, crops 4x nearest'
               % (name, float(m['dx']), float(m['dy'])), fill=(0, 0, 0), font=scl_png.font(20))
        d.text((gap, 32), '  |  '.join(c[2] for c in cols), fill=(20, 20, 20), font=scl_png.font(14))
        for i, (rn, (sx, sy)) in enumerate(regs.items()):
            y = head + i * (th + lab + gap)
            d.text((gap, y), rn, fill=(0, 0, 0), font=scl_png.font(16))
            for k, c in enumerate(cols):
                t = scl_png.crop(pics[c[0], c[1]], hd_x(m, sx) - 8, hd_y(m, sy) - 8)
                sh.paste(Image.fromarray(t).resize((tw, th), Image.NEAREST), (gap + k * (tw + gap), y + lab))
        sh.save(os.path.join(out, 'sheet_%s.png' % name), optimize=True)
        print(name, 'done')


if __name__ == '__main__':
    cmd = sys.argv[1]
    if cmd == 'pattern':
        write_hex(source(mode(sys.argv[2]), sys.argv[4] if len(sys.argv) > 4 else 'cols'), sys.argv[3])
    elif cmd == 'render':
        from PIL import Image
        m = mode(sys.argv[2])
        Image.fromarray(render(source(m, sys.argv[4]), m, sys.argv[3])).save(sys.argv[5])
    elif cmd == 'compare':
        m = mode(sys.argv[2])
        want = render(source(m, sys.argv[4]), m, sys.argv[3]).astype(int)
        want[:, 0] = 0                       # HD column 0: the generator's, black
        got = load_hex(sys.argv[5], OH, OW).astype(int)
        tol = int(sys.argv[6]) if len(sys.argv) > 6 else 1
        d = np.abs(got - want)
        bad = np.argwhere(d.max(2) > tol)
        print('%s %s: max difference %d code(s), %d pixel(s) over %d%s' % (sys.argv[2], sys.argv[3], d.max(), len(bad), tol,
              '' if not len(bad) else ', first at row %d col %d: RTL %s model %s'
              % (bad[0][0], bad[0][1], got[tuple(bad[0])].tolist(), want[tuple(bad[0])].tolist())))
        sys.exit(0 if not len(bad) else 1)
    elif cmd == 'fromwr':
        # nat_model.py fromwr DUMP LOG T OUT.hex: the writer's view (tb_crt_frame
        # +wrdump) as a W x H source (W, H the frame's measurements in LOG,
        # its last "wr frame"; N its fields' lines, "vp ... n1"); prints the
        # c31 mode name for compare
        import re
        W, H = [(int(m[1]), int(m[2])) for m in re.finditer(r'wr frame: W (\d+) top \d+ H (\d+)', open(sys.argv[3]).read())][-1]
        a = np.zeros((H, W, 3), np.uint8)
        for l in open(sys.argv[2]):
            ln, wd, d = l.split()
            ln, wd, d = int(ln), int(wd), int(d, 16)
            for k, v in ((2 * wd, d & 0xFFFFFF), (2 * wd + 1, d >> 24)):
                if 0 <= ln < H and k < W:
                    a[ln, k] = (v & 255, (v >> 8) & 255, v >> 16)   # {b, g, r}
        write_hex(a, sys.argv[5])
        N = [int(m[1]) for m in re.finditer(r' n1 (\d+) ', open(sys.argv[3]).read())][-1]
        print('c31_%dx%d_n%d_t%s' % (W, H, N, sys.argv[4]))
    elif cmd == 'selftest':
        sys.exit(0 if selftest() else 1)
    elif cmd == 'pngs':
        pngs(sys.argv[2], sys.argv[3:])
    else:
        sys.exit(__doc__)
