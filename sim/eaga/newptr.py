#!/usr/bin/env python3
"""Apollo's new pointer (S07): what the screen must show, a model of its own, written from Apollo's pointer.md and from
eaga.md, not from the RTL.  newptr.py gen <leg> <dir> writes the commands for newptr_tb.sv, newptr.py check <leg> <dir> compares
the pictures it wrote down, pixel for pixel.  Both run the same leg; run.sh new does it all.
  sizes_<a>_<b>   Apollo's sizes a to b: the pointer over a corner, inside, over the opposite corner, gone
  formats_<a>_<b> 640x360 in Apollo's formats a to b: every edge, corner and last place outside
  p96             over the driver's screen in 8, 15, 16, 32 bit, and an 8-bit one at a pixel a clock and at 1.5
  live            image and palette written anew while they are shown, hidden and shown in mid-picture
  doors           which pointer is shown and where, by hand: P96's, Apollo's old one, the new one
  demo busy end   a program that only writes the place; P96 changes its own pointer under a program; a program ends
  hidden mode     hidden by the column or the row alone; a move and a new size in mid-picture
  load_<size>     the same image and palette written again without a pause: nothing may change
  random_<seed>   all of it in any order against the model, on small screens"""
import random, sys

SIZES = {1: (320, 200), 2: (320, 240), 3: (320, 256), 4: (640, 400), 5: (640, 480), 6: (640, 512), 7: (960, 540), 8: (480, 270), 9: (304, 224), 10: (1280, 720),
         11: (640, 360), 12: (800, 600), 13: (1024, 768), 14: (720, 576), 15: (848, 480), 16: (640, 200), 17: (1920, 1080), 18: (1280, 1024), 19: (1280, 800),
         20: (1440, 900), 21: (720, 405)}
CPP = {1: 16, 2: 16, 3: 16, 4: 8, 5: 6, 6: 6, 7: 4, 8: 16, 9: 16, 10: 2, 11: 8, 12: 4, 13: 2, 14: 5, 15: 5, 16: 8, 17: 1, 18: 1, 19: 2, 20: 1, 21: 7}
FIRST = {11: 27}                                  # the raster's line of row 0 (for the middle of a picture)
SMALL = {1: (320, 40), 2: (320, 40), 16: (320, 24)}    # leg random: run.sh makes these sizes small, 2, 1 and 2 clocks a pixel
BYTES = {1: 1, 2: 2, 3: 2, 4: 3, 5: 4, 6: 2}
FAST, CARD = 0x49876540, 0x40123440

def pat(a):                                       # vid_mem.sv
    h = (a * 0x9E3779B1) & 0xFFFFFFFF
    return (h >> 24) ^ ((h >> 8) & 255)
def clamp(v): return 0 if v < 0 else 255 if v > 255 else v
def pixel(b, fmt):
    if fmt == 1: return (b[0], b[0] ^ 255, (b[0] & 15) << 4 | b[0] >> 4)      # run.sh's palette
    if fmt == 4: return (b[0], b[1], b[2])
    if fmt == 5: return (b[1], b[2], b[3])
    v = b[0] << 8 | b[1]
    r, g, l = (v >> 11 & 31, v >> 5 & 63, v & 31) if fmt == 2 else (v >> 10 & 31, v >> 5 & 31, v & 31)
    return (r << 3 | r >> 2, g << 2 | g >> 4 if fmt == 2 else g << 3 | g >> 2, l << 3 | l >> 2)
cache = {}
def picture(base, fmt, w, h, step):
    k = (base, fmt, w, h, step)
    if k in cache: return cache[k]
    if len(cache) > 3: cache.clear()
    base = 0xF000000 | base & 0xFFFFFF if base >> 24 == 0x40 else base - 0x48000000
    out, n = [], BYTES[fmt]
    for y in range(h):
        a = base + y * step
        if fmt == 6:
            for x in range(0, w, 2):
                y0, u, y1, v = (pat(a + 2 * x + i) for i in range(4))
                for l in (y0, y1):
                    c = 298 * (l - 16) + 128
                    out.append((clamp(c + 409 * (v - 128) >> 8), clamp(c - 208 * (v - 128) - 100 * (u - 128) >> 8), clamp(c + 517 * (u - 128) >> 8)))
        else:
            row = [pat(a + i) for i in range(w * n)]
            out += [pixel(row[x:x + n], fmt) for x in range(0, w * n, n)]
    cache[k] = out
    return out
def text(c): return "%02x%02x%02x" % c
def mean(a, b): return tuple((p + q) >> 1 for p, q in zip(a, b))

