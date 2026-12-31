#!/usr/bin/env python3
"""proof.sh: plant a fault at one input of every black box and memory, which `expose -evert` has made output ports.
boxfault.py <dir> <new>: for each box <dir>/f_<n>.il, the design <new> in which the box's first input that is no
clock, no constant and not chip8m (0 in the proof) reads 0 instead; prints "<n> <input>" for each."""
import re, sys
d, new = sys.argv[1:]
lines = open(f'{d}/{new}.il').read().split('\n')
width, done = {}, set()
for l in lines:
    m = re.match(r'  wire (?:width (\d+) )?output \d+ (\\\S+)\.(\w+)$', l)
    if m: width[m[2] + '.' + m[3]] = int(m[1] or 1)
for i, l in enumerate(lines):
    m = re.match(r'  connect ((\\\S+)\.(\w+)) (.*)$', l)
    if not m or m[1] not in width or m[2] in done or re.search('clk|clock|^chip8m$', m[3], re.I) or re.fullmatch(r"\d+'[01x]+", m[4]): continue
    out = lines[:]
    out[i] = "  connect %s %d'%s" % (m[1], width[m[1]], '0' * width[m[1]])
    done.add(m[2])
    open(f'{d}/f_{len(done)}.il', 'w').write('\n'.join(out))
    print(len(done), m[1])
for b in {n.rsplit('.', 1)[0] for n in width} - done: print('-', b)
