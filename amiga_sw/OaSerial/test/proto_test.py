#!/usr/bin/env python3
"""The serial port's protocol, C against Python (and each against itself), over a line that loses, doubles and
reorders frames, in simulated time.   proto_test.py [number of random runs]"""
import random
import struct
import sys

from ends import C, Py, Line

bad = 0


def check(what, ok, more=''):
    global bad
    bad += not ok
    print('ok    ' if ok else 'FAILED', what, more, flush=True)


def meet(line):
    for _ in range(60000):
        line.step()
        if all(e.o.peer if isinstance(e, C) else e.peer for e in line.ends) and not line.way:
            return
    raise SystemExit('FAILED the two ends do not find each other')


def talk(line, data, seconds, most=(4000, 4000), stop=None):
    """Both programs write and read in pieces of random size.  Returns what each has read."""
    rnd, at, got, end = line.rnd, [0, 0], [bytearray(), bytearray()], line.now + seconds
    over = 0
    while line.now < end and not all(len(got[i]) >= len(data[1 - i]) for i in (0, 1)):
        line.step()
        for i, e in enumerate(line.ends):
            if at[i] < len(data[i]) and rnd.random() < 0.7:
                at[i] += e.write(data[i][at[i]:at[i] + rnd.choice((1, 1, 30, 1408, rnd.randint(1, 5000)))])
            over |= e.waiting() > e.size
            if rnd.random() < 0.5:
                got[i] += e.read(rnd.randint(1, most[i]))
        if stop and stop(got):
            break
    return got if not over else [b'more than its room', b'']


