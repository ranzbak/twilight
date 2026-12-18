#!/bin/bash
# sim/hdmi_upsample: gates for the HDMI scaler (findings/scaler/plan.md).
#
#   rat*       chipset, Scaling sharp (cfg 1000) unless named: the ring
#              check (tb_crt_frame "the line-buffer ring": the reader never
#              reads a line the writer is writing, no line is overwritten
#              while an HD line reads it, the lag 2..15 lines -- in time:
#              >= 2 at an HD line's first read, < 16 at its last) over
#              four whole frames once VPOS has glided to its target, and the
#              geometry (scl_check.py geom: over the 720 rows DE shows, y
#              steps exactly 2/5 resp. 1/3 per HD line; row 0's centre at
#              source line 24.2 PAL / 22.1667 NTSC: the window 24..311 /
#              22..261 fills the height, Paul 2026-12-18, nat_model.py).
#              rat50 rat60: PAL, NTSC (the study's frame, scaler/mkframes.py)
#              also the window check (scl_check.py window: row 0 shows line
#              24 / 22, row 719 line 311 / 261, the picture lit from the
#              frame's first lit line to row 719: no letterbox, the last
#              line not cut), and HD frame 8 = nat_model.py's of the same
#              frame within +-1 code (as nat*; ratarea50 too); ratarea50:
#              Scaling area; ratlace50, ratlace60:
#              interlace -- the long field's rows half a line lower in the
#              source (the fields interleave); ratf60: PAL on the 60 Hz path
#              (3x, ring only); ratvp50/ratvm50/ratvp60/ratvm60: VPOS +64 /
#              -64 (the OSD's ends; the window moves by as many source
#              lines, the vsync lines inside it), ring and stepping
#   nat*       the RTL against the native-pixel scaler's model
#              (findings/hdmi/native-scaler-plan.md S2; nat_model.py compare)
#              on its cols pattern, HD frame 8: every pixel and channel
#              within +-1 code, and nat_check.py (a)..(d) on the RTL's
#              frame.  nat50s nat50a nat60s nat60a: chipset PAL / NTSC,
#              Scaling sharp / area
#   rtg*       RTG (tb_crt_frame +rtg720*: the Picasso96 mode 1280x720 at
#              56.72 MHz, 1504 x 754, vsync position 12; the source's pixel
#              timed as the RTL's, see tb_crt_frame "RTG source"; rtg_check.py
#              on HD frames 8, 9), and no vsync fault at the pins.  Shown 1:1:
#              every HD pixel is the source pixel (x - x0 - dx, y - y0), x0 =
#              (1280 - W) / 2, black outside the W columns (and HD column 0,
#              the generator's), every source line in exactly one HD row.
#              rtg720: 720p50 (the input brings 754 lines a frame, the HD
#              frame 750: the reader falls behind 4 lines a frame until the
#              write side's restart); rtg1024: 1024 wide, centred (32 lines
#              in the ring); rtg720c: 113.44 MHz, 2496 x 757, 720p60, a CLUT
#              mode: its pixel one clk_114 later than the 16-bit modes', past
#              the write's tap of 1 -- one pixel right (dx 1, pinned).  Each
#              also: the ring check (lag 2..15, rtg1024 ..31), the RTG path
#              in frames 8, 9 ("rtg path N"), the writer (tb_crt_frame "the
#              writer": every coded pixel stored once, in order, at its word;
#              the measured W x H).  wrrtgvs: 1280x720 with vsync inside
#              the active lines (+rtgvbp=-10): W 1280 measured every frame,
#              the count not saturating (plan A2)
#   unitlin    crt_post alone (tb_crt_post_unit): its linear path (vertical
#              and horizontal blend) = the bit-exact model (scl_check.py lin)
#   tables     the linear-light tables: decode -> MAC -> encode for every
#              code pair, phase, kernel, both ratios, bit-exact, against
#              the float model: max error 1 (scl_mkroms.py check)
#   natmodel   the native-pixel scaler's model (plan S0; nat_model.py): its
#              selftest (the vertical weights = crt_swrom.mem, the fixed
#              point = the float study model), and nat_check.py on its own
#              HD frames of the cols pattern -- chip50, chip60, rtg640
#              (960x720), rtg800 (960x720), Sharp and Area: (a) energy per
#              source column / line, (b) every one there, (c) monotonic at
#              the right positions, (d) centred.  Pictures in $B/nat_*.png
#
# Retired in S2 (plan S2): ring* (the line-rate ring), ratrows, lr*, lin_*
# (the line-rate picture they compare against is gone; nat* compare the RTL
# with the model instead), natold* (became nat*), rtg768 (an RTG mode not
# 1:1 has no geometry until S3).
# The golden frames (golden.sh check) are the other gate of every step.
# Usage: scaler_run.sh [leg ...] (default: all).  Logs: build/scaler/.
# SCALER_JOBS parallel simulations (default 2).
set -e
cd "$(dirname "$0")"
./crt_build.sh > /dev/null
B=build/scaler
mkdir -p $B
declare -A ARGS
FP="+frame=build/scaler_pal.hex"
FN="+ntsc +frame=build/scaler_ntsc.hex"
ARGS[rat50]="$FP +cfg=1000 +first=8 +frames=4 +out=$B/rat50"
ARGS[rat60]="$FN +cfg=1000 +first=8 +frames=4 +out=$B/rat60"
ARGS[ratarea50]="$FP +cfg=2000 +first=8 +frames=4 +out=$B/ratarea50"
ARGS[ratlace50]="$FP +lace +cfg=1000 +first=8 +frames=4 +out=$B/ratlace50"
ARGS[ratlace60]="$FN +lace +cfg=1000 +first=8 +frames=4 +out=$B/ratlace60"
ARGS[ratf60]="$FP +force60 +cfg=1000 +first=8 +frames=4"
ARGS[ratvp50]="$FP +cfg=1000 +voff=64 +first=24 +frames=3 +out=$B/ratvp50"
ARGS[ratvm50]="$FP +cfg=1000 +voff=-64 +first=24 +frames=3 +out=$B/ratvm50"
ARGS[ratvp60]="$FN +cfg=1000 +voff=64 +first=24 +frames=3 +out=$B/ratvp60"
ARGS[ratvm60]="$FN +cfg=1000 +voff=-64 +first=24 +frames=3 +out=$B/ratvm60"
for k in nat50s:chip50:1000 nat50a:chip50:2000 nat60s:chip60:1000 nat60a:chip60:2000; do
	IFS=: read l md c <<< "$k"
	n=""; [ $md = chip60 ] && n="+ntsc "
	ARGS[$l]="$n+frame=build/nat_$md.hex +cfg=$c +first=8 +frames=1 +out=$B/$l"
