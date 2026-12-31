#!/usr/bin/env bash
# own.sh <name> [vasm option]...   <name>.s to build/<name>.adf, a disk that loads the program to $70000 and starts it (as those of vAmigaTS); OUT=<other name>
set -euo pipefail
cd "$(dirname "$0")"; n=$1; shift; o=build/${OUT:-$n}; mkdir -p build
"${VASM:-/opt/vbcc/bin/vasmm68k_mot}" -quiet -Fbin -m68000 -no-opt "$@" -o "$o.bin" "$n.s"
python3 -I - "$o" <<'P'
import struct, sys
o = sys.argv[1]; p = open(o + '.bin', 'rb').read(); n = (len(p) + 1024 + 511) // 512 * 512
b = struct.pack('>4sII', b'DOS\0', 0, 880) + bytes.fromhex('4bf900070000' '237c') + struct.pack('>IH', n, 0x24) + bytes.fromhex('234d0028' '237c000004000' '02c' '337c0002001c' '2c780004' '4eaefe38' '4ed5')
b = b.ljust(1024, b'\0'); s = 0
for w in struct.unpack('>256I', b): s += w; s = (s & 0xffffffff) + (s >> 32)
b = b[:4] + struct.pack('>I', ~s & 0xffffffff) + b[8:]
open(o + '.adf', 'wb').write((b + p).ljust(901120, b'\0'))
P
echo "$o.adf"
