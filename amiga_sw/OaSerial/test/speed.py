#!/usr/bin/env python3
"""How fast the serial port is by the protocol alone, in simulated time: bytes a second for several numbers of data
frames that one acknowledgement answers (OA_ACK_EVERY, Serial.ACK_EVERY).  The rate of the line is that of 8N1."""
from ends import C, Py, Line, build


def run(every, rate, way, delay=0.0015, lose=0, both=False):
    C.lib, Py.ACK_EVERY = build(f'-DOA_ACK_EVERY={every}'), every
    a, b = C(1), Py(2)
    line = Line(a, b, rate=rate, delay=delay, lose=lose)
    for _ in range(2000):
        line.step()
    ends = (a, b) if way == 'from' else (b, a)
    seconds, start, got = 20, line.now, 0
    line.sent = [0, 0]
    while line.now < start + seconds:
        for w, r in (ends, ends[::-1]) if both else (ends,):
            w.write(bytes(8192))
        line.step()
        got += len(ends[1].read(65536))
        ends[0].read(65536)
    acks = line.sent[0 if ends[1] is a else 1]
    return got / seconds / 1000, acks / seconds


print('KB/s from the Amiga / to the Amiga, and (acknowledgements a second)')
for name, *how in ('2,000,000 baud', 200000), ('both ways', 200000, dict(both=True)), ('20 ms more on the way', 200000, dict(delay=0.02)), \
        ('1 frame of 100 lost', 200000, dict(lose=0.01)), ('1 of 1,000 lost', 200000, dict(lose=0.001)), ('460,800 baud', 46080), ('115,200 baud', 11520):
    row = []
    for every in 1, 2, 4, 8:
        x, y = (run(every, how[0], w, **(how[1] if len(how) > 1 else {})) for w in ('from', 'to'))
        row.append(f'N={every}: {x[0]:5.1f} / {y[0]:5.1f} ({x[1]:3.0f})')
    print(f'{name:22}', '  '.join(row), flush=True)
