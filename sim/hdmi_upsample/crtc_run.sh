#!/bin/bash
# sim/hdmi_upsample: R9, the RTG card's own raster (rtl/rtg/rtg_crtc.v,
# findings/rtg-review/r9-crtc.md) into the HDMI scaler (tb_crt_frame +crtc:
# the CRTC RTL with minimig_virtual_top.v's RTG path copied around it, the
# registers as minimig.card SetCrtc writes them).
#
#   mN       every mode of amiga_sw/rtg/Picasso96Settings.txt (N its line),
#            ON at input field 1, HD frames 10..11.  The genlock: every HD
#            frame from 6 on ends at an RTG frame end, one length (+-1 line)
#            -- printed, "CEA" when it is 750 +-1 --, one 5-line vsync each
#            (no fault); the writer measures the mode's W x H every frame
#            from the third (the raster's active area is exactly the
#            mode's) and stores every coded pixel once, in order ("wr
#            check"); the ring
#            (lag 2..D-1, D 64 / 32 / 16; every word the wanted line's).
#            1280x720 modes also 1:1 (rtg_check.py on frames 10, 11).
#   dx2 dup0 MUTANTS: m19 with a wrong offset (2) expected, m7 with every even
#            pixel expected twice: must FAIL the wr check
#   stb1 stb15 MUTANTS: m19 (1 clk_114 a pixel) and m7 (1.5) with the CLUT
#            modes' strobe a clock early (+oldstb, as until 2026-12-30: one
#            pixel right; half the pixels lost): must FAIL the wr check
#            A mode whose frame is not 750 +- 1 HD lines (the 15 untuned
#            ones, sim/rtg_crtc/frames.py --table) reports its failures
#            as xfail: wrong on HDMI before R9 too, until it is retuned.
#   pN       the modes narrower than 640 or lower than 480 (the lores and
#            small modes, findings/rtg-review/lores-modes.md) and every CLUT mode but m13 (1:1 above): mode N's raster with
#            the native scaler's cols pattern as the picture (nat_model.py
#            pattern rtgWxH): HD frame 10 = nat_model.py's (square pixels
#            filling the height, centred) within +-1 code, nat_check.py
#            (a)..(d), the ring
#   lo312 lo31   MUTANTS: 320x240 HiColor at 16.2 MHz in a PAL-like 1038 x
#            313 (15.6 kHz) and a 31 kHz 574 x 565 frame, both 750 HD
#            lines: the genlock band clamps the scale (720 (q - d) > 58
#            lines), the picture is not 960x720: must FAIL the pN checks
#   sw       an RTG-to-RTG mode change, the driver's order (SetGC, no ON
#            change): 1280x720 HiColor (ON at field 4) -> 640x480 HiColor
#            (field 12) -> back (field 20): per switch at most 3 HD frames
#            of another length, then steady (scl_check.py switch), HD
#            frames 28, 29 1:1 (rtg_check.py), the ring
#   off      Workbench (PAL) -> RTG 1280x720 (field 4) -> off (field 12):
#            HD frames 22..25 = leg pal's (the chipset's picture, by its
#            pixel hash): the chipset picture comes back as it was
#   pal      the same frame with the CRTC never on (off's reference)
#   nomux    MUTANT: m10's mode with the chipset's syncs and the CRTC's
#            picture (no input mux): must FAIL (the writer's W x H, the
#            1:1 picture)
# Usage: crtc_run.sh [leg ...] (default all).  Logs: build/crtc/.  At most
# CRTC_JOBS simulations at a time (default 1: the machine's limit is two);
# SIM: a prefix for each (default nice -n 19; e.g. a flock slot lock).
# EAGA=1: the driver's modes on EAGA's raster (rtl/eaga/eaga_raster.v), logs in build/crtc_eaga/.
set -e
cd "$(dirname "$0")"
./crt_build.sh > /dev/null
B=build/crtc${EAGA:+_eaga}
mkdir -p $B
declare -A ARGS INFO
# the modes: P96 ModeInfo -> plusargs (the control word as ResolvePixelClock
# picks it), and "W H D 1to1" for the checks
while IFS='|' read -r n w h a i; do
	ARGS[m$n]="+crtc $a +crtcon=1 +first=10 +frames=2"
	INFO[m$n]="$w $h $i"
	[ "$w$h" = 1280720 ] && ARGS[m$n]="${ARGS[m$n]} +out=$B/m$n"
	read d _ xf t <<< "$i"
	[ "$w$h" != 1280720 ] && [ "$w" -lt 640 -o "$h" -lt 480 -o "${a/cw=8/}" != "$a" ] && { ARGS[p$n]="+crtc $a +crtcon=1 +first=10 +frames=1 +rtgimg=build/nat_rtg${w}x$h.hex +out=$B/p$n"; INFO[p$n]="$w $h $d $xf $t"; }
