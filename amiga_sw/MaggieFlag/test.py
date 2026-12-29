#!/usr/bin/env python3
"""test.py <objdump>: the 68k code of flag.c in the Unicorn emulator (a 68040), its register writes into the model of the unit.
Same sums as expect.h, and the same pictures as the PC's own run of flag.c."""
import ctypes, re, subprocess, sys
from unicorn import Uc, UC_ARCH_M68K, UC_MODE_BIG_ENDIAN, UC_PROT_ALL, UC_HOOK_MEM_WRITE, UC_HOOK_MEM_INVALID
from unicorn.m68k_const import *
RAM, SIZE, TEX, AREA, DST, STACK, END = 0x40400000, 0x400000, 0x80000, 0x100000, 0x200000, 0x60000, 0xf000
elf = open('build/flag68k.elf', 'rb').read()
sym = {l.split()[-1]: int(l[:8], 16) for l in subprocess.check_output([sys.argv[1], '-t', 'build/flag68k.elf'], text=True).splitlines() if re.match('[0-9a-f]{8} ', l)}
so = ctypes.CDLL('./build/host.so')
mem = ctypes.create_string_buffer(SIZE + 4096); at = (ctypes.addressof(mem) + 4095) & ~4095
so.hw_init(ctypes.c_void_p(at), RAM, SIZE); so.hw_write.argtypes = [ctypes.c_uint] * 3
uc = Uc(UC_ARCH_M68K, UC_MODE_BIG_ENDIAN); uc.ctl_set_cpu_model(UC_CPU_M68K_M68040)
uc.mem_map(0, 0x80000); uc.mem_map(0xdff000, 0x1000); uc.mem_map_ptr(RAM, SIZE, UC_PROT_ALL, at)
ph, n = int.from_bytes(elf[28:32], 'big'), int.from_bytes(elf[44:46], 'big')
for i in range(n):                                              # the ELF's segments
    t, off, va, _, size = (int.from_bytes(elf[ph + 32 * i + 4 * k:][:4], 'big') for k in range(5))
    if t == 1: uc.mem_write(va, elf[off:off + size])
writes, bad = [0], []
def hook(uc, access, a, size, v, _):
    if not 0xdff250 <= a < 0xdff290 or size not in (2, 4) or a % size and a % 4 != 2 or (size == 4 and a % 4): bad.append((hex(a), size))
    writes[0] += 1; so.hw_write(a, v & (1 << 8 * size) - 1, size)
uc.hook_add(UC_HOOK_MEM_WRITE, hook, begin=0xdff000, end=0xdfffff)
def call(f, *args):
    sp = STACK - 4 * len(args) - 4
    uc.mem_write(sp, b''.join((a & 0xffffffff).to_bytes(4, 'big') for a in (END, *args)))
    uc.reg_write(UC_M68K_REG_A7, sp); uc.emu_start(sym[f], END); return uc.reg_read(UC_M68K_REG_D0)
dds = open('build/flag.dds', 'rb').read()[128:]; ctypes.memmove(at + TEX, dds, len(dds))
want = [int(x, 16) for x in re.findall(r'0x[0-9a-f]{8}', open('expect.h').read())]
def leftovers():                                                # another program's values in every register but the length, which starts, and our status
    for a in range(0xdff250, 0xdff290, 2):
        if a not in (0xdff25e, 0xdff264): so.hw_write(a, 0x5a5a, 2)
call('tex2_make', RAM + TEX); fail = 0
for i, w in enumerate(want):
    leftovers()
    call('test_fill', i, RAM + AREA); call('test_draw', i, RAM + AREA, RAM + TEX); s = call('test_sum', RAM + AREA)
    print('test %d: %08x %s' % (i, s, 'ok' if s == w else 'WRONG, not %08x' % w)); fail += s != w
for bits, sc, phase in ((32, 1, 0), (16, 2, 460), (16, 1, 777)):
    uc.mem_write(0x70000, b''.join(x.to_bytes(4, 'big') for x in (RAM + DST, 640 * sc * bits // 8, bits, sc)))
    leftovers()
    writes[0] = 0; call('flag_picture', 0x70000, RAM + TEX, phase)
    px = subprocess.run(['build/host', 'picture', 'build/flag.dds', str(phase), str(bits), str(sc)], capture_output=True, check=True).stdout.split(b'255\n', 1)[1]
    raw = ctypes.string_at(at + DST, 640 * 360 * sc * sc * bits // 8)
    if bits == 32: got = bytes(b for i in range(0, len(raw), 4) for b in raw[i + 1:i + 4])
    else: got = bytes(b for i in range(0, len(raw), 2) for b in (raw[i] & 0xf8, (raw[i] << 8 | raw[i + 1]) >> 3 & 0xfc, raw[i + 1] << 3 & 0xf8))
    print('picture %dx%d, %d bit: %d register writes, %s' % (640 * sc, 360 * sc, bits, writes[0], 'ok' if got == px else 'WRONG')); fail += got != px
if bad: print('writes outside the registers or crooked:', bad[:5]); fail += 1
print('PASS' if not fail else 'FAIL'); sys.exit(fail != 0)
