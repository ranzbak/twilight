#!/usr/bin/env python3
"""Planted faults: each line changes one thing, and the test named with it has to fail.   mutants.py proto|pc|device [number ...]
proto and pc: this PC only, a few minutes; device: FS-UAE (fsuae/run.py), one run after the other."""
import os
import shutil
import subprocess
import sys
import tempfile

here = os.path.dirname(os.path.realpath(__file__))
top = here + '/..'
net = top + '/../../tools/net'
P, S = [sys.executable, here + '/proto_test.py', '80'], ['SELFTEST']
FAULTS = dict(
    proto=[
        ('a frame of the session just left counts as a new start', ' || from == o->left', '', P),
        ('taken without a look at the session it is for', 'if (get32(f + 8) != o->me)', 'if (0)', P),
        ('taken at any offset', 'at != o->got || ', '', P),
        ('taken without room', ' || n > o->rxsize - oa_waiting(o)', '', P),
        ('the end of the ring forgotten', 'copy(ring, p + k, n - k);', '', P),
        ('nothing is sent again', 'o->nxt = o->una;\n\t\to->probe = 1;', '', P),
        ('all is taken as arrived when one frame is acknowledged', 'AFTER(a, o->nxt) ? o->high : a', 'o->high', P),
        ('a doubled old acknowledgement counts', '!AFTER(a, o->una) || ', '', P),
        ('more than the limit allows', 'n = o->limit - o->nxt;', 'n = OA_DATA;', P),
        ('silent when there is room again', 'o->ack_now = 1;\n\treturn n;', '(void)0;\n\treturn n;', P),
        ('without the other side two tries a second', '(now - o->t_heard > T_GONE ? T_ALIVE : T_AGAIN)', 'T_AGAIN', P),
        ('no sign of life', ' && now - o->t_sent < T_ALIVE', '', P),
        ('what was written before the PC is there is forgotten', '.fresh = 1', '.fresh = 0', P),
        ('openaars-net starts again: what may have arrived is sent once more', '\tif (AFTER(a, o->opened))\n\t\to->fresh = 0;\n', '', P),
        ('openaars-net starts again: what the last program wrote goes with it', 'o->base += o->opened;\n\t\to->end -= o->opened;', '', P),
        ('openaars-net starts again: the first line after opening is lost', 'o->fresh = 1;', 'o->fresh = 0;', P),
    ],
    pc=[
        ('a frame of the session just left counts as a new start', 'if source in (0, self.left):', 'if source == 0:', P),
        ('taken without a look at the session it is for', 'if to != self.me:', 'if False:', P),
        ('taken at any offset', 'self.near(at, self.got) != self.got or ', '', P),
        ('32 bits not continued', 'return by + ((value - by + (1 << 31)) & 0xFFFFFFFF) - (1 << 31)', 'return value', P),
        ('all is taken as arrived when one frame is acknowledged', 'self.high if ack > self.nxt else ack', 'self.high', P),
        ('silent when there is room again', "self.ack_now = True                 # the other side had to stop", 'pass   #', P),
        ('speaks to an Amiga without the driver', 'if not self.peer:                       # an', 'if False:   #', P),
        ('serial frames go to the network interface', 'elif kind == ETHER and data[12:14] == Serial.TYPE:', 'elif False:', S),
        ('what waited for the Amiga before its reset is sent to it after', '                    self.flush_pty()', '                    pass', S),
        ('a full virtual port loses bytes', 'self.serial.taken(os.write(self.pty, self.serial.inp))', 'self.serial.taken(len(self.serial.inp) * (os.write(self.pty, self.serial.inp) > 0))', S),
        ('serial frames from the network interface go to the Amiga', ' and data[12:14] != Serial.TYPE:', ':', S),
    ],
    device=[
        ('a read starts again at the buffer\'s begin', 'oa_read(o, (UBYTE *)io->IOSer.io_Data + io->IOSer.io_Actual, n)', 'oa_read(o, (UBYTE *)io->IOSer.io_Data, n)', ['cmds', 'stream=200000']),
        ('IOF_QUICK stays set on a request that waits', 'io->IOSer.io_Flags &= ~IOF_QUICK;\n\tAddTail', 'AddTail', ['cmds']),
        ('AbortIO gives back a write from its beginning', 'io->IOSer.io_Flags |= 1 << 5;', 'io->IOSer.io_Actual = 0; io->IOSer.io_Flags |= 1 << 5;', ['abort']),
        ('CMD_FLUSH takes the one under way too', 'abort_all(&base->reads, 0);', 'abort_all(&base->reads, 1);', ['cmds']),
        ('CMD_STOP stops nothing', 'if (base->stopped)\n\t\treturn;', '', ['cmds']),
        ('the next program gets the last one\'s bytes', 'oa_read(&base->oa, 0, RING);\n\t\tbase->stopped = 0;\n\t\t/*', 'base->stopped = 0;\n\t\t/*', ['cmds']),
        ('a program that is gone keeps its requests in the lists', '\t\tclear(&base->reads);\n\t\tclear(&base->writes);\n', '', ['cmds']),
        ('the next program gets the last one\'s parameters', '\t\t\tdefaults();\n', '', ['cmds']),
        ('a write of length -1 longer than the buffer ends too early', 'all = n < RING;', '', ['cmds']),
        ('the device does not tell the protocol of the next program', '\t\t\toa_open(&base->oa);\n', '', ['again']),
        ('two programs at once', 'else if (!first && !(', 'else if (0 && !(', ['cmds']),
        ('the same session after a reset', 'session ? session : 1', '1', ['reset']),
        ('offline: the reads are not given again', '\t\t\t\t\tpost(p);\n', '', ['--roadshow', '--offline', 'stream=1500000']),
        ('a read after the first round is not given again', '\t\t\tPermit();\n\t\t\tpost(p);', '\t\t\tPermit();', ['stream=200000']),
    ])


