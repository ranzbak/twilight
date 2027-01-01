#!/bin/bash
# sim/hdmi_upsample: gates for the HDMI CRT emulation (pal_to_ddr.sv,
# pal_to_hd_upsample.v, crt_post.v; study 2026-10-08, design 2026-10-09).
#
# Since S2 (findings/hdmi/native-scaler-plan.md) the chipset is always on
# the exact-ratio path: from the real vsync the restart glides to its
# RATIO_VB position (+ VPOS) in steps of 5 input lines a frame, HD frames
# 3..5 at VPOS 0 (up to 7 at VPOS -8).  Legs that measure a still picture
# take frame 6, the VPOS legs frame 9 and later.
#
#   unit       crt_post alone: weight 1.0 on one tap, CRT off = that tap
#              unchanged (15-pixel latency, all 256 values, each of the
#              three taps); bloom alone (no vertical effect) unchanged too;
#              each mask mode's column pattern; bloom fills the scanline gap
#              of white (more on high), not of a dark grey
#   bypass15   OSD config 0, 15 kHz input, 2 frames: a picture, and the beam
#              filter's output = its input every clk_114 (beam bypass);
#              bypass31 the same at 31 kHz (+dbl: since S4 a native 31 kHz
#              field, the sequencer's geometry, shown from HD frame 6: the
#              legs take frames 7..8), bypass60
#              on the 60 Hz upsampler.  (Bit-identical to the committed
#              path ref/ until S2 of findings/hdmi/native-scaler-plan.md:
#              the native-pixel scaler changes every picture by design)
#   gate31     every CRT item selected (mask, bloom, beam too) but 31 kHz
#              input: the picture of bypass31 (pic hashes), the beam filter
#              never on
#   rtg        RTG on (+rtg720: the 1280 x 720 coded source; since S3 the
#              sequencer shows RTG only from a real RTG source, the Amiga
#              picture with i_rtg (+rtg, S2's leg) stays black): every CRT item
#              selected (mask, bloom, beam too) and CRT off (+cfg=0), both
#              with RTG on: frame 3 byte-identical, so the CRT effects stay
#              gated off; the beam filter never on
#   beamfx15   every other CRT effect on, beam off: the beam filter's output
#              = its input every clk_114 (15 kHz); beamfx31, beamfx60 the
#              same at 31 kHz and on the 60 Hz upsampler
#   (dim, mask*, bloom*, beam_w*: Edges Full (cfg bit 3, S5), since their
#   regions lie in the left border, which Edges CRT blacks out)
#   dim        Scanlines dim (beam profile 2 + LUT page 2), HD frame 6:
#              flat-field beat <= 2 %, light within 2 % of the source (the
#              regions in source coordinates, crt_check.py)
#   lace       interlaced, dim: the two fields' source positions 0.5 +- 0.02
#              input line apart (their scanlines interleave)
#   osd        OSD config 0 -> dim during HD frame 3: frame 3 = bypass15's
#              (pic hashes), frame 4 changed, the latch moves once, at a
#              frame end
#   osdfx      the same for the new bits: 0 -> mask shadow + bloom high
#   osdspi     userio_osd over SPI: the video command's optional second byte
#              sets {scaling, beam, bloom, mask}; one byte (an older
#              firmware) leaves them 0; the first byte's bits 3:2 set
#              hdmi_geo {Edges Full, Aspect Fill} (S5)
#   mask       mask grille (3-px R G B), scanlines off: period 3 in the
#              border, lit > dimmed, light within 3 % (LUT compensation)
#   mask2      mask grille strong: the same
#   maskmg     mask shadow (2-px magenta / green): period 2
#   mask_dim   grille + scanlines dim: light within 2 %, beat <= 2 %
#   bloom      dim + bloom high: white-bar scanline modulation <= 0.5 x
#              dim's, dark ramp bit-identical to dim, border light +- 7 %
#              (x1.061 at S2's exact 2.5x phases, x1.043 at the line rate)
#   bloom_lo   dim + bloom low: modulation <= 0.85 x dim's, border +- 3 %
#   beam_wWbB  horizontal beam spot (crt_beamh.v), Beam width W (1 sharp,
#              2 medium, 3 soft), Bloom B (0 off, 1 low, 2 high), on the
#              dither frame (crt_mkdither.py): its output stream over a whole
#              input field equals crt_beamh.py's model, every sample
#   beamalign  medium and soft + bloom high: the 720p picture equals the
#              picture of the model-filtered frame with the filter off,
#              delayed by the filter's sync delay -- bit-identical, so the
#              filtered picture sits where the plain one does (both with
#              Edges Full: the reference's cfg bit 3 must be the beam legs')
#   beammetric dither blending on the 720p picture (the study's metric,
#              HD frame 6, the regions mapped by the chipset geometry):
#              lowres checkerboard contrast cv 13.8 +- 0.5 % at medium,
#              3.4 +- 0.5 at soft, 13.0 +- 0.5 at sharp + bloom low (S2's
#              numbers: 2.6 HD px per lores pixel, the box in linear light;
#              the study's at 3.2 px were 15.8, 4.0, 14.9), sharp between
#              medium and the study's sigma-0.4 42.7; hires checkerboards
#              <= 0.5 / 1.3 +- 0.5;
#              every 50 % patch's mean within 1 code of the linear mix
#   hposm      OSD Video Pos HPOS -24 (signed offset), 50 Hz: the picture
#              is hpos0's moved 24 HD pixels left, pixel for pixel; hposp
#              +24 moves it right; hposm60 / hposp60 the same on the 60 Hz
#              upsampler (against hpos060)
#   hposv      VPOS 16, HPOS 0 (50 Hz): no horizontal move against hpos0
#              (the 50 Hz path once took its horizontal offset from VPOS)
#   vposp      OSD Video Pos VPOS +8 (signed, 64 us steps = one 15 kHz input
#              line, positive down), 50 Hz: every non-black row is a row of
#              vpos0's picture (VPOS 0, frame 9) moved 8 x 2.5 = 20 HD lines
#              down, frames 9 and 10 identical, every frame >= 730 HD lines
#              with one vsync; vposm -8 up; vposp60 / vposm60 the same on
#              the 60 Hz upsampler (8 x 3 = 24 HD lines, against vpos060)
#   vposlace   interlaced, VPOS +8 (vposlacem -8): the picture of each field
#              is vposlace0's moved, and the two fields' source positions
#              stay 0.5 +- 0.02 input line apart
#   vposchg    VPOS +8 -> +4 during HD frame 10: frames 11 and 12 at +4
#              and frame 11 = frame 12 below the top 20 HD lines (each
#              frame's top four input lines show line buffers written before
#              the restart: after a frame of another length, other ones), 12
#              = 13, every frame >= 730 HD lines with one vsync, at most one
#              frame of another length; vposchg0 0 -> +4 the same;
#              vposchgz +4 -> 0 and vposchgzm -4 -> 0: frames 12 and 13
#              bit-identical to vpos0's frame 9
#   vposglide  VPOS -8 -> +8 during HD frame 10 (more than one frame may
#              shorten by): every frame clean at one VPOS (crt_vpos.py vpos:
#              its line phases; odd steps move by half rows at 2.5x, no
#              picture to compare), the position moving monotonically to +8
#              at most 5 steps a frame, every frame >= 730 HD lines with one
#              vsync, the last two frames = vposp's
#   osdbeam    OSD config 0 -> beam medium during HD frame 3: frame 3 =
#              bypass15's, frame 4 changed, the beam latch moves once, in
#              the vertical blank (input lines 2..6)
#   osd2spi    userio_osd's OSD text layer commands over SPI
#              (tb_osd_text_spi.v): cells by lane, font, palette staging,
#              cfg + commit toggle, VERSION bytes 10-14, an unknown command
#              and 0x0C untouched; the two mutants (commit, lane) must fail
#   osd2off    the OSD text layer (osd_text.v) loaded, committed disabled:
#              the pictures = bypass15's (pic hashes of the frames both
#              ran), and every record of golden.sh's p50 (pictures, frame
#              lengths, pin signatures; back on since S5 re-recorded the
#              golden set)
#   osd2win    the layer on, scale 2, 64 x 20 at (128, 40): adv_ddr's
#              picture = osd_text model.py over the generator's picture
#              (osd2_check.py, no stored golden); and at the pins, both
#              bus words of every pixel (adv_ddr's {r, g[7:4]}, {g[3:0], b})
#              = the model over the generator's picture, pin x = model x
#              (osd2_check.py pins: a layer pixel straddling two pin pixels
#              fails here, the one-clock-per-pixel picture cannot see it);
#              osd2win60 the same on the 60 Hz path; both print where the
#              pin raster sits on the generator's ("osd2 pins")
#   nosync     the Amiga hsync and vsync stop from HD frame 4 on (RTG mode
#              with its sync start past the frame size), RGB runs on: the
#              signal generator's watchdog ends one frame of 1500 lines
#              (vt_count 0..1499, the last one cut at its start like every
#              frame's: 1499 hsyncs, as a 750-line frame counts 749), then
#              the raster free-runs: every later frame 749 hsyncs, all with
#              one vsync, at least 6 of them; no frame longer than 1500
#
# Retired in S2 (native-scaler-plan.md): ripple (crt_wrom.mem, the
# time-based weights, is gone; the vertical weights are crt_swrom.mem's,
# scaler_run.sh tables / nat*), vposdbl (31 kHz had no geometry until S4;
# S4's VPOS at 31 kHz is scaler_run.sh nat31vp: RTL = model, exactly).
# Re-baselined in S3: rtg / rtg0 take +rtg720 (a real RTG source), not +rtg.
# S5: +cfg's bits 3:2 are Edges Full / Aspect Fill (the legs with fff and 3ff
# run Fill + Full: only beam-bypass and CRT-gating checks look at them).
#
# The Lores/Hires Filter legs (dim_hv, bloom_hv, split, the unit's [1 6 1]/8
# and [1 2 1]/4 steps) went with the filters on 2026-10-26
# (findings/osd-redesign/plan.md 3.13); cfg bits 5:4 are reserved since
# (3:2: Edges, Aspect since S5).
#
# Usage: crt_run.sh [leg ...] (default: all).  Needs iverilog, verilator,
# python3 with numpy and PIL.  Pictures and logs: build/img/.  CRT_JOBS=N for
# N parallel simulations (default 2).
set -e
cd "$(dirname "$0")"
./crt_build.sh > /dev/null
mkdir -p build/img
V=build/tb_crt_frame/Vtb
I=build/img
declare -A ARGS=(
	[bypass15]="+frames=2"
	[bypass31]="+dbl +first=7 +frames=2"
	[gate31]="+dbl +cfg=fff +first=7 +frames=2"
	[bypass60]="+force60 +frames=2"
	[rtg]="+rtg720 +cfg=fff +out=$I/rtg"
	[rtg0]="+rtg720 +cfg=0 +out=$I/rtg0"
	[beamfx15]="+cfg=3ff"
	[beamfx31]="+dbl +cfg=3ff"
	[beamfx60]="+force60 +cfg=3ff"
	[hpos0]="+out=$I/hpos0"
	[vpos0]="+first=9 +frames=2 +out=$I/vpos0"
	[vpos060]="+force60 +first=9 +frames=2 +out=$I/vpos060"
	[hposm]="+hoff=-24 +out=$I/hposm"
	[hposp]="+hoff=24 +out=$I/hposp"
	[hposv]="+voff=16 +out=$I/hposv"
	[hpos060]="+force60 +out=$I/hpos060"
	[hposm60]="+force60 +hoff=-24 +out=$I/hposm60"
	[hposp60]="+force60 +hoff=24 +out=$I/hposp60"
	[vposp]="+voff=8 +first=9 +frames=2 +out=$I/vposp"
	[vposm]="+voff=-8 +first=9 +frames=2 +out=$I/vposm"
	[vposp60]="+force60 +voff=8 +first=9 +frames=2 +out=$I/vposp60"
	[vposm60]="+force60 +voff=-8 +first=9 +frames=2 +out=$I/vposm60"
	[vposlace0]="+lace +first=9 +frames=2 +out=$I/vposlace0"
	[vposlace]="+lace +voff=8 +first=9 +frames=2 +out=$I/vposlace"
	[vposlacem]="+lace +voff=-8 +first=9 +frames=2 +out=$I/vposlacem"
	[vposchg]="+voff=8 +voff2=4 +vofframe=10 +voffline=300 +first=9 +frames=5 +out=$I/vposchg"
	[vposchg0]="+voff2=4 +vofframe=10 +voffline=300 +first=9 +frames=5 +out=$I/vposchg0"
	[vposchgz]="+voff=4 +voff2=0 +vofframe=10 +voffline=300 +first=9 +frames=5 +out=$I/vposchgz"
	[vposchgzm]="+voff=-4 +voff2=0 +vofframe=10 +voffline=300 +first=9 +frames=5 +out=$I/vposchgzm"
	[vposglide]="+voff=-8 +voff2=8 +vofframe=10 +voffline=300 +first=9 +frames=8 +out=$I/vposglide"
	[osdbeam]="+cfg=000 +cfg2=800 +cfgframe=3 +cfgline=300 +frames=2"
	[nosync]="+nosync=4 +first=2 +frames=12"
	[dim]="+cfg=09 +first=6 +out=$I/dim"
	[lace]="+cfg=01 +lace +frames=2 +out=$I/lace"
	[osd]="+cfg=00 +cfg2=01 +cfgframe=3 +cfgline=300 +frames=2"
	[osdfx]="+cfg=000 +cfg2=2c0 +cfgframe=3 +cfgline=300 +frames=2"
	[mask]="+cfg=048 +first=6 +out=$I/mask"
	[mask2]="+cfg=088 +first=6 +out=$I/mask2"
	[maskmg]="+cfg=0c8 +first=6 +out=$I/maskmg"
	[mask_dim]="+cfg=049 +first=6 +out=$I/mask_dim"
	[bloom]="+cfg=209 +first=6 +out=$I/bloom"
	[bloom_lo]="+cfg=109 +first=6 +out=$I/bloom_lo"
	[osd2off]="+osd2=$I/osd2off.d +first=6"
	[osd2win]="+osd2=$I/osd2win.d +out=$I/osd2win +osd2gen=$I/osd2win_gen +pins=2 +pinsfile=$I/osd2win_pins.txt"
	[osd2win60]="+force60 +osd2=$I/osd2win.d +out=$I/osd2win60 +osd2gen=$I/osd2win60_gen +pins=2 +pinsfile=$I/osd2win60_pins.txt"
)
DITHER="+frame=build/dither.hex +hires=build/dither_hires.hex"
BEAMS=""
for w in 1 2 3; do for b in 0 1 2; do
	BEAMS="$BEAMS beam_w${w}b${b}"
	ARGS[beam_w${w}b${b}]="$DITHER +cfg=$(printf %03x $(( (w << 10) | (b << 8) | 8 ))) +first=6 +out=$I/beam_w${w}b${b} +sdump=$I/beam_w${w}b${b}.sd"
