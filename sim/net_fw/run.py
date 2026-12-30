#!/usr/bin/env python3
"""Firmware of the network card on the simulated host CPU: cost, waits, and the frames compared on both sides.
   ~/.cache/simslot.sh python3 sim/net_fw/run.py [rx=frames] [tx=frames] [len=1514] [ms=60] [slat=8] [sjit=8] [hw=0]
   [fill=126: every data byte 7E, which costs two on the line]
   [poll=0: the main loop never calls net_poll()]
   [flood=1: the Amiga writes TDMD every microsecond, 2: STOP, 3: STOP, INIT and STRT in turn, 4: it sets OWN again, without
   STP, in each transmit descriptor that comes back, 5: the same with STP in the first]"""
import os, random, struct, subprocess, sys, zlib
here = os.path.dirname(os.path.abspath(__file__)); top = here + '/../..'; b = here + '/build'
o = dict(rx=8, tx=8, len=1514, ms=60, slat=8, sjit=8, hw=0, fill=0, poll=1, flood=0)
for a in sys.argv[1:]:
    k, v = a.split('='); o[k] = int(v)
gcc = os.environ.get('RV_GCC_DIR', os.path.expanduser('~/opt/xpack-riscv-none-elf-gcc-15.2.0-1')) + '/bin/riscv-none-elf-'
os.makedirs(b, exist_ok=True)
def sh(*c, **k): return subprocess.run(c, check=True, **k)

fw = top + '/fw/ctrl'
F = '-march=rv32imc_zicsr_zifencei -mabi=ilp32 -ffunction-sections -fdata-sections -fno-builtin -funsigned-char -ffreestanding -std=gnu23'.split()
objs = []
for src, opt in ((fw+'/arch/crt0.S', '-Os'), (fw+'/arch/trap.S', '-Os'), (fw+'/arch/trap.c', '-Os'), (fw+'/arch/irq.c', '-Os'),
                 (fw+'/uart.c', '-Os'), (fw+'/net/net.c', '-Os'), (fw+'/net/lance.c', '-O2'), (fw+'/net/link.c', '-O2'), (here+'/main.c', '-Os')):
    ob = f'{b}/{os.path.basename(src)}.o'; objs.append(ob)
    sh(gcc+'gcc', *F, opt, f'-DPOLL={o["poll"]}', '-I'+fw, '-I'+fw+'/arch', '-c', '-o', ob, src)
sh(gcc+'gcc', *F, '-nostdlib', '-nostartfiles', '-Wl,--gc-sections', '-T', fw+'/arch/firmware.ld', '-Wl,--no-warn-rwx-segments', '-o', b+'/fw.elf', *objs, '-lgcc')
sh(gcc+'objcopy', '-O', 'binary', b+'/fw.elf', b+'/fw.bin')
sh(gcc+'gcc', '-march=rv32imc_zicsr', '-mabi=ilp32', '-nostdlib', '-nostartfiles', '-I'+top+'/sim/rv_l1/sw', '-Wl,-Ttext=0,-e,_reset', '-o', b+'/boot.elf', top+'/sim/rv_l1/sw/boot_fw.S')
sh(gcc+'objcopy', '-O', 'binary', b+'/boot.elf', b+'/boot.bin')
def words(d): d += bytes(-len(d) % 4); return [d[i:i+4].hex() for i in range(0, len(d), 4)]
open(b+'/sdram.hex', 'w').write('@800\n' + '\n'.join(words(open(b+'/fw.bin', 'rb').read())))
r = words(open(b+'/boot.bin', 'rb').read()); open(b+'/rom.hex', 'w').write('\n'.join(r + ['5a5a5a5a'] * (2048 - len(r))))

ESC = {0x7E: b'\x7d\x5e', 0x7D: b'\x7d\x5d'}
def frame(c): return b'\x7e' + b''.join(ESC.get(x, bytes([x])) for x in c + struct.pack('<I', zlib.crc32(c))) + b'\x7e'
random.seed(1)
mac = bytes.fromhex('0080104f4101')
hello = frame(b'\0\1' + struct.pack('>I', 2000000))
sent = [mac + bytes.fromhex('020102030405') + b'\x08\x00' + (bytes([o['fill']]) * (o['len'] - 14) if o['fill'] else random.randbytes(o['len'] - 14)) for _ in range(o['rx'])]
line = hello + frame(b'\2') + b''.join(frame(b'\x10' + s) for s in sent) + b'~'
open(b+'/line.hex', 'w').write('\n'.join('%02x' % x for x in line))

