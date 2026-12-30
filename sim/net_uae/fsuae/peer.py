#!/usr/bin/env python3
"""The far side of roadshow.sh, on this PC's loopback only: gives and takes files whose bytes it knows.
  peer.py PORTFILE          GET /SEED/LENGTH gives them, POST /SEED/LENGTH compares them; one line for each
  peer.py --make SEED LENGTH FILE"""
import http.server, os, random, sys, time
def data(seed, n): return random.Random(seed).randbytes(n)
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def say(self, what, n, t):
        print(f'{what}, {n} bytes, {t:.1f} s, {n / max(t, .001) / 1000:.0f} KB/s in the emulator', flush=True)
    def do_GET(self):
        seed, n = map(int, self.path.split('/')[1:3]); d = data(seed, n); sent = 0; t = time.time()
        self.send_response(200); self.send_header('Content-Length', str(n)); self.end_headers()
        try:
            while sent < n: sent += self.connection.send(d[sent:sent + 8192])
            self.connection.shutdown(1); self.connection.recv(1)        # until the Amiga has closed: all of it has arrived
            self.say('down: sent all', n, time.time() - t)
        except OSError as e: self.say(f'down: BROKEN ({e.strerror})', sent, time.time() - t)
    def do_POST(self):
        seed, n = map(int, self.path.split('/')[1:3]); want = data(seed, n); t = time.time(); got = b''
        try:
            while len(got) < int(self.headers['Content-Length']):
                b = self.rfile.read1(65536)
                if not b: break
                got += b
        except OSError: pass
        first = next((i for i, (a, b) in enumerate(zip(got, want)) if a != b), min(len(got), n))
        self.say('up: every byte right' if got == want else f'up: DAMAGED, first difference at byte {first} of {n}', len(got), time.time() - t)
        self.send_response(200); self.send_header('Content-Length', '3'); self.end_headers(); self.wfile.write(b'ok\n')
if sys.argv[1] == '--make': open(sys.argv[4], 'wb').write(data(int(sys.argv[2]), int(sys.argv[3]))); sys.exit()
s = http.server.ThreadingHTTPServer(('127.0.0.1', 0), H)
open(sys.argv[1] + '.new', 'w').write(str(s.server_port)); os.rename(sys.argv[1] + '.new', sys.argv[1])
s.serve_forever()
