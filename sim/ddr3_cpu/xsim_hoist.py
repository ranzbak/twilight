#!/usr/bin/env python3
"""xsim_hoist.py <dir> -- the faster core's use-before-declaration, for xsim.

xsim (2023.2) turns an identifier used in a port connection or expression
before its declaration into an implicit ONE-BIT net, and then keeps that net
over the later `logic [31:0] x;` ("VRFC 10-2938 'x' is already implicitly
declared").  Verilator and Vivado synthesis resolve the later declaration.
In the faster core that made decode's `push` a z (no instruction ever left
the decoder: sim/ddr3_cpu FASTER legs fetched forever and retired nothing)
and truncated 32-bit nets such as ex_latch and iw_va to one bit.

This moves each such declaration line to just after the module's port list,
in the run directory's copy only (run.sh, FASTER=1).  `wire x = expr;`
becomes a declaration up there and an `assign` where it was.  Every name in
NAMES must be found, so a moved line in a new core version fails loudly.

It first refuses a continuous assignment (`assign`, `wire x = expr`) that
calls a module function reading module signals: xsim does not evaluate it
again when only those signals change (the LRM's operands are the call's
arguments), so it keeps a stale value -- AG's operand read D0 as 0 in the
pattern program (findings/rtg-review/dual-issue-bug.md).  Synthesis and
Verilator are not affected; the core writes such logic as always_comb.
"""
import glob
import re
import sys

NAMES = {
    'ap68040.sv': ['lk_abandon', 'iw_req', 'iw_va', 'ic_inv', 'ic_inv_scope', 'ic_inv_pa',
                   'iatc_flush_all', 'iatc_flush_la', 'iatc_wr', 'iatc_wla', 'iatc_went',
                   'ras_rv', 'ras_rtp', 'ras_rn', 'ras_rgh', 'dbg_f', 'dbg_d'],
    'ap68040_decode.sv': ['bw_we', 'bw_wa', 'bw_wd', 'push'],
    'ap68040_fpif.sv': ['n_class', 'n_opm'],
    'ap68040_backend.sv': ['ex_latch'],
}

def fn_globals(d):
    """continuous assignments calling a module function that reads module signals"""
    out = []
    for p in sorted(glob.glob(d + '/*.sv')):
        s = re.sub(r'//[^\n]*', '', re.sub(r'/\*.*?\*/', '', open(p).read(), flags=re.S))
        fre = re.compile(r'\bfunction\s+(?:automatic\s+)?[^;(]*?(\w+)\s*\(([^)]*)\)\s*;(.*?)\bendfunction', re.S)
        outside = fre.sub('', s)
        names = set()
        for m in re.finditer(r'^\s*(?:logic|wire|reg|\w+_t)\b(?:\s*\[[^\]]*\])*\s+([^;=]+?)\s*[=;]', outside, re.M):
            names |= {re.sub(r'\[.*', '', n).strip() for n in m.group(1).split(',')}
        rd = {}
        for m in fre.finditer(s):
            fn, args, body = m.groups()
            loc = {re.sub(r'\[[^\]]*\]', ' ', a).split()[-1] for a in args.split(',') if a.strip()}
            loc |= set(re.findall(r'^\s*(?:logic|bit|int|integer|\w+_t)\b(?:\s*\[[^\]]*\])*\s+(\w+)', body, re.M))
            rd[fn] = (set(re.findall(r'(?<![.\w])([A-Za-z_]\w*)', body)) & names) - loc, body
        g = {f for f, (r, _) in rd.items() if r}
        while True:   # ... or calling one that does
            n = {f for f, (_, b) in rd.items() if f not in g and any(re.search(r'\b%s\s*\(' % h, b) for h in g)}
            if not n:
                break
            g |= n
        for x in [t.strip() for t in outside.split(';') if re.match(r'\s*(assign|wire)\b', t)]:
            c = sorted(f for f in g if re.search(r'\b%s\s*\(' % f, x))
            if c:
                out.append(f"{p.split('/')[-1]}: {' '.join(x.split())[:90]} ({', '.join(c)})")
    return out


d = sys.argv[1]
bad = fn_globals(d)
if bad:
    sys.exit('xsim_hoist: continuous assignments xsim keeps stale (make them always_comb):\n  ' + '\n  '.join(bad))
for f, names in NAMES.items():
    p = f'{d}/{f}'
    lines = open(p).read().split('\n')
    end = next(i for i, l in enumerate(lines) if l.startswith(');'))
    hoist = []
    for n in names:
        if any(re.search(r'\b' + n + r'\b', h) for h in hoist):
            continue                      # (on a line already moved)
        pat = re.compile(r'^\s*(logic|wire|\w+_t)\b[^;=]*\b' + n + r'\b[^;]*;')
        k = next((i for i in range(end + 1, len(lines)) if pat.match(lines[i])), None)
        if k is None:
            sys.exit(f'xsim_hoist: {f}: no declaration of {n}')
        l = lines[k]
        m = re.match(r'^(\s*)wire\s+(\[[^\]]*\]\s*)?' + n + r'\s*=\s*(.*);\s*$', l)
        if m:
            hoist.append(f'wire {m.group(2) or ""}{n};')
            lines[k] = f'{m.group(1)}assign {n} = {m.group(3)};'
        elif '=' not in l:
            hoist.append(l.strip())
            lines[k] = ''
        else:
            sys.exit(f'xsim_hoist: {f}: cannot hoist: {l}')
    lines[end + 1:end + 1] = ['// (xsim_hoist.py)'] + hoist
    open(p, 'w').write('\n'.join(lines))
    print(f'xsim_hoist: {f}: {len(names)} names')
