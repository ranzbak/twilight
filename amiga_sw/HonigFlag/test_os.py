#!/usr/bin/env python3
"""test_os.py: the finished program HonigFlag, loaded as LoadSeg does, in the Unicorn emulator with just enough of a pretended AmigaOS and Picasso96, and the
model of the unit behind the registers.  It runs the tests, draws some pictures, gets F1 and F10, prints and gives everything back."""
import ctypes, struct, sys
from unicorn import *
from unicorn.m68k_const import *
RAM, SIZE = 0x40400000, 0x800000
LIB = {n: 0x20000 + 0x2000 * i for i, n in enumerate(('exec', 'dos.library', 'intuition.library', 'graphics.library', 'Picasso96API.library', 'timer'))}
D, A = [UC_M68K_REG_D0 + i for i in range(8)], [UC_M68K_REG_A0 + i for i in range(8)]

class Machine:
    def __init__(s, args, honig=True, stuck=False, cache=False, key_after=4, long_at=0):
        s.args, s.honig, s.stuck, s.key_after, s.long_at = args, honig, stuck, key_after, long_at
        s.mem = ctypes.create_string_buffer(SIZE + 4096); s.at = (ctypes.addressof(s.mem) + 4095) & ~4095
        s.so = ctypes.CDLL('./build/host.so'); s.so.hw_write.argtypes = [ctypes.c_uint] * 3; s.so.hw_init(ctypes.c_void_p(s.at), RAM, SIZE)
        s.uc = u = Uc(UC_ARCH_M68K, UC_MODE_BIG_ENDIAN); u.ctl_set_cpu_model(UC_CPU_M68K_M68040)
        u.mem_map(0, 0x400000); u.mem_map(0xdff000, 0x1000); u.mem_map_ptr(RAM, SIZE, UC_PROT_ALL, s.at)
        u.mem_write(LIB['exec'] - 0x800, b'\x4e\x75' * 0x6800)
        s.w32(4, LIB['exec']); u.mem_write(LIB['exec'] + 296, struct.pack('>H', 0x4f))
        # RawDoFmt: Python makes the string at $30000, this gives it to the caller's routine a byte at a time, the 0 as well
        u.mem_write(0x31000, bytes.fromhex('48e70038 49f900030000 101c 4e92 4a2cffff 66f6 4cdf1c00 4e75'))
        u.mem_write(LIB['exec'] - 522, bytes.fromhex('4ef900031000'))
        s.fast, s.chip, s.live, s.now, s.busy, s.bad, s.text, s.frames, s.keys, s.shown, s.locks, s.reads, s.err = RAM, 0x100000, {}, 1000, 0, 0, '', 0, [0x50, 0x59], [], 0, [], []
        u.hook_add(UC_HOOK_CODE, s.call, begin=LIB['exec'] - 0x800, end=LIB['timer'] + 0x100)
        u.hook_add(UC_HOOK_MEM_WRITE, s.wr, begin=0xdff000, end=0xdfffff); u.hook_add(UC_HOOK_MEM_READ, s.rd, begin=0xdff000, end=0xdfffff)
        u.hook_add(UC_HOOK_MEM_INVALID, lambda uc, acc, a, n, v, d: s.err.append('address %x at %x' % (a, uc.reg_read(UC_M68K_REG_PC))) or False)
    def r32(s, a): return int.from_bytes(s.uc.mem_read(a, 4), 'big')
    def w32(s, a, v): s.uc.mem_write(a, (v & 0xffffffff).to_bytes(4, 'big'))
    def str(s, a): return bytes(s.uc.mem_read(a, 300)).split(b'\0')[0].decode('latin1')
    def alloc(s, n, fast):
        n = (n + 7) & ~7; a = s.fast if fast else s.chip
        if fast: s.fast += n + 8
        else: s.chip += n + 8
        assert s.fast <= RAM + SIZE and s.chip < 0x3f0000; s.live[a] = n; s.uc.mem_write(a, b'\0' * n); return a
    def rd(s, uc, acc, a, n, v, _):
        s.reads.append(a & 0xfff); q = 0
        if a & 0xfff == 2: q = 0x4000 if s.busy else 0
        elif not s.honig: q = 0
        elif a & 0xfff == 0x264: q = (s.busy > 0) | s.bad << 1
        elif a & 0xfff == 0x3ea: q = 12847
        elif a & 0xfff == 0x3fc: q = 0x510
        if s.busy and not s.stuck: s.busy -= 1
        uc.mem_write(a, struct.pack('>H', q))
    def wr(s, uc, acc, a, n, v, _):
        if not 0xdff250 <= a < 0xdff290 or not s.honig: s.err.append('write to %x' % a); return
        v &= (1 << 8 * n) - 1
        if a == 0xdff264: s.bad = 0; return
        if a == 0xdff250: s.tex = v
        s.so.hw_write(a, v, n)
        if a == 0xdff25e: s.busy = 3; s.bad |= s.tex < 0x40000000
    def call(s, uc, pc, n, _):
        lib = min((x for x in LIB.items() if pc <= x[1]), key=lambda x: x[1] - pc); lvo = pc - lib[1]; f = (lib[0], lvo)
        d, a = [uc.reg_read(r) for r in D], [uc.reg_read(r) for r in A]; ret = 0; tag = {}
        if f in ((('intuition.library'), -612), ('intuition.library', -606), ('Picasso96API.library', -60)):
            t = a[0] if lib[0][0] == 'P' else a[1]
            while s.r32(t): tag[s.r32(t)] = s.r32(t + 4); t += 8
        match f:
            case ('exec', -552): ret = LIB.get(s.str(a[1]), 0)
            case ('exec', -198) | ('exec', -684): ret = s.alloc(d[0], bool(d[1] & 4))
            case ('exec', -210) | ('exec', -690):
                if a[1] not in s.live: s.err.append('free of %x' % a[1])
                else: del s.live[a[1]]
            case ('exec', -294): ret = 0x32000; s.w32(0x32000 + 172, 1)          # pr_CLI: from a Shell
            case ('exec', -444): s.w32(a[1] + 20, LIB['timer'])
            case ('exec', -522):
                i, out, fmt, args = 0, '', s.str(a[0]), a[1]
                while i < len(fmt):
                    if fmt[i] != '%': out += fmt[i]; i += 1; continue
                    j = i + 1
                    while fmt[j] in '-0123456789l': j += 1
                    spec, v = fmt[i:j].replace('l', '') + fmt[j], s.r32(args)
                    if fmt[j] != 's' and 'l' not in fmt[i:j]: s.err.append('16 bit argument in ' + fmt)
                    out += spec % (s.str(v) if fmt[j] == 's' else v - (v >> 31 << 32) if fmt[j] == 'd' else v); args += 4; i = j + 1
                uc.mem_write(0x30000, out.encode('latin1') + b'\0'); return
            case ('exec', -732):
                back, new = s.r32(a[7]), s.r32(a[0] + 8); s.w32(a[0] + 8, a[7] + 4); s.w32(new - 4, back); uc.reg_write(UC_M68K_REG_A7, new - 4)
            case ('exec', -372):
                ret = 0
                if s.frames >= s.key_after and s.keys:
                    ret = 0x33000; s.w32(ret + 20, 0x400); uc.mem_write(ret + 24, struct.pack('>HH', s.keys.pop(0), 0)); s.key_after += 3
            case ('exec', -306) | ('exec', -378) | ('exec', -414) | ('exec', -450) | ('exec', -636): pass
            case ('dos.library', -798):
                assert s.str(d[1]) == 'HIRES/S,STATS/S,NOSHOW/S,BITS/K/N'; ret = 1
                for i, v in enumerate(s.args):
                    if i == 3 and v: s.w32(0x34000, v); v = 0x34000
                    s.w32(d[2] + 4 * i, v)
            case ('dos.library', -858): pass
            case ('dos.library', -948): s.text += s.str2(d[1])
            case ('intuition.library', -612): ret = 0x35000; s.scr = tag
            case ('intuition.library', -606): ret = 0x36000
            case ('intuition.library', -768):
                ret = s.alloc(32, False); hi, bits = s.scr[0x80000024], s.scr[0x80000025]; w = s.scr[0x80000023] * bits // 8
                bm = s.alloc(40, False); s.w32(ret, bm); s.w32(bm, s.alloc(w * hi + 16, True)); s.w32(bm + 4, w); s.w32(bm + 8, 6 if bits == 32 else 10); s.live[ret] = bm
            case ('intuition.library', -774):
                bm = s.live.pop(a[1]); del s.live[s.r32(bm)]; del s.live[bm]
            case ('intuition.library', -780): s.shown.append(s.r32(s.r32(a[1]))); s.frames += 1; ret = 1; s.now += (s.frames == s.long_at) << 31      # 50 minutes go by
            case ('intuition.library', -270) | ('intuition.library', -66) | ('intuition.library', -72): pass
            case ('graphics.library', -270): pass
            case ('graphics.library', -756): uc.mem_write(a[1], b'\0' * 88); uc.mem_write(a[1] + 16, s.dims()); ret = 88
            case ('Picasso96API.library', -60): s.mode = (tag[0x80000063], tag[0x80000064], tag[0x80000065]); ret = 0x50111000
            case ('Picasso96API.library', -48): s.locks += 1; s.w32(a[1], s.r32(a[0])); uc.mem_write(a[1] + 4, struct.pack('>HHI', s.r32(a[0] + 4), 0, s.r32(a[0] + 8))); ret = 1
            case ('Picasso96API.library', -54): s.locks -= 1
            case ('timer', -60): s.now += 20000; s.w32(a[0], 0); s.w32(a[0] + 4, s.now); ret = 709379
            case _: s.err.append('call %s %d' % f)
        uc.reg_write(UC_M68K_REG_D0, ret & 0xffffffff)
        for r in (UC_M68K_REG_D1, UC_M68K_REG_A1): uc.reg_write(r, 0xdeadbeef)        # an OS call may destroy these
        uc.reg_write(UC_M68K_REG_A0, 0xdeadbeef)
    def str2(s, a): return bytes(s.uc.mem_read(a, 4096)).split(b'\0')[0].decode('latin1')
    def dims(s): return b'\0' * 10 + struct.pack('>4H', 0, 0, s.mode[0] - 1, s.mode[1] - 1)
    def load(s):                                        # a hunk file
        h = open('HonigFlag', 'rb').read(); p = 0
        def g():
            nonlocal p; p += 4; return int.from_bytes(h[p - 4:p], 'big')
        assert g() == 0x3f3 and g() == 0; n = g(); g(); g(); at = [s.alloc((g() & 0x3fffffff) * 4 + 8, False) + 4 for _ in range(n)]; k = 0
        while p < len(h):
            t = g() & 0x3fffffff
            if t in (0x3e9, 0x3ea): m = g() * 4; s.uc.mem_write(at[k], h[p:p + m]); p += m
            elif t == 0x3eb: g()
            elif t == 0x3ec:
                while (m := g()):
                    b = at[g()]
                    for _ in range(m): o = at[k] + g(); s.w32(o, s.r32(o) + b)
            elif t == 0x3f2: k += 1
            elif t == 0x3f0:
                while (m := g()): p += 4 * m + 4
            else: raise SystemExit('hunk %x' % t)
        s.seg = set(at[i] - 4 for i in range(n)); return at[0]
    def run(s):
        go = s.load(); s.w32(0xf0000 - 4, 0xe0000); s.uc.reg_write(UC_M68K_REG_A7, 0xf0000 - 4)
        try: s.uc.emu_start(go, 0xe0000)
        except UcError as e: s.err.append('%s at %x' % (e, s.uc.reg_read(UC_M68K_REG_PC)))
        left = set(s.live) - s.seg
        if left: s.err.append('not freed: ' + ' '.join('%x' % x for x in left))
        if s.locks: s.err.append('locks left: %d' % s.locks)
        rc = s.uc.reg_read(UC_M68K_REG_D0); return rc