def main(runs):
    session = iter(range(1000, 10 ** 9))
    kinds = (C, Py), (C, C), (Py, Py), (Py, C)
    fail = again = 0
    for seed in range(runs):
        rnd = random.Random(seed)
        a, b = kinds[seed % 2 if seed % 8 else seed // 8 % 4]
        # Two ends that both wait to be spoken to: a driver speaks first, so one of them is told
        ends = [a(next(session)), b(next(session))]
        if a is b is Py:
            ends[0].peer = ends[1].me
        line = Line(*ends, rate=rnd.choice((11520, 200000, 1000000)), jitter=rnd.choice((0, 0.02)),
                    lose=rnd.choice((0, 0.01, 0.1, 0.3)), twice=rnd.choice((0, 0.1)), seed=seed)
        meet(line)
        if rnd.random() < 0.5:                 # the offsets pass 32 bits
            x, y = 2 ** 32 - rnd.randint(1, 20000), 2 ** 32 - rnd.randint(1, 20000)
            line.way.clear()
            ends[0].shift(x, y)
            ends[1].shift(y, x)
        data = [rnd.randbytes(rnd.randint(1, 40000)) for _ in range(2)]
        got = talk(line, data, 400, (rnd.choice((20, 4000)), rnd.choice((20, 4000))))
        if [bytes(g) for g in got] != data[::-1]:
            fail += 1
            if fail < 5:
                print(f'       run {seed}: {a.__name__}-{b.__name__}, lose {line.lose}, {len(got[0])} of {len(data[1])} and {len(got[1])} of {len(data[0])} bytes')
        again += sum(line.sent)
    check(f'{runs} random runs, every byte in order at both ends', not fail, f'{again} frames')

    # Restart of either side in the middle: what is written afterwards arrives whole, nothing of it is mixed with the old.
    fail = 0
    for seed in range(runs // 4):
        rnd = random.Random(seed)
        ends = [C(next(session)), Py(next(session))]
        line = Line(*ends, lose=rnd.choice((0, 0.1)), jitter=rnd.choice((0, 0.02)), twice=0.1, seed=seed)
        meet(line)
        old = [b'a' * 60000, b'b' * 60000]
        n = rnd.randint(0, 40000)
        talk(line, old, 60, stop=lambda got: len(got[0]) >= n and line.ends[0].o.una)     # before an answer the driver keeps what it has
        who = seed % 2
        line.ends[who] = (C, Py)[who](next(session))        # frames of the old one are still on their way
        new = [rnd.randbytes(20000), rnd.randbytes(20000)]
        # the side that lives on learns of it with the first new frame
        if who == 1:                                         # the program waits to be spoken to
            for _ in range(8000):
                line.step()
                if line.ends[1].peer:
                    break
        met = [e.o if isinstance(e, C) else e for e in line.ends]
        for _ in range(8000):
            if met[1 - who].peer == met[who].me and met[who].peer:
                break
            line.step()
        for e in line.ends:
            e.read(10 ** 6)                                  # nothing new has been written yet
        got = talk(line, new, 100)
        fail += [bytes(g) for g in got] != new[::-1]
    check(f'{runs // 4} restarts in the middle of traffic', not fail, f'{fail} wrong' if fail else '')

    # openaars-net starts again in the middle of a transfer: nothing that the old one had comes a second time.
    fail = early = 0
    for seed in range(runs):
        rnd = random.Random(seed)
        a, b = C(next(session)), Py(next(session))
        line = Line(a, b, lose=rnd.choice((0, 0.1)), twice=rnd.choice((0, 0.1)), seed=seed)
        meet(line)
        if seed % 2:                                         # another program has written before
            a.write(bytes(5000))
            for _ in range(4000):
                line.step()
            b.read(9999)
        a.open()
        base, stream, at, end = b.got, rnd.randbytes(200000), 0, line.now + rnd.choice((0.005, 0.02, 0.2, 0.4))
        while line.now < end:
            at += a.write(stream[at:at + 5000])
            line.step()
            b.read(9999)
        answered = 0 < (a.o.una - a.o.opened & 0xFFFFFFFF) < 1 << 31
        early += not answered
        line.ends[1] = c = Py(next(session))
        got = bytearray()
        while len(got) < 20000 and line.now < end + 60:
            at += a.write(stream[at:at + 5000])
            line.step()
            got += c.read(9999)
        first = stream.find(got[:8])
        # Without an answer since the opening everything is sent; the old one may have had the first frames of it.
        fail += len(got) < 20000 or bytes(got) != stream[first:first + len(got)] or (first < b.got - base if answered else first != 0)
    check(f'{runs} restarts of openaars-net in a transfer, {early} before its first answer: nothing twice, or all from the start', not fail and 0 < early < runs, f'{fail} wrong' if fail else '')

    # The device is closed (and silent) while openaars-net starts again: the first line of the next program arrives.
    a, b = C(1), Py(2)
    line = Line(a, b)
    meet(line)
    a.write(b'old')
    for _ in range(3000):
        line.step()
    line.pause[0] = 1e9
    line.ends[1] = b = Py(3)
    a.write(b'never sent')
    a.open()
    a.write(b'ATZ')
    line.pause[0] = 0
    for _ in range(4000):
        line.step()
    check('written at once after opening, openaars-net started again meanwhile: arrives, and nothing older', b.read(99) == b'ATZ')

    # A late frame of the session just left is no new start.
    for kind, other in (C, Py), (Py, C):
        x, old, new = kind(7), other(8), other(9)
        x.receive(new_frame(old, 7), 1)
        late = new_frame(old, 7)
        x.receive(new_frame(new, 7), 1.1)
        state = x.o if kind is C else x
        ok = state.peer == 9 and not x.receive(late, 1.2) and state.peer == 9
        check(f'{kind.__name__}: a frame of the session just left is dropped', ok)

    # Data for a session that is over
    for kind in C, Py:
        x = kind(7)
        x.receive(data_frame(8, 6, 0, 100), 1)
        ok = not x.waiting()
        x.receive(data_frame(8, 7, 0, 100), 1)
        check(f'{kind.__name__}: takes only data for its own session', ok and x.waiting() == 100)

    # What a program writes before the other side is there is kept; without it no more than one frame a second.
    a, b = C(1), Py(2)
    line = Line(a, b)
    line.dead = True
    before = bytes(range(256)) * 200
    n = a.write(before)
    for _ in range(20000):
        line.step()
    quiet = line.sent[:]
    line.dead = False
    got = bytearray()
    for _ in range(4000):
        line.step()
        got += b.read(5000)
    check('written before the PC is there: kept, one try a second', n == a.size and got == before[:n] and 9 <= quiet[0] <= 11 and quiet[1] == 0, f'{quiet[0]} frames in 10 s')

    # The other side goes away for 20 s in the middle.  Tries once a second, and then it goes on.
    for x, y in (a, b), (b, a):
        line.sent = [0, 0]
        line.dead = True
        data = random.Random(5).randbytes(20000)
        x.write(data)
        for k in range(40000):
            line.step()
            if k == 8000:
                line.sent = [0, 0]
        quiet = max(line.sent)
        line.dead = False
        got = bytearray()
        for _ in range(6000):
            line.step()
            got += y.read(5000)
        check(f'{type(x).__name__} sends, silence for 20 s: nothing lost', got == data and quiet <= 17, f'{quiet} frames in the last 16 s')

    # Quiet: one frame a second each.  A reader that does not read: the sender stops, and goes on at once when there is room.
    line.sent = [0, 0]
    for _ in range(20000):
        line.step()
    check('nothing to say', max(line.sent) <= 12, f'{line.sent[0]} and {line.sent[1]} frames in 10 s')
    for x, y in (0, 1), (1, 0):
        w, r = line.ends[x], line.ends[y]
        n = 0
        for _ in range(6000):
            n += w.write(bytes(4000))
            line.step()
        full = r.waiting()
        line.sent = [0, 0]
        for _ in range(10000):
            line.step()
        stopped = line.sent[x] <= 6 and r.waiting() == full
        r.read(5000)
        t = line.now
        while r.waiting() <= full - 5000 and line.now < t + 5:
            line.step()
            w.write(bytes(4000))
        check(f'{type(r).__name__} is not read: {type(w).__name__} stops and goes on at once', stopped and full > r.size - 1408 and line.now - t < 0.02,
              f'{full} bytes held, goes on after {(line.now - t) * 1000:.0f} ms')
        while line.now < t + 20:
            line.step()
            r.read(5000)

    # Rubbish with the right type
    rnd, x, y = random.Random(3), C(1), Py(2)
    for k in range(20000):
        f = bytearray(rnd.randbytes(rnd.choice((0, 25, 26, 60, 1434, 1500))))
        f[:4] = b'\x4f\x41\1\0'[:len(f)]
        if len(f) > 26 and k % 2:
            f[24:26] = rnd.choice((0, 34, 1408, 1409, 65535)).to_bytes(2, 'big')
        x.receive(f, k)
        y.receive(f, k)
        x.frame(k)
        y.frame(k)
    check('rubbish does no harm', x.waiting() <= x.size and y.waiting() <= y.size)

    # A sender that does not keep to the limit
    for kind in C, Py:
        x = kind(1)
        for k in range(60):
            x.receive(data_frame(2, 1, k * 1408, 1408), 1)
        check(f'{kind.__name__}: no more is taken than there is room for', x.size - 1408 < x.waiting() <= x.size)
    print(f'{bad} failed' if bad else 'all passed')
    return bool(bad)


def data_frame(me, to, at, n):
    return struct.pack('>HBB5IH', 0x4F41, 1, 0, me, to, at, 0, 0, n) + bytes(n)


def new_frame(end, to):
    """What `end` says when it knows that the other one is `to`."""
    (end.o if isinstance(end, C) else end).peer = to
    if isinstance(end, C):
        end.o.ack_now = 1
    else:
        end.ack_now = True
    return end.frame(1)


sys.exit(main(int(sys.argv[1]) if len(sys.argv) > 1 else 400))
