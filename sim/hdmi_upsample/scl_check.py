#!/usr/bin/env python3
"""Checks for scaler_run.sh (findings/scaler/plan.md steps 3-5,
findings/hdmi/native-scaler-plan.md).

  scl_check.py ring LOG FROM [LAGMIN LAGMAX [notime]]
      tb_crt_frame's "ring N:" lines from HD frame FROM on: no read of a
      word the wanted line has not written yet, none of one a later line has
      overwritten, no wrong line, fewer words in use than the ring has; the lag (the line being written minus the cur line) within
      LAGMIN..LAGMAX (default 2..15: next line complete), and in time (the write side's
      position inside its line counted) >= LAGMIN at the line's first read
      and < LAGMAX + 1 at its last (not with a 5th argument 'notime': in
      the line-rate mode the vsync lines do not start buffers, so the time
      since the last one says nothing there).  Prints the frames' extremes.
  scl_check.py geom PHASEFILE FRAME HZ Y0 [TOL]
      the chipset's vertical stepping in HD frame FRAME (tb_crt_frame
      +out's PREFIX_phase.txt): over the 720 rows DE shows, y steps
      exactly 2/5 (HZ 50) or 1/3 (HZ 60) line per HD line (the RTL's
      2^-20 fixed point: 419430 / 349525), and the absolute source position
      of row 0's centre (cur line's vcnt + frac(y) + 0.5, extrapolated
      from the first row with a >= 0) is Y0 +- TOL (default 0.002), modulo
      the field (312 / 262 lines: with VPOS the window may start in the
      field before).
  scl_check.py window PHASEFILE HEX FRAME FIRST LAST LIT0 LIT1
      the window fills the height (Paul 2026-12-18): row 0's centre lies in
      source line FIRST and row 719's in line LAST, and the picture
      HEX's lit rows are LIT0..LIT1 (the source's own blank lines only).
  scl_check.py switch LOG MAXODD
      a mode switch (tb_crt_frame +swrtg / +rtgsw, "swrtg:" / "rtgsw:"
      lines): from the HD frame the switch falls in up to the next switch
      (or the run's end), at most MAXODD frames of another length than the
      segment's last (the switch's own and one jump, Paul's Q6: no glide),
      all within its first four frames (the jump follows the first whole
      frame measured), and every frame after them shows its 720 rows (ring
      N: 720 lines; the frames before may be black while the sequencer
      settles).  Prints per switch the frame lengths and the black frames.
  scl_check.py lin UNITLOG
      tb_crt_post_unit's "lin" lines (the linear-light blend, every kernel
      of both tables, 16 phases, 6 value pairs each): the output equals
      scl_mkroms.py's bit-exact model (decode, weights, rounding, encode)
      in all three channels; and its "hlin" lines (the horizontal blend,
      40 weight pairs x 6 tap triples): nat_model.py's arithmetic.
"""
import re, sys
import numpy as np

STEP = {50: 419430, 60: 349525}

# the picture's row 0 is HD line TOP of the frame (pal_to_ddr.sv's generator
# window, PAL_VT_TOP, since 2026-10-27)
TOP = 15

def phases(fn, frame, top=0):
    """per HD line: f h phase hires vphase ratio y cur next, keyed h - top
    (h: the frame's line, line starts since the restart)"""
    out = {}
    for l in open(fn):
        f = l.split()
        if int(f[0]) == frame:
            out[int(f[1]) - top] = [int(x) for x in f[2:]]
    return out

