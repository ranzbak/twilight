#!/usr/bin/env python3
"""The PC's end of oatest.c: does on the virtual serial port what the Amiga asks for.   agent.py <port>
  give SEED N | both SEED N SEED N (to and from the Amiga) | slow SEED N | hex DIGITS | junk N | stop (run.py does it) | end"""
import os
import sys
import threading
import time

tty = os.open(sys.argv[1], os.O_RDWR | os.O_NOCTTY)
rest = b''


def numbers(x, n):
    out = bytearray(n)
    for i in range(n):
        x ^= x << 13 & 0xFFFFFFFF
        x ^= x >> 17
        x ^= x << 5 & 0xFFFFFFFF
        out[i] = x & 0xFF
    return bytes(out)


def read(most=65536):
    global rest
    data, rest = rest or os.read(tty, most), b''
    return data


def write(data):
    while data:
        data = data[os.write(tty, data):]


def take(want, pause=0):
    global rest
    got = bytearray()
    while len(got) < len(want):
        got += read(2048 if pause else 65536)
        if pause:
            time.sleep(pause)
    got, rest = bytes(got[:len(want)]), bytes(got[len(want):]) + rest
    first = next((i for i in range(len(want)) if got[i] != want[i]), None) if got != want else None
    say(f'{len(want)} bytes from the Amiga: ' + ('right' if first is None else f'WRONG from {first} on: {got[first:first + 16].hex()} instead of {want[first:first + 16].hex()}'))
    write(b'ok\n' if first is None else b'bad')


def say(text):
    print(time.strftime('%H:%M:%S'), text, flush=True)


def line():
    global rest
    got = b''
    while b'\n' not in got:
        got += read()
    got, rest = got.split(b'\n', 1)
    return got


while True:
    words = line().decode('latin1').split()
    say(' '.join(words)[:80])
    what, n = words[0] if words else '', [int(w) for w in words[1:]] if words and words[0] != 'hex' else []
    if what == 'give':
        write(numbers(*n))
    elif what == 'both':
        there, back = numbers(*n[:2]), numbers(*n[2:])
        t = threading.Thread(target=write, args=(there,))
        t.start()
        if back:
            got = bytearray()           # the answer goes behind the data
            while len(got) < len(back):
                got += read()
            t.join()
            rest = bytes(got)
            take(back)
        t.join()
    elif what == 'slow':
        want = numbers(*n)
        time.sleep(2)
        take(want, 0.01)
    elif what == 'hex':
        write(bytes.fromhex(words[1]))
    elif what == 'junk':
        write(b'O' * n[0])
        got = b''
        while not got.endswith(b'@@START@@\n'):
            got = got[-20:] + read()
        say('the Amiga is there again')
    elif what == 'stop':
        time.sleep(60)
    elif what == 'end':
        break
    else:
        say(f'NOT UNDERSTOOD: {words}')
