#!/usr/bin/env python3
"""trace on stdin -> script on stdout: two byte writes that make a word become one, and what was read is left out.
Before the driver reads CSR0 the card has caught up (sync): it answers what it sees there."""
import sys
held = None
def out(l): print(l)
for l in sys.stdin:
    p = l.split('#')[0].split()
    if not p: continue
    a = int(p[1], 16) if p[0] != 'raw' else 0
    if held and p[0] == 'b' and a == held[0] + 1:
        out(f'w {held[0]:04X} {held[1]}{p[2]}'); held = None; continue
    if held: out(f'b {held[0]:04X} {held[1]}'); held = None
    if p[0] == 'b' and a % 2 == 0: held = (a, p[2])
    else:
        if p[:2] == ['r', '4000']: out('sync')
        out(' '.join(p))