def geom(fn, frame, hz, y0w, tol=0.002):
    p = phases(fn, frame, TOP)
    rows = sorted(j for j in p if 0 <= j < 720 and p[j][3] == 1)
    if len(rows) < 700:
        print('frame %d: %d HD lines in the ratio mode' % (frame, len(rows))); return False
    bad = [j for j in rows[1:] if j - 1 in p and p[j][4] - p[j - 1][4] != STEP[hz]]
    ys = [(j, p[j][5] + (p[j][4] & 0xFFFFF) / 2 ** 20 + 0.5) for j in rows if p[j][4] >= 0]
    j1, yy = ys[0]
    y0 = yy - j1 * STEP[hz] / 2 ** 20
    last = int(ys[-1][1] - 0.5)
    L = 312 if hz == 50 else 262          # VPOS can put the window into the field before
    d = (y0 - y0w + L / 2) % L - L / 2
    ok = not bad and abs(d) <= tol
    print('frame %d: %d HD lines stepping %d/2^20 = %.6f line (%s), row 0 centre at source line %.4f (want %.4f), rows %d..719 from source lines %d..%d'
          % (frame, len(rows), STEP[hz], STEP[hz] / 2 ** 20, 'all' if not bad else '%d off, first at %d' % (len(bad), bad[0]),
             y0, y0w, j1, p[j1][5], last))
    return ok

def window(fn, hexfn, frame, first, last, lit0, lit1):
    p = phases(fn, frame, TOP)
    line = lambda j: (p[j][5] * 2 ** 20 + (p[j][4] & 0xFFFFF) + 2 ** 19) >> 20   # the line the row's centre is in
    lit = np.nonzero(load(hexfn).any(1))[0]
    ok = line(0) == first and line(719) == last and lit.size and lit[0] == lit0 and lit[-1] == lit1
    print('frame %d: row 0 centred in line %d (want %d), row 719 in line %d (want %d), lit rows %d..%d (want %d..%d)'
          % (frame, line(0), first, line(719), last, lit[0] if lit.size else -1, lit[-1] if lit.size else -1, lit0, lit1))
    return bool(ok)

def load(fn):
    a = np.array([int(l, 16) for l in open(fn)], dtype=np.uint32)
    return a.reshape(720, 1280)

def ring(log, frm, lo=2, hi=15, timed=True):
    rows = []
    for l in open(log):
        m = re.match(r'ring (\d+): (\d+) lines, lag (-?\d+)\.\.(-?\d+), rd-wr (\d+), overwritten (\d+), wrongline (\d+), ratio (\d+) \(top (\d+)\), time lag (-?[\d.]+)\.\.(-?[\d.]+), words (\d+) of (\d+)', l)
        if m and int(m[1]) >= frm:
            rows.append(tuple(int(x) for x in m.groups()[:9]) + m.groups()[9:11] + (int(m[12]), int(m[13])))
    if not rows:
        print('no ring lines from frame %d' % frm); return False
    fmin = min(float(r[9]) for r in rows); fmax = max(float(r[10]) for r in rows)
    lmin = min(r[2] for r in rows); lmax = max(r[3] for r in rows)
    rw = sum(r[4] for r in rows); ow = sum(r[5] for r in rows); wl = sum(r[6] for r in rows)
    lines = sum(r[1] for r in rows); top = sum(r[8] for r in rows)
    ratio = sorted(set(r[7] for r in rows))
    ok = rw == 0 and ow == 0 and wl == 0 and lmin >= lo and lmax <= hi and min(r[1] for r in rows) >= 600
    words, size = max(r[11] for r in rows), rows[0][12]
    ok = ok and words < size and (not timed or (fmin >= lo and fmax < hi + 1))
    print('frames %d..%d, %d HD lines: lag %d..%d (allowed %d..%d), in time %.2f..%.2f, rd-wr %d, overwritten %d, wrongline %d, ratio %s, stale top-line reads %d, words %d of %d'
          % (rows[0][0], rows[-1][0], lines, lmin, lmax, lo, hi, fmin, fmax, rw, ow, wl, ratio, top, words, size))
    return ok