done
for k in rtg720:+rtg720 rtg1024:"+rtg720 +rtgw=1024" rtg720c:+rtg720c wrrtgvs:"+rtg720 +rtgvbp=-10"; do
	ARGS[${k%%:*}]="${k#*:} +first=8 +frames=2 +out=$B/${k%%:*}"
done
ALL="rat50 rat60 ratarea50 ratlace50 ratlace60 ratf60 ratvp50 ratvm50 ratvp60 ratvm60"
ALL="$ALL nat50s nat50a nat60s nat60a rtg720 rtg1024 rtg720c wrrtgvs tables unitlin natmodel"
legs=("$@"); [ ${#legs[@]} -eq 0 ] && legs=($ALL)
[ -f build/nat_chip50.hex ] || python3 nat_model.py pattern chip50 build/nat_chip50.hex
[ -f build/nat_chip60.hex ] || python3 nat_model.py pattern chip60 build/nat_chip60.hex
for l in "${legs[@]}"; do [ -n "${ARGS[$l]}" ] && echo "$l ${ARGS[$l]}"; done | \
	xargs -P ${SCALER_JOBS:-2} -L 1 bash -c 'l=$0; build/tb_crt_frame/Vtb "$@" > '"$B"'/$l.log 2>&1 || echo "$l: simulation failed"'
fail=0
pass() { echo "  pass  $1"; }
bad()  { echo "  FAIL  $1"; fail=1; }
for l in "${legs[@]}"; do
	case $l in
	ring*)
		first=$(echo "${ARGS[$l]}" | sed 's/.*+first=\([0-9]*\).*/\1/')
		m=$(python3 scl_check.py ring $B/$l.log $first 3 4 notime) && pass "$l: $m" || bad "$l: $m"
		;;
	rtg*|wrrtgvs)
		w=1280; dx=0; hi=15
		[ $l = rtg1024 ] && { w=1024; hi=31; }
		[ $l = rtg720c ] && dx=clut
		if [ $l != wrrtgvs ]; then
			m=$(python3 rtg_check.py $w $dx 1 $B/$l 8 9) && pass "$l: $m" || bad "$l: $m"
			m=$(python3 scl_check.py ring $B/$l.log 8 2 $hi) && pass "$l: ring $m" || bad "$l: ring $m"
			[ "$(grep -cE '^rtg path (8|9): rtg$' $B/$l.log)" = 2 ] && pass "$l: frames 8, 9 on the rtg path" \
				|| bad "$l: not on the rtg path: $(grep -E '^rtg path (8|9):' $B/$l.log | tr '\n' ' ')"
		fi
		# the writer: every coded pixel once, in order; W x H measured every frame from the third on
		m=$(grep '^wr check:' $B/$l.log); [[ $m =~ ^wr\ check:\ [1-9][0-9]*\ writes,\ 0\ bad$ ]] && pass "$l: $m" || bad "$l: $m"
		# (wrrtgvs: W only -- its source has 715 lines, rt_y 5..719, and the
		# restart inside the picture cuts one: the geometry of such a mode is S3's)
		h=" H 720"; [ $l = wrrtgvs ] && h=""
		m=$(grep '^wr frame:' $B/$l.log | tail -n +3 | sort | uniq -c | tr -s ' ' | tr '\n' ';')
		[ "$(grep '^wr frame:' $B/$l.log | tail -n +3 | grep -vc "W $w top .*$h stride")" = 0 ] && pass "$l: $m" || bad "$l: writer frames: $m"
		# the vsync check at the pins (tb_crt_frame.v): one 5-line pulse per HD frame
		grep -q '^vsync FAIL' $B/$l.log && bad "$l: $(grep -c '^vsync FAIL' $B/$l.log) vsync faults, first: $(grep -m1 '^vsync FAIL' $B/$l.log)"
		;;
	nat5*|nat6*)
		md=chip${l:3:2}; k=sharp; [ ${l: -1} = a ] && k=area
		m=$(python3 nat_model.py compare $md $k cols $B/${l}_8.hex) && pass "$l: $m" || bad "$l: $m"
		m=$(python3 nat_check.py $md $k $B/${l}_8.hex) && pass "$l: nat_check $(echo "$m" | tail -1 | sed 's/^ *//')" \
			|| bad "$l: nat_check $m"
		python3 -c "import nat_check as C, sys; from PIL import Image; Image.fromarray(C.load(sys.argv[1])).save(sys.argv[2])" \
			$B/${l}_8.hex $B/$l.png
		;;
	natmodel)
		m=$(python3 nat_model.py selftest | tail -1) && pass "$l: $m" || bad "$l: $m"
		for md in chip50 chip60 rtg640 rtg800; do
			for k in sharp area; do
				python3 nat_model.py render $md $k cols $B/nat_${md}_$k.png
				m=$(python3 nat_check.py $md $k $B/nat_${md}_$k.png) && pass "$l: $md $k: $(echo "$m" | tail -1 | sed "s/^ *//")" \
					|| bad "$l: $md $k: $m"
			done
		done
		;;
	tables)
		m=$(python3 scl_mkroms.py check) && pass "$l: $m" || bad "$l: $m"
		;;
	unitlin)
		vvp -n build/tb_crt_post_unit.vvp > $B/unit.log
		m=$(python3 scl_check.py lin $B/unit.log) && pass "$l: $m" || bad "$l: $m"
		;;
	rat*)
		first=$(echo "${ARGS[$l]}" | sed 's/.*+first=\([0-9]*\).*/\1/')
		m=$(python3 scl_check.py ring $B/$l.log $first 2 15) && pass "$l: ring $m" || bad "$l: ring $m"
		[ $l = ratf60 ] && continue
		hz=50; c=24.2; [ ${l: -2} = 60 ] && { hz=60; c=22.1667; }
		case $l in ratvp*) c=$(python3 -c "print($c - 64)");; ratvm*) c=$(python3 -c "print($c + 64)");; esac
		for f in $(seq $first $((first + 2))); do
			cf=$c
			# interlace: the long field's rows lie half a line lower in the source
			if [[ $l == ratlace* ]] && grep -q "^lf $f 1" $B/$l.log; then cf=$(python3 -c "print($c + 0.5)"); fi
			m=$(python3 scl_check.py geom $B/${l}_phase.txt $f $hz $cf) && pass "$l: $m" || bad "$l: $m"
		done
		# the window fills the height: PAL 24..311 (the frame lit from line 26: row 5, centre 26.2), NTSC 22..261
		w="24 311 5 719"; [ $hz = 60 ] && w="22 261 0 719"
		if [ $l = rat50 ] || [ $l = rat60 ]; then
			m=$(python3 scl_check.py window $B/${l}_phase.txt $B/${l}_8.hex 8 $w) && pass "$l: $m" || bad "$l: $m"
		fi
		# the study's frame against the model too (the nat* legs' check)
		case $l in rat50|rat60|ratarea50)
			md=chip$hz; k=sharp; [ $l = ratarea50 ] && k=area
			src=build/scaler_pal.hex; [ $hz = 60 ] && src=build/scaler_ntsc.hex
			m=$(python3 nat_model.py compare $md $k $src $B/${l}_8.hex) && pass "$l: $m" || bad "$l: $m";;
		esac
		;;
	esac
done
[ $fail -eq 0 ] && echo "ALL TESTS PASSED" || { echo "FAILURES"; exit 1; }