class Leg:
    def __init__(self, small=False):
        self.cmd, self.expect, self.sizes, self.r = [], [], {**SIZES, **SMALL} if small else SIZES, random.Random(7)
        self.cpp = {**CPP, 1: 2, 2: 1, 16: 2} if small else CPP
        self.size = self.fmt = 0; self.base = CARD
        # the pointers
        self.owner = "p96"; self.place = "p96"
        self.px = self.py = self.ena = self.zoom = 0
        self.ax = self.ay = 0; self.hides = [False, False]
        self.old = [[0] * 32 for _ in range(32)]; self.col = [None, (0, 0, 0), (0, 0, 0), (0, 0, 0)]
        self.new = [(0, 0)] * 1024; self.pal = [(0, 0, 0)] * 256; self.at = 0; self.no = 0
    def do(self, *c): self.cmd.append(" ".join(str(x) for x in c))
    # ---- what a program writes, and the model of it
    def word(self, a, v): self.do("W", "%x" % a, "%x" % (v & 0xFFFF)); self.took(a, v & 0xFFFF)
    def long(self, a, v): self.do("L", "%x" % a, "%x" % (v & 0xFFFFFFFF)); self.took(a, v >> 16 & 0xFFFF); self.took(a + 2, v & 0xFFFF)
    def took(self, a, v):
        rgb12 = tuple((v >> s & 15) * 17 for s in (8, 4, 0))
        if 0xDFD000 <= a < 0xDFD800: self.new[(a - 0xDFD000) // 2] = (v >> 8, v >> 7 & 1); self.owner = "new"
        elif a == 0xDFF390: self.at = v & 511
        elif a == 0xDFF394: self.new[2 * self.at] = (v >> 8, v >> 7 & 1); self.owner = "new"
        elif a == 0xDFF396: self.new[2 * self.at + 1] = (v >> 8, v >> 7 & 1); self.at = (self.at + 1) & 511; self.owner = "new"
        elif a == 0xDFF3A8: self.no = v & 255
        elif a == 0xDFF3AA: self.pal[self.no] = (v & 255,) + self.pal[self.no][1:]
        elif a == 0xDFF3AC: self.pal[self.no] = (self.pal[self.no][0], v >> 8, v & 255)
        elif a in (0xDFF3A2, 0xDFF3A4, 0xDFF3A6): self.col[(a - 0xDFF3A0) // 2] = rgb12; self.owner = "old"
        elif 0xDFF800 <= a < 0xDFF840:
            r, p = (a - 0xDFF800) // 4, (a >> 1) & 1
            for c in range(16): self.old[r][c] = self.old[r][c] & (1 if p else 2) | (v >> (15 - c) & 1) << p
            self.owner = "old"
        elif a in (0xDFF1D0, 0xDFF1D2):
            s = v - 65536 if v & 0x8000 else v
            self.hides[a >> 1 & 1] = not -2048 <= s < 2048; self.place = "apollo"      # (either of the two hides)
            if a & 2: self.ay = s - 8
            else: self.ax = s - 16
    def drv(self, o, v):
        self.do("D", "%x" % o, "%x" % (v & 0xFFFF)); v &= 0xFFFF
        if 0x180 <= o < 0x200:
            if not self.size:                     # in Apollo's sizes the system's mouse counts for nothing
                self.place = "p96"
                if self.owner == "old": self.owner = "p96"
            s = (v & 0xFFF) - (4096 if v & 0x800 else 0)
            if o == 0x180: self.px = s
            if o == 0x182: self.py = s
            if o == 0x184: self.ena = v & 1
            if o == 0x186: self.zoom = v & 1
            if o in (0x188, 0x18C, 0x190): n = (o - 0x184) // 4; self.col[n] = (v & 255,) + self.col[n][1:]
            if o in (0x18A, 0x18E, 0x192): n = (o - 0x186) // 4; self.col[n] = (self.col[n][0], v >> 8, v & 255)
        if 0x300 <= o < 0x400:
            r, p, c0 = (o - 0x300) // 8, o >> 2 & 1, 16 if o & 2 else 0
            for c in range(16): self.old[r][c0 + c] = self.old[r][c0 + c] & (1 if p else 2) | (v >> (15 - c) & 1) << p
            if not self.size or self.owner == "old": self.owner = "p96"
    # ---- the rule: which pointer is there, where, and its pixel: None or (colour, half)
    def pointer(self):
        app = self.size != 0
        if self.owner == "p96":
            its = app and self.place == "apollo"                      # a program that only writes the place moves the system's image
            on = its or self.ena and not app
            if self.place == "apollo" and any(self.hides): on = False
            z = 2 if self.zoom else 1
            old = [r[:] for r in self.old]; col = self.col[:]
            return (self.ax if its else self.px, self.ay if its else self.py, 32 * z, lambda x, y: (col[old[y // z][x // z]], False) if old[y // z][x // z] else None) if on else None
        if self.owner == "old":
            old = [r[:] for r in self.old]; col = self.col[:]
            if any(self.hides) and self.place == "apollo": return None
            return (self.ax, self.ay, 16, lambda x, y: (col[old[y][x]], False) if old[y][x] else None)
        new, pal = self.new[:], self.pal[:]
        f = lambda x, y: (pal[new[32 * y + x][0]], not new[32 * y + x][1]) if new[32 * y + x][0] else None
        f.new, f.pal = new, pal
        if app or self.place == "apollo": return None if any(self.hides) else (self.ax, self.ay, 32, f)
        return (self.px, self.py, 32, f) if self.ena else None
    # ---- look at the next picture
    def look(self, also=None, step=None):
        w, h = self.sizes[self.size] if self.size else self.dsize
        twice = 2 if self.size == 16 else 1
        lost = 1 if not self.size and self.dcpp == 1 and self.dfmt != 1 else 0      # (the driver's raster never shows the first column at a pixel a clock and 16 bit)
        self.do("C", "p%d" % len(self.expect), w - lost, h * twice, self.cpp[self.size] if self.size else 0 if lost else self.dcpp)
        self.expect.append((self.base, self.fmt, w, h, twice, self.step if not self.size else w * BYTES[self.fmt], [self.pointer()] if also is None else also, lost))
    def end(self): self.do("E")
    # ---- programs
    def program(self, size, fmt, base=FAST):
        self.long(0xDFF1EC, base); self.word(0xDFF1E6, 0); self.word(0xDFF1F4, size << 8 | fmt); self.do("S", size)
        self.size, self.fmt, self.base = size, fmt, base
    def ends(self): self.word(0xDFF1F4, 0); self.do("S", 0); self.size = 0; self.fmt, self.base = self.dfmt, CARD; self.over()
    def over(self):                               # the program's pointer goes with it; the old one stays until the driver's next word
        self.place = "p96"
        if self.owner == "new": self.owner = "p96"
    def reset(self):
        self.do("R"); self.size = self.ena = 0; self.owner = self.place = "p96"
    def p96(self, fmt, w=320, h=40, clut=0, f16=1, pw=1, ctl=1, cpp=2, bpr=640, ht=800):
        self.do("D", "178", 0); self.do("N", 3000); self.do("M", clut, f16, "%x" % pw)
        self.step = bpr
        act = int(w * (pw + 1) / 2) if clut else w * (pw + 1)
        for o, v in ((0x106, ctl), (0x108, bpr), (0x10A, w * BYTES[fmt] // 2), (0x10C, 0xFFF), (0x10E, 0), (0x110, 0), (0x168, ht - 1), (0x16A, ht - 1 - act), (0x16C, 8), (0x16E, 40),
                     (0x170, h + 7), (0x172, 7), (0x174, 1), (0x176, 3), (0x100, CARD >> 16 & 255), (0x102, CARD & 0xFFFF), (0x17A, 1), (0x178, 1)): self.do("D", "%x" % o, "%x" % v)
        self.size, self.fmt, self.dfmt, self.base, self.dsize, self.dcpp = 0, fmt, fmt, CARD, (w, h), cpp
        self.do("T")
    def move(self, x, y): self.long(0xDFF1D0, (x + 16 & 0xFFFF) << 16 | y + 8 & 0xFFFF)           # ApolloLib: + 16, + 8
    def park(self): self.word(0xDFF1D0, 0x3FFF); self.word(0xDFF1D2, 0x3FFF)
    def some(self): return (self.r.choice((0, self.r.randrange(256), self.r.randrange(1, 256))) << 8 | self.r.choice((0, 0xFF, 0, 0xFF, 0xAA, 0x7F, 0x80, 1)))
    def image(self, door=0xDFF394):               # ApolloShowPointer: 256 colours, then 512 longs
        for i in range(256): self.word(0xDFF3A8, i); self.long(0xDFF3AA, self.r.randrange(1 << 24))
        self.shape(door)
    def shape(self, door=0xDFF394):
        if door == 0xDFF394: self.word(0xDFF390, 0)
        for i in range(512): self.long(door if door == 0xDFF394 else door + 4 * i, self.some() << 16 | self.some())
    def old_image(self):
        for i in range(16): self.long(0xDFF800 + 4 * i, self.r.randrange(1 << 32))
        for i in (2, 4, 6): self.word(0xDFF3A0 + i, self.r.randrange(4096))
    def p96_image(self):
        for i in range(128): self.drv(0x300 + 2 * i, self.r.randrange(65536))
        for i in range(6): self.drv(0x188 + 2 * i, self.r.randrange(65536))
    def shots(self, places):
        for p in places:
            if p is None: self.park()
            else: self.move(*p)
            self.do("T"); self.look(); self.end()

def crit2(l, seed, rounds):
    """what a user must see, whatever came before: not the RTL's rule but its outcome.  The base class only keeps the memories."""
    r = l.r = random.Random(1000 + seed); l.p96(2); l.p96_image(); X = [0x180, 0x182, 0x184, 0x186]
    for o in X: l.drv(o, 0)
    wait = lambda: l.do("N", r.choice((0, 3, r.randrange(40), r.randrange(900), r.randrange(50000))))
    xy = lambda: (r.randrange(-20, 300), r.randrange(-20, 30))
    def mouse():
        for o, v in zip(X, xy()): l.drv(o, v)
    def drvreg():
        k = r.randrange(5)
        if k < 2: mouse()
        elif k == 2: l.drv(0x184, r.randrange(2))
        elif k == 3: l.drv(0x186, r.randrange(2))
        else: l.drv(0x188 + 2 * r.randrange(6), r.randrange(65536))
    def newimg(clear=False):
        l.word(0xDFF390, 0)
        for i in range(512): l.long(0xDFF394, 0 if clear else l.some() << 16 | l.some())
    def bits():                                    # a program's odd words
        k = r.randrange(5)
        if k == 0: l.word(0xDFF390, r.randrange(512)); l.long(0xDFF394, l.some() << 16 | l.some())
        elif k == 1: l.word(0xDFF3A8, r.randrange(256)); l.long(0xDFF3AA, r.randrange(1 << 24))
        elif k == 2: l.move(*xy())
        elif k == 3: l.word(r.choice((0xDFF1D0, 0xDFF1D2)), r.choice((0x3FFF, 0x1010, 0x7FFF, 40)))
        else: l.park()
    def oldimg():
        for i in range(16): l.long(0xDFF800 + 4 * i, r.randrange(1 << 32))
        for i in (2, 4, 6): l.word(0xDFF3A0 + i, r.randrange(4096))
    def mode(s=None):                              # written, not waited for
        l.long(0xDFF1EC, FAST); l.word(0xDFF1E6, 0); m = s or r.choice((1, 2, 16)); l.word(0xDFF1F4, m << 8 | 2); return m
    def reinit():
        l.do("R"); l.p96(2); l.p96_image()
    def end():
        k = r.randrange(6)
        if k < 3: l.word(0xDFF1F4, 0)
        elif k == 3: l.do("X")                     # the CPU's RESET instruction
        elif k == 4: l.do("D", "178", "1")         # the driver takes the screen
        else: l.do("D", "100", "%x" % (CARD >> 16 & 255)); l.do("D", "102", "%x" % (CARD & 0xFFFF))
    def settle(m):
        l.do("S", m); l.do("T"); l.do("T"); l.size = m; l.fmt, l.base = (2, FAST) if m else (l.dfmt, CARD)
    def p96s(x, y):                                # its image as it stands in the memory
        o = [q[:] for q in l.old]; c = l.col[:]; z = 2 if l.zoom else 1
        return (x, y, 32 * z, lambda a, b: (c[o[b // z][a // z]], False) if o[b // z][a // z] else None)
    def olds(x, y):
        o = [q[:] for q in l.old]; c = l.col[:]; return (x, y, 16, lambda a, b: (c[o[b][a]], False) if o[b][a] else None)
    def news(x, y):
        n, c = l.new[:], l.pal[:]; return (x, y, 32, lambda a, b: (c[n[32 * b + a][0]], not n[32 * b + a][1]) if n[32 * b + a][0] else None)
    def see(what, why): l.why[len(l.expect)] = why; l.look([what]); l.end()
    l.why = {}
    for i in range(256): l.word(0xDFF3A8, i); l.long(0xDFF3AA, r.randrange(1 << 24))
    for n in range(rounds):
        for _ in range(r.randrange(9)):            # anything at all, at any moment
            r.choice((drvreg, drvreg, bits, bits, l.p96_image, oldimg, newimg, mode, end, end, lambda: newimg(True), lambda: l.do("X")))(); wait()
        if r.randrange(12) == 0: reinit()
        k = r.randrange(8)
        if k == 0:                                 # the Workbench: the program is gone, Intuition sets its pointer, the mouse moves
            end(); l.word(0xDFF1F4, 0); wait(); settle(0); l.p96_image(); mouse(); l.drv(0x184, 1); l.do("T"); see(p96s(l.px, l.py), "W1 driver's image and place")
            continue
        l.word(0xDFF1F4, 0); settle(0); l.p96_image(); mouse(); l.drv(0x184, 1); wait()          # a sound Workbench, then a program
        early = r.randrange(2); m = r.choice((1, 2, 16)); at = xy()
        own = k in (1, 2, 3); old = k == 4
        if early:                                  # image and place before the size
            if own: newimg()
            if old: oldimg()
            if own or old: l.move(*at)
            wait()
        mode(m)
        if not early:
            wait()
            if own: newimg()
            if old: oldimg()
        if not early or not own: settle(m); l.move(*at)
        if early and own:                          # (P96's image between the program's and its size takes the pointer, as on Apollo's card)
            for _ in range(r.randrange(3)): drvreg(); wait()
            settle(m)
        for _ in range(r.randrange(5)):            # the system goes on underneath
            if old or r.randrange(3): drvreg()
            else: l.p96_image()
            wait()
        settle(m)
        see((news if own else olds if old else p96s)(*at), "P%d early %d" % (k, early))
        if k == 7: continue
        for _ in range(r.randrange(4)):            # it goes on, may hide or clear its pointer, or write another size
            if old: r.choice((l.park, lambda: l.move(*xy()), drvreg))()
            else: r.choice((bits, bits, lambda: newimg(True), newimg, drvreg, l.p96_image, lambda: mode()))()
            wait()
        l.drv(0x184, 1); end(); last = r.randrange(3)
        if last == 0 and not old: l.park()         # the last words, in the same picture or the next
        settle(0)
        if old: continue
        if last: see(p96s(l.px, l.py), "E0 ended, at once")
        mouse(); l.do("T"); see(p96s(l.px, l.py), "E1 ended, the mouse moved")
    open("/dev/null")

def leg(name):
    kind, *arg = name.split("_"); arg = [int(x) for x in arg]
    l = Leg(kind.startswith("random"))
    if kind == "sizes":
        l.image()
        for s in range(arg[0], arg[1] + 1):
            w, h = SIZES[s]
            fmt = 1 + s % 6
            if CPP[s] == 1 and fmt >= 4 or s == 17: fmt = 1 + s % 3         # (black in true colour there; YUV below)
            l.program(s, fmt); l.do("T")
            l.shots([(-9, -5), (w // 2 + 3, h // 2 - 7), (w - 13, h - 11), None][:4 if s in (1, 16) else 3])
            if CPP[s] == 1: l.program(s, 6 if s != 17 else 1); l.do("T"); l.shots([(0, 0), (w - 31, h - 32)])
    elif kind == "formats":
        for fmt in range(arg[0], arg[1] + 1):
            l.image(0xDFF394 if fmt % 2 else 0xDFD000)
            l.program(11, fmt, FAST + (0 if fmt >= 5 else fmt)); l.do("T")
            l.shots([(100, 50), (0, 0), (-31, 100), (-32, 100), (609, 101), (639, 101), (640, 101), (200, -31), (200, -32), (201, 329), (201, 359), (201, 360), (-31, -31), (639, 359), (-20, 340), (620, -3), None, (3, 4)])
    elif kind == "p96":
        l.image()
        for a in (dict(fmt=2), dict(fmt=3, f16=0), dict(fmt=5, ctl=4, bpr=1280), dict(fmt=1, clut=1, pw=3, bpr=320), dict(fmt=1, clut=1, pw=1, cpp=1, bpr=320, ht=480),
                  dict(fmt=1, clut=1, pw=2, cpp=0, bpr=320, ht=640), dict(fmt=2, pw=0, cpp=1, bpr=640, ht=480), dict(fmt=2, pw=3, cpp=4, ht=1400)):
            l.p96(**a); l.shots([(40, 3), (-7, -9), (300, 20), (-31, 39), (319, -31), (320, 5), (5, 40), (-32, 0), None])
            if a["fmt"] == 2 and "pw" not in a:   # a program's own format over it (RiVA: size 0)
                for f in (1, 6, 3):
                    l.long(0xDFF1EC, FAST); l.word(0xDFF1F4, f); l.do("T"); l.do("T"); l.fmt, l.base = f, FAST; l.dcpp = 2; l.shots([(9, 9), (-3, 30)])
                l.word(0xDFF1F4, 0); l.do("T")
    elif kind == "live":
        l.image(); l.program(11, 5); l.do("T"); f = FIRST[11]
        l.move(100, 50); l.do("T")
        for k, door in enumerate((0xDFF394, 0xDFD000, 0xDFF394, 0xDFD000)):
            before = l.pointer(); mark = len(l.expect); l.look([before]); l.do("Y", f + 50 + 9 * k)
            l.image(door) if k < 2 else l.shape(door)
            l.end(); after = l.pointer()
            l.expect[mark] = l.expect[mark][:6] + (("either", before, after), 0)      # each pixel by the image and the palette before or after
            l.look(); l.end()
        # hidden, moved and shown in mid-picture: the next picture changes, whole
        l.look(); l.do("Y", f + 60); l.park(); l.end(); l.look(); l.do("Y", f + 60); l.move(200, 90); l.end(); l.look(); l.do("Y", f + 100); l.move(201, 95); l.end(); l.look(); l.end()
        # half an image: the rest stays
        l.word(0xDFF390, 200)
        for i in range(100): l.long(0xDFF394, l.some() << 16 | l.some())
        l.word(0xDFF390, 500)
        for i in range(30): l.long(0xDFF394, l.some() << 16 | l.some())     # over the end: on at 0
        l.do("T"); l.look(); l.end()
        # a colour while it is shown (no image): only the palette
        for i in range(1, 256): l.word(0xDFF3A8, i); l.long(0xDFF3AA, l.r.randrange(1 << 24))
        l.do("T"); l.look(); l.end()
    elif kind == "doors":
        def see(who): l.do("T"); assert (l.pointer() and (l.pointer()[0], l.pointer()[1])) == who, (who, l.pointer()); l.look(); l.end()
        l.p96(2); l.p96_image()
        for o, v in ((0x180, 5), (0x182, 4), (0x184, 1), (0x186, 1)): l.drv(o, v)
        see((5, 4))                                    # P96's, zoomed
        l.image(); see((5, 4))                         # the new one takes its place, without zoom
        l.drv(0x180, 50); see((50, 4))                 # and goes on with the driver's mouse
        l.drv(0x184, 0); see(None); l.drv(0x184, 1); see((50, 4))
        l.move(200, 2); see((200, 2)); l.park(); see(None)     # Apollo's place counts when it is the later one
        l.drv(0x182, 9); see((50, 9))
        l.program(1, 2); see(None)                     # Apollo's size: only Apollo's place, and it is parked
        l.drv(0x180, 60); see(None); l.move(30, 100); see((30, 100)); l.drv(0x180, 61); see((30, 100))
        l.old_image(); l.move(40, 90); see((40, 90))   # the old pointer, then the new one again
        l.word(0xDFF390, 0); l.long(0xDFF394, 0x05FF0600); see((40, 90))
        l.ends(); see((61, 9)); l.long(0xDFF394, 0x07FF08AA); see((61, 9)); l.move(20, 6); see((20, 6))      # it is over: P96's; and the new one on the Workbench
        l.word(0xDFF390, 40); l.word(0xDFF392, 300); l.long(0xDFF394, 0x05FF0680); see((20, 6))              # $DFF392 is nothing
        l.drv(0x180, 60); see((60, 9))
        l.p96_image(); see((60, 9))                    # the driver sets its image: P96's
        l.word(0xDFF3A8, 1); l.long(0xDFF3AA, 0x123456); see((60, 9))      # a colour alone changes nothing
        l.long(0xDFD000, 0x01FF0100); see((60, 9)); l.old_image(); see((20, 6)); l.drv(0x180, 7); see((7, 9))
        l.long(0xDFD000, 0x01FF0100); l.move(70, 3); see((70, 3)); l.reset(); l.p96(2); see(None)
        l.program(1, 2); see(None); l.ends(); l.drv(0x184, 1); see((7, 9))      # nothing left of it, nor of the place in a program that writes none
        l.long(0xDFD000, 0x01FF0100); see((7, 9))
        l.move(30, 5); l.drv(0x180, 8); see((8, 9)); l.program(1, 2); see((30, 5))      # a program's size: Apollo's place at once, though the driver's is the later one
    elif kind in ("demo", "busy", "end"):
        l.p96(2); l.p96_image()
        for o, v in ((0x180, 5), (0x182, 4), (0x184, 1), (0x186, 0)): l.drv(o, v)
        l.do("T"); l.look(); l.end()
        if kind == "demo":                         # the image the system has shown so far, at the program's place, wherever the system's mouse goes
            img, col = [r[:] for r in l.old], l.col[:]; f = lambda x, y: (col[img[y][x]], False) if img[y][x] else None
            l.program(1, 2); l.do("T"); l.look([None]); l.end()
            l.move(30, 100); l.do("T"); l.look([(30, 100, 32, f)]); l.end()
            l.drv(0x180, 70); l.drv(0x182, 20); l.do("T"); l.look([(30, 100, 32, f)]); l.end()
            l.park(); l.do("T"); l.look([None]); l.end()
            l.ends(); l.do("T"); l.look([(70, 20, 32, f)]); l.end()
            l.program(1, 2); l.old_image(); l.move(31, 101); l.do("T"); l.look(); l.end(); assert l.pointer()[2] == 16
            l.drv(0x180, 71); l.do("T"); assert l.pointer()[2] == 16; l.look(); l.end()     # Apollo's old one too
        else:
            l.image(); l.program(1, 2); l.move(30, 100); l.do("T"); l.look(); l.end(); p = l.pointer()
            if kind == "busy": l.p96_image(); l.do("T"); l.look([p]); l.end()
            else:
                for i in range(512): l.long(0xDFF394, 0)
            l.ends(); l.do("T"); assert l.pointer()[:2] == (5, 4); l.look(); l.end()
            l.drv(0x180, 9); l.do("T"); l.look(); l.end()
    elif kind == "hidden":
        l.image(); l.program(1, 2); l.do("T"); l.shots([(30, 100)])
        for x, y in ((0x3FFF, 108), (0x1010, 108), (0x7FFF, 108), (46, 0x3FFF), (46, 0x1010)):
            l.word(0xDFF1D0, x); l.word(0xDFF1D2, y); l.do("T"); l.look([None]); l.end()
        l.word(0xDFF1D2, 108); l.do("T"); l.look(); l.end()
    elif kind == "load":
        l.image()
        for s in arg:
            l.program(s, 2 if s != 17 else 1); l.move(11, 3); l.do("T"); l.look(); l.do("G"); l.word(0xDFF390, 0)
            for i in range(1536):
                (c, s0), (e, s1) = l.new[2 * (i & 511)], l.new[2 * (i & 511) + 1]
                l.long(0xDFF394, c << 24 | s0 * 255 << 16 | e << 8 | s1 * 255)
                if i & 1: n = i >> 1 & 255; r, g, b = l.pal[n]; l.word(0xDFF3A8, n); l.long(0xDFF3AA, r << 16 | g << 8 | b)
            l.end()
    elif kind == "mode":
        l.image(); l.program(1, 2); l.do("T"); l.move(290, 5)
        for s, f in ((17, 1), (2, 6), (18, 2), (16, 1), (20, 3), (9, 5), (13, 4), (3, 2)):
            l.do("Y", 100); l.move(SIZES[s][0] - 20, -3); l.program(s, f); l.look(); l.end()
    elif kind == "randomlate":    # after the size has gone a program clears its image as well
        l.p96(2); l.p96_image()
        for o, v in ((0x180, 5), (0x182, 4), (0x184, 1), (0x186, 0)): l.drv(o, v)
        l.image(); l.program(1, 2); l.move(30, 10); l.do("T"); l.look(); l.end(); l.ends(); l.shape(); 
        for i in range(512): l.long(0xDFF394, 0)
        for o, v in ((0x184, 0), (0x184, 1), (0x180, 50), (0x182, 6)): l.drv(o, v)
        l.owner = l.place = "p96"; l.do("T"); l.look(); l.end()
    elif kind == "randomearly":   # P96 sets its image between the program's image and its size
        l.p96(2); l.p96_image()
        for o, v in ((0x180, 5), (0x182, 4), (0x184, 1), (0x186, 0)): l.drv(o, v)
        l.image(); l.move(30, 10); p = l.pointer(); l.p96_image()
        if arg[0]: l.drv(0x180, 6)
        l.program(1, 2); l.do("T"); l.look([p]); l.end()
    elif kind == "randomcrit": crit2(l, arg[0], arg[1] if len(arg) > 1 else 150)
    elif kind == "random":
        l.r = random.Random(arg[0]); r = l.r
        l.p96(2); l.p96_image(); l.old_image(); l.image(); l.move(0, 0)
        for o in (0x180, 0x182, 0x184, 0x186): l.drv(o, 0)
        for n in range(260):
            for _ in range(r.randrange(1, 4)):
                k = r.randrange(16)
                x, y = r.choice((r.randrange(-36, 330), r.randrange(-34, 20))), r.randrange(-34, 42)
                if k < 5: l.move(x, y)
                elif k == 5: l.word(r.choice((0xDFF1D0, 0xDFF1D2)), r.choice((0x3FFF, r.randrange(65536), r.randrange(-40, 60))))
                elif k < 8: l.drv(0x180, x); l.drv(0x182, y); l.drv(0x184, r.randrange(4) != 0); l.drv(0x186, r.randrange(2))
                elif k == 8:
                    l.word(0xDFF390, r.randrange(65536))
                    for _ in range(r.randrange(40)): l.long(0xDFF394, l.some() << 16 | l.some())
                elif k == 9:
                    for _ in range(r.randrange(1, 9)):
                        a = 0xDFD000 + 2 * r.randrange(1022)
                        if r.randrange(2): l.long(a, l.some() << 16 | l.some())
                        else: l.word(a, l.some())
                elif k == 10: l.word(0xDFF3A8, r.randrange(65536)); l.long(0xDFF3AA, r.randrange(1 << 32))
                elif k == 11: l.long(0xDFF800 + 4 * r.randrange(16), r.randrange(1 << 32))
                elif k == 12: l.word(0xDFF3A2 + 2 * r.randrange(3), r.randrange(65536))
                elif k == 13: l.drv(0x300 + 2 * r.randrange(128), r.randrange(65536))
                elif k == 14: l.drv(0x188 + 2 * r.randrange(6), r.randrange(65536))
                elif l.size and r.randrange(2): l.ends()
                else: l.program(r.choice((1, 2, 16)), r.choice((1, 2, 3, 6)))
            l.do("T"); l.look()
            if r.randrange(2):                         # in mid-picture: seen in the next one
                l.do("G"); l.do("N", r.randrange(12000)); l.move(r.randrange(-36, 330), r.randrange(-34, 42))
            l.end()
    else: sys.exit("unknown leg " + name)
    return l

def mixed(b, a, x, y):                            # what a pixel may be while image and palette are written (a colour is two words)
    out = []
    for i, s in (b.new[32 * y + x], a.new[32 * y + x]):
        p, q = b.pal[i], a.pal[i]
        out += [(c, not s) for c in (p, q, p[:1] + q[1:], q[:1] + p[1:])] if i else [None]
    return out

def lay(under, p):
    if p is None: return under
    return mean(under, p[0]) if p[1] else p[0]

def check(name, d):
    l = leg(name); bad = seen = half = total = changed = 0
    for n, (base, fmt, w, h, twice, step, ptr, lost) in enumerate(l.expect):
        got = open("%s/p%d" % (d, n)).read().split("\n")[:-1]
        bg = picture(base, fmt, w, h, step); want = [text(c) for c in bg]
        either = {}
        if ptr[0] == "either":
            px, py, size, f0 = ptr[1]; _, _, _, f1 = ptr[2]
            places = [(x, y) for y in range(32) for x in range(32)]
            for x, y in places:
                k = (py + y) * w + px + x
                either[k] = {text(lay(bg[k], p)) for p in mixed(f0, f1, x, y)}
                want[k] = text(lay(bg[k], f0(x, y)))
                if want[k] != text(lay(bg[k], f1(x, y))): changed += got[k] == text(lay(bg[k], f1(x, y))) if k < len(got) else 0
        elif ptr[0] is not None:
            px, py, size, f = ptr[0]
            for y in range(max(0, py), min(h, py + size)):
                for x in range(max(0, px), min(w, px + size)):
                    p = f(x - px, y - py)
                    if p is not None: want[y * w + x] = text(lay(bg[y * w + x], p)); seen += 1; half += p[1]
        if twice == 2: want = [c for y in range(h) for _ in (0, 1) for c in want[y * w:(y + 1) * w]]
        if lost: want = [c for k, c in enumerate(want) if k % w]
        total += len(want)
        if got != want:
            wrong = [k for k, (g, e) in enumerate(zip(got, want)) if g != e and g not in either.get(k, ())]
            if len(got) != len(want) or wrong:
                bad += 1
                if bad < 9:
                    k = wrong[0] if wrong else 0
                    print(getattr(l, "why", {}).get(n, ""), "FAIL %s picture %d (%dx%d, format %d, pointer %s): %d of %d pixels, %d wrong, the first in line %d, column %d: %s, must be %s" % (
                        name, n, w, h, fmt, ptr[0] and ptr[0][:3], len(got), len(want), len(wrong), k // w, k % w, got[k] if k < len(got) else "-", want[k]))
    log = open(d + "/log").read()
    for s in log.split("\n"):
        if s.startswith("FAIL") or "Error" in s or "rror:" in s: print(s); bad += 1
    if "NEWPTR: %d pictures, 0 errors" % len(l.expect) not in log: print("FAIL %s: the bench did not end well" % name); bad += 1
    if name == "live" and changed < 50: print("FAIL live: no picture with both images"); bad += 1
    print("NEWPTR %s: %d pictures, %d pixels, %d of the pointer, %d of them half transparent%s: %s" % (
        name, len(l.expect), total, seen, half, ", %d changed while they were shown" % changed if changed else "", "FAIL" if bad else "PASS"))
    return bad == 0

if __name__ == "__main__":
    what, name, d = sys.argv[1:]
    if what == "gen": open(d + "/cmd", "w").write("\n".join(leg(name).cmd) + "\n")
    else: sys.exit(not check(name, d))
