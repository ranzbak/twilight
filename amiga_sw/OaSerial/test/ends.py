"""Both ends of the serial port's protocol for the tests, and a line between them, in simulated time.
C(...) is ../proto.c, compiled here; Py(...) is the class Serial of tools/net/openaars-net."""
import ctypes
import heapq
import importlib.machinery
import importlib.util
import os
import random
import subprocess
import sys
import tempfile

here = os.path.dirname(os.path.abspath(__file__))
sys.dont_write_bytecode = True
path = os.environ.get('OANET', here + '/../../../tools/net/openaars-net')
loader = importlib.machinery.SourceFileLoader('oanet', path)
oanet = importlib.util.module_from_spec(importlib.util.spec_from_loader('oanet', loader))
loader.exec_module(oanet)
u32, u8, ptr = ctypes.c_uint32, ctypes.c_uint8, ctypes.POINTER(ctypes.c_uint8)


class Oa(ctypes.Structure):
    _fields_ = [(n, u32) for n in 'me peer left'.split()] + [('tx', ptr), ('rx', ptr)] + [(n, u32) for n in (
        'txsize rxsize una nxt high end limit short_end rd got told t_sent t_moved t_heard t_owed opened base').split()] + [
        (n, u8) for n in 'probe ack_now owed fresh'.split()]


def build(*flags):
    with tempfile.TemporaryDirectory() as d:
        subprocess.run(['gcc', '-O2', '-Wall', '-Wextra', '-Werror', '-shared', '-fPIC', *flags, '-o', d + '/p.so',
                        os.environ.get('PROTO', here + '/../proto.c'), '-I' + here + '/..'], check=True)
        lib = ctypes.CDLL(d + '/p.so')
    lib.oa_out.restype = lib.oa_write.restype = lib.oa_read.restype = u32
    return lib


class C:
    lib = None

    def __init__(self, session, size=32768):
        C.lib = C.lib or build()
        self.o, self.size = Oa(), size
        self.mem = [(u8 * size)(), (u8 * size)()]
        self.buf = (u8 * 65536)()
        self.lib.oa_init(ctypes.byref(self.o), u32(session), self.mem[0], u32(size), self.mem[1], u32(size), u32(0))

    def open(self):
        self.lib.oa_open(ctypes.byref(self.o))

    ms = staticmethod(lambda now: u32(int(now * 1000)))

    def receive(self, f, now):
        return self.lib.oa_in(ctypes.byref(self.o), bytes(f), u32(len(f)), self.ms(now))

    def frame(self, now):
        n = self.lib.oa_out(ctypes.byref(self.o), self.buf, self.ms(now))
        return bytes(self.buf[:n]) or None

    def write(self, data):
        return self.lib.oa_write(ctypes.byref(self.o), bytes(data), u32(len(data)))

    def read(self, n):
        n = self.lib.oa_read(ctypes.byref(self.o), self.buf, u32(min(n, 65536)))
        return bytes(self.buf[:n])

    def waiting(self):
        return self.o.got - self.o.rd & 0xFFFFFFFF

    def shift(self, mine, other):
        for n in 'una nxt high end short_end opened'.split():
            setattr(self.o, n, getattr(self.o, n) + mine)
        self.o.limit += mine
        for n in 'rd got told'.split():
            setattr(self.o, n, getattr(self.o, n) + other)


class Py(oanet.Serial):
    size = oanet.Serial.WINDOW

    def write(self, data):
        n = min(self.room(), len(data))
        self.out += data[:n]
        return n

    def read(self, n):
        data = bytes(self.inp[:n])
        self.taken(len(data))
        return data

    def waiting(self):
        return len(self.inp)

    def shift(self, mine, other):
        self.una, self.nxt, self.high, self.limit, self.short_end = (
            x + mine for x in (self.una, self.nxt, self.high, self.limit, self.short_end))
        self.got, self.told = self.got + other, self.told + other


class Line:
    """Two ends and what is between: rate in bytes a second, delay and jitter in seconds, lose and twice as probabilities."""
    HEAD = 14 + 1 + 4 + 2       # Ethernet, type, CRC, two 7E

    def __init__(self, a, b, rate=200000, delay=0.002, jitter=0, lose=0, twice=0, seed=1):
        self.ends, self.rate, self.delay, self.jitter, self.lose, self.twice = [a, b], rate, delay, jitter, lose, twice
        self.rnd = random.Random(seed)
        self.now, self.free, self.way, self.count = 1.0, [0, 0], [], 0
        self.sent, self.dead = [0, 0], False
        self.pause = [0, 0]         # an end that is busy with other things until then

    def step(self, dt=0.0005):
        self.now += dt
        while self.way and self.way[0][0] <= self.now:
            _, _, to, f = heapq.heappop(self.way)
            self.ends[to].receive(f, self.now)
        for i in 0, 1:
            # 8 KB wait in front of the line, as in the driver's queue and openaars-net's
            while self.free[i] < self.now + 8192 / self.rate and self.pause[i] <= self.now and (f := self.ends[i].frame(self.now)):
                self.sent[i] += 1
                self.free[i] = max(self.free[i], self.now) + (len(f) + self.HEAD + f.count(b'~') + f.count(b'}')) / self.rate
                if self.dead or self.rnd.random() < self.lose:
                    continue
                for _ in range(2 if self.rnd.random() < self.twice else 1):
                    self.count += 1
                    heapq.heappush(self.way, (self.free[i] + self.delay + self.rnd.random() * self.jitter, self.count, 1 - i, f))