def main(group, *numbers):
    file = net + '/openaars-net' if group == 'pc' else top + ('/proto.c' if group == 'proto' else '/device.c')
    good, missed = open(file).read(), 0
    for i, (what, old, new, test) in enumerate(FAULTS[group], 1):
        if numbers and str(i) not in numbers:
            continue
        if good.count(old) != 1:
            sys.exit(f'{group} {i}: "{old}" is there {good.count(old)} times')
        with tempfile.TemporaryDirectory() as d:
            env = dict(os.environ)
            if group == 'device':
                for f in 'device.c', 'proto.c', 'proto.h', 'sana.h', 'Makefile':
                    shutil.copy(f'{top}/{f}', d)
                open(d + '/device.c', 'w').write(good.replace(old, new))
                subprocess.run(['make', '-s', '-C', d, 'EXTRA=-Wno-unused'], check=True)
                env['DEVICE'], cmd = d + '/oaserial.device', [here + '/fsuae/run.py', '-s', '60', *test]
            elif group == 'proto':
                open(d + '/proto.c', 'w').write(good.replace(old, new))
                env['PROTO'], cmd = d + '/proto.c', test
            else:
                shutil.copytree(net, d + '/net')
                open(d + '/net/openaars-net', 'w').write(good.replace(old, new))
                env['OANET'], cmd = d + '/net/openaars-net', [d + '/net/openaars-net', '--selftest'] if test == S else test
            try:
                r = subprocess.run(['nice', '-n', '19', *cmd], env=env, capture_output=True, text=True, errors='replace', timeout=60 if test == P else 300)
                out, code = r.stdout + r.stderr, r.returncode
            except subprocess.TimeoutExpired as e:
                out, code = 'FAILED it does not end\n' + (e.stdout or b'').decode(), 1
        if 'CalledProcessError' in out or 'SyntaxError' in out:
            sys.exit(f'{group} {i}: does not compile\n{out}')
        why = [x.strip() for x in out.splitlines() if 'FAILED' in x or 'WRONG' in x or 'NOT FINISHED' in x] or out.strip().splitlines()[-1:]
        missed += not code
        print(f'{"found    " if code else "NOT FOUND"} {group} {i} {what}: {why[0][:150] if why else ""}', flush=True)
    return missed != 0


sys.exit(main(*sys.argv[1:]))