def case(name, want, rc, lacks=(), **kw):
    m = Machine(**kw); got = m.run()
    bad = m.err + ['no "%s"' % w for w in want if w not in m.text] + ['"%s"' % w for w in lacks if w in m.text] + (['return code %d' % got] if got != rc else [])
    print('==== %s: %s, %d pictures shown' % (name, 'ok' if not bad else 'WRONG ' + '; '.join(bad[:6]), m.frames)); return m, bool(bad)

which = sys.argv[1:] or ['show', 'hires', 'long', 'none', 'stuck']; fail = 0
rate = lambda m: [l for l in m.text.split('\n') if 'pictures a second' in l]
if 'show' in which:
    m, b = case('HonigFlag STATS', ['Honig 3D engine found: board 5, core 12847\n', 'All tests passed', 'pictures a second', '640x360, 32 bit'], 0, ['WRONG'], args=[0, 1, 0, 0]); fail += b; print(m.text)
if 'hires' in which:
    m, b = case('HonigFlag HIRES STATS', ['All tests passed', '1280x720, 16 bit'], 0, ['WRONG'], args=[1, 1, 0, 0], key_after=2); fail += b; print(m.text)
if 'long' in which:
    m0, b = case('six pictures', ['pictures a second'], 0, args=[0, 1, 0, 0], key_after=6); fail += b
    m, b = case('six pictures, 50 minutes in between', ['pictures a second'], 0, args=[0, 1, 0, 0], key_after=6, long_at=3); fail += b; print(rate(m0), rate(m))
    if ': 0.' in rate(m)[0]: print('WRONG: the sums run over'); fail += 1
if 'none' in which:
    m, b = case('on a core without Honig', ['This core has no Honig 3D engine'], 10, args=[0, 1, 0, 0], honig=False); fail += b; print(m.text)
    if 0x3fc in m.reads: print('WRONG: reads the mirror of FMODE'); fail += 1
if 'stuck' in which:
    m, b = case('a unit that stays busy', ['The 3D engine stays busy.'], 10, args=[0, 1, 0, 0], stuck=True); fail += b; print(m.text)
print('PASS' if not fail else 'FAIL'); sys.exit(fail != 0)
