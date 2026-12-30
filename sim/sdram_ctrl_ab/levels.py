#!/usr/bin/env python3
"""Longest path, in LUTs and MUXF7/8, from sdram_ctrl's chipset inputs to each register (yosys JSON netlist)."""
import collections, functools, json, re, sys
sys.setrecursionlimit(100000)
START = ('chipAddr', 'chipL', 'chipU', 'chipL2', 'chipU2', 'chipRW', 'chip_dma')
PINS = ('sdaddr', 'ba', 'sd_cmd', 'dqm')
m = json.load(open(sys.argv[1]))['modules']['sdram_ctrl']
COMB = re.compile(r'LUT\d$|MUXF[78]$|CARRY4$|INV$|IBUF$')
drv = {}
for name, c in m['cells'].items():
    if COMB.match(c['type']):
        ins = [b for p, bits in c['connections'].items() if c['port_directions'][p] == 'input' for b in bits]
        for p, bits in c['connections'].items():
            if c['port_directions'][p] == 'output':
                for b in bits: drv[b] = (0 if c['type'] in ('INV', 'IBUF') else 1, ins)
start = {b: p for p in START for b in m['netnames'].get(p, {'bits': []})['bits']}
if any(c['type'] == 'lv_late' for c in m['cells'].values()):    # levels.sh's boxes, one per input bit
    start = {c['connections']['q'][0]: 'chip' for c in m['cells'].values() if c['type'] == 'lv_late'}
    order = ['chip_dma', 'chipRW', 'chipU2', 'chipL2', 'chipU', 'chipL'] + ['chipAddr'] * 23
    for n, c in m['cells'].items():
        if c['type'] == 'lv_late': start[c['connections']['q'][0]] = order[int(re.search(r'\[(\d+)\]$', n)[1])]
@functools.lru_cache(None)
def depth(b, group):
    if b in start: return 0 if start[b] in group else None
    if b not in drv: return None
    w, ins = drv[b]
    d = [x for x in (depth(i, group) for i in ins) if x is not None]
    return max(d) + w if d else None
@functools.lru_cache(None)
def regdepth(b):        # from clk_114 registers and the other ports
    if b in start or isinstance(b, str): return None
    if b not in drv: return 0
    d = [x for x in map(regdepth, drv[b][1]) if x is not None]
    return max(d) + drv[b][0] if d else None
net = {b: n for n, v in m['netnames'].items() if not v.get('hide_name') for b in v['bits']}
for c in m['cells'].values():     # an output register is known by its pad's name
    if c['type'] in ('OBUF', 'IOBUF'):
        i, o = c['connections']['I'][0], c['connections'].get('O' if c['type'] == 'OBUF' else 'IO')[0]
        if o in net: net[i] = net[o]
ADDR, REQ = START[:5], START[5:]
res = collections.defaultdict(lambda: [-1, -1, -1])
for name, c in m['cells'].items():
    if not c['type'].startswith('FD'): continue
    reg = re.sub(r'\[.*', '', net.get(c['connections']['Q'][0], name))
    if reg in ('sd_cs', 'sd_ras', 'sd_cas', 'sd_we'): reg = 'sd_cmd'
    for p in ('D', 'CE', 'R', 'S'):
        for b in c['connections'].get(p, []):
            for k, d in enumerate((depth(b, ADDR), depth(b, REQ), regdepth(b))):
                if d is not None: res[reg][k] = max(res[reg][k], d)
hit = {r: v for r, v in res.items() if max(v[:2]) >= 0}
assert hit
f = lambda d: '-' if d < 0 else str(d)
print('%-22s %18s %16s %14s' % ('register', 'chipAddr/bytes', 'chip_dma/chipRW', 'clk_114 regs'))
for r, v in sorted(hit.items(), key=lambda x: (x[0] not in PINS, -max(x[1][:2]), x[0])):
    print('%-22s %18s %16s %14s' % (('* ' if r in PINS else '  ') + r, *map(f, v)))
t = collections.Counter(re.sub(r'\d.*', '', c['type']) for c in m['cells'].values())
top = lambda k, regs: max(res[r][k] for r in regs)
pins = [r for r in PINS if r in res]
print('LEVELS pins addr %d req %d; all addr %d req %d; pins from clk_114 registers %d; LUTs %d, MUXF %d, FF %d' % (
    top(0, pins), top(1, pins), top(0, hit), top(1, hit), top(2, pins), t['LUT'], t['MUXF'], t['FDRE'] + t['FDSE'] + t['FDCE'] + t['FDPE']))