# as sim/host_bridge/run.sh: the delayed default would undo the ack of the same clock edge
c = open(top+'/rtl/host/hostcache.v').read(); assert "ack <= #1 1'b0" in c
open(b+'/hostcache.v', 'w').write(c.replace("ack <= #1 1'b0", "ack <= 1'b0"))
rtl = [top+'/rtl/host/rv_hostcpu.v', top+'/rtl/host/vexriscv/VexOsd.v', b+'/hostcache.v', top+'/rtl/sdram/dpram_inf_generic.v',
       top+'/sim/host_bridge/sdram_host_model.v', here+'/tb_net_fw.v']
sh('verilator', '--binary', '--timing', '-j', '2', '-Wno-fatal', '-Wno-lint', '-Wno-MULTIDRIVEN', '-Wno-INITIALDLY', '--public-flat-rw', '--top-module', 'tb_net_fw',
   '-MAKEFLAGS', 'OPT_FAST=-O2 OPT_GLOBAL=-O2', '--Mdir', b+'/vl', '-o', 'sim', *rtl, stdout=open(b+'/compile.log', 'w'), stderr=subprocess.STDOUT)
sh(b+'/vl/sim', f'+ROM={b}/rom.hex', f'+SDRAM_HEX={b}/sdram.hex', f'+LINE={b}/line.hex', f'+NLINE={len(line)}', f'+NBOOT={len(hello)}',
   f'+OUT={b}/tx.txt', f'+RXOUT={b}/rx.txt', f'+TXN={o["tx"]}', f'+TXLEN={o["len"]}', f'+MS={o["ms"]}', f'+SLAT={o["slat"]}', f'+SJIT={o["sjit"]}', f'+HW={o["hw"]}', f'+FILL={o["fill"]}', f'+FLOOD={o["flood"]}', cwd=b)

out = bytes(int(l.split()[0], 16) for l in open(b+'/tx.txt'))
text, _, rest = out.partition(b'~')
assert text == b'\n' * 40 + b'boot log\n', text
got, bad, last = [], 0, '-'
for p in (b'~' + rest).split(b'~'):
    if not p: continue
    c = p.replace(b'}^', b'~').replace(b'}]', b'}')
    if zlib.crc32(c[:-4]) == struct.unpack('<I', c[-4:])[0]: got.append(c[:-4])
    else: bad += 1
eth = [c[1:] for c in got if c[0] == 0x10]
for c in got:
    if c[0] == 2: last = c[1:].decode()
print('last ALIVE:', last)
rx = [bytes.fromhex(l.split()[0])[:int(l.split()[1])] for l in open(b+'/rx.txt')]
want = [s + struct.pack('<I', zlib.crc32(s)) for s in (x.ljust(60, b'\0') for x in sent)]
assert rx == want[:len(rx)], 'received frames differ'
ram = bytes([o['fill']]) * 32768 if o['fill'] else b''.join(struct.pack('>H', i * 40503 & 0xFFFF) for i in range(16384))
assert o['tx'] == 0 or o['flood'] or all(len(e) == o['len'] for e in eth), 'length'
if o['len'] <= 1280 and not o['flood']:
    tx = [ram[0x5000 + 1280 * i:][:o['len']] for i in range(8)]
    first = tx.index(eth[0]) if eth else 0      # those before the PC is heard go nowhere
    for i, e in enumerate(eth): assert e == tx[(first + i) % 8], f'transmitted frame {i} differs'
print(f'PASS: {len(rx)} of {len(sent)} frames to the Amiga and {len(eth)} of {o["tx"]} from it are right; {bad} cut off at the end')

# where the handler's clocks went, per function
syms = sorted((int(l.split()[0], 16), l.split()[2]) for l in subprocess.run([gcc+'nm', b+'/fw.elf'], capture_output=True, text=True).stdout.splitlines() if l.split()[1] in 'tT')
prof = {}
for l in open(b+'/prof.txt'):
    pc, n, t = l.split(); f = [s for a, s in syms if a <= int(pc, 16)][-1]
    x = prof.setdefault(f, [0, 0]); x[0] += int(n); x[1] += int(t)
print('  '.join(f'{f} {n}/{t}' for f, (n, t) in sorted(prof.items(), key=lambda x: -x[1][1])[:10]) + '  (instructions/clocks)')
