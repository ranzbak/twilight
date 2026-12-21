#!/usr/bin/env python3
"""minimig.card 0.6's engine hooks: the ops for hooks_test.asm and the check of
its log (test_hooks.sh).

  gen <tmp> <card source>   hops.i + ops.json
  check <tmp>               fb.log against the models

The ops: BlitTemplate, BlitPattern, BlitPlanar2Chunky and DrawLine calls,
random and edge cases, some the engine takes and some Picasso96's routine
must get.  For each op the check
  * replays the logged register writes on a model of rtg_blit2 (the bench
    sim/rtg_ddr3 holds the RTL to the same model) and draws the reference
    with Picasso96's semantics (WinUAE picasso96_win.cpp: picasso_BlitTemplate,
    picasso_BlitPattern, PlanarToChunky; the P96 driver docs: DrawLine); the
    two images must be equal;
  * every byte the engine writes lies in the rectangle HwStart pushed;
  * the engine or Picasso96's routine, as the rules the card has (format,
    mask, draw mode, MinHook/MinLine, alignment, limits) say;
  * at most 512 template RAM longs a start.
"""
import json, random, re, sys

BPP = [0, 1, 3, 3, 2, 2, 4, 4, 4, 4, 2, 2, 2, 2, 0, 0]
COMPFMT = (1, 4, 10, 12)            # COMPLEMENT's rgbmask all ones
VRAMSZ = 0x60000
FB = dict(DST=0x700, SRC=0x704, STR=0x708, SIZE=0x70C, PAT=0x710, CTRL=0x714, BG=0x718,
          TDATA=0x71C, TCFG=0x720, PCFG=0x724, LMAJ=0x728, LMIN=0x72C, LERR=0x730, LINC=0x734)
FBN = {v: k for k, v in FB.items()}


def s16(v):
    v &= 0xffff
    return v - 0x10000 if v & 0x8000 else v


def s32(v):
    v &= 0xffffffff
    return v - (1 << 32) if v & 0x80000000 else v


def penbytes(pen, bpp):
    return [(pen >> (8 * (bpp - 1 - i))) & 0xff for i in range(bpp)]


def bresenham(x0, y0, x1, y1):
    """-> [(x, y, e before the step)] of the whole line, hz, l, sd"""
    dx, dy = x1 - x0, y1 - y0
    sx, sy = (-1 if dx < 0 else 1), (-1 if dy < 0 else 1)
    hz = abs(dx) >= abs(dy)         # rtg.library 40.3945: a 45 degree line is horizontal
    l, sd = (abs(dx), abs(dy)) if hz else (abs(dy), abs(dx))
    e, x, y, pts = 2 * sd - l, x0, y0, []
    for n in range(l + 1):
        pts.append((x, y, e))
        if e >= 0:
            if hz: y += sy
            else: x += sx
            e -= 2 * l
        if hz: x += sx
        else: y += sy
        e += 2 * sd
    return pts, hz, l, sd


