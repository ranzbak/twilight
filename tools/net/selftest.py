"""Self-test of openaars-net: plays the card on a pty and the network interface on a pair of sockets."""
import faulthandler
import fcntl
import os
import random
import select
import socket
import struct
import subprocess
import sys
import tempfile
import termios
import threading
import time

MAC = bytes.fromhex('008010123456')
LINE_RATE = 200000      # bytes a second at 2 Mbaud


def at_2m(text):
    """What a CP2105 set to 2 Mbaud makes of 115,200 baud text: a zero per falling edge."""
    edges = 0
    for c in text:
        bits = [1, 0] + [c >> i & 1 for i in range(8)] + [1]
        edges += sum(a > b for a, b in zip(bits, bits[1:]))
    return bytes(edges)


class Card:
    """The card's side, after net-contract.md sections 3 and 7, and the Amiga's driver of the serial port (section 8)."""

    def __init__(self, net, port):
        self.net, self.port = net, port
        self.m, self.s = os.openpty()
        net.set_line(self.s, net.BOOT_BAUD)
        os.symlink(os.ttyname(self.s), port)
        self.lock = threading.Lock()
        self.got = []               # frames from the PC but ALIVE, HELLO and the serial port's
        self.driver = None          # opened by driver_start()
        self.stream_in = b''        # what the Amiga's program has read
        self.reads = True           # it reads
        self.lose = 0               # serial frames lost: one of so many, both ways
        self.serial = 0             # serial frames from the PC
        self.write_lock = threading.Lock()
        self.top = 2000000          # above this nothing gets through
        self.gone = self.network = self.mute = self.paced = False
        self.quiet = False          # no ALIVE: it would fall into frames the test sends in pieces
        self.reset()
        self.thread = threading.Thread(target=self.run, daemon=True)
        self.thread.start()

    def reset(self):
        self.baud = self.net.BOOT_BAUD
        self.up = False
        self.last_good = 0
        self.deframer = self.new_deframer()

    def new_deframer(self):
        n = self.net
        return n.Deframer(bytes([n.HELLO, n.ALIVE, n.ETHER]))

    def same_speed(self):
        return self.baud <= self.top and abs(self.net.get_baud(self.m) - self.baud) < self.baud * 0.02

    def send(self, data):
        with self.lock:
            if self.mute or self.gone:
                return
            if not self.same_speed():
                data = at_2m(data) if self.baud == self.net.BOOT_BAUD else b''
            while data:
                data = data[os.write(self.m, data):]

    def frame(self, kind, data=b''):
        self.send(self.net.encode(kind, data))

    def run(self):
        next_alive = 0
        due = time.monotonic()
        while not self.gone:
            now = time.monotonic()
            if self.baud != self.net.BOOT_BAUD and now - self.last_good > self.net.SILENCE:
                self.reset()
            if self.up and not self.quiet and now >= next_alive:
                next_alive = now + 1
                self.frame(self.net.ALIVE, b'card statistics')
            self.drive()
            if not select.select([self.m], [], [], 0.005 if self.driver else 0.05)[0]:
                due = time.monotonic()
                continue
            data = os.read(self.m, 256 if self.paced else 65536)
            if self.paced:
                due += len(data) / LINE_RATE
                time.sleep(max(0, due - time.monotonic()))
            if self.same_speed():
                for kind, x in self.deframer.feed(data):
                    if kind >= 0:
                        self.receive(kind, x)

    def receive(self, kind, x):
        n = self.net
        self.last_good = time.monotonic()
        if kind == n.HELLO:
            version, baud = struct.unpack('>BI', x)
            if self.network and version == 1:
                self.frame(n.HELLO_OK, struct.pack('>BI', 1, baud) + MAC + b'\0')
                self.baud = baud
            return
        self.up = True              # the PC has followed: from here on the card may speak
        if kind == n.ETHER and x[12:14] == n.Serial.TYPE:
            self.serial += 1
            if self.driver and not (self.lose and self.serial % self.lose == 0):
                self.driver.receive(x[14:], time.monotonic())
        elif kind != n.ALIVE:
            self.got.append(x)

    def driver_start(self):
        """The Amiga after a reset: a new session."""
        n = self.net

        class Driver(n.Serial):             # speaks first
            WINDOW = 32768

            def frame(self, now):
                if self.peer or now - self.t_sent < 1:
                    return super().frame(now)
                self.t_sent = now
                return self.HEAD.pack(0x4F41, 1, 0, self.me, 0, 0, 0, self.WINDOW, 0)
        self.stream_in, self.sent_frames = b'', 0
        self.driver = Driver(random.getrandbits(32) | 1)

    def drive(self):
        d = self.driver
        if not d or not self.up:
            return
        if self.reads and d.inp:
            self.stream_in += d.inp
            d.taken(len(d.inp))
        while True:
            with self.write_lock:
                f = d.frame(time.monotonic())
            if not f:
                return
            self.sent_frames += 1
            if not (self.lose and self.sent_frames % self.lose == 0):
                self.serial_frame(f)

    def serial_frame(self, f):
        self.frame(self.net.ETHER, self.net.Serial.MAC + MAC + self.net.Serial.TYPE + f)

    def stream(self, data):
        """What a program on the Amiga writes: waits while the driver is full."""
        while data:
            with self.write_lock:
                n = max(0, self.driver.WINDOW - len(self.driver.out))
                self.driver.out += data[:n]
            data = data[n:]
            time.sleep(0.001)

    def unplug(self):
        os.unlink(self.port)        # first: the name of the pty may soon belong to somebody's terminal
        self.gone = True
        self.thread.join()
        os.close(self.m)
        os.close(self.s)


