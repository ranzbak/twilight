#!/usr/bin/env bash
# Plumbing test for RtgBench, run under vamos (amitools, python3.10 only here).
#
# vamos has no graphics, no Picasso96 and no timer.device.  RtgBench built with
# -DVAMOS skips the screen and the timer; each test reports a synthetic op
# count, tick count and counter differences instead.  This checks:
#   * ReadArgs: the options are understood, bad values are refused (rc 10)
#   * the passes: engine, software, CPU; ACCEL and SOFT alone
#   * every number printed (ops/s, MB/s, seconds, the counters) against a
#     Python model of the 64-bit arithmetic
# It does NOT check the drawing or the timing: only the board can (README.md).
#
#   INC_ASM=<NDK include_i> ./test_rtgbench.sh
set -u
cd "$(dirname "$0")"
INC_ASM=${INC_ASM:-$HOME/NDK_3.9/Include/include_i/}
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
vasmm68k_mot -quiet -m68040 -Fhunkexe -kick1hunks -nosym -DVAMOS=1 -I "$INC_ASM" \
  -o "$TMP/RtgBench" RtgBench.asm || { echo "test_rtgbench: FAIL (assembly)"; exit 1; }

run() {   # run <name> <args...>: output in $TMP/<name>.out, rc in $TMP/<name>.rc
  local name=$1; shift
  (cd "$TMP" && timeout 120 python3.10 -c "from amitools.tools.vamos import main; import sys; sys.argv=['vamos','--vols-base-dir','vols','-C','68040','RtgBench']+sys.argv[1:]; sys.exit(main())" "$@" >"$name.out" 2>&1; echo $? >"$name.rc")
}
run both
run accel ACCEL
run soft SOFT
run mode MODEID=0x5002100A
run baddepth DEPTH=7
run badsecs SECS=0
run badmode MODEID=xyz

python3.10 - "$TMP" <<'EOF'
import re, sys
tmp = sys.argv[1]
fail = []
def out(n): return open(f"{tmp}/{n}.out").read()
def rc(n): return int(open(f"{tmp}/{n}.rc").read())

GFX = [("RectFill 16x16", 256), ("RectFill 64x64", 4096), ("RectFill 256x256", 65536),
       ("RectFill 640x480", 307200), ("ScrollRaster 640x480 dy=1", 307200),
       ("ScrollRaster 640x480 dx=8", 307200), ("BltBitMap 256x256", 65536)]
CPU = [("CPU write 640x480", 307200), ("CPU read 640x480", 307200)]
E = 709379

def expect(tests):
    lines = []
    for k, (name, pix) in enumerate(tests, 1):
        ops, ticks = 1000 + 37 * k, E + 1234 * k
        r = ops * 100 * E // ticks
        mb = pix * r // 1000000
        s = ticks * 100 // E
        lines.append("%-26s %6d.%02d ops/s %4d.%02d MB/s  (%d ops in %d.%02d s)"
                     % (name, r // 100, r % 100, mb // 100, mb % 100, ops, s // 100, s % 100))
        d = [100 * k + i for i in range(18)]
        lines.append("   calls/engine: FillRect %d/%d InvertRect %d/%d BlitRect %d/%d"
                     " NoMask %d/%d; WaitBlitter %d, busy polls %d" % tuple(d[:10]))
        lines.append("   push: CPUSHA %d, CPUSHL lines %d; software because of: switch %d"
                     " mask %d format %d small %d wide %d vram %d" % tuple(d[10:]))
    return lines

def check(name, tests, passes):
    o = out(name)
    if rc(name) != 0: fail.append(f"{name}: rc {rc(name)}")
    got = [l for l in o.splitlines() if l.startswith(("RectFill", "Scroll", "Blt", "CPU", "   "))]
    exp = expect(tests)
    if got != exp:
        for g, e in zip(got + ["<none>"] * len(exp), exp):
            if g != e:
                fail.append(f"{name}: got  {g!r}\n      want {e!r}"); break
    p = [l for l in o.splitlines() if l.startswith("-- ")]
    if p != passes: fail.append(f"{name}: passes {p}")
    if "mode $50021000 640x480, 1 byte(s) a pixel" not in o: fail.append(f"{name}: header")

ENG, SOFT, CPUP = ("-- engine", "-- software (every hook to Picasso96's own routine)",
                   "-- CPU alone, inside p96LockBitMap")
check("both", GFX + GFX + CPU, [ENG, SOFT, CPUP])
check("accel", GFX + CPU, [ENG, CPUP])
check("soft", GFX + CPU, [SOFT, CPUP])
if "mode $5002100a 640x480" not in out("mode").lower(): fail.append("mode: MODEID not taken")
for n, msg in (("baddepth", "DEPTH must be"), ("badsecs", "SECS must be"), ("badmode", "MODEID must be")):
    if rc(n) != 10 or msg not in out(n): fail.append(f"{n}: rc {rc(n)} {out(n)[:200]!r}")

if fail:
    print("test_rtgbench: FAIL"); print("\n".join(fail)); sys.exit(1)
print("test_rtgbench: PASS (7 runs, %d report lines checked)" % (3 * (2 * 7 + 2 + 7 + 2 + 7 + 2)))
EOF
