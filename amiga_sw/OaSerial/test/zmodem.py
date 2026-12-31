#!/usr/bin/env python3
"""A ZModem transfer each way: sz and rz on openaars-net's port, started as a user does, and sz and rz as the Amiga's
terminal program behind ../proto.c.  The line between them has the real one's speed.   zmodem.py [bytes]"""
import os
import random
import select
import subprocess
import sys
import tempfile
import time
import tty

from ends import C, here, oanet

sys.path.insert(0, here + '/../../../tools/net')
import selftest


class Card(selftest.Card):
    """With the driver as the Amiga has it, and its program on the pty `program`."""
    program, due = None, 0

    def drive(self):
        d = self.driver
        if not d or not self.up:
            return
        now = time.monotonic()
        while self.due < now + 0.01 and (f := d.frame(now)):        # two frames ahead of the line at most
            self.serial_frame(f)
            self.due = max(self.due, now) + (len(f) + 21) / selftest.LINE_RATE
        if select.select([], [self.program], [], 0)[1] and (x := d.read(1024)):
            os.write(self.program, x)
        while d.o.txsize - (d.o.end - d.o.una) >= 1024 and select.select([self.program], [], [], 0)[0]:
            d.write(os.read(self.program, 1024))


def main(size):
    with tempfile.TemporaryDirectory() as tmp:
        card = Card(oanet, tmp + '/board')
        card.network = card.paced = True
        card.program, slave = os.openpty()
        tty.setraw(slave)
        amiga, pc = tmp + '/amiga', tmp + '/pc'
        os.mkdir(amiga)
        os.mkdir(pc)
        program = subprocess.Popen([sys.executable, oanet.__file__, '--port', card.port, '--no-tap', '--serial-link', tmp + '/port', '--log', '/dev/null'],
                                   stderr=subprocess.DEVNULL)
        ok = selftest.wait(lambda: card.up)
        card.driver = C(random.getrandbits(32) | 1)
        data = random.Random(1).randbytes(size)
        for what, source, target in ('from the PC to the Amiga', pc, amiga), ('from the Amiga to the PC', amiga, pc):
            name = what[5:].split()[1] + '.bin'
            with open(f'{source}/{name}', 'wb') as f:
                f.write(data)
            port = os.open(tmp + '/port', os.O_RDWR | os.O_NOCTTY)
            ends = {pc: port, amiga: slave}
            t = time.monotonic()
            receiver = subprocess.Popen(['rz', '-b', '-q'], cwd=target, stdin=ends[target], stdout=ends[target])
            sender = subprocess.Popen(['sz', '-b', '-q', name], cwd=source, stdin=ends[source], stdout=ends[source])
            try:
                ok &= sender.wait(120) == 0 and receiver.wait(20) == 0
                t = time.monotonic() - t
                ok &= open(f'{target}/{name}', 'rb').read() == data
            except (subprocess.TimeoutExpired, FileNotFoundError):
                ok = False
            for p in sender, receiver:
                p.kill()
            os.close(port)
            print('ok    ' if ok else 'FAILED', f'{size} bytes {what}, {size / t / 1000:.0f} KB/s', flush=True)
        program.terminate()
        program.wait()
        card.unplug()
    return not ok


sys.exit(main(int(sys.argv[1]) if len(sys.argv) > 1 else 2000000))
