#!/usr/bin/env python3
"""The speed table from the logs of ../maggie/run.sh speed: table.py [directory of the logs [build]]"""
import re, sys
d = sys.argv[1] if len(sys.argv) > 1 else 'build'
b_ = sys.argv[2] if len(sys.argv) > 2 else 'dut'
names = ['speed_none', 'speed_360', 'speed_720x16', 'speed_720x32', 'cpu', 'think']
T = {n: {int(m[1]): m for m in re.finditer(r'^CASE (\d+) pixels (\d+) jobs (\d+) clocks (\d+) Mpix ([\d.]+) clk_job ([\d.]+) held_job ([\d.]+) \| (.*)$',
     open(f'{d}/{n}_{b_}.log').read(), re.M)} for n in names}
print('M pixels/s (jobs of 8 and 3: clocks a job)'); print(f'{"":36}' + ''.join(f'{n.replace("speed_", ""):>12}' for n in names[:5]) + '   where the clocks go (360)')
for c in sorted(T['speed_360']):
    s, z, f, b = c // 1000, c // 100 % 10, c // 10 % 10, c % 10
    name = f'{["620", "620 in 16s", "8", "3"][s]:11}{["copy", "mul", "add"][b]:5}{["point", "bilin"][f]:6}{["", "depth"][z]:6}'
    v = [T[n][c] for n in names[:5]]
    print(f'{name:36}' + ''.join(f'{float(m[6]) if s > 1 else float(m[5]):12.1f}' for m in v) + '   ' + T['speed_360'][c][8])
print('\nCPU with 60 clocks of other work in each job, 360: clocks a job, of these held')
for c, m in sorted(T['think'].items()):
    if c >= 2000: print(c, m[6], m[7])
for n in 'direct', 'batch', 'scene', 'cpu', 'cpu0':
    try: print(n, *re.findall(r'^CASE [089]... .*|^CASE 0 .*|^CPU.*', open(f'{d}/{n}_{b_}.log').read(), re.M), sep='\n')
    except OSError: pass