def wait(condition, seconds=10):
    end = time.monotonic() + seconds
    while not condition():
        if time.monotonic() > end:
            return False
        time.sleep(0.005)
    return True


def cpu(thread):
    return time.clock_gettime(time.pthread_getcpuclockid(thread.ident))


def main(net):
    faulthandler.dump_traceback_later(180, exit=True)
    failed = []

    def check(what, ok, more=''):
        print(f'{"ok    " if ok else "FAILED"} {what}{": " if more else ""}{more}', flush=True)
        if not ok:
            failed.append(what)

    rnd = random.Random(1)

    def packet(i, size=None):
        body = rnd.randbytes(size or rnd.randint(14, 1514))
        if rnd.random() < 0.2:      # the worst case for the escapes
            body = bytes(rnd.choice(b'~}^]') for _ in body)
        return struct.pack('>I', i) + body[4:]

    # 1. The frame format, against the CRC-32 every table gives for "123456789".
    known = bytes.fromhex('7e 31 32 33 34 35 36 37 38 39 26 39 f4 cb 7e')
    check('frame format, known value', net.encode(0x31, b'23456789') == known)
    check('frame format, escapes', net.encode(0x10, b'~}^]')[:8] == bytes.fromhex('7e 10 7d5e 7d5d 5e 5d'))
    longest = 1600 - 5
    check('frame format, longest content', [
        [k for k, _ in net.Deframer(b'\x10').feed(net.encode(0x10, bytes(n)))][-1] for n in (longest, longest + 1)
    ] == [0x10, net.JUNK])

    # 2. Text and frames cut at random places: no byte of text may be lost or changed.
    ok = True
    for _ in range(300):
        line, text = b'', b''
        frames = 0
        for _ in range(8):
            t = bytes(rnd.choice(b'ab ! ~\n') for _ in range(rnd.randint(0, 12)))
            line, text = line + t, text + t
            if rnd.random() < 0.5:
                line += net.encode(net.LOG, rnd.randbytes(20))
                frames += 1
        d = net.Deframer(net.FROM_CARD)
        pieces = []
        while line:
            n = rnd.randint(1, 30)
            pieces += d.feed(line[:n])
            line = line[n:]
        pieces += d.flush()
        ok &= b''.join(x for k, x in pieces if k < 0) == text and sum(k >= 0 for k, _ in pieces) == frames
    check('text with 7E in it between frames, cut anywhere', ok)

    told = []
    b = net.Bridge('', 0, os.open('/dev/null', os.O_RDONLY), None, None, told.append)
    for _ in range(2):
        b.frame(net.ETHER, bytes(60))
    check('network interface that takes nothing is reported once', len(told) == 1 and b.eth_lost == 2)

    tmp = tempfile.TemporaryDirectory()
    link = tmp.name + '/serial'
    m, s = os.openpty()
    line = net.Line(os.ttyname(s), 2000000)
    f, sent, got = net.encode(net.ETHER, bytes(1000)), 0, 0
    for _ in range(3):
        while line.send(f):
            sent += len(f)
        time.sleep(0.05)
    line.speed(1000000)
    while select.select([m], [], [], 0.3)[0]:
        got += len(os.read(m, 65536))
    check('queue emptied at a change of speed', got <= 4096 + 2 * len(f), f'{got} of {sent} bytes still sent')

    # The whole program, started as a user does.
    card = Card(net, tmp.name + '/board2')
    card.network = True
    attr = termios.tcgetattr(card.s)
    attr[3] |= termios.ECHO | termios.ICANON
    attr[4] = attr[5] = termios.B9600
    termios.tcsetattr(card.s, termios.TCSANOW, attr)
    before = fcntl.ioctl(card.s, net.TCGETS2, bytes(44))
    messages = open(tmp.name + '/messages', 'w+')

    def start(*args):
        return subprocess.Popen([sys.executable, net.__file__, '--port', card.port, '--no-tap', *args],
                                stdout=subprocess.DEVNULL, stderr=messages)
    with open(link, 'w') as file:
        file.write('mine')
    wrong = [start('--serial-link', link), start('--baud', '1000')]
    refused = wait(lambda: all(p.poll() for p in wrong), 2)
    for p in wrong:
        p.kill()
        p.wait()
    ok = refused and not os.path.islink(link) and open(link).read() == 'mine'
    check('ordinary file under --serial-link and a wrong --baud refused', ok)
    os.unlink(link)
    card.reset()
    termios.tcsetattr(card.s, termios.TCSANOW, attr)
    first = start('--serial-link', link, '--log', '/dev/full')
    ok = wait(lambda: os.path.islink(link)) and wait(lambda: card.up)
    target = ok and os.readlink(link)
    second = start('--serial-link', link)
    time.sleep(1)
    ok &= second.poll() is None and os.readlink(link) == target
    second.terminate()
    second.wait()
    messages.seek(0)
    check('second copy on the same port: refused, the link stays',
          ok and os.path.islink(link) and os.readlink(link) == target and 'busy' in messages.read())
    for _ in range(3):
        card.frame(net.LOG, b'no room\n')
        time.sleep(0.1)
    messages.seek(0)
    check('log on a full disk', first.poll() is None and card.up and messages.read().count('cannot be written') == 1)
    first.terminate()
    check('stopped with SIGTERM: link removed, old settings of the port back',
          first.wait() == 0 and not os.path.lexists(link)
          and fcntl.ioctl(card.s, net.TCGETS2, bytes(44)) == before)
    card.unplug()

    # The program in this process, in its own threads.
    port = tmp.name + '/board'
    tap, wire = socket.socketpair(socket.AF_UNIX, socket.SOCK_SEQPACKET)
    # tap stays blocking: such a pair holds few packets and would drop where a real interface does not
    wire.settimeout(5)
    pty, pty_name = net.open_pty()
    log, said = bytearray(), []
    bridge = net.Bridge(port, 2000000, tap.fileno(), pty, log.extend, said.append)
    program = threading.Thread(target=bridge.run, daemon=True)
    program.start()
    from_card = []

    def receive_packets():
        while True:
            try:
                from_card.append(wire.recv(2048))
            except TimeoutError:
                pass
    threading.Thread(target=receive_packets, daemon=True).start()

    def connected():
        return bridge.up and card.up

    # 3. No port, then a card that starts, writes its log and only later knows about the network.
    time.sleep(0.3)
    card = Card(net, port)
    wait(lambda: bridge.line)
    text = b''.join(b'Booting %d ~ [ok] ~~~ !mark! }^ 100%%\r\n' % i for i in range(150))
    for i in range(0, len(text), 23):
        card.send(text[i:i + 23])
        time.sleep(0.002)
    check('boot log on the screen at once', wait(lambda: text in log, 0.6) and bytes(log) == text)
    del log[:]
    card.send(b'\x1b]0;title\x07 text \x9b2J\n')
    check('nothing in the log can steer the terminal', wait(lambda: log == b'.]0;title. text .2J\n', 1))
    card.network = True
    check('hello and speed change', wait(connected) and net.get_baud(card.m) == 2000000, said[-1])
    del log[:]
    card.frame(net.LOG, b'log in a frame ~\n')
    check('log in a frame', wait(lambda: log == b'log in a frame ~\n'))

    # 4. 1,000 frames both ways at the same time, as fast as this computer can.
    down, up = [packet(i) for i in range(1000)], [packet(i) for i in range(1000)]
    threads = [program, *bridge.line.threads]
    start, used = time.monotonic(), sum(map(cpu, threads))
    sender = threading.Thread(target=lambda: [card.frame(net.ETHER, x) for x in down])
    sender.start()
    for x in up:
        wire.send(x)
    ok = wait(lambda: len(card.got) >= 1000 and len(from_card) >= 1000, 30)
    took, used = time.monotonic() - start, sum(map(cpu, threads)) - used
    total = sum(map(len, down)) + sum(map(len, up))
    check('1,000 frames both ways, no limit on the line',
          ok and card.got == up and from_card == [x.ljust(60, b'\0') for x in down],
          f'{total / took / 1000:.0f} KB/s in all, {used / total * 1e9:.0f} ns of CPU time a byte')

    # 5. The same at the speed of the real line, both directions full, for 5 seconds.
    card.got.clear()
    from_card.clear()
    card.paced = card.quiet = True
    time.sleep(0.1)
    bridge.line.fullest = 0
    x = packet(0, 1514).translate(bytes(range(125)) + b'\0\0' + bytes(range(127, 256)))    # no escapes
    start, used = time.monotonic(), [cpu(t) for t in threads]
    lost = bridge.eth_lost
    end = start + 5
    stop_wire = threading.Thread(target=lambda: [wire.send(x) for _ in iter(lambda: time.monotonic() < end, False)])
    stop_wire.start()
    frame, sent = net.encode(net.ETHER, x), 0
    stream, due = b'', start
    while time.monotonic() < end:
        if len(stream) < 256:
            stream += frame
            sent += 1
        card.send(stream[:256])
        stream = stream[256:]
        due += 256 / LINE_RATE
        time.sleep(max(0, due - time.monotonic()))
    card.send(stream)
    took = time.monotonic() - start
    used = [cpu(t) - u for t, u in zip(threads, used)]
    rates = [len(card.got) * 1514 / took / 1000, len(from_card) * 1514 / took / 1000]
    fullest = bridge.line.fullest
    ok = wait(lambda: len(from_card) == sent, 2) and bridge.eth_lost == lost and connected()
    check('both ways at the speed of the line, 5 s', ok and min(rates) > 180,
          f'{rates[0]:.0f} KB/s to, {rates[1]:.0f} KB/s from the card, longest read {fullest} of 4095 bytes'
          + (' (this computer is very busy)' if fullest == 4095 else ''))
    print('       CPU time of the program: ' + ', '.join(
        f'{n} {u / took:.1%}' for n, u in zip(('main', 'reader', 'writer'), used)) + ' of one core')
    stop_wire.join()
    time.sleep(0.3)
    card.paced = False
    time.sleep(0.3)

    # 6. Damaged frames between good ones.
    from_card.clear()
    del log[:]
    frames = [packet(i, 200) for i in range(600)]
    good, line = [], b''
    for i, x in enumerate(frames):
        f = net.encode(net.ETHER, x)
        at = rnd.randrange(1, len(f) - 1)
        damage = i // 3 % 6 if i % 3 == 1 else -1
        if damage == 0:
            f = f[:at] + bytes([f[at] ^ 1 << rnd.randrange(8)]) + f[at + 1:]
        elif damage == 1:
            f = f[:at] + f[at + 1:]
        elif damage == 2:
            f = f[1:]
        elif damage == 3:
            f = f[:-1]
        elif damage == 4:
            f = f[:at]
        elif damage == 5:
            f = f[:at] + rnd.randbytes(3) + f[at:]
        else:
            good.append(x)
        line += f
    before = bridge.damaged
    for i in range(0, len(line), 777):
        card.send(line[i:i + 777])
    wait(lambda: from_card and from_card[-1] == frames[-1])
    count = bridge.damaged - before
    check('200 damaged frames between 400 good ones',
          set(good) <= set(from_card) <= set(frames) and count >= 130 and connected() and not log,
          f'{len(from_card)} delivered, all as sent, {count} pieces counted as damaged')

    # Damaged frames that look like slow text, or have text in them.
    from_card.clear()
    zeros = net.encode(net.ETHER, b'\1' * 14 + bytes(1000))
    line = b''.join((zeros, b'\x7e\x11' + zeros[2:], zeros, b'\x7f' + zeros[1:], zeros))
    for i in range(0, len(line), 512):
        card.send(line[i:i + 512])
        time.sleep(512 / LINE_RATE)
    time.sleep(0.05)
    card.send(b'\x7e\x11' + zeros[2:500])
    time.sleep(0.005)
    card.send(zeros[500:])                  # and nothing behind it
    time.sleep(0.2)
    check('one damaged byte in frames full of zeros', connected() and len(from_card) == 3, f'{len(from_card)} of 3 delivered')
    before = bridge.damaged
    page = net.encode(net.ETHER, b'\1' * 14 + b'somebody\'s page \x1b]0;title\x07 ' + b'lorem ipsum ' * 60)
    line = page[:20] + b'~' + page[21:] + net.encode(0x30, b' a type from the future\n') + net.encode(net.ALIVE)
    for i in range(0, len(line), 64):
        card.send(line[i:i + 64])
        time.sleep(0.002)
    ok = wait(lambda: bridge.damaged >= before + 3, 1)
    card.send(b'text between frames\n')
    time.sleep(0.05)
    card.frame(net.ALIVE)
    ok &= wait(lambda: b'frames\n' in log, 1) and log == b'text between frames\n'
    check('broken frames and unknown types counted, not shown', ok)

    # What does not belong on the line or the network.
    from_card.clear()
    card.got.clear()
    before, lost = bridge.damaged, bridge.eth_lost
    sizes = 13, 1515, 14, 1514
    for size in sizes:
        card.frame(net.ETHER, bytes(size))
        wire.send(bytes(size))
    ok = wait(lambda: len(card.got) >= 2 and len(from_card) >= 2, 1)
    time.sleep(0.1)
    check('Ethernet frames of 13 and 1,515 bytes dropped, both ways',
          ok and [len(x) for x in card.got] == [14, 1514] and [len(x) for x in from_card] == [60, 1514]
          and bridge.damaged == before + 2 and bridge.eth_lost == lost + 2)
    card.quiet = False

    # 7. The serial port, with nobody reading at first; the network must go on meanwhile.
    there, back = rnd.randbytes(300000), rnd.randbytes(100000)
    slave = os.open(pty_name, os.O_RDWR | os.O_NOCTTY)
    wire.send(MAC + net.Serial.MAC + net.Serial.TYPE + bytes(46))
    time.sleep(1.2)
    check('no driver on the Amiga: no serial frames, also none from the network', card.serial == 0)
    card.driver_start()
    ok = wait(lambda: card.driver.peer and bridge.serial.peer == card.driver.me)
    threading.Thread(target=card.stream, args=(there,), daemon=True).start()
    time.sleep(1.5)
    held = card.driver.una
    card.got.clear()
    from_card.clear()
    wire.send(frames[0])
    check('serial port not read: the Amiga stops, the network goes on',
          ok and 65536 <= held < 200000 and wait(lambda: card.got == [frames[0]], 1) and card.driver.una == held, f'{held} bytes held here')

    def write(data):
        while data:
            data = data[os.write(slave, data):]

    def read(size, seconds=5):
        got = b''
        while len(got) < size and select.select([slave], [], [], seconds)[0]:
            got += os.read(slave, 65536)
        return got

    def both_ways():
        card.stream_in = b''
        threading.Thread(target=write, args=(back,), daemon=True).start()
        got = read(len(there))
        wait(lambda: len(card.stream_in) >= len(back), 30)
        return got == there and card.stream_in == back
    check('serial port both ways', both_ways(), f'{len(there)} and {len(back)} bytes')
    card.lose = 20
    threading.Thread(target=card.stream, args=(there,), daemon=True).start()
    check('one serial frame of 20 lost, both ways: no byte lost', both_ways())
    card.lose = 0
    check('no serial frame reaches the network interface', not from_card)

    d, before = card.driver, bridge.damaged
    good = net.Serial.HEAD.pack(0x4F41, 1, 0, d.me, d.peer, d.nxt & 0xFFFFFFFF, d.got & 0xFFFFFFFF, d.told & 0xFFFFFFFF, 3)
    for bad in good[:3] + b'\1' + good[4:], b'\0' + good[1:], good[:2] + b'\2' + good[3:], good[:4] + b'\0\0\0\0' + good[8:]:
        card.serial_frame(bad + b'bad')
    card.serial_frame(good[:-2] + b'\x05\x81' + bytes(1409))
    ok = wait(lambda: bridge.damaged == before + 5, 1)
    card.serial_frame(good[:12] + (d.nxt + 1 & 0xFFFFFFFF).to_bytes(4, 'big') + good[16:] + b'gap')
    check('wrong unit, magic, version, session, length: counted; a gap: not taken', ok and not read(1, 0.3) and bridge.damaged == before + 5)

    card.reads = False              # the Amiga's program stands still: what is too much stays in the virtual port
    card.stream_in = b''
    writer = threading.Thread(target=write, args=(back,), daemon=True)
    writer.start()
    time.sleep(1.5)
    held = len(card.driver.inp)
    card.reads = True
    check('the Amiga does not read: the PC stops', held == card.driver.WINDOW and writer.is_alive()
          and wait(lambda: card.stream_in == back), f'{held} bytes held there')

    # 8. The card goes silent in the middle of it, and comes back.
    card.stream_in = b''
    threading.Thread(target=card.stream, args=(there,), daemon=True).start()
    threading.Thread(target=write, args=(back,), daemon=True).start()
    got = read(100000)
    start = time.monotonic()
    card.mute = True
    ok = wait(lambda: not bridge.up)
    fell = time.monotonic() - start
    ok &= wait(lambda: net.get_baud(card.m) == 115200, 1) and 1.9 < fell < 3.5
    card.mute = False
    check('silence', ok and wait(connected), f'given up after {fell:.1f} s, together again after '
          f'{time.monotonic() - start:.1f} s')
    got += read(len(there) - len(got))
    check('silence in the middle of serial traffic: no byte lost', got == there and wait(lambda: card.stream_in == back))

    # The Amiga is reset in the middle: what waited is thrown away, both ways, and nothing old comes afterwards.
    threading.Thread(target=card.stream, args=(b'o' * 60000,), daemon=True).start()
    time.sleep(0.5)
    waiting = len(bridge.serial.inp)
    card.reads = False
    write(b'OLD' * 12000)
    time.sleep(0.3)
    late = net.Serial.HEAD.pack(0x4F41, 1, 0, card.driver.me, bridge.serial.me, 0, 0, 65536, 0)
    card.driver_start()
    card.reads = True
    ok = wait(lambda: bridge.serial.peer == card.driver.me and card.driver.peer)
    card.serial_frame(late)         # one of before the reset
    time.sleep(0.2)
    ok &= waiting > 0 and not read(1, 0.2) and card.stream_in == b'' and bridge.serial.peer == card.driver.me
    threading.Thread(target=card.stream, args=(there,), daemon=True).start()
    check('reset of the Amiga: the serial port starts empty, then all is right', ok and both_ways(), said[-1])
    # 9. Another FPGA image: 115,200 baud text while the program is at 2 Mbaud.
    for what, first in ('card reset', b''), ('card reset in the middle of a frame', net.encode(net.ETHER, frames[1])[:99]):
        card.send(first)
        card.reset()
        card.network = False
        if first:
            time.sleep(0.35)        # the restart; without it the 0.3 s inside a frame cost 1,300 characters
        del log[:]
        card.send(b'\n' * 40)
        time.sleep(0.0535)
        start = time.monotonic()
        due = start
        for i in range(0, len(text), 11):
            card.send(text[i:i + 11])
            due += 11 / 11520
            time.sleep(max(0, due - time.monotonic()))
        time.sleep(0.5)
        kept = log.lstrip(b'.\n')
        card.network = True
        ok = text.endswith(kept) and len(text) - len(kept) < 100
        check(what, wait(connected) and ok, f'the first {len(text) - len(kept)} characters of the log lost')

    # 10. Unplugged and plugged in again.
    card.unplug()
    time.sleep(1)
    card = Card(net, port)
    del log[:]
    wait(lambda: any('open' in s for s in said[-1:]))
    card.send(text)
    ok = wait(lambda: bytes(log) == text, 2)
    card.network = True
    ok &= wait(connected)
    from_card.clear()
    card.got.clear()
    wire.send(frames[2])
    card.frame(net.ETHER, frames[3])
    check('unplugged and plugged in again', ok and wait(lambda: from_card == [frames[3]] and card.got == [frames[2]], 2))

    # 11. A line that does 1 Mbaud and no more.
    net.SILENCE, bridge.since, card.top = 0.5, 0, 1000000
    ok = wait(lambda: 'does not work' in said[-2] + said[-1])
    net.SILENCE = 3
    ok &= wait(connected) and net.get_baud(card.m) == 1000000
    slower = [x for x in said if 'does not work' in x]
    check('lower speed after three connections that failed', ok and len(slower) == 1, slower and slower[0])

    print(f'{len(failed)} failed' if failed else 'all passed')
    bridge.stop = True
    program.join(2)
    faulthandler.cancel_dump_traceback_later()
    return bool(failed)
