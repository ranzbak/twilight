#!/usr/bin/env python3
"""The native-pixel scaler's sequencer (findings/hdmi/native-scaler-plan.md
2.3, stage S3), bit for bit as pal_to_hd_upsample.sv "The sequencer" computes
it at each write-side restart from the frame that ended -- for RTG, and since
S4 for the chipset's native 31 kHz modes (c31: d = q, the zero-drift rule).  nat_model.py's RTG
modes take their geometry from here, so the model and the RTL share one
definition.

  nat_seq.py consistency   the same formulas on the chipset's inputs give
                           its constants RATIO_VB50/60 (exactly) and
                           RATIO_YB50/60 (within the 8-bit phase bucket the
                           chipset's vertical weights use)
  nat_seq.py show W H TOP T P0 HZ60 [LP LC VPOS]   print the outputs

Units: Q24 (2^24 = one sample / one line) unless named.  Inputs: W samples
of the widest line, H lines with samples, TOP the first of them (lines from
the measured frame's restart, line 0 the first whole one), T clk_114 per
input line, P0 clk_114 from the line end to the vsync's falling edge (the
restart's place in its line), LP / LC the restart move (input lines,
positive = earlier, VPOS's sign) of the measured frame's restart and of the
one just made, VPOS the RTG Video Pos (input lines, positive = down).
"""
import sys

Q = 1 << 24
# HD line in clk_114, Q24: 3960 / 3300 clk_148 (720p50 / 720p60) at the
# bench's clocks (113.443 / 148.649 MHz, tb_crt_frame.v; the board's differ
# by < 0.1 %, under half a line of lag over a frame)
QHD = {0: 50702838051, 1: 42252365043}
XP = {0: 198, 1: 196}            # pal_to_ddr.sv: the X origin per path
VT_TOP = 15                      # HD row 0 is HD line 15
LAGC = 5872026                   # 0.35 line: the latency, calibrated (scaler_run.sh rtg720)
LMAX = 100                       # the restart move's range
DMIN, DMAX = Q >> 2, 2 * Q       # d: 0.25 .. 2 (G fits Q16 in 20 bits; dx <= 2: the reader's window)


def ring_words():
    """the ring's size, pal_to_hd_upsample.sv's RING_WORDS"""
    import os, re
    rtl = open(os.path.join(os.path.dirname(os.path.abspath(__file__)),
                            '../../rtl/openaars/adv7511/pal_to_hd_upsample.sv')).read()
    return int(re.search(r'RING_WORDS = (\d+)', rtl)[1])


RING = ring_words()


def band_of(w):
    """the genlock band's half width in lines for a widest line of w samples (the RTL's band_of)"""
    if RING == 16384:
        return 10 if w > 1024 else 26 if w > 512 else 58
    return 7 if w > 1664 else 10 if w > 1024 else 20 if w > 816 else 26 if w > 512 else 44 if w > 384 else 58


def gain(b):
    """G = 1 / b, Q16, rounded (b Q24)"""
    return ((1 << 41) + b) // (2 * b)


def floor_div(a, b):
    return a // b


