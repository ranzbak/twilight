#!/usr/bin/env python3
"""oaserial.device in FS-UAE, the whole way: oatest -> oaserial.device -> a2065.device -> lance.c, link.c (wire.cpp) -> pty -> openaars-net
-> its virtual serial port -> agent.py.  No window appears.

  run.py [--lose N] [--roadshow DIR] [--amiga 'LINE'] LEG ...      legs of oatest.c: cmds blocks slow abort reset gone again stream=N down=N up=N

--lose N: N bytes of a million vanish on the line, each way.  The legs gone and
again stop openaars-net and start it again; --freeze: it stands still for 5 s in the middle of the first transfer, so the card gives the line up.
--roadshow: a real TCP/IP program works beside it: 1 MB comes down over TCP and goes back up, twice; with --offline the card goes offline and online first.
Needs a bootable Workbench (AMIGA_HD), a Kickstart (AMIGA_ROM), DRIVER=<a2065.device>, FSUAE=<tree of make.sh>: everybody's own copies."""
import argparse
import http.server
import os
import random
import re
import shutil
import signal
import subprocess as sp
import sys
import tempfile
import threading
import time

here = os.path.dirname(os.path.realpath(__file__))
top = here + '/../..'
home = os.path.expanduser
HD, DRIVER = os.environ.get('AMIGA_HD', home('~/.cache/fsuae-openaars/hd')), os.environ.get('DRIVER', home('~/.cache/a2065-driver/a2065.device'))
FSUAE = os.environ.get('FSUAE', home('~/work/fsuae-n06'))
DEVICE = os.environ.get('DEVICE', top + '/oaserial.device')
OANET = os.environ.get('OANET', top + '/../../tools/net/openaars-net')

p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
p.add_argument('--lose', type=int, default=0)
p.add_argument('--seed', type=int, default=1)
p.add_argument('--freeze', action='store_true')
p.add_argument('--roadshow', nargs='?', const=home('~/.cache/roadshow/full/Roadshow-1.15'))
p.add_argument('--offline', action='store_true')
p.add_argument('--baud', default='2000000')
p.add_argument('-s', type=float, default=100, help='seconds until it is given up')
p.add_argument('-v', action='store_true')
p.add_argument('legs', nargs='+')
a = p.parse_args()
os.nice(19 - os.nice(0))
if a.roadshow and os.getuid():          # a network of its own, in which this program may make the TAP interface; this PC's is not touched
    os.execvp('unshare', ['unshare', '-rnm', sys.executable, *sys.argv])

tmp = tempfile.mkdtemp(prefix='oaserial-')
started = []


DATA, came = random.Random(6).randbytes(1 << 20), []


class Files(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, data):
        self.send_response(200)
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        self.reply(DATA)

    def do_POST(self):
        came.append(self.rfile.read(int(self.headers['Content-Length'])))
        self.reply(b'ok')


def start(name, *args, **kw):
    f = open(f'{tmp}/{name}.txt', 'ab')
    started.append(sp.Popen(args, stdout=f, stderr=sp.STDOUT, **kw))
    return started[-1]


def text(name):
    try:
        return open(f'{tmp}/{name}', encoding='latin1').read()
    except OSError:
        return ''


