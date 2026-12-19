#!/usr/bin/env python3
"""Picasso96Settings (DEVS:Picasso96Settings) to text and back.

  python3 p96settings.py dump  Picasso96Settings      > Picasso96Settings.txt
  python3 p96settings.py build Picasso96Settings.txt    Picasso96Settings

The file is IFF FORM P96S: ANNO, STHD (struct Settings), BDNM (board name),
then per resolution an RSHD (MoniTool struct Resolution) followed by its
MIHD chunks (struct ModeInfo without the Node). Layouts from P96's
settings.h. One text line per chunk, key=value; strings are Python literals
so padding bytes survive the round trip. Lines starting with '#' are
comments (dump writes each mode's line and frame rates as one).
"""
import ast
import re
import struct
import sys

STHD = ('>IHh30s', ['boardtype', 'ordering', 'lastselected', 'name'])
RSHD = ('>IHHhhH22s', ['id', 'width', 'height', 'active', 'lastselected', 'flags', 'name'])
MIHD = ('>hhHHBBHHhHBBHHHHBBI',
        ['opencount', 'active', 'width', 'height', 'depth', 'flags',
         'htotal', 'hblank', 'hsyncstart', 'hsyncsize', 'hskew', 'henskew',
         'vtotal', 'vblank', 'vsyncstart', 'vsyncsize', 'clock', 'divide', 'pixelclock'])
KIND = {b'STHD': ('settings', STHD), b'RSHD': ('resolution', RSHD), b'MIHD': ('mode', MIHD)}
HEX = {'id', 'flags', 'clock', 'divide'}


def fmt(key, v):
    if isinstance(v, bytes):
        return '%s=%s' % (key, ascii(v.rstrip(b'\0').decode('latin-1')))
    return '%s=%s' % (key, hex(v) if key in HEX else v)


def rates(m):
    """Frame rate as Picasso96Mode shows it, and as the chipset beam counter
    runs it: minimig.card programs HTOTAL = HorTotal/(pixels per colour
    clock) - 1 and VTOTAL = VerTotal - 2, so a frame is VerTotal - 1 lines."""
    p96 = m['pixelclock'] / m['htotal'] / m['vtotal']
    cc = m['htotal'] * 100 // (m['pixelclock'] // 35450)
    hw = 113440000 / 32 / cc / (m['vtotal'] - 1)
    return '# %.2f kHz %.2f Hz in P96; %d colour clocks x %d lines = %.2f Hz on the chipset' % (
        m['pixelclock'] / m['htotal'] / 1000, p96, cc, m['vtotal'] - 1, hw)


def dump(data):
    assert data[:4] == b'FORM' and data[8:12] == b'P96S'
    out, p = [], 12
    while p < len(data):
        cid, n = data[p:p + 4], struct.unpack('>I', data[p + 4:p + 8])[0]
        body = data[p + 8:p + 8 + n]
        if cid in KIND:
            word, (f, keys) = KIND[cid]
            vals = dict(zip(keys, struct.unpack(f, body)))
            out.append(('  ' if word == 'mode' else '') + word + ' ' +
                        ' '.join(fmt(k, vals[k]) for k in keys))
            if word == 'mode':
                out.append('  ' + rates(vals))
        elif cid == b'ANNO':
            out.append('anno text=%s' % ascii(body.decode('latin-1')))
        elif cid == b'BDNM':
            out.append('board ' + fmt('name', body))
        else:
            raise SystemExit('unknown chunk %r' % cid)
        p += 8 + n + (n & 1)
    return '\n'.join(out) + '\n'


def build(text):
    chunks = b''
    for line in text.splitlines():
        line = line.strip()
        if not line or line.startswith('#'):
            continue
        word, rest = line.split(None, 1)
        kv = {k: (ast.literal_eval(v).encode('latin-1') if v[0] in '\'"' else int(v, 0))
              for k, v in re.findall(r'(\w+)=("(?:[^"\\]|\\.)*"|\'(?:[^\'\\]|\\.)*\'|\S+)', rest)}
        if word == 'anno':
            cid, body = b'ANNO', kv['text']
        elif word == 'board':
            cid, body = b'BDNM', kv['name'].ljust(32, b'\0')
        else:
            cid = {'settings': b'STHD', 'resolution': b'RSHD', 'mode': b'MIHD'}[word]
            f, keys = KIND[cid][1]
            missing = set(keys) - set(kv)
            if missing:
                raise SystemExit('%s: missing %s' % (word, sorted(missing)))
            body = struct.pack(f, *(kv[k] for k in keys))
        chunks += cid + struct.pack('>I', len(body)) + body + b'\0' * (len(body) & 1)
    return b'FORM' + struct.pack('>I', len(chunks) + 4) + b'P96S' + chunks


if __name__ == '__main__':
    if len(sys.argv) == 3 and sys.argv[1] == 'dump':
        sys.stdout.write(dump(open(sys.argv[2], 'rb').read()))
    elif len(sys.argv) == 4 and sys.argv[1] == 'build':
        data = build(open(sys.argv[2]).read())
        assert build(dump(data)) == data, 'round trip failed'
        open(sys.argv[3], 'wb').write(data)
    else:
        raise SystemExit(__doc__)