done < <(python3 - ../../amiga_sw/rtg/Picasso96Settings.txt <<'PY'
import re, sys
n = 0
for l in open(sys.argv[1]):
    if not l.strip().startswith('mode '):
        continue
    m = {k: int(v, 0) for k, v in re.findall(r'(\w+)=(-?\w+)', l)}
    clut = m['depth'] == 8
    pw = round((2 if clut else 1) * 113440000 / m['pixelclock']) - 1
    cw = (0x8000 if clut else 0) | pw
    w = m['width']
    d = 64 if w <= 512 else 32 if w <= 1024 else 16
    print(n, w, m['height'],
          '+p96w=%d +p96h=%d +p96ht=%d +p96hss=%d +p96hsz=%d +p96vt=%d +p96vss=%d +p96vsz=%d +p96cw=%x' % (
              w, m['height'], m['htotal'], m['hsyncstart'], m['hsyncsize'], m['vtotal'],
              m['vsyncstart'], m['vsyncsize'], cw),
          # off: the frame is not 750 +- 1 HD lines (sim/rtg_crtc/frames.py --table),
          # the mode is not shown right until it is retuned: its failures are xfail
          '%d 0 %d %d' % (d, abs((m['htotal'] * (pw + 1) * (1 if clut else 2) // 2 * (m['vtotal'] - 1)) * 750 / 2266516 - 750) > 1,
          m['htotal'] * (pw + 1) * (1 if clut else 2) // 2),   # clk_114 a line
          sep='|')
    n += 1
PY
)
MODES=$(for k in "${!INFO[@]}"; do echo $k; done | sort -V | tr '\n' ' ')
for k in $MODES; do [[ $k == p* ]] && { read w h _ <<< "${INFO[$k]}"; python3 nat_model.py pattern rtg${w}x$h build/nat_rtg${w}x$h.hex; }; done
[ -f build/nat_rtg320x240.hex ] || python3 nat_model.py pattern rtg320x240 build/nat_rtg320x240.hex
LO="+crtc +p96w=320 +p96h=240 +p96hss=16 +p96hsz=64 +p96vss=12 +p96vsz=5 +p96cw=6 +crtcon=1 +first=10 +frames=1 +rtgimg=build/nat_rtg320x240.hex"
ARGS[lo312]="$LO +p96ht=1038 +p96vt=313 +out=$B/lo312"
ARGS[lo31]="$LO +p96ht=574 +p96vt=565 +out=$B/lo31"
ARGS[sw]="+crtc +crtcon=4 +crtcsw=12 +first=28 +frames=2 +out=$B/sw"
ARGS[off]="+crtc +crtcon=4 +crtcoff=12 +first=22 +frames=4"
ARGS[pal]="+crtc +crtcon=1000 +first=22 +frames=4"
ARGS[nomux]="+crtc +crtcnomux +crtcon=1 +first=10 +frames=2 +out=$B/nomux"
ARGS[dx2]="${ARGS[m19]} +wrdx=2"
ARGS[dup0]="${ARGS[m7]} +wrdup=1"
ARGS[stb1]="${ARGS[m19]} +oldstb"
ARGS[stb15]="${ARGS[m7]} +oldstb"
ALL="$MODES sw off pal nomux dx2 dup0 stb1 stb15 lo312 lo31"
legs=("$@"); [ ${#legs[@]} -eq 0 ] && legs=($ALL)
[[ " ${legs[*]} " == *" off "* && " ${legs[*]} " != *" pal "* ]] && legs+=(pal)
for l in "${legs[@]}"; do [ -n "${ARGS[$l]}" ] && echo "$l ${ARGS[$l]}"; done | \
	xargs -P ${CRTC_JOBS:-1} -L 1 bash -c 'l=$0; ${SIM:-nice -n 19} build/tb_crt_frame${EAGA:+_eaga}/Vtb "$@" > '"$B"'/$l.log 2>&1 || echo "$l: simulation failed"'
fail=0
pass() { echo "  pass  $1"; }
bad()  { if [ "${xf:-0}" = 1 ]; then echo "  xfail $1 (off 50 Hz)"; else echo "  FAIL  $1"; fail=1; fi; }
# genlock: HD frames from 6 on, one length +-1, ending at RTG frame ends
genlock() {
	python3 - "$1" <<'PY'
import re, sys
f = {int(m[1]): int(m[2]) for m in (re.match(r'hd frame (\d+): (\d+) lines', l) for l in open(sys.argv[1])) if m}
L = [f[k] for k in sorted(f) if k >= 6]
if len(L) < 4:
    print('only %d HD frames from 6 on' % len(L)); sys.exit(1)
ok = max(L) - min(L) <= 1
print('HD frames 6..%d: %s lines%s' % (max(f), ' '.join(map(str, L)),
      ' (CEA 750 +-1)' if all(abs(x - 750) <= 1 for x in L) else ''))
sys.exit(0 if ok else 1)
PY
}
for l in "${legs[@]}"; do
	log=$B/$l.log; xf=0
	case $l in
	m*)
		read w h d dx xf _ <<< "${INFO[$l]}"
		m=$(genlock $log) && pass "$l ${w}x$h: $m" || bad "$l ${w}x$h: $m"
		m=$(grep '^vsync check' $log); [[ $m =~ \ 0\ faults$ ]] && pass "$l: $m" || bad "$l: $m"
		m=$(grep '^wr frame:' $log | tail -n +3 | sort | uniq -c | tr -s ' ' | tr '\n' ';')
		[ "$(grep '^wr frame:' $log | tail -n +3 | grep -vc "W $w top .* H $h band")" = 0 ] && pass "$l: $m" || bad "$l: writer frames: $m"
		m=$(grep '^wr check:' $log); [[ $m =~ ^wr\ check:\ [1-9][0-9]*\ writes,\ 0\ bad$ ]] && pass "$l: $m" || bad "$l: $m"
		m=$(python3 scl_check.py ring $log 8 2 $((d - 1))) && pass "$l: ring $m" || bad "$l: ring $m"
		if [ "$w$h" = 1280720 ]; then
			m=$(python3 rtg_check.py 1280 $dx 1 $B/$l 10 11) && pass "$l: $m" || bad "$l: $m"
		fi
		;;
	p[0-9]*)
		read w h d xf t <<< "${INFO[$l]}"
		m=$(python3 nat_model.py compare rtg${w}x${h}_t$t sharp cols $B/${l}_10.hex) && pass "$l ${w}x$h: $m" || bad "$l ${w}x$h: $m"
		m=$(python3 nat_check.py rtg${w}x${h}_t$t sharp $B/${l}_10.hex) && pass "$l: nat_check $(echo "$m" | tail -1 | sed 's/^ *//')" \
			|| bad "$l: nat_check $m"
		m=$(python3 scl_check.py ring $log 8 2 $((d - 1))) && pass "$l: ring $m" || bad "$l: ring $m"
		m=$(grep '^vsync check' $log); [[ $m =~ \ 0\ faults$ ]] && pass "$l: $m" || bad "$l: $m"
		python3 -c "import nat_check as C, sys; from PIL import Image; Image.fromarray(C.load(sys.argv[1])).save(sys.argv[2])" \
			$B/${l}_10.hex $B/$l.png
		;;
	lo*)
		# the mutant must fail the pN picture checks: report what caught it
		c=0; why=""
		m=$(python3 nat_model.py compare rtg320x240 sharp cols $B/${l}_10.hex) || { c=$((c + 1)); why="$why compare: $(echo "$m" | tail -1);"; }
		m=$(python3 nat_check.py rtg320x240 sharp $B/${l}_10.hex) || { c=$((c + 1)); why="$why nat_check: $(echo "$m" | grep -m2 -i 'fail' | tr '\n' ' ');"; }
		[ $c -gt 0 ] && pass "$l: the mutant fails $c of 2 picture checks ($(grep '^wr frame:' $log | tail -1);$why)" \
			|| bad "$l: the mutant passed the picture checks"
		python3 -c "import nat_check as C, sys; from PIL import Image; Image.fromarray(C.load(sys.argv[1])).save(sys.argv[2])" \
			$B/${l}_10.hex $B/$l.png
		;;
	sw)
		m=$(python3 scl_check.py switch $log 3) && pass "$l: $(echo "$m" | tr '\n' ' ')" || bad "$l: $(echo "$m" | tr '\n' ' ')"
		m=$(python3 rtg_check.py 1280 0 1 $B/$l 28 29) && pass "$l: $m" || bad "$l: $m"
		m=$(python3 scl_check.py ring $log 24 2 15) && pass "$l: ring $m" || bad "$l: ring $m"
		m=$(grep '^vsync check' $log); [[ $m =~ \ 0\ faults$ ]] && pass "$l: $m" || bad "$l: $m"
		;;
	off)
		m=$(python3 - $log $B/pal.log <<'PY'
import re, sys
def pics(fn):
    return {int(m[1]): m[2] for m in (re.match(r'pic (\d+): (\w+)', l) for l in open(fn)) if m}
a, b = pics(sys.argv[1]), pics(sys.argv[2])
ref = {b[k] for k in range(22, 26)}
got = [a.get(k) for k in range(22, 26)]
ok = len(ref) == 1 and all(g in ref for g in got)
print('HD frames 22..25 %s the chipset picture (pal: %s)' % ('are' if ok else 'are NOT', ' '.join(sorted(ref))))
sys.exit(0 if ok else 1)
PY
) && pass "$l: $m" || bad "$l: $m"
		m=$(grep '^vsync check' $log); [[ $m =~ \ 0\ faults$ ]] && pass "$l: $m" || bad "$l: $m"
		;;
	pal)
		m=$(grep '^vsync check' $log); [[ $m =~ \ 0\ faults$ ]] && pass "$l: $m" || bad "$l: $m"
		;;
	dx2|dup0|stb*)
		m=$(grep '^wr check:' $log); [[ $m =~ ^wr\ check:\ [1-9][0-9]*\ writes,\ [1-9][0-9]*\ bad$ ]] && pass "$l: the mutant fails ($m)" || bad "$l: the mutant passed ($m)"
		;;
	nomux)
		# the mutant must fail the mode checks: report what caught it
		c=0
		[ "$(grep '^wr frame:' $log | tail -n +3 | grep -vc 'W 1280 top .* H 720 band')" = 0 ] || c=$((c + 1))
		python3 rtg_check.py 1280 0 1 $B/$l 10 11 > /dev/null || c=$((c + 1))
		[ $c -gt 0 ] && pass "$l: the mutant fails $c of 2 checks ($(grep '^wr frame:' $log | tail -1))" \
			|| bad "$l: the mutant (no sync mux) passed"
		;;
	esac
done
[ $fail -eq 0 ] && echo "ALL TESTS PASSED" || { echo "FAILURES"; exit 1; }