def switch(log, maxodd):
    frames, rows, marks = {}, {}, []
    for l in open(log):
        m = re.match(r'hd frame (\d+): (\d+) lines', l)
        if m:
            frames[int(m[1])] = int(m[2])
        m = re.match(r'ring (\d+): (\d+) lines', l)
        if m:
            rows[int(m[1]) - 1] = int(m[2])   # "ring N" closes HD frame N - 1
        if l.startswith(('swrtg:', 'rtgsw:')):
            marks.append(max(frames) + 1 if frames else 0)
    if not marks:
        print('no switch in the log'); return False
    ok = True
    for i, f0 in enumerate(marks):
        f1 = marks[i + 1] - 1 if i + 1 < len(marks) else max(frames)
        seg = [f for f in range(f0, f1 + 1) if f in frames]
        if len(seg) < 4:
            print('switch at HD frame %d: only %d frames after it' % (f0, len(seg))); ok = False; continue
        last = frames[seg[-1]]
        odd = [f for f in seg if frames[f] != last]
        nodd = len(odd)
        early = not odd or odd[-1] <= seg[0] + 3
        steady = [f for f in seg if f > (odd[-1] if odd else seg[0] - 1)]
        # black frames of the settled length: the writer holding the picture
        # until the new geometry measures twice (R9's CRTC settles the length
        # at once); they count with the odd ones (within the first four)
        while steady and rows.get(steady[0], -1) == 0 and steady[0] <= seg[0] + 3:
            steady.pop(0)
        # steady frames show the settled picture's rows (720; 640x480's row 0 sits
        # at y -0.17, a blend with the black line above: 719)
        rl = [rows[f] for f in steady if f in rows]
        good = nodd <= maxodd and early and bool(rl) and rl[-1] >= 719 and all(r == rl[-1] for r in rl)
        black = [f for f in seg if rows.get(f, -1) == 0]
        ok &= good
        print('switch at HD frame %d: frames %d..%d %s lines; %d of another length (allowed %d)%s; black frames %s; %s'
              % (f0, seg[0], seg[-1], ' '.join(str(frames[f]) for f in seg), nodd, maxodd,
                 '' if early else ' NOT within the first four', black or 'none', 'ok' if good else 'FAIL'))
    return ok


def lin(log):
    import scl_mkroms as R
    n = bad = 0
    for l in open(log):
        f = l.split()
        if f[:1] != ['lin']: continue
        k, ph, c0, c1, o, same = map(int, f[1:])
        q0, q1 = R.qweights(k >> 2, k & 3, ph)
        want = int(R.rtl_blend(c0, c1, q0, q1))
        n += 1
        if o != want or not same:
            bad += 1
            if bad <= 5: print('kernel %d phase %d: %d %d -> %d, model %d' % (k, ph, c0, c1, o, want))
    # the horizontal blend (nat_model.render's step), the vertical at 1.0
    hn = hbad = 0
    for l in open(log):
        f = l.split()
        if f[:1] != ['hlin']: continue
        w0, w2, c0, c1, c2, o = map(int, f[1:])
        s0, s1, s2 = R.DEC[c0], R.DEC[c1], R.DEC[c2]
        h = min(max(s1 + ((w0 * (s0 - s1) + w2 * (s2 - s1) + (1 << 14)) >> 15), 0), R.LMAX)
        want = R.ENC[R.enc_idx(h)]
        hn += 1
        if o != want:
            hbad += 1
            if hbad <= 5: print('w0 %d w2 %d taps %d %d %d -> %d, model %d' % (w0, w2, c0, c1, c2, o, want))
    print('linear blend: %d of %d vertical, %d of %d horizontal outputs = the bit-exact model' % (n - bad, n, hn - hbad, hn))
    return n >= 700 and bad == 0 and hn >= 200 and hbad == 0

if __name__ == '__main__':
    if sys.argv[1] == 'lin':
        sys.exit(0 if lin(sys.argv[2]) else 1)
    if sys.argv[1] == 'geom':
        a = sys.argv[2:]
        sys.exit(0 if geom(a[0], int(a[1]), int(a[2]), float(a[3]), *(float(x) for x in a[4:5])) else 1)
    if sys.argv[1] == 'window':
        a = sys.argv[2:]
        sys.exit(0 if window(a[0], a[1], *(int(x) for x in a[2:7])) else 1)
    if sys.argv[1] == 'switch':
        sys.exit(0 if switch(sys.argv[2], int(sys.argv[3])) else 1)
    if sys.argv[1] == 'ring':
        a = sys.argv[2:]
        ok = ring(a[0], int(a[1]), *(int(x) for x in a[2:4]), timed=(a[4:5] != ['notime']))
        sys.exit(0 if ok else 1)
