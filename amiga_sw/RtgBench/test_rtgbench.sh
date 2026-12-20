#!/usr/bin/env bash
# Plumbing test for RtgBench, run under vamos (amitools, python3.10 only here).
#
# vamos has no graphics, no Picasso96 and no timer.device.  RtgBench built with
# -DVAMOS skips the screen and the timer; each test reports a synthetic op
# count, tick count and counter differences instead, from a fake card block:
# minimig.card 0.5 (layout 2, tunables), or 0.4 with -DFAKEV1.  This checks:
#   * ReadArgs: the options are understood, bad values are refused (rc 10)
#   * the passes for each card and option (0.5: the A/B passes too)
#   * every number printed (ops/s, MB/s, seconds, the counters, the raw
#     costs, the summary's us an op) against a Python model of the 64-bit
#     arithmetic
# It does NOT check the drawing or the timing: only the board can (README.md).
#
#   INC_ASM=<NDK include_i> ./test_rtgbench.sh
set -u
cd "$(dirname "$0")"
INC_ASM=${INC_ASM:-$HOME/NDK_3.9/Include/include_i/}
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
for v in RtgBench:"" RtgBench1:"-DFAKEV1=1"; do
  vasmm68k_mot -quiet -m68040 -Fhunkexe -kick1hunks -nosym -DVAMOS=1 ${v#*:} -I "$INC_ASM" \
    -o "$TMP/${v%%:*}" RtgBench.asm || { echo "test_rtgbench: FAIL (assembly)"; exit 1; }
done

run() {   # run <binary> <name> <args...>: output in $TMP/<name>.out, rc in $TMP/<name>.rc
  local bin=$1 name=$2; shift 2
  (cd "$TMP" && timeout 120 python3.10 -c "from amitools.tools.vamos import main; import sys; sys.argv=['vamos','--vols-base-dir','vols','-C','68040',sys.argv[1]]+sys.argv[2:]; sys.exit(main())" "$bin" "$@" >"$name.out" 2>&1; echo $? >"$name.rc")
}
run RtgBench1 both
run RtgBench1 accel ACCEL
run RtgBench1 soft SOFT
run RtgBench both2
run RtgBench accel2 ACCEL
run RtgBench soft2 SOFT
run RtgBench old2 ACCEL OLDPUSH
run RtgBench mode MODEID=0x5002100A
run RtgBench baddepth DEPTH=7
run RtgBench badsecs SECS=0
run RtgBench badmode MODEID=xyz

python3.10 - "$TMP" <<'EOF'
import re, sys
tmp = sys.argv[1]
fail = []
def out(n): return open(f"{tmp}/{n}.out").read()
def rc(n): return int(open(f"{tmp}/{n}.rc").read())

GFX = [("RectFill 16x16", 256), ("RectFill 32x32", 1024), ("RectFill 64x64", 4096),
       ("RectFill 256x256", 65536), ("RectFill 640x480", 307200),
       ("ScrollRaster 640x480 dy=1", 307200), ("ScrollRaster 640x480 dx=8", 307200),
       ("BltBitMap 16x16", 256), ("BltBitMap 32x32", 1024), ("BltBitMap 64x64", 4096),
       ("BltBitMap 256x256", 65536)]
CPU = [("CPU write 640x480", 307200), ("CPU read 640x480", 307200)]
RAW = [("blitter register write", 20000), ("blitter status read", 20000),
       ("CPUSHL dc, one line", 8192), ("CPUSHA dc, clean cache", 1024), ("Supervisor() call", 4096)]
E = 709379
ENG, SOFT, CPUP = ("-- engine", "-- software (every hook to Picasso96's own routine)",
                   "-- CPU alone, inside p96LockBitMap")
OLD = "-- engine, push rule of 0.2 (OLDPUSH)"
REGS = "-- engine, 0.4's register path (every register written, the status always read)"
PA, PL = "-- engine, CPUSHA for every blit (PUSHMAX 0)", "-- engine, CPUSHL for every blit (PUSHMAX unlimited)"
NOMIN = "-- engine, no size limit (MINFILL 0, MINCOPY 0)"
RAWH, SUMH = "-- one access, timed over many under Forbid", "-- summary: us an op in each pass above"
COL = {ENG: "engine", OLD: "oldpush", SOFT: "software", REGS: "0.4regs", PA: "CPUSHA", PL: "CPUSHL", NOMIN: "nomin"}

def tick(k): return 1000 + 37 * k, E + 1234 * k            # synthetic ops, ticks of the k-th test

def expect(passes, v2):
    """passes: the gfx passes' headers in order -> every line RtgBench prints after the card lines"""
    lines, k, usop = [], 0, []
    def test(name, pix):
        nonlocal k
        k += 1
        ops, ticks = tick(k)
        r = ops * 100 * E // ticks
        mb = pix * r // 1000000
        sec = ticks * 100 // E
        lines.append("%-26s %6d.%02d ops/s %4d.%02d MB/s  (%d ops in %d.%02d s)"
                     % (name, r // 100, r % 100, mb // 100, mb % 100, ops, sec // 100, sec % 100))
        d = [100 * k + i for i in range(22 if v2 else 18)]
        lines.append("   calls/engine: FillRect %d/%d InvertRect %d/%d BlitRect %d/%d"
                     " NoMask %d/%d; WaitBlitter %d, busy polls %d" % tuple(d[:10]))
        lines.append("   push: CPUSHA %d, CPUSHL lines %d; software because of: switch %d"
                     " mask %d format %d small %d wide %d vram %d" % tuple(d[10:18]))
        if v2:
            lines.append("   BlitPattern %d/%d; blitter register writes %d, status reads skipped %d"
                         % tuple(d[18:22]))
        return (ticks * 10**6 // E) * 100 // ops
    for p in passes:
        lines.append(p)
        usop.append([test(n, x) for n, x in GFX])
    lines.append(CPUP)
    for n, x in CPU: test(n, x)
    if v2:
        lines.append(RAWH)
        for n, cnt in RAW:
            k += 1
            ticks = tick(k)[1]
            lines.append("%-26s %8d ns  (%d in %d E ticks)" % (n, ticks * 10**9 // E // cnt, cnt, ticks))
        lines.append(SUMH)
        lines.append("%-26s" % "test (us an op)" + "".join(" %9s" % COL[p] for p in passes))
        for i, (n, _) in enumerate(GFX):
            lines.append("%-26s" % n + "".join(" %6d.%02d" % (u[i] // 100, u[i] % 100) for u in usop))
    return lines

def check(name, passes, v2):
    o = out(name)
    if rc(name) != 0: fail.append(f"{name}: rc {rc(name)}")
    got = o.splitlines()
    got = got[next(i for i, l in enumerate(got) if l.startswith("-- ")):]
    exp = expect(passes, v2)
    if got != exp:
        for g, e in zip(got + ["<none>"] * len(exp), exp):
            if g != e:
                fail.append(f"{name}: got  {g!r}\n      want {e!r}"); break
        else:
            fail.append(f"{name}: {len(got)} lines, want {len(exp)}")
    if "mode $50021000 640x480, 1 byte(s) a pixel" not in o: fail.append(f"{name}: header")
    if v2 and "card tunables: MINFILL 768 MINCOPY 256 (bytes), PUSHMAX 192 (lines)" not in o:
        fail.append(f"{name}: tunables line")
    return len(exp)

n = 0
n += check("both", [ENG, SOFT], False)
n += check("accel", [ENG], False)
n += check("soft", [SOFT], False)
n += check("both2", [ENG, SOFT, REGS, PA, PL, NOMIN], True)
n += check("accel2", [ENG, REGS, PA, PL, NOMIN], True)
n += check("soft2", [SOFT], True)
n += check("old2", [OLD, REGS, PA, PL, NOMIN], True)
if "mode $5002100a 640x480" not in out("mode").lower(): fail.append("mode: MODEID not taken")
for nm, msg in (("baddepth", "DEPTH must be"), ("badsecs", "SECS must be"), ("badmode", "MODEID must be")):
    if rc(nm) != 10 or msg not in out(nm): fail.append(f"{nm}: rc {rc(nm)} {out(nm)[:200]!r}")

if fail:
    print("test_rtgbench: FAIL"); print("\n".join(fail)); sys.exit(1)
print("test_rtgbench: PASS (11 runs, %d report lines checked)" % n)
EOF
