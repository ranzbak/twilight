#!/usr/bin/env bash
# minimig.card's blitter hooks under vamos (amitools, python3.10), no board.
#
# card_test.asm includes the card's source (-DCARDTEST) and runs a list of
# hook calls (made here: fixed edge cases, then random fills, copies,
# inverts, NoMask copies and pattern fills, some repeated at another x), each
# followed by WaitBlitter as Picasso96 calls it, three times:
#   1. CTL_ALLREGS + CTL_PUSHFIRST: every register written at each start
#      (0.4), the cache push before the start (0.7): the reference;
#   2. the defaults: only the changed words (the register shadow), the push
#      deferred to WaitBlitter (0.8);
#   3. CTL_PUSHAFTER: the push right after the start, in the hook.
# Checked for every call:
#   * started or not, as a Python model of the hook's rules says (thresholds
#     from the source's EQUs, mask, minterm, format, alignment, WIDTH/HEIGHT
#     limits, BlitPattern's first period by Picasso96);
#   * the engine's registers after run 2 equal run 1's (the source and its
#     stride for copies, the pattern for fills);
#   * the cache push: CPUSHL lines as the model counts them, or one CPUSHA;
#     in the hook for runs 1 and 3, none there and one deferred push in
#     WaitBlitter for run 2 (test_hooks.sh checks the order and the lines);
#   * the calls of Picasso96's routine;
#   * runs 2 and 3 write fewer registers in total, never more than 11 a start.
# What it does NOT check: the pixels (no engine here), the status polls (the
# registers are memory), the real cache instructions (vamos is user mode).
#
#   INC_ASM=<NDK include_i> ./test_card.sh
set -u
cd "$(dirname "$0")"
INC_ASM=${INC_ASM:-$HOME/NDK_3.9/Include/include_i/}
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

python3 - "$TMP" ../minimig.card.asm <<'EOF'
import random, re, sys, json
tmp, src = sys.argv[1], open(sys.argv[2]).read()
eq = lambda n: int(re.search(r"^%s\s+EQU\s+(\d+)" % n, src, re.M).group(1))
T = dict(minfill=eq("BLT_MINFILL"), mincopy=eq("BLT_MINCOPY"), pushmax=eq("PUSH_MAXLINES"))
r = random.Random(5)
ops = []
def op(hook, d, bpr, off1=0, off2=0, pat=0):
    d = [v & 0xffffffff for v in d] + [0] * (8 - len(d))
    ops.append(dict(hook=hook, d=d, bpr=bpr, off1=off1, off2=off2, pat=pat))