# ---------------------------------------------------------------- gen
def gen(tmp, src):
    eq = lambda n: int(re.search(r"^%s\s+EQU\s+(\d+)" % n, src, re.M).group(1))
    T = dict(minhook=eq("HW_MINHOOK"), minline=eq("HW_MINLINE"))
    r = random.Random(7)
    ops, data, lab = [], [], [0]

    def blob(b, pad=4):
        lab[0] += 1
        n = "d%d" % lab[0]
        data.append("\tdcb.b\t%d,$5a\n%s:" % (pad, n) if pad else "%s:" % n)
        for i in range(0, len(b), 32):
            data.append("\tdc.b\t" + ",".join("$%02x" % v for v in b[i:i + 32]))
        data.append("\tdcb.b\t%d,$a5\n\teven" % (pad or 2))
        return n

    def surface(bpp, rows):
        """-> fmt-independent: bpr, off (sometimes misaligned for bpp)"""
        bpr = r.choice([640, 1000, 1280, 2560, 960, 1500, 1002]) // bpp * bpp
        if r.random() < 0.06: bpr += 1
        off = r.choice([0, 0x100, 0x104, 0x2000, 0x2008])
        if r.random() < 0.05: off += 1
        return bpr, off

    FMTS = [1, 1, 10, 4, 9, 6, 2, 12]
    # then P96Speed's line test: solid lines from the centre to the edges
    star = [(x, y) for x in range(0, 200, 13) for y in (0, 99)] + [(x, y) for y in range(5, 99, 9) for x in (0, 199)]
    for i in range(420 + 2 * len(star)):
        kind = r.choice([0, 0, 1, 1, 2, 3, 3]) if i < 420 else 3
        if kind in (0, 1):
            fmt = r.choice(FMTS); bpp = BPP[fmt] or 1
            bpr, off = surface(bpp, 0)
            maxw = (bpr - 1) // bpp
            w = min(maxw, r.choice([1, 7, 16, 33, 64, 100, 200, 333, 640, maxw]))
            h = r.choice([1, 2, 8, 9, 16, 30, 40, 60])
            x, y = r.randrange(0, maxw - w + 1), r.randrange(0, 100 - h)
            dm = r.choice([0, 0, 1, 1, 2, 4, 5, 6, 3, 7, 1 | 0x80])
            mask = r.choice([0xff] * 6 + [0x0f])
            fg, bg = r.getrandbits(32), r.getrandbits(32)
            if kind == 0:
                xo = r.choice([0, 0, 1, 5, 8, 13, 15, 31])
                tbpr = ((xo + w + 15) // 16) * 2 + r.choice([0, 0, 2, 6])
                tmem = [r.getrandbits(8) for _ in range(tbpr * h)]
                if r.random() < 0.03: tbpr |= 0x8000          # negative BytesPerRow: Picasso96
                n = blob(tmem)
                lab[0] += 1; s = "s%d" % lab[0]
                data.append("%s:\tdc.l\t%s\n\tdc.w\t$%x\n\tdc.b\t%d,%d\n\tdc.l\t$%x,$%x\n\teven"
                            % (s, n, tbpr, xo, dm & 0xff, fg, bg))
                ops.append(dict(hook=0, d=[x, y, w, h, mask, 0, 0, fmt], a1=0, a2=s, off=off, bpr=bpr,
                                fmt=fmt, tmem=tmem, tbpr=tbpr, xo=xo, dm=dm, fg=fg, bg=bg))
            else:
                size = r.choice([0, 1, 2, 3, 4, 5, 8, 8, 9])
                pm = [r.getrandbits(8) for _ in range(2 << min(size, 8))]
                xo, yo = r.randrange(0, 40), r.randrange(0, 600)
                n = blob(pm, 0)
                lab[0] += 1; s = "s%d" % lab[0]
                data.append("%s:\tdc.l\t%s\n\tdc.w\t%d,%d\n\tdc.l\t$%x,$%x\n\tdc.b\t%d,%d\n\teven"
                            % (s, n, xo, yo, fg, bg, size, dm & 0xff))
                ops.append(dict(hook=1, d=[x, y, w, h, mask, 0, 0, fmt], a1=0, a2=s, off=off, bpr=bpr,
                                fmt=fmt, pm=pm, size=size, xo=xo, yo=yo, dm=dm, fg=fg, bg=bg))
        elif kind == 2:
            fmt = r.choice([1] * 8 + [10])
            bpr, off = surface(1, 0)
            depth = r.choice([1, 2, 3, 4, 5, 8, 8, 0, 9])
            bmw = r.choice([40, 80, 100, 128])                 # bytes a plane row
            w = min(bpr - 1, bmw * 8 - 8, r.choice([1, 16, 33, 70, 200, 320, 640]))
            h = r.choice([1, 2, 5, 16, 40])
            bmh = h + 3
            sx, sy = r.randrange(0, bmw * 8 - w + 1), r.randrange(0, 4)
            x, y = r.randrange(0, bpr - w), r.randrange(0, 100 - h)
            planes, pl = [], []
            for k in range(8):
                c = r.random()
                if k >= max(depth, 1): planes.append(0); pl.append("0"); continue
                if c < 0.1: planes.append(0); pl.append("0")
                elif c < 0.2: planes.append(-1); pl.append("-1")
                else:
                    b = [r.getrandbits(8) for _ in range(bmw * bmh)]
                    planes.append(b); pl.append(blob(b))
            minterm = r.choice([0xc] * 8 + [0x3])
            mask = r.choice([0xff] * 8 + [0x0f])
            lab[0] += 1; s = "s%d" % lab[0]
            data.append("%s:\tdc.w\t%d,%d\n\tdc.b\t0,%d\n\tdc.w\t0\n\tdc.l\t%s\n\teven"
                        % (s, bmw, bmh, depth, ",".join(pl)))
            ops.append(dict(hook=2, d=[sx, sy, x, y, w, h, minterm, mask], a1=s, a2=0, off=off, bpr=bpr,
                            fmt=fmt, depth=depth, bmw=bmw, planes=planes))
        else:
            fmt = r.choice([1, 1, 10, 9, 4, 2]); bpp = BPP[fmt] or 1
            bpr, off = surface(bpp, 0)
            maxx = (bpr - 1) // bpp
            for _ in range(100):
                x0, y0 = r.randrange(0, maxx), r.randrange(0, 100)
                ln = r.choice([3, 20, 60, 150, 400])
                x1 = min(maxx - 1, max(0, x0 + r.randrange(-ln, ln + 1)))
                y1 = min(99, max(0, y0 + r.randrange(-ln, ln + 1)))
                if r.random() < 0.1: y1 = y0 + (x1 - x0) // 2 if 0 <= y0 + (x1 - x0) // 2 < 100 else y1
                if r.random() < 0.05: x1 = x0 + (y1 - y0) if 0 <= x0 + (y1 - y0) < maxx else x1
                if (x0, y0) != (x1, y1) or r.random() < 0.1: break
            if i >= 420:
                fmt = (1, 10)[i & 1]; bpp = BPP[fmt]; bpr, off = 640, 0x100
                (x0, y0), (x1, y1) = (100, 50), star[(i - 420) // 2]
            pts, hz, l, sd = bresenham(x0, y0, x1, y1)
            k0 = r.choice([0, 0, r.randrange(0, l + 1)])
            k1 = r.choice([l, l, r.randrange(k0, l + 1)])
            X, Y, e = pts[k0]
            dX, dY = x1 - x0, y1 - y0
            # rtg.library 40.3945 passes magnitudes, the direction is dX/dY's sign;
            # the P96 driver docs say signed deltas: the card must draw both
            ld, sdl = (dX, dY) if hz else (dY, dX)
            if r.random() < 0.8: ld, sdl = abs(ld), abs(sdl)
            if r.random() < 0.05: e += 1                     # another convention: Picasso96
            ptrn = r.choice([0xffff] * 6 + [0, 0x5555])
            dm = r.choice([0, 0, 1, 1, 4, 5, 2, 0x80])
            fg, bg = r.getrandbits(32), r.getrandbits(32)
            mask = r.choice([0xff] * 6 + [0x0f])
            if i >= 420: k0, k1, (X, Y, e), ptrn, dm, mask = 0, l, pts[0], 0xffff, 0, 0xff
            lab[0] += 1; s = "s%d" % lab[0]
            data.append("%s:\tdc.w\t%d,%d,%d,%d,%d,%d,%d,%d,$%x,0\n\tdc.l\t$%x,$%x\n\tdc.w\t%d\n\tdc.b\t%d,0\n\tdc.w\t%d,%d\n\teven"
                        % (s, X, Y, k1 - k0, dX & 0xffff, dY & 0xffff, sdl & 0xffff, ld & 0xffff, e & 0xffff,
                           ptrn, fg, bg, 1 if hz else 0, dm, x0, y0))
            ops.append(dict(hook=3, d=[mask, 0, 0, 0, 0, 0, 0, fmt], a1=0, a2=s, off=off, bpr=bpr, fmt=fmt,
                            pix=[(px, py) for px, py, _ in pts[k0:k1 + 1]], e=e, e_ok=e == pts[k0][2],
                            l=k1 - k0, ptrn=ptrn, dm=dm, fg=fg, bg=bg))
    with open(f"{tmp}/hops.i", "w") as f:
        for o in ops:
            f.write("\tdc.l\t%d,%s,%s,%s,%d,%d,%d\n" % (o["hook"], ",".join("$%x" % (v & 0xffffffff) for v in o["d"]),
                                                     o["a1"], o["a2"], o["off"], o["bpr"], o["fmt"]))
        f.write("\tdc.l\t-1\n")
        f.write("\n".join(data) + "\n")
    json.dump(dict(ops=ops, T=T), open(f"{tmp}/ops.json", "w"))


# ---------------------------------------------------------------- the models
def expect(o, T):
    """-> 'hw', 'soft' or 'none' (nothing to draw), as the card decides"""
    fmt = o["fmt"]; bpp = BPP[fmt] if fmt < 16 else 0
    if o["hook"] == 2:
        sx, sy, x, y, w, h, mt, mask = o["d"]
        if mt != 0xc or mask != 0xff or fmt != 1 or not 1 <= o["depth"] <= 8: return "soft"
        if w * h == 0 or w * h < T["minhook"]: return "soft"
        if w > 16383 or h > 4095: return "soft"
        return "hw"
    dm = o["dm"]
    mask = o["d"][0] if o["hook"] == 3 else o["d"][4]
    if o["hook"] == 3 and dm & 2: return "soft"
    if bpp not in (1, 2, 4) or (bpp == 1 and mask & 0xff != 0xff): return "soft"
    if dm & 3 == 3 or (dm & 3 == 2 and fmt not in COMPFMT): return "soft"
    if o["hook"] == 3:
        p = o["ptrn"] ^ (0xffff if dm & 4 else 0)
        if p not in (0, 0xffff): return "soft"
        if p == 0 and dm & 1 == 0: return "none"
        if o["l"] + 1 < T["minline"] or not o["e_ok"]: return "soft"
        if (o["off"] | o["bpr"]) & (bpp - 1): return "soft"
        return "hw"
    x, y, w, h = o["d"][:4]
    if o["hook"] == 0 and o["tbpr"] & 0x8000: return "soft"
    if o["hook"] == 1 and o["size"] > 8: return "soft"
    if w * h == 0 or w * h < T["minhook"]: return "soft"
    if (o["off"] + y * o["bpr"] + x * bpp | o["bpr"]) & (bpp - 1): return "soft"
    if dm & 3 == 2 and w * bpp > 4080: return "soft"
    return "hw"


def p96(o, m):
    """Picasso96's result on the image m (bytearray)"""
    fmt = o["fmt"]; bpp = BPP[fmt]
    bpr, off = o["bpr"], o["off"]

    def px(xx, yy, bit, dm, fg, bg):
        a = off + yy * bpr + xx * bpp
        if dm & 4: bit ^= 1
        if dm & 3 == 2:
            if bit:
                for b in range(bpp): m[a + b] ^= 0xff
        elif dm & 3 == 1 or bit:
            m[a:a + bpp] = bytes(penbytes(fg if bit else bg, bpp))
    if o["hook"] == 0:
        x, y, w, h = o["d"][:4]
        for rr in range(h):
            for c in range(w):
                bp = o["xo"] + c
                bit = o["tmem"][rr * o["tbpr"] + bp // 8] >> (7 - bp % 8) & 1
                px(x + c, y + rr, bit, o["dm"], o["fg"], o["bg"])
    elif o["hook"] == 1:
        x, y, w, h = o["d"][:4]
        pmask = (1 << o["size"]) - 1
        for rr in range(h):
            pr = (rr + o["yo"]) & pmask
            word = o["pm"][2 * pr] << 8 | o["pm"][2 * pr + 1]
            for c in range(w):
                px(x + c, y + rr, word >> (15 - ((c + o["xo"]) & 15)) & 1, o["dm"], o["fg"], o["bg"])
    elif o["hook"] == 2:
        sx, sy, x, y, w, h = o["d"][:6]
        for rr in range(h):
            for c in range(w):
                v, bp = 0, sx + c
                for k in range(o["depth"]):
                    p = o["planes"][k]
                    b = 0 if p == 0 else 1 if p == -1 else p[(sy + rr) * o["bmw"] + bp // 8] >> (7 - bp % 8) & 1
                    v |= b << k
                m[off + (y + rr) * bpr + x + c] = v
    else:
        bit = 1 if o["ptrn"] == 0xffff else 0
        for xx, yy in o["pix"]:
            px(xx, yy, bit, o["dm"] & 5, o["fg"], o["bg"])


def engine(regs, tram, m, wrote):
    """rtg_blit2 from its registers on m; wrote: the byte offsets it writes"""
    ctl = regs["CTRL"]
    lb = ctl >> 9 & 3; bpp = 1 << lb
    copy, jam1, invb, mode = ctl & 1, ctl >> 3 & 1, ctl >> 7 & 1, ctl >> 4 & 7
    inv = ctl >> 2 & 1 & copy
    dst, src = regs["DST"] & 0xffffff, regs.get("SRC", 0) & 0xffffff
    dstr, sstr = regs.get("STR", 0) >> 16, regs.get("STR", 0) & 0xffff
    wb, h = regs.get("SIZE", 0) >> 16 & 0x3fff, regs.get("SIZE", 0) & 0xfff

    def put(a, v):
        m[a] = v; wrote.add(a)

    def pen(p, a):
        return p >> (8 * (3 - (a & 3))) & 0xff
    if mode == 4:
        lerr, linc = regs["LERR"], regs["LINC"]
        e, n = s16(lerr >> 16), lerr & 0xffff
        s2, l2 = linc >> 16, linc & 0xffff
        a = dst
        for _ in range(n):
            for b in range(bpp): put(a + b, pen(regs["PAT"], a + b))
            if e >= 0:
                a += s32(regs["LMIN"]); e -= l2
            a += s32(regs["LMAJ"]); e += s2
        return
    tcfg, pcfg = regs.get("TCFG", 0), regs.get("PCFG", 0)
    ts, dp, pxo = tcfg & 0x1ff, (tcfg >> 12 & 7) + 1, tcfg >> 16 & 15
    for rr in range(h):
        drow, srow = dst + rr * dstr, src + rr * sstr
        lead = (drow & 15) >> lb
        for c in range(wb // bpp):
            if mode == 3:
                bn = c + (drow & 15)
                v = 0
                for k in range(dp):
                    v |= (tram[rr * ts + bn // 32 * dp + k] >> (31 - bn % 32) & 1) << k
                put(drow + c, v)
                continue
            if mode == 1:
                bn = c + lead
                bit = tram[rr * ts + bn // 32] >> (31 - bn % 32) & 1
            else:
                prow = ((pcfg & 0xff) + rr) & (pcfg >> 8 & 0xff)
                bit = tram[prow] >> (15 - ((c + pxo) & 15)) & 1
            bit ^= invb
            for b in range(bpp):
                a = drow + c * bpp + b
                if copy:
                    if not jam1 or bit: put(a, m[srow + c * bpp + b] ^ (0xff if inv else 0))
                elif jam1:
                    if bit: put(a, pen(regs["PAT"], a))
                else:
                    put(a, pen(regs["PAT"] if bit else regs["BG"], a))


# ---------------------------------------------------------------- check
def check(tmp):
    J = json.load(open(f"{tmp}/ops.json")); ops, T = J["ops"], J["T"]
    log = open(f"{tmp}/fb.log", "rb").read()
    ents = [(int.from_bytes(log[i:i + 2], "big"), int.from_bytes(log[i + 2:i + 6], "big"))
            for i in range(0, len(log) - 5, 6)]
    rr = random.Random(3)
    ref = bytearray(rr.getrandbits(8) for _ in range(VRAMSZ)); eng = bytearray(ref)
    if not ents or ents[0][0] != 0xFFF8:
        print("test_hooks: FAIL: no MemoryBase in the log"); sys.exit(1)
    mbase, ents = ents[0][1], ents[1:]

    def pushed(a, rects):
        for r0, r1, r2, r3 in rects:
            d = a - (r0 - mbase)
            k = d // r3 if r3 else 0
            if d >= 0 and k < r2 and d - k * r3 < r1: return True
        return False
    fail, tally, i = [], {}, 0
    regs, tram, tptr = {}, [0] * 512, 0
    for n, o in enumerate(ops):
        if i >= len(ents) or ents[i] != (0xFFF0, n):
            fail.append(f"op {n}: log out of step at {i}"); break
        i += 1
        starts, push, wrote, over = 0, [], set(), False
        while i < len(ents) and ents[i][0] != 0xFFF4:
            a, v = ents[i]; i += 1
            if a >= 0xF00:
                push.append(v); continue
            k = FBN.get(a)
            if k is None:
                fail.append(f"op {n}: write to ${a:x}"); continue
            if k == "TDATA":
                if tptr >= 512: over = True
                else: tram[tptr] = v
                tptr += 1
                continue
            regs[k] = v
            if k == "CTRL":
                starts += 1
                engine(regs, tram, eng, wrote)
                tptr = 0
        soft = ents[i][1] if i < len(ents) else -1
        i += 1
        want = expect(o, T)
        got = "hw" if starts else "soft" if soft >= 1 else "none"
        if starts and soft: got = f"engine and Picasso96 ({soft})"
        tally[(o["hook"], want)] = tally.get((o["hook"], want), 0) + 1
        if got != want:
            fail.append(f"op {n} hook {o['hook']}: {got}, model {want}: " +
                        json.dumps({k: o[k] for k in o if k not in ("tmem", "pm", "planes", "pix")}))
        if over: fail.append(f"op {n}: more than 512 template longs a start")
        if want == "hw":
            p96(o, ref)
            if starts == 0: eng[:] = ref
            rects = [push[j:j + 4] for j in range(0, len(push), 4)]
            for a in sorted(wrote):
                if not pushed(a, rects):
                    fail.append(f"op {n}: byte +{a:x} written outside the pushed lines"); break
            if ref != eng:
                d = [j for j in range(VRAMSZ) if ref[j] != eng[j]]
                fail.append(f"op {n} hook {o['hook']}: {len(d)} bytes differ, first +{d[0]:x} "
                            f"engine {eng[d[0]]:02x} Picasso96 {ref[d[0]]:02x}: " +
                            json.dumps({k: o[k] for k in o if k not in ("tmem", "pm", "planes", "pix")}))
        eng[:] = ref
    if fail:
        print("test_hooks: FAIL"); print("\n".join(fail[:15])); sys.exit(1)
    names = ["BlitTemplate", "BlitPattern", "BlitPlanar2Chunky", "DrawLine"]
    print("test_hooks: PASS (" + ", ".join(
        "%s %d engine %d Picasso96%s" % (names[h], tally.get((h, "hw"), 0), tally.get((h, "soft"), 0),
                                          " %d none" % tally[(h, "none")] if (h, "none") in tally else "")
        for h in range(4)) + ")")


if __name__ == "__main__":
    if sys.argv[1] == "gen": gen(sys.argv[2], open(sys.argv[3]).read())
    else: check(sys.argv[2])