done; done
ALL="unit osdspi bypass15 bypass31 gate31 bypass60 rtg beamfx15 beamfx31 beamfx60 dim lace osd osdfx osdbeam mask mask2 maskmg mask_dim bloom bloom_lo $BEAMS beamalign beammetric hposm hposp hposv hposm60 hposp60 vposp vposm vposp60 vposm60 vposlace vposlacem vposchg vposchg0 vposchgz vposchgzm vposglide nosync osd2spi osd2off osd2win osd2win60"
legs=("$@"); [ ${#legs[@]} -eq 0 ] && legs=($ALL)
# the bloom legs compare against the same picture without bloom
want() { local x; for x in "${legs[@]}"; do [ "$x" = "$1" ] && return 0; done; return 1; }
{ want bloom || want bloom_lo; } && ! want dim && legs+=(dim)
want rtg && ! want rtg0 && legs+=(rtg0)
# the Video Pos legs compare against the picture at offset 0
for x in hposm hposp hposv; do want $x && ! want hpos0 && legs+=(hpos0); done
for x in hposm60 hposp60; do want $x && ! want hpos060 && legs+=(hpos060); done
for x in vposp vposm vposchg vposchg0 vposchgz vposchgzm; do want $x && ! want vpos0 && legs+=(vpos0); done
for x in vposp60 vposm60; do want $x && ! want vpos060 && legs+=(vpos060); done
want gate31 && ! want bypass31 && legs+=(bypass31)
for x in osd osdfx osdbeam osd2off; do want $x && ! want bypass15 && legs+=(bypass15); done
for x in vposlace vposlacem; do want $x && ! want vposlace0 && legs+=(vposlace0); done
want vposglide && ! want vposp && legs+=(vposp)
# beamalign and beammetric use the beam legs' pictures
want beamalign && { want beam_w2b0 || legs+=(beam_w2b0); want beam_w3b2 || legs+=(beam_w3b2); }
want beammetric && for x in beam_w1b0 beam_w2b0 beam_w3b0 beam_w1b1; do want $x || legs+=($x); done
# the OSD text layer legs' data (osd2_check.py)
want osd2off && python3 osd2_check.py gen $I/osd2off.d off
{ want osd2win || want osd2win60; } && python3 osd2_check.py gen $I/osd2win.d win
# the Verilator legs, CRT_JOBS (2) at a time (one core each)
P=${CRT_JOBS:-2}
sims=(); for l in "${legs[@]}"; do [ -n "${ARGS[$l]}" ] && sims+=("$l"); done
for l in "${sims[@]}"; do echo "$l ${ARGS[$l]}"; done | \
	xargs -P $P -L 1 bash -c 'l=$0; '"$V"' "$@" > '"$I"'/$l.log 2>&1 || echo "$l: simulation failed"'
# beamalign: the model-filtered dither frame, filter off, delayed by the
# sync delay the filter reported
if want beamalign; then
	for x in w2b0 w3b2; do
		w=${x:1:1}; b=${x:3:1}
		python3 crt_beamh.py prefilter build/dither.hex $I/pre_$x.hex $w $b
		d=$(grep -m1 'beam latched .* -> 1' $I/beam_$x.log | sed 's/.*sync delay //')
		echo "${d:-0}" > $I/align_$x.delay
		echo "align_$x +frame=$I/pre_$x.hex +hires=build/dither_hires.hex +cfg=008 +srcdelay=${d:-0} +first=6 +out=$I/align_$x"
	done | xargs -P $P -L 1 bash -c 'l=$0; '"$V"' "$@" > '"$I"'/$l.log 2>&1 || echo "$l: simulation failed"'
fi

fail=0
pass() { echo "  pass  $1"; }
bad()  { echo "  FAIL  $1"; fail=1; }
# HD frames $2..$3 of leg $1: each >= 730 HD lines, and exactly one vsync per
# frame as the bench attributes it ("vsync FAIL", tb_crt_frame.v): a frame cut
# before its vsync line (VPOS moves; the CEA front porch of 5 since 2026-12-17)
# gets it on the next frame's first lines, so the raw count per frame ("hd
# frame N: L lines, V vsync") reads 0 then 2 there; prints the lengths
hdframes() {
	awk -v a=$2 -v b=$3 '/^hd frame / { n = $3 + 0; if (n >= a && n <= b) {
		l = $4 + 0; s = s " " l; if (l < 730) bad = 1 } }
		/^vsync FAIL/ { bad = 1 }
		END { printf "HD lines per frame %d..%d:%s\n", a, b, s; exit bad }' $I/$1.log
}
# how many of HD frames $2..$3 of leg $1 differ in length (by more than one
# HD line) from frame $2 - 1
hdother() {
	awk -v a=$2 -v b=$3 '/^hd frame / { n = $3 + 0; l = $4 + 0; if (n == a - 1) r = l;
		if (n >= a && n <= b && (l > r + 1 || l < r - 1)) c++ } END { print c + 0 }' $I/$1.log
}
# the beam filter's bypass: no mismatch while off; $2 = 1: never on either
beamoff() {
	local m; m=$(grep '^beam bypass:' $I/$1.log)
	echo "$m" | awk -v never=$2 '{ exit !($3 == 0 && $5 > 1000000 && (never == 0 || $9 == 0)) }'
}
pic() { grep -m1 "^pic $2: " $I/$1.log | cut -d' ' -f3; }   # HD frame $2's picture hash
# the pictures of HD frames 3.. both legs ran equal (at least $3 of them;
# frame 1 shows the config before its latch)
samepics() {
	local f n=0; for f in $(grep '^pic ' $I/$1.log | cut -d' ' -f2 | tr -d :); do
		[ $f -ge 3 ] && [ -n "$(pic $2 $f)" ] || continue
		[ "$(pic $1 $f)" = "$(pic $2 $f)" ] || return 1; n=$((n + 1))
	done; [ $n -ge $3 ]
}
for l in "${legs[@]}"; do
	case $l in
	unit)
		u=$(vvp -n build/tb_crt_post_unit.vvp)
		echo "$u" | grep -q "bypass identity: 0 mismatches" && pass "unit bypass identity" || bad "unit bypass identity"
		echo "$u" | grep -q "bloom alone identity: 0 mismatches" && pass "unit bloom alone: identity" || bad "unit bloom alone: identity"
		for n in 1 2 3; do
			echo "$u" | grep -q "^mask=$n: .* OK" && pass "unit mask $n: column pattern" || { bad "unit mask $n"; echo "$u" | grep "^mask=$n"; }
		done
		echo "$u" | grep -q "^bloom gap .* OK" && pass "unit bloom: white gap filled (high > low > off), dark grey untouched" \
			|| { bad "unit bloom"; echo "$u" | grep "^bloom gap"; }
		;;
	hposm|hposp|hposm60|hposp60)
		n=24; [ ${l:4:1} = m ] && n=-24
		r=hpos0; [ ${l: -2} = 60 ] && r=hpos060
		m=$(python3 crt_hpos.py shift $I/${r}_3.hex $I/${l}_3.hex $n) && ok=1 || ok=0
		echo "$m" | sed 's/^/        /'
		[ $ok -eq 1 ] && pass "$l: Video Pos HPOS $n moves the picture $n HD pixels" || bad "$l"
		;;
	hposv)
		m=$(python3 crt_hpos.py rows $I/hpos0_3.hex $I/hposv_3.hex) && ok=1 || ok=0
		echo "$m" | sed 's/^/        /'
		[ $ok -eq 1 ] && pass "hposv: VPOS does not move the 50 Hz picture sideways" || bad "hposv"
		;;
	vposp|vposm|vposp60|vposm60)
		n=8; [ ${l:4:1} = m ] && n=-8
		r=vpos0; hz=50; [ ${l: -2} = 60 ] && { r=vpos060; hz=60; }
		m=$(python3 crt_vpos.py shift $I/${r}_9.hex $I/${l}_9.hex $n $hz) && ok=1 || ok=0
		echo "$m" | sed 's/^/        /'
		[ $ok -eq 1 ] && pass "$l: VPOS $n moves the picture $n input lines" || bad "$l"
		cmp -s $I/${l}_9.hex $I/${l}_10.hex && pass "$l: frames 9 and 10 identical" || bad "$l: frames 9 and 10 differ"
		m=$(hdframes $l 1 10) && pass "$l: $m" || bad "$l: $m"
		;;
	vposlace|vposlacem)
		n=8; [ $l = vposlacem ] && n=-8
		for f in 9 10; do
			m=$(python3 crt_vpos.py shift $I/vposlace0_$f.hex $I/${l}_$f.hex $n 50) && ok=1 || ok=0
			echo "$m" | sed 's/^/        /'
			[ $ok -eq 1 ] && pass "$l: field $f is vposlace0's moved $n input lines" || bad "$l: field $f"
		done
		m=$(python3 crt_check.py lace $I/${l}_phase.txt 9 10)
		echo "        $m"
		echo "$m" | awk '{ v = $(NF-6) + 0; exit !(v >= 0.48 && v <= 0.52) }' \
			&& pass "$l: source position 0.5 +- 0.02" || bad "$l: lace position"
		m=$(hdframes $l 1 10) && pass "$l: $m" || bad "$l: $m"
		;;
	vposchg|vposchg0|vposchgz|vposchgzm)
		v=4; [ ${l:0:8} = vposchgz ] && v=0
		grep '^voff change' $I/$l.log | sed 's/^/        /'
		ok=1
		for f in 11 12; do
			m=$(python3 crt_vpos.py where $I/vpos0_9.hex $I/${l}_$f.hex 50 -10 10) || ok=0
			echo "        frame $f: $m"; [ "$m" = "at $v" ] || ok=0
		done
		cmp -s $I/${l}_12.hex $I/${l}_13.hex || ok=0
		python3 crt_vpos.py same $I/${l}_11.hex $I/${l}_12.hex 20 || ok=0
		[ $ok -eq 1 ] && pass "$l: frames 11 and 12 at VPOS $v, 12 and 13 identical, 11 = 12 below the top 20 HD lines" || bad "$l: frames 11..13"
		# back at VPOS 0: the real-vsync path again, the picture at offset 0
		if [ $v = 0 ]; then
			cmp -s $I/${l}_12.hex $I/vpos0_9.hex && cmp -s $I/${l}_13.hex $I/vpos0_9.hex \
				&& pass "$l: frames 12 and 13 bit-identical to vpos0's" || bad "$l: frames 12, 13 differ from vpos0's"
		fi
		m=$(hdframes $l 1 13) && pass "$l: $m" || bad "$l: $m"
		o=$(hdother $l 10 13)
		[ "$o" -le 1 ] && pass "$l: $o frame(s) of another length" || bad "$l: $o frames of another length"
		;;
	vposglide)
		grep '^voff change' $I/$l.log | sed 's/^/        /'
		ok=1; prev=-99; ks=""
		for f in 9 10 11 12 13 14 15; do
			m=$(python3 crt_vpos.py vpos $I/${l}_phase.txt $f 50) || ok=0
			k=${m#at }; ks="$ks $m"
			if [ "$m" = "at $k" ]; then
				[ $f = 9 ] && [ "$k" != -8 ] && ok=0
				[ $prev != -99 ] && { [ $k -lt $prev ] || [ $((k - prev)) -gt 5 ]; } && ok=0
				prev=$k
			else ok=0; fi
		done
		echo "        frames 9..15:$ks"
		cmp -s $I/${l}_15.hex $I/vposp_9.hex && cmp -s $I/${l}_16.hex $I/vposp_9.hex || ok=0
		[ $ok -eq 1 ] && pass "$l: each frame clean, -8 -> +8 monotonic, <= 5 a frame, frames 15, 16 = vposp's" || bad "$l"
		m=$(hdframes $l 1 16) && pass "$l: $m" || bad "$l: $m"
		;;
	nosync)
		# from HD frame 4 (nosync) on: one watchdog frame (1500 lines, the
		# bench counts 1499 hsyncs), then free-run frames of 749 hsyncs,
		# each with 1 vsync; no frame longer than 1500
		m=$(awk '/^hd frame / { n = $3 + 0; l = $4 + 0; v = $6 + 0; if (l > 1500) bad = 1
			if (n >= 4) { s = s " " l "/" v
				if (!wd) { if (l == 1499 && v == 1) wd = n; else bad = 1 }
				else { c++; if (l != 749 || v != 1) bad = 1 } } }
			END { printf "HD lines/vsyncs per frame from 4:%s (watchdog frame %d, %d free-run)\n", s, wd, c
				exit bad || !wd || c < 6 }' $I/$l.log) && ok=1 || ok=0
		grep '^hd frame ' $I/$l.log | sed 's/^/        /'
		[ $ok -eq 1 ] && pass "$l: syncs stopped, $m" || bad "$l: $m"
		;;
	osdspi)
		u=$(vvp -n build/tb_osd_video.vvp)
		echo "$u" | grep FAIL | sed 's/^/        /'
		echo "$u" | grep -q "osd video: 0 errors" && pass "osdspi: second byte -> {scaling, beam, bloom, mask}, one byte leaves them off" || bad "osdspi"
		;;
	osd2spi)
		u=$(vvp -n build/tb_osd_text_spi.vvp)
		echo "$u" | grep FAIL | sed 's/^/        /'
		echo "$u" | grep -q "osd text spi: 0 errors" && pass "osd2spi: 0x2C/0x3C/0x4C/0x5C, VERSION 10-14, 0x6C and 0x0C" || bad "osd2spi"
		for m in OSD_TXT_MUTANT_COMMIT OSD_TXT_MUTANT_LANE; do
			vvp -n build/tb_osd_text_spi_$m.vvp | grep -q "osd text spi: 0 errors" && bad "osd2spi: mutant $m not caught" \
				|| pass "osd2spi: mutant $m caught"
		done
		;;
	osd2off)
		samepics $l bypass15 2 && pass "$l: layer loaded, off: the pictures of bypass15" || bad "$l: pictures differ from bypass15's"
		m=$(python3 golden.py check $I/$l.log golden/p50.txt) && pass "$l: golden p50 $m" || bad "$l: golden p50 $m"
		;;
	osd2win|osd2win60)
		grep -m1 '^osd2 pins' $I/$l.log | sed 's/^/        /'
		m=$(python3 osd2_check.py check $I/osd2win.d $I/${l}_gen_3.hex $I/${l}_3.hex) && pass "$l: picture $m" || bad "$l: $m"
		# the pins (pin frame 2 = HD frame 3): both bus words of every pixel
		m=$(python3 osd2_check.py pins $I/osd2win.d $I/${l}_gen_3.hex $I/${l}_gen_3b.hex $I/${l}_pins.txt) && pass "$l: $m" || bad "$l: $m"
		;;
	bypass15|bypass31|gate31|bypass60)
		if [ $l = gate31 ]; then
			samepics $l bypass31 2 && pass "$l: every CRT item on at 31 kHz: the pictures of bypass31" || bad "$l: pictures differ from bypass31's"
		fi
		grep -q "non-black" $I/$l.log && ! grep -q " 0 non-black" $I/$l.log || bad "$l: empty picture"
		beamoff $l 1 && pass "$l: beam filter off, its output = its input ($(grep '^beam bypass:' $I/$l.log | cut -d: -f2))" \
			|| { bad "$l: beam bypass"; grep '^beam bypass:' $I/$l.log; }
		;;
	rtg)
		if cmp -s $I/rtg_3.hex $I/rtg0_3.hex; then pass "rtg: CRT effects all on = CRT off, frame 3 byte-identical"
		else bad "rtg: CRT on differs from CRT off"; fi
		grep -q "non-black" $I/$l.log && ! grep -q " 0 non-black" $I/$l.log || bad "$l: empty picture"
		beamoff $l 1 && pass "$l: beam filter off, its output = its input ($(grep '^beam bypass:' $I/$l.log | cut -d: -f2))" \
			|| { bad "$l: beam bypass"; grep '^beam bypass:' $I/$l.log; }
		;;
	beamfx15|beamfx31|beamfx60)
		beamoff $l 1 && pass "$l: every other effect on, beam off: its output = its input ($(grep '^beam bypass:' $I/$l.log | cut -d: -f2))" \
			|| { bad "$l"; grep '^beam bypass:' $I/$l.log; tail -3 $I/$l.log; }
		;;
	beam_w[123]b[012])
		w=${l:6:1}; b=${l:8:1}
		m=$(python3 crt_beamh.py stream build/dither.hex $I/$l.sd $w $b) && ok=1 || ok=0
		echo "        $m"
		grep -q 'beam latched .* -> 1' $I/$l.log || ok=0
		[ $ok -eq 1 ] && pass "$l: output stream = model, every sample of a field" || { bad "$l"; tail -3 $I/$l.log; }
		;;
	beamalign)
		for x in w2b0 w3b2; do
			if [ -f $I/beam_${x}_6.hex ] && [ -f $I/align_${x}_6.hex ] && cmp -s $I/beam_${x}_6.hex $I/align_${x}_6.hex \
			   && grep -q ' 0 mismatches' $I/align_$x.log
			then pass "beamalign $x: picture = model-filtered frame, filter off, delayed $(cat $I/align_$x.delay) clk_114"
			else bad "beamalign $x"; fi
		done
		;;
	beammetric)
		m=$(python3 crt_beamh.py metrics build/dither_regions.json $I/beam_w1b0_6.hex $I/beam_w2b0_6.hex $I/beam_w3b0_6.hex $I/beam_w1b1_6.hex) && ok=1 || ok=0
		echo "$m" | sed 's/^/        /' | cut -c1-200
		cv() { echo "$m" | grep "^$I/beam_$1_6.hex" | grep -o "$2 e[0-9]* cv[0-9.]*" | sed 's/.*cv//'; }
		emax=$(echo "$m" | grep -o ' e[0-9]* ' | tr -d ' e' | sort -n | tail -1)
		r=$(awk -v a=$(cv w1b0 chk_bw_lo) -v b=$(cv w2b0 chk_bw_lo) -v c=$(cv w3b0 chk_bw_lo) -v d=$(cv w1b1 chk_bw_lo) \
		        -v bh=$(cv w2b0 chk_bw_hi) -v dh=$(cv w1b1 chk_bw_hi) -v e=${emax:-99} 'BEGIN {
			ok = (b >= 13.3 && b <= 14.3) && (c >= 2.9 && c <= 3.9) && (d >= 12.5 && d <= 13.5) &&
			     (a > b && a < 42.7) && (bh <= 0.5) && (dh >= 0.8 && dh <= 1.8) && (e <= 1)
			printf "lowres cv sharp %.1f medium %.1f soft %.1f sharp+bloom-low %.1f, hires medium %.1f sharp+bloom-low %.1f, max err %d\n", a, b, c, d, bh, dh, e
			exit !ok }') && ok2=1 || ok2=0
		[ $ok -eq 1 ] && [ $ok2 -eq 1 ] && pass "beammetric: $r" || bad "beammetric: $r"
		;;
	dim|mask_dim)
		m=$(python3 crt_check.py flat $I/${l}_6.hex)
		echo "        $m"
		echo "$m" | awk '{ L = $3 + 0; B = $5 + 0; exit !(L >= 0.98 && L <= 1.02 && B <= 2.0) }' \
			&& pass "$l: light within 2 %, beat <= 2 %" || bad "$l"
		;;
	lace)
		m=$(python3 crt_check.py lace $I/lace_phase.txt 3 4)
		echo "        $m"
		echo "$m" | awk '{ v = $(NF-6) + 0; exit !(v >= 0.48 && v <= 0.52) }' \
			&& pass "lace: source position 0.5 +- 0.02" || bad "lace"
		;;
	osdbeam)
		f3=$([ "$(pic $l 3)" = "$(pic bypass15 3)" ] && echo 0 || echo changed)
		f4=$([ "$(pic $l 4)" = "$(pic bypass15 4)" ] && echo 0 || echo changed)
		nl=$(grep -c '^beam latched' $I/$l.log || true)
		ln=$(grep -m1 '^beam latched' $I/$l.log | sed 's/.*input line \([0-9]*\).*/\1/')
		grep '^beam latched\|^cfg change' $I/$l.log | sed 's/^/        /'
		if [ "$f3" = "0" ] && [ -n "$f4" ] && [ "$f4" != "0" ] && [ "$nl" = "1" ] && [ -n "$ln" ] && [ "$ln" -ge 2 ] && [ "$ln" -le 6 ]
		then pass "$l: frame 3 unchanged, frame 4 changed, beam latched once, in input line $ln"
		else bad "$l (frame 3: $f3, frame 4: $f4, beam latches: $nl, line: $ln)"; fi
		;;
	osd|osdfx)
		f3=$([ "$(pic $l 3)" = "$(pic bypass15 3)" ] && echo 0 || echo changed)
		f4=$([ "$(pic $l 4)" = "$(pic bypass15 4)" ] && echo 0 || echo changed)
		nl=$(grep -c '^cfg latched' $I/$l.log || true)
		grep '^cfg' $I/$l.log | sed 's/^/        /'
		if [ "$f3" = "0" ] && [ -n "$f4" ] && [ "$f4" != "0" ] && [ "$nl" = "1" ] && grep -q '^cfg latched.*at frame end: 1' $I/$l.log
		then pass "$l: frame 3 unchanged, frame 4 changed, latched once at the frame end"
		else bad "$l (frame 3: $f3, frame 4: $f4, latches: $nl)"; fi
		;;
	mask|mask2|maskmg)
		p=3; [ $l = maskmg ] && p=2
		m=$(python3 crt_check.py mask $I/${l}_6.hex $p) && ok=1 || ok=0
		echo "$m" | sed 's/^/        /'
		[ $ok -eq 1 ] && pass "$l: period $p, lit > dimmed, light within 3 %" || bad "$l"
		;;
	bloom|bloom_lo)
		r=dim
		x=0.5; bd=0.07; [ $l = bloom_lo ] && { x=0.85; bd=0.03; }
		m=$(python3 crt_check.py bloom $I/${l}_6.hex $I/${r}_6.hex $x $bd) && ok=1 || ok=0
		echo "$m" | sed 's/^/        /'
		[ $ok -eq 1 ] && pass "$l: white-bar modulation <= $x x $r's, dark ramp unchanged" || bad "$l"
		;;
	esac
done
# pictures of the effects, for the eye
for l in "${legs[@]}"; do
	case $l in dim|mask*|bloom*) [ -f $I/${l}_6.hex ] && python3 crt_tohex2img.py $I/${l}_6.hex > /dev/null ;; esac
done
[ $fail -eq 0 ] && echo "ALL TESTS PASSED" || { echo "FAILURES"; exit 1; }
