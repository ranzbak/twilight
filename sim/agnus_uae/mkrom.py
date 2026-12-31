#!/usr/bin/env python3
"""mkrom.py <loader.bin> <test.adf> <out.rom>: the program of a vAmigaTS boot disk behind loader.s.
The boot block of these disks reads a number of bytes from $400 on to $70000 and jumps there; any other kind is refused."""
import struct, sys
loader, disk, out = sys.argv[1:]
d = open(disk, 'rb').read()
rom = open(loader, 'rb').read()
if d[:4] != b'DOS\0' or d[12:18] != bytes.fromhex('4bf900070000') or d[18:20] != b'\x23\x7c' or d[24:26] != b'\0\x24':
    sys.exit(f'{disk}: another kind of boot block')
n = struct.unpack('>I', d[20:24])[0]
if len(rom) != 0x1000 or n > 0x7EFF0: sys.exit(f'{disk}: {n} bytes, loader {len(rom)}')
rom = rom[:-4] + struct.pack('>I', n) + d[0x400:0x400 + n]
# the 68000 reads its interrupt vectors' numbers from the end of the ROM
open(out, 'wb').write(rom.ljust(0x7FFF0, b'\0') + struct.pack('>8H', *range(24, 32)))