def rtg(W, H, top, T, p0, hz60=0, Lp=0, Lc=0, vpos=0, mrtg=True, c31=None):
    """T None: no genlock band (the square fit as is; L meaningless); c31:
    the chipset at 31 kHz, (N1, N2) its last two fields' lines: d = q (the
    whole field, no drift; needs T), the centre line (N1 + N2) / 4"""
    dW = (W << 24) // 1280
    dH = (H << 24) // 720
    if T is None:
        q, p, B, Bhi = max(dW, dH), 0, 0, 0
    else:
        q = QHD[hz60] // T
        p = max(Q - (p0 << 24) // T, 0)
        B = band_of(W) * Q // 720
        Bhi = 19 * Q // 720 if band_of(W) == 20 else B   # (the RTL's code 6)
    d = min(max(q if c31 else max(dW, dH), q - B), q + Bhi)
    d = min(max(d, DMIN), DMAX)
    gs, ga = gain(d >> 1), gain(d)
    m1 = (1279 + 2 * XP[hz60]) * d
    vs = ((W >> 1) << 24) - (m1 >> 1) - (d >> 2)
    va = ((W >> 1) << 24) - (m1 >> 1) - (d >> 1)
    # row 0's y (its centre - 0.5), in lines of the picture
    hh = (c31[0] + c31[1]) >> 2 if c31 else H >> 1
    ypic = ((hh - vpos) << 24) - ((719 * d) >> 1) - (Q >> 1)
    y0 = ypic - 15 * d                        # HD line 0
    if c31:
        top = Lp                              # the field from the real vsync's line (RTL step 17)
    yng = ypic + ((top - Lp) << 24)           # row 0, lines after the real vsync's line
    tdisp = top - Lp + Lc                     # the picture's first line, this frame's restart
    m3 = 719 * (q - d)
    lagb = 15 * q + min(0, m3) + LAGC - p - yng - 2 * Q
    L = max(-LMAX, min(LMAX, lagb >> 24)) if mrtg else 0
    return dict(q=q, p=p, d=d, gs=gs, ga=ga, vs=vs, va=va, ypic=ypic, y0=y0, top=tdisp, L=L,
                valid=mrtg and L == Lc, band=band_of(W), lagb=lagb)


def lag(g, r):
    """the formula's lag at HD row r (input lines, y-based) with the restart move L"""
    return ((VT_TOP + r) * g['q'] + LAGC - g['p'] - (g['ypic'] + ((g['top']) << 24) + r * g['d'])) / Q


# ---------------------------------------------------------------- chipset
# pal_to_hd_upsample.sv's chipset constants (Q20 lines) and the bench's
# PAL / NTSC field (tb_crt_frame.v): T = 7264 clk_114; the short field's
# vsync falls at hpos 264, the line ends (hsync's end) at hpos 70 + 6 clk
# of sync delay (p0 3103, tb_crt_frame +vpdebug); the window's first line
# (PAL 24, NTSC 22) is 18 / 16 lines after the vsync's line (vcnt 5)
def rtl_const(name):
    """a chipset constant as pal_to_hd_upsample.sv has it"""
    import os, re
    rtl = open(os.path.join(os.path.dirname(os.path.abspath(__file__)),
                            '../../rtl/openaars/adv7511/pal_to_hd_upsample.sv')).read()
    m = re.search(r"localparam logic (?:signed )?\[\d+:0\]\s+%s = (-?)\d+'s?d(\d+);" % name, rtl)
    return int(m[1] + m[2])


CHIP = {h: dict(dy=rtl_const('RATIO_STEP%d' % hz) << 4, yb=rtl_const('RATIO_YB%d' % hz),
                vb=rtl_const('RATIO_VB%d' % hz), H=hh, top=top)
        for h, hz, hh, top in ((0, 50, 288, 18), (1, 60, 240, 16))}
T_CHIP, P0_CHIP = 7264, 3103


def chip(hz60):
    """the sequencer's vertical formulas with the chipset's dy (its PAR rule,
    not the square fit): the restart move L and YB (y of HD line 0 at the
    restart, before the line-phase term -p the chipset's y adds)"""
    c = CHIP[hz60]
    d = c['dy']
    q = QHD[hz60] // T_CHIP
    p = Q - (P0_CHIP << 24) // T_CHIP
    ypic = ((c['H'] >> 1) << 24) - ((719 * d) >> 1) - (Q >> 1)
    yng = ypic + (c['top'] << 24)
    lagb = 15 * q + min(0, 719 * (q - d)) + LAGC - p - yng - 2 * Q
    L = lagb >> 24
    # restart-relative y of HD line 0 = yng + L - 15 d; the chipset's y0 =
    # YB - p (in 2^-20: YB - 1 + the line fraction since the last line end)
    yb = (yng + (L << 24) - 15 * d + p) >> 4
    return L, yb


def consistency():
    ok = True
    for hz60 in (0, 1):
        c = CHIP[hz60]
        L, yb = chip(hz60)
        # the chipset's 8-bit phase: 2^-8 line buckets
        same_bucket = (yb >> 12) == (c['yb'] >> 12)
        good = L == c['vb'] and same_bucket
        ok &= good
        print('%s: L %d (RATIO_VB %d), YB %.4f lines (RATIO_YB %.4f, %s phase bucket) %s'
              % ('NTSC' if hz60 else 'PAL', L, c['vb'], yb / 2 ** 20, c['yb'] / 2 ** 20,
                 'the same' if same_bucket else 'another', 'ok' if good else 'MISMATCH'))
    print('consistency', 'passed' if ok else 'FAILED')
    return ok


if __name__ == '__main__':
    if sys.argv[1:2] == ['consistency']:
        sys.exit(0 if consistency() else 1)
    if sys.argv[1:2] == ['show']:
        a = [int(x) for x in sys.argv[2:]]
        g = rtg(*a)
        for k, v in g.items():
            print('%-6s %s' % (k, v if not isinstance(v, int) or k in ('L', 'top', 'ws', 'gs', 'ga') else '%d (%.6f)' % (v, v / Q)))
        print('lag row 0 %.3f, row 719 %.3f' % (lag(g, 0), lag(g, 719)))
        sys.exit(0)
    sys.exit(__doc__)