# edge cases: empty, taller than HEIGHT, wider than WIDTH, odd stride, odd base
op(0, [0, 0, 0, 10, 5, 0xff, 0, 1], 640)
op(0, [0, 0, 1, 5000, 5, 0xff, 0, 1], 64)
op(0, [0, 0, 4100, 1, 5, 0xff, 0, 9], 16400)
op(0, [3, 2, 300, 40, 0x1234, 0xff, 0, 10], 1000, 0x108)
op(0, [3, 2, 300, 40, 0x1234, 0xff, 0, 10], 1000, 0x108)      # the same again
op(4, [5, 1, 64, 20, 0xff, 0, 0, 1], 640, pat=3 | 1 << 8)     # JAM2, 8 rows a period
FMTS = [(1, 1), (10, 2), (9, 4), (2, 3)]
for i in range(400):
    if ops and r.random() < 0.3:
        o = json.loads(json.dumps(ops[-1])); o["d"][0] = (o["d"][0] + r.randrange(1, 9)) & 0xffff
        ops.append(o); continue
    fmt, bpp = r.choice(FMTS)
    bpr = r.choice([640, 1000, 1280, 2560, 960, 1500]) // bpp * bpp
    off1, off2 = r.choice([0, 0x100, 0x104, 0x10a]), r.choice([0, 0x2000, 0x2006])
    hook = r.choice([0, 0, 1, 2, 2, 3, 4])
    maxw = bpr // bpp
    w = min(maxw, r.choice([1, 8, 16, 33, 64, 100, 200, maxw // 2]))
    h = r.choice([1, 2, 8, 16, 40, 100])
    x, y = r.randrange(0, maxw - w + 1), r.randrange(0, 40)
    mask = r.choice([0xff] * 6 + [0x0f])
    if hook == 0:
        op(0, [x, y, w, h, r.randrange(1 << 32), mask, 0, fmt], bpr, off1)
    elif hook == 1:
        op(1, [x, y, w, h, mask, 0, 0, fmt], bpr, off1)
    elif hook in (2, 3):
        sx, sy = r.randrange(0, maxw - w + 1), r.randrange(0, 40)
        m = mask if hook == 2 else r.choice([0xc] * 5 + [0x6])
        op(hook, [sx, sy, x, y, w, h, m, fmt], bpr, off1, off2)
    else:
        size, dm = r.choice([0, 1, 3, 4, 8, 9]), r.choice([1, 1, 1, 0, 3, 5])
        op(4, [x, y, w, h, mask, 0, 0, fmt], bpr, off1, pat=size | dm << 8)
with open(f"{tmp}/ops.i", "w") as f:
    for o in ops:
        f.write("\tdc.l\t%d,%s,%d,%d,%d,%d\n" % (o["hook"], ",".join("$%x" % v for v in o["d"]),
                                              o["bpr"], o["off1"], o["off2"], o["pat"]))
json.dump(dict(ops=ops, T=T), open(f"{tmp}/ops.json", "w"))
EOF

vasmm68k_mot -quiet -nowarn=1012 -m68040 -Fhunkexe -kick1hunks -nosym -no-opt -DCARDTEST=1 \
  -I "$TMP" -I .. -I "$INC_ASM" -o "$TMP/card_test" card_test.asm \
  || { echo "test_card: FAIL (assembly)"; exit 1; }
(cd "$TMP" && timeout 300 python3.10 -c "from amitools.tools.vamos import main; import sys; sys.argv=['vamos','-m','4096','-C','68040','card_test']; sys.exit(main())" >out 2>&1) \
  || { echo "test_card: FAIL (vamos)"; tail -20 "$TMP/out"; exit 1; }

python3 - "$TMP" <<'EOF'
import json, sys
tmp = sys.argv[1]
J = json.load(open(f"{tmp}/ops.json")); ops, T = J["ops"], J["T"]
rows = [l.split()[1:] for l in open(f"{tmp}/out") if l.startswith("op ")]
n = len(ops)
if len(rows) != 3 * n:
    print("test_card: FAIL: %d lines, want %d" % (len(rows), 3 * n)); sys.exit(1)
K = ["i", "started", "ctrl", "dst", "src", "dstr", "sstr", "w", "h", "pat", "pusha", "pushl", "writes", "soft",
     "hookpush", "batches"]
HEX = {"ctrl", "dst", "src", "pat"}
R = [{k: int(v, 16 if k in HEX else 10) for k, v in zip(K, r)} for r in rows]
ref, new, aft = R[:n], R[n:2 * n], R[2 * n:]
BPP = [0, 1, 3, 3, 2, 2, 4, 4, 4, 4, 2, 2, 2, 2, 0, 0]
fail = []

def copy_ok(wb, h, dst_inv=True):
    return 0 < wb <= 4080 and wb * h >= T["mincopy"] and wb * h > 0 and h <= 4095

def push(dst, wb, h, bpr):
    est = h * (((dst & 15) + wb + 15) // 16 + (1 if bpr & 15 else 0))
    if est > T["pushmax"]:
        return 1, 0
    return 0, sum((((dst + k * bpr) & 15) + wb + 15) // 16 for k in range(h))

def model(o):
    """-> (started, soft calls, (dst, wb, h) of the push) for one call"""
    d, bpr, hook = o["d"], o["bpr"], o["hook"]
    fmt = d[7]; bpp = BPP[fmt] if fmt < 16 else 0
    w16 = lambda v: v & 0xffff
    if hook == 0:
        x, y, w, h, mask = w16(d[0]), w16(d[1]), w16(d[2]), w16(d[3]), d[5] & 0xff
        if mask != 0xff or bpp in (0, 3): return 0, 1, None
        a, wb = o["off1"] + y * bpr + x * bpp, w * bpp
        if wb * h == 0 or wb * h < T["minfill"]: return 0, 1, None
        if (a | bpr) & (bpp - 1): return 0, 1, None
        if wb > 16383 or h > 4095: return 0, 1, None
        return 1, 0, (a, wb, h)
    if hook == 4:
        x, y, w, h, mask = w16(d[0]), w16(d[1]), w16(d[2]), w16(d[3]), d[4] & 0xff
        size, dm = o["pat"] & 0xff, (o["pat"] >> 8) & 0xff
        if mask != 0xff or dm & 3 != 1 or size > 8 or h <= (1 << size): return 0, 1, None
        p = 1 << size; wb = w * bpp
        if bpp == 0 or not copy_ok(wb, h - p): return 0, 2, None
        return 1, 1, (o["off1"] + (y + p) * bpr + x * bpp, wb, h - p)
    if hook == 1:
        x, y, w, h, mask = w16(d[0]), w16(d[1]), w16(d[2]), w16(d[3]), d[4] & 0xff
        sx, sy, ok = x, y, mask == 0xff
        doff = o["off1"]
    else:
        sx, sy, x, y, w, h = (w16(v) for v in d[:6])
        ok = (d[6] & 0xff) == (0xff if hook == 2 else 0xc)
        doff = o["off1"] if hook == 2 else o["off2"]
    wb = w * bpp
    if not ok or bpp == 0 or not copy_ok(wb, h): return 0, 1, None
    return 1, 0, (doff + y * bpr + x * bpp, wb, h)

skipped = 0
for i, (o, a, b, c) in enumerate(zip(ops, ref, new, aft)):
    st, soft, p = model(o)
    for run, x in (("ref", a), ("new", b), ("after", c)):
        if x["started"] != st or x["soft"] != soft:
            fail.append(f"op {i} {run}: started {x['started']} soft {x['soft']}, model {st} {soft}: {o}")
        pa, pl = push(p[0], p[1], p[2], o["bpr"]) if st else (0, 0)
        if (x["pusha"], x["pushl"]) != (pa, pl):
            fail.append(f"op {i} {run}: push {x['pusha']}/{x['pushl']}, model {pa}/{pl}: {o}")
        # where: in the hook (PUSHFIRST, PUSHAFTER) or in WaitBlitter (the default)
        inhook, batches = (0, st) if run == "new" else (pa + pl, 0 if run == "ref" else st)
        if (x["hookpush"], x["batches"]) != (inhook, batches):
            fail.append(f"op {i} {run}: pushed in the hook {x['hookpush']}, deferred pushes "
                        f"{x['batches']}, model {inhook} {batches}: {o}")
    if st:
        keys = ["ctrl", "dst", "dstr", "w", "h"] + (["src", "sstr"] if a["ctrl"] & 1 else ["pat"])
        for run, x in (("new", b), ("after", c)):
            bad = [k for k in keys if a[k] != x[k]]
            if bad: fail.append(f"op {i}: registers differ {bad}: ref {a} {run} {x}")
            if x["writes"] > 11 or x["writes"] < 1:
                fail.append(f"op {i}: writes {run} {x['writes']}")
        if a["writes"] != 11: fail.append(f"op {i}: writes ref {a['writes']}")
        skipped += a["writes"] - b["writes"]
    elif a["writes"] or b["writes"] or c["writes"]:
        fail.append(f"op {i}: writes without a start")
started = sum(x["started"] for x in new)
if skipped <= 0: fail.append("no register write was skipped")
if fail:
    print("test_card: FAIL"); print("\n".join(fail[:20])); sys.exit(1)
print("test_card: PASS (%d calls three times, %d started, %d of %d register writes skipped)"
      % (n, started, skipped, 11 * started))
EOF
