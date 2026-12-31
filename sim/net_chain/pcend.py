#!/usr/bin/env python3
"""The PC of the bench: the real tools/net/openaars-net on a pty, living in the simulation's time.
   pcend.py <port> <shared memory> <text file>, started by chain.cpp.  Its network interface is a socket here, with this
   file at the other end: it sends numbered frames when the bench wants them and checks those of the Amiga."""
import importlib.machinery
import importlib.util
import mmap
import os
import select
import socket
import sys
import threading
import time
import types

here = os.path.dirname(os.path.abspath(__file__))
port, shm, textfile = sys.argv[1:4]
with open(shm, 'r+b') as f:
    S = memoryview(mmap.mmap(f.fileno(), 4096)).cast('q')
NOW, LIMIT, LEN, FILL, KIND, UP, SENT, OK, BAD, LOST, LATMAX, LATSUM, LAST, SLIMIT, SOUT, SOK, SBAD = range(17)

loader = importlib.machinery.SourceFileLoader('oanet', here + '/../../tools/net/openaars-net')
sys.dont_write_bytecode = True
oanet = importlib.util.module_from_spec(importlib.util.spec_from_loader('oanet', loader))
loader.exec_module(oanet)


def now():
    return S[NOW] / 1e9 + 1000


def sim_select(r, w, x, timeout=None):
    end = None if timeout is None else now() + timeout
    while True:
        got = select.select(r, w, x, 0 if timeout == 0 else 0.001)
        if any(got) or end is not None and now() >= end:
            return got


def sim_sleep(t):
    end = now() + t
    while now() < end:
        time.sleep(0.001)


oanet.time = types.SimpleNamespace(monotonic=now, sleep=sim_sleep)
oanet.select = types.SimpleNamespace(select=sim_select)

AMIGA, PC = bytes.fromhex('0080104f4101'), bytes.fromhex('020102030405')


def body(seq, dirn, fill, n):
    x = (seq * 2654435761 & 0xFFFFFFFF) ^ (dirn * 0x5A5A5A5A) ^ 1
    out = bytearray()
    for _ in range(n):
        x ^= x << 13 & 0xFFFFFFFF
        x ^= x >> 17
        x ^= x << 5 & 0xFFFFFFFF
        out.append(fill or x & 0xFF)
    return bytes(out)


def sender():
    while True:
        if not (bridge.up and S[SENT] < S[LIMIT]):
            time.sleep(0.0005)
            continue
        n = S[SENT]
        f = AMIGA + PC + b'\x88\xb5' + bytes([S[KIND], 0]) + n.to_bytes(4, 'big') + S[NOW].to_bytes(8, 'big')
        far.send(f + body(n, 0, S[FILL], S[LEN] - 28))
        S[SENT] = n + 1


def receiver():
    want = 0
    while True:
        f = far.recv(4096)
        seq = int.from_bytes(f[16:20], 'big')
        kind, dirn = f[14], f[15]
        good = f == PC + AMIGA + f[12:28] + body(seq, dirn, S[FILL], len(f) - 28) and f[12:14] == b'\x88\xb5' and seq >= want
        if not good:
            S[BAD] += 1
            continue
        S[LOST] += seq - want if S[OK] else 0      # those before the line was up go nowhere
        want = seq + 1
        lat = S[NOW] - int.from_bytes(f[20:28], 'big')
        S[LATSUM] += lat
        S[LATMAX] = max(S[LATMAX], lat)
        S[LAST] = lat
        S[OK] += 1


def table():
    x, out = 1, bytearray()
    while len(out) < 65521:
        x ^= x << 13 & 0xFFFFFFFF
        x ^= x >> 17
        x ^= x << 5 & 0xFFFFFFFF
        out.append(x & 0xFF)
    return bytes(out)


def stream(at, n):
    at %= len(tab)
    return (tab + tab)[at:at + n]


def ser_writer():
    while True:
        n = min(4096, S[SLIMIT] - S[SOUT])
        if n > 0:
            S[SOUT] += os.write(user, stream(S[SOUT], n))
        else:
            time.sleep(0.0005)


def ser_reader():
    while True:
        b = os.read(user, 4096)
        S[SBAD] += b != stream(S[SOK], len(b))
        S[SOK] += len(b)


def say(text):
    out.write(b'\n%% %.4f %s\n' % (S[NOW] / 1e9, text.encode()))
    S[UP] = bridge.up


class Bridge(oanet.Bridge):
    def hello_ok(self, data):
        super().hello_ok(data)
        S[UP] = self.up

    def down(self, why):
        super().down(why)
        S[UP] = self.up


out = open(textfile, 'wb', buffering=0)
near, far = socket.socketpair(socket.AF_UNIX, socket.SOCK_SEQPACKET)
near.setblocking(False)
far.setsockopt(socket.SOL_SOCKET, socket.SO_SNDBUF, 4608)      # the queue in front of the program is not the question
pty, name = oanet.open_pty()
bridge = Bridge(port, 2000000, near.fileno(), pty, out.write, say)
tab, user = table(), os.open(name, os.O_RDWR | os.O_NOCTTY)      # the program on the PC's end of the serial port
for t in sender, receiver, ser_writer, ser_reader:
    threading.Thread(target=t, daemon=True).start()
bridge.run()
