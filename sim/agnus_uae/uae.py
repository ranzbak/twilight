#!/usr/bin/env python3
"""uae.py <A500|A500+|A1200> <rom> <out.dma> [-f FROM] [-t TO] [-c 'OPTION = VALUE'] [-p PICTURE.png]: runs a ROM image on FS-UAE and writes what every
DMA slot of the frames FROM to TO did.  Needs the FS-UAE with uae.patch in $UAE.  Its window is inside one that is never mapped: nothing appears on the screen."""
import argparse, os, subprocess as sp, sys, tempfile, time
import Xlib.display
a = argparse.ArgumentParser(description=__doc__)
a.add_argument('machine', choices=['A500', 'A500+', 'A1200']); a.add_argument('rom'); a.add_argument('out')
a.add_argument('-f', type=int, default=100); a.add_argument('-t', type=int, default=103)
a.add_argument('-c', action='append', default=[]); a.add_argument('-p'); a.add_argument('-s', type=float, default=40, help='seconds at most')
a = a.parse_args()
UAE = os.environ.get('UAE', os.path.expanduser('~/.cache/g01/fsuae/fs-uae'))
with tempfile.TemporaryDirectory(prefix='uae-', dir=os.path.dirname(os.path.abspath(a.out))) as tmp:
    conf = ['[config]', 'amiga_model = ' + a.machine, 'kickstart_file = ' + os.path.abspath(a.rom), 'base_dir = ' + tmp, 'fullscreen = 0', 'window_width = 720',
            'window_height = 576', 'automatic_input_grab = 0', 'initial_input_grab = 0', 'floppy_drive_count = 0', 'chip_memory = ' + ('2048' if a.machine == 'A1200' else '1024'),
            'uae_cycle_exact = true', 'uae_cpu_cycle_exact = true', 'uae_cpu_memory_cycle_exact = true', 'uae_blitter_cycle_exact = true', 'uae_immediate_blits = false'] + a.c
    open(tmp + '/c.fs-uae', 'w').write('\n'.join(conf) + '\n')
    xd = Xlib.display.Display()
    hidden = xd.screen().root.create_window(0, 0, 720, 576, 0, xd.screen().root_depth)
    xd.sync()
    r, w = os.pipe()
    x = sp.Popen(['Xephyr', '-parent', str(hidden.id), '-displayfd', str(w), '-screen', '720x576', '+extension', 'GLX'], pass_fds=[w], stderr=sp.DEVNULL)
    os.close(w)
    display = ':' + os.fdopen(r).readline().strip()
    env = dict(os.environ, DISPLAY=display, LIBGL_ALWAYS_SOFTWARE='1', ALSOFT_DRIVERS='null', G01_DMA=a.out + '.new', G01_FROM=str(a.f), G01_TO=str(a.t))
    log = open(a.out + '.log', 'w')
    f = sp.Popen(['nice', '-n', '19', UAE, tmp + '/c.fs-uae'], env=env, stdout=log, stderr=sp.STDOUT)
    t0 = time.time(); shot = False
    try:
        while f.poll() is None and time.time() - t0 < a.s:
            if a.p and not shot and os.path.exists(a.out + '.new'): sp.run(['import', '-window', 'root', a.p], env=env); shot = True
            time.sleep(.05)
    finally:
        for p in (f, x):
            p.terminate()
            try: p.wait(5)
            except sp.TimeoutExpired: p.kill()
    if f.returncode: sys.exit(f'{a.rom}: FS-UAE ended with {f.returncode}, {a.out}.log')
    os.replace(a.out + '.new', a.out)