try:
    hd = tmp + '/hd'
    os.mkdir(hd)
    for d in 'C Classes Devs L Libs Prefs S System'.split():
        shutil.copytree(f'{HD}/{d}', f'{hd}/{d}', symlinks=True)
    os.makedirs(hd + '/Devs/Networks', exist_ok=True)
    shutil.copy(DRIVER, hd + '/Devs/Networks/a2065.device')
    shutil.copy(DEVICE, hd + '/Devs/oaserial.device')
    shutil.copy(top + '/build/oatest', hd + '/C/oatest')
    lines = ['oatest ' + ' '.join(a.legs)]
    net = ['--no-tap']
    if a.roadshow:
        rs = a.roadshow + '/Workbench'
        for x in os.listdir(rs + '/C'):
            shutil.copy(f'{rs}/C/{x}', hd + '/C/')
        for x in os.listdir(rs + '/Libs'):
            if x.endswith('.library'):
                shutil.copy(f'{rs}/Libs/{x}', hd + '/Libs/')
        shutil.copy(rs + '/Libs/020/bsdsocket.library', hd + '/Libs/')
        shutil.copytree(rs + '/Devs/Internet', hd + '/Devs/Internet')
        os.makedirs(hd + '/Devs/NetInterfaces')
        s = open(rs + '/Storage/NetInterfaces/A2065', encoding='latin1').read()
        s = re.sub(r'^configure=dhcp', 'address=192.168.70.2\nnetmask=255.255.255.0', s, flags=re.M)
        open(hd + '/Devs/NetInterfaces/card', 'w', encoding='latin1').write(s)
        sp.run(['mount', '-t', 'sysfs', 'none', '/sys'], check=True)        # shows this network
        for c in 'tuntap add dev oanet0 mode tap', 'addr add 192.168.70.1/24 dev oanet0', 'link set oanet0 up', 'link set lo up':
            sp.run(['ip', *c.split()], check=True)
        threading.Thread(target=http.server.ThreadingHTTPServer(('192.168.70.1', 8000), Files).serve_forever, daemon=True).start()
        net = ['--as-root']
        get = ['wget -nv -t 1 -O RAM:down.bin http://192.168.70.1:8000/', 'wget -nv -t 1 -O RAM:ok.txt --post-file=RAM:down.bin http://192.168.70.1:8000/']
        middle = ['Offline a2065.device TIMEOUT 10', 'Wait 2', 'Online a2065.device TIMEOUT 10'] if a.offline else []
        open(hd + '/S/Bg', 'w').write('\n'.join(['FailAt 100', 'Wait 2', *middle, *get, *get, 'List RAM:down.bin LFORMAT "%L" >SYS:size', 'Copy RAM:down.bin SYS:', 'Echo >SYS:bgdone ok', '']))
        lines = ['AddNetInterface DEVS:NetInterfaces/card', 'ping -c 2 192.168.70.1', 'Run Execute S:Bg', *lines, 'Execute S:Till', 'ShowNetStatus INTERFACE=card']
        open(hd + '/S/Till', 'w').write('\n'.join(['Lab again', 'If NOT EXISTS SYS:bgdone', 'C:Wait 1', 'Skip again BACK', 'EndIf', '']))
    env = dict(os.environ, AMIGA_HD=hd, OA_PORT=tmp + '/port', OA_STATS=tmp + '/stats', OA_LOSE=f'{a.lose}:{a.seed}')
    amiga = start('amiga', FSUAE + '/openaars/run.py', '-s', str(a.s), '-c', 'network_card = a2065', *lines, env=env)

    def program():
        return start('openaars-net', OANET, '--port', tmp + '/port', '--serial-link', tmp + '/serial', '--log', tmp + '/log', '--stats', '--baud', a.baud, *net)
    pc = program()

    def pc_end():
        until = time.time() + 30
        while not os.path.islink(tmp + '/serial') and time.time() < until:
            time.sleep(.1)
        return start('agent', sys.executable, here + '/../agent.py', tmp + '/serial')
    agent, stopped = pc_end(), False
    while amiga.poll() is None:
        time.sleep(.1)
        said = text('agent.txt')
        if a.freeze and ' both ' in said:
            a.freeze = False
            time.sleep(1.5)
            pc.send_signal(signal.SIGSTOP)
            time.sleep(5)
            pc.send_signal(signal.SIGCONT)
        if ' stop\n' in said and not stopped:
            stopped = True
            agent.kill()
            pc.terminate()
            pc.wait()
            time.sleep(6)
            pc = program()
            agent = pc_end()
    out = text('amiga.txt')
    print(out.strip())
    ok = 'RESULT ok' in out and 'FAILED' not in out and 'NOT FINISHED' not in out
    if a.roadshow:
        print(f'1 MB down and up over TCP meanwhile: {came.count(DATA)} of 2 right')
        if came != [DATA] * 2:
            ok = False
            down = open(hd + '/down.bin', 'rb').read() if os.path.exists(hd + '/down.bin') else b''
            print(f'in RAM: on the Amiga {text("hd/size").strip()} bytes, its copy here {len(down)}, ' + ('right' if down == DATA else 'WRONG') + '; came back:', *(
                f'{len(x)} bytes, first wrong one {next((i for i, (y, z) in enumerate(zip(x, DATA)) if y != z), None)};' for x in came))
    said = text('openaars-net.txt')
    stats = text('stats').strip()
    faults = re.search(r'faults (\d+)', stats)
    ok &= bool(faults) and faults[1] == '0' and 'WRONG' not in text('agent.txt') and 'NOT UNDERSTOOD' not in text('agent.txt')
    print('card:', stats)
    if a.v or not ok:
        print('---- agent\n' + text('agent.txt') + '---- openaars-net\n' + said + '---- log\n' + text('log')[-500:])
    else:
        print('PC:  ', said.strip().splitlines()[-1])
    print('PASS' if ok else 'FAIL', *a.legs)
finally:
    for x in started:
        if x.poll() is None:
            x.terminate()
            try:
                x.wait(8)
            except sp.TimeoutExpired:
                x.kill()
    shutil.rmtree(tmp, ignore_errors=True)
sys.exit(not ok)
