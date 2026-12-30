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
#              Scaling sharp / area (Aspect 4:3, Edges CRT, the defaults);
#              nat50f nat60f: Aspect Fill (S5: dx 5/4 PAL, 9/8 NTSC, the old
#              scaler's 3.2 / 3.56 HD px per lowres pixel)
#   edge*      Edges (S5): the wide pattern (every sample of lines 26..310 /
#              22..260 white) = the model's within +-1 code, and its lit
#              width on row 360 within 2 px of the window's samples / dx:
#              edge50 CRT (1408 / (20/13) = 915), edge50w Full (the line's
#              1684 samples: 1095), edge50f Fill + CRT (1126), edge60f NTSC
#              Fill + CRT (1252)
#   fillold50  Aspect Fill + Edges Full on the CRT bench's frame
#              (build/amiga_frame.hex) = the model's, its lit width within 2
#              px of the old scaler's (7599d193: x 41..1249, 1209 px, S5
#              measured; Fill shows it at x 1..1209, CX's centring);
#              fillold60 NTSC: the old one cropped it at both sides (x
#              1..1279), Fill (1343 px wide) from x 1 on
#   nat31*     the chipset at 31 kHz (S4; +dbl: the doubled cols frame as a
#              native 624-line field): the sequencer's geometry, d = q (the
#              whole field, no drift), from the vsync's line: HD frame 8 =
#              nat_model.py's (mode c31_*, its source the writer's view of
#              the frame, tb_crt_frame +wrdump) within +-1 code, the ring
#              (lag 2..31, D 32), no vsync fault.  nat31 Sharp, nat31a Area,
#              nat31vp VPOS +8 (31 kHz lines: y moves, the restart follows)
#   rtgpos     RTG Video Pos (Paul's Q5, a nudge on the centring): rtg640
#              with HPOS +8, VPOS +4: rtg640's frame moved 8 px right and
#              4 / d = 6 rows down, within +-1 code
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
#   rtgn*      RTG through the sequencer (native-scaler-plan.md S3): the
#              cols pattern (nat_model.py pattern rtgWxH) as the RTG picture,
#              HD frame 8 = nat_model.py's (its RTG geometry is nat_seq.py,
#              the sequencer bit for bit) within +-1 code, nat_check.py
#              (a)..(d) (square pixels, centred, filling the height), the
#              ring (lag 2..63 / 31 / 15 lines, every word the wanted line's) and
#              no vsync fault.  Paul's P96 modes (FrameSize / Position /
#              SyncSize, 2026-12-18): rtg640 / rtg640a 640x480 at 28.36 MHz
#              (4 clk_114 a pixel), 1096 x 519, Sharp / Area: 960x720 at x
#              160; rtg720x480 720x480 1128 x 504 (square: 1080x720);
#              rtg800 / rtg800a 800x600 at 37.81 MHz (3 clk_114), 1206 x
#              629; and rtg640v 640x480 in 1081 x 525 (the lag drifts 23 of
#              D 32 lines); rtg768 / rtg768a 1024x768 at 60 Hz, 1173 x 806
#              (960x720, d 1.067: Area's box over 1 line, renormalised);
#              rtg320 320x256 in 1000 x 284 of 8 clk_114 (D 64); rtgclamp
#              640x480 in 946 x 600: 720 (q - d) outside the band, d clamped
#              to q - 26/720 (an 839x629 picture, centred, never torn);
#              rtgbp13 / 17 / 25: rtg640 with the back porch 13 / 17 / 25
#              lines: the same picture (the first line on row 0), no RTG_VB
#   rtgtall    1024x768 with 886 lines a frame (Picasso96Settings.txt): the
#              one listed mode whose band 12288 ring words narrow (20
#              lines, 26 with 16384): fewer rows, the model's picture, no tear
#   ringw*     the ring at its limit, each band's worst case (coded pixel):
#              ringw512 ringw816 ringw832 ringw1024 ringw1024b (the reader
#              faster than the writer) ringw1664 ringw2048, and ringw2100, a line longer
#              than the writer takes: cut at 2048 samples (W 2048), nothing
#              written into the next line.  Every word read is the wanted
#              line's (ring check: tb_crt_frame's tags), "words U" < the ring
#   rtgvsin    1280x720 with vsync inside the active lines (+rtgvbp=-10): W
#              1280 measured every frame, the count not saturating (plan A2;
#              S2's wrrtgvs); the line the restart falls in is the next
#              frame's line -1; the sequencer moves the restart up (L 16) so
#              all 715 lines land in a frame: H 715 from writer frame 6 on
#   rtgsw      a mode switch 640x480 -> 1280x720 (field 8) -> 640x480 (field
#              16, i_rtg stays 1): per switch at most 3 HD frames of another
#              length (the source field the switch cuts, the restart at the
#              new length's first negedge, the one jump to the new move,
#              Paul's Q6), black frames until the geometry holds, then steady
#              (scl_check.py switch); HD frame 26 = the model's 640x480
#   rtgsw320   1280x720 -> 320x256 (B02): the switch from line 435 of the one to line 100
#              of the other left the screen black for good, the restart never
#              coming out of the picture (its place was measured from itself);
#              at most 4 HD frames of another length (measured: also a 5-line one)
#   sw720 sw720b   Workbench (PAL) -> RTG 1280x720, Paul's exact mode (V5
#              board 2026-12-18: 16-bit 1504 x 754 at 56.72 MHz, hsync 22,
#              active from 224, vsync 4 lines 16 after the picture; sw720b
#              his 8-bit timing, vsync 5 lines 15 after): the switch check
#              as rtgsw but at most 2 (no cut field), then 1:1 (rtg_check.py)
#              and the ring
#   seqcons    nat_seq.py consistency: the sequencer's formulas on the
#              chipset's inputs give its RATIO_VB50/60 and RATIO_YB50/60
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
# Renamed in S3: wrrtgvs -> rtgvsin.
# Added in S4 + S5: nat50f nat60f, edge*, fillold50/60, nat31*, rtgpos.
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
# the chipset 15 kHz legs: leg -> "model mode, kernel, cfg, source (cols /
# wide: nat_model.py pattern; else a bench frame), expected lit width (wide)"
declare -A NCHIP=(
	[nat50s]="chip50 sharp 1000 cols"
	[nat50a]="chip50 area 2000 cols"
	[nat60s]="chip60 sharp 1000 cols"
	[nat60a]="chip60 area 2000 cols"
	[nat50f]="chip50f sharp 1004 cols"
	[nat60f]="chip60f sharp 1004 cols"
	[edge50]="chip50 sharp 1000 wide 915.2"
	[edge50w]="chip50w sharp 1008 wide 1094.6"
	[edge50f]="chip50f sharp 1004 wide 1126.4"
	[edge60f]="chip60f sharp 1004 wide 1251.6"
	[fillold50]="chip50fw sharp 100c build/amiga_frame.hex 1209"
	[fillold60]="chip60fw sharp 100c build/amiga_frame.hex crop"
)
for l in "${!NCHIP[@]}"; do
	read md k c src w <<< "${NCHIP[$l]}"
	n=""; [ ${md:4:2} = 60 ] && n="+ntsc "
	f=$src; [ $src = cols ] && f=build/nat_${md:0:6}.hex; [ $src = wide ] && f=build/nat_${md:0:6}_wide.hex
	ARGS[$l]="$n+frame=$f +cfg=$c +first=8 +frames=1 +out=$B/$l"
done
for k in nat31:1000 nat31a:2000 nat31vp:"1000 +voff=8"; do
	ARGS[${k%%:*}]="+dbl +frame=build/nat_chip50.hex +cfg=${k#*:} +vpdebug +first=8 +frames=1 +out=$B/${k%%:*} +wrdump=$B/${k%%:*}.wr"
done
for k in rtg720:+rtg720 rtg1024:"+rtg720 +rtgw=1024" rtg720c:+rtg720c rtgvsin:"+rtg720 +rtgvbp=-10"; do
	ARGS[${k%%:*}]="${k#*:} +first=8 +frames=2 +out=$B/${k%%:*}"
done
# the sequencer's RTG legs: leg -> "model mode, kernel, ring lag max (D - 1), bench timing"
R640="+rtgw=640 +rtgh=480 +rtght=1096 +rtgvt=519 +rtgcpp=4 +rtghs=272 +rtgha0=408 +rtgvs=5 +rtgfp=20"
declare -A NRTG=(
	[rtg640]="rtg640x480 sharp 31 $R640"
	[rtg640a]="rtg640x480 area 31 $R640"
	[rtg640v]="rtg640x480 sharp 31 +rtgw=640 +rtgh=480 +rtght=1081 +rtgvt=525 +rtgcpp=4 +rtghs=272 +rtgha0=408 +rtgvs=5 +rtgfp=20"
	[rtg720x480]="rtg720x480 sharp 31 +rtgw=720 +rtgh=480 +rtght=1128 +rtgvt=504 +rtgcpp=4 +rtghs=272 +rtgha0=368 +rtgvs=5 +rtgfp=12"
	[rtg800]="rtg800x600 sharp 31 +rtgw=800 +rtgh=600 +rtght=1206 +rtgvt=629 +rtgcpp=3 +rtghs=192 +rtgha0=342 +rtgvs=5 +rtgfp=15"
	[rtg800a]="rtg800x600 area 31 +rtgw=800 +rtgh=600 +rtght=1206 +rtgvt=629 +rtgcpp=3 +rtghs=192 +rtgha0=342 +rtgvs=5 +rtgfp=15"
	[rtg768]="rtg1024x768 sharp 31 +rtgw=1024 +rtgh=768 +rtght=1173 +rtgvt=806 +rtgcpp=2 +rtghs=40 +rtgha0=100 +rtgvs=5 +rtgfp=3"
	[rtg768a]="rtg1024x768 area 31 +rtgw=1024 +rtgh=768 +rtght=1173 +rtgvt=806 +rtgcpp=2 +rtghs=40 +rtgha0=100 +rtgvs=5 +rtgfp=3"
	[rtg320]="rtg320x256 sharp 63 +rtgw=320 +rtgh=256 +rtght=1000 +rtgvt=284 +rtgcpp=8 +rtghs=64 +rtgha0=164 +rtgvs=5 +rtgfp=3"
	[rtgclamp]="rtg640x480_t3784 sharp 31 +rtgw=640 +rtgh=480 +rtght=946 +rtgvt=600 +rtgcpp=4 +rtghs=100 +rtgha0=200 +rtgvs=5 +rtgfp=40"
	[rtgtall]="rtg1024x768_t2560 sharp 31 +rtgw=1024 +rtgh=768 +rtght=1280 +rtgvt=885 +rtgcpp=2 +rtghs=64 +rtgha0=160 +rtgvs=8 +rtgfp=18"
	[rtgbp13]="rtg640x480 sharp 31 $R640 +rtgvbp=13"
	[rtgbp17]="rtg640x480 sharp 31 $R640 +rtgvbp=17"
	[rtgbp25]="rtg640x480 sharp 31 $R640 +rtgvbp=25"
)
for l in "${!NRTG[@]}"; do
	read md k hi t <<< "${NRTG[$l]}"
	c=""; [ $k = area ] && c="+cfg=2000 "
	ARGS[$l]="+rtg720 $t +rtgimg=build/nat_${md%_t*}.hex $c+first=8 +frames=1 +out=$B/$l"
done
ARGS[ringw512]="+rtg720 +rtgw=512 +rtgh=1057 +rtght=649 +rtgvt=1163 +rtgcpp=3 +rtghs=12 +rtgha0=20 +rtgvs=3 +rtgfp=5 +first=8 +frames=2"
ARGS[ringw816]="+rtg720 +rtgw=816 +rtgh=1105 +rtght=1601 +rtgvt=1180 +rtgcpp=1 +rtghs=12 +rtgha0=20 +rtgvs=3 +rtgfp=28 +first=8 +frames=2"
ARGS[ringw832]="+rtg720 +rtgw=832 +rtgh=1088 +rtght=1623 +rtgvt=1164 +rtgcpp=1 +rtghs=12 +rtgha0=20 +rtgvs=3 +rtgfp=12 +first=8 +frames=2"
ARGS[ringw1024b]="+rtg720 +rtgw=1024 +rtgh=1149 +rtght=1928 +rtgvt=1175 +rtgcpp=1 +rtghs=12 +rtgha0=20 +rtgvs=3 +rtgfp=4 +first=8 +frames=2"
ARGS[ringw1024]="+rtg720 +rtgw=1024 +rtgh=480 +rtght=1349 +rtgvt=560 +rtgcpp=3 +rtghs=40 +rtgha0=100 +rtgvs=5 +rtgfp=3 +first=8 +frames=2"
ARGS[ringw1664]="+rtg720 +rtgw=1664 +rtgh=1188 +rtght=1849 +rtgvt=1226 +rtgcpp=1 +rtghs=30 +rtgha0=60 +rtgvs=5 +rtgfp=3 +first=8 +frames=2"
ARGS[ringw2048]="+rtg720 +rtgw=2048 +rtgh=1000 +rtght=2130 +rtgvt=1064 +rtgcpp=1 +rtghs=20 +rtgha0=50 +rtgvs=5 +rtgfp=3 +first=8 +frames=2"
ARGS[ringw2100]="+rtg720 +rtgw=2100 +rtgh=1000 +rtght=2200 +rtgvt=1030 +rtgcpp=1 +rtghs=20 +rtgha0=50 +rtgvs=5 +rtgfp=3 +first=8 +frames=2"
ARGS[rtgpos]="+rtg720 $R640 +rtgimg=build/nat_rtg640x480.hex +hoffrtg=8 +voffrtg=4 +first=8 +frames=1 +out=$B/rtgpos"
ARGS[rtgsw]="+rtg720 $R640 +rtgimg=build/nat_rtg640x480.hex +rtgsw=8 +first=26 +frames=1 +out=$B/rtgsw"
ARGS[rtgsw320]="+rtg720 +rtgw=320 +rtgh=256 +rtght=1000 +rtgvt=284 +rtgcpp=8 +rtghs=64 +rtgha0=164 +rtgvs=5 +rtgfp=3 +rtgimg=build/nat_rtg320x256.hex +rtgsw=8 +rtgswv=440 +rtgswv2=100 +first=26 +frames=1 +out=$B/rtgsw320"
ARGS[sw720]="+swrtg=6 +rtghs=22 +rtgha0=224 +rtgvs=4 +rtgfp=16 +first=12 +frames=2 +out=$B/sw720"
ARGS[sw720b]="+swrtg=6 +rtghs=22 +rtgha0=224 +rtgvs=5 +rtgfp=15 +first=12 +frames=2 +out=$B/sw720b"
ALL="rat50 rat60 ratarea50 ratlace50 ratlace60 ratf60 ratvp50 ratvm50 ratvp60 ratvm60"
ALL="$ALL nat50s nat50a nat60s nat60a nat50f nat60f edge50 edge50w edge50f edge60f fillold50 fillold60"
ALL="$ALL nat31 nat31a nat31vp rtg720 rtg1024 rtg720c rtgvsin"
ALL="$ALL rtg640 rtg640a rtg640v rtg720x480 rtg800 rtg800a rtg768 rtg768a rtg320 rtgclamp rtgtall ringw512 ringw816 ringw832 ringw1024 ringw1024b ringw1664 ringw2048 ringw2100 rtgbp13 rtgbp17 rtgbp25"
ALL="$ALL rtgpos rtgsw rtgsw320 sw720 sw720b seqcons tables unitlin natmodel"
legs=("$@"); [ ${#legs[@]} -eq 0 ] && legs=($ALL)
# rtgpos compares against rtg640's frame
[[ " ${legs[*]} " == *" rtgpos "* && " ${legs[*]} " != *" rtg640 "* ]] && legs+=(rtg640)
[ -f build/nat_chip50.hex ] || python3 nat_model.py pattern chip50 build/nat_chip50.hex
[ -f build/nat_chip60.hex ] || python3 nat_model.py pattern chip60 build/nat_chip60.hex
for md in chip50 chip60; do [ -f build/nat_${md}_wide.hex ] || python3 nat_model.py pattern $md build/nat_${md}_wide.hex wide; done
for md in rtg640x480 rtg720x480 rtg800x600 rtg1024x768 rtg320x256; do
	[ -f build/nat_$md.hex ] || python3 nat_model.py pattern $md build/nat_$md.hex
done
for l in "${legs[@]}"; do [ -n "${ARGS[$l]}" ] && echo "$l ${ARGS[$l]}"; done | \
	xargs -P ${SCALER_JOBS:-2} -L 1 bash -c 'l=$0; build/tb_crt_frame/Vtb "$@" > '"$B"'/$l.log 2>&1 || echo "$l: simulation failed"'
fail=0
pass() { echo "  pass  $1"; }
bad()  { echo "  FAIL  $1"; fail=1; }
for l in "${legs[@]}"; do
	case $l in
	ringw*)
		w=${l#ringw}; w=${w%b}; [ $w = 2100 ] && w=2048
		m=$(python3 scl_check.py ring $B/$l.log 8 2 48) && pass "$l: ring $m" || bad "$l: ring $m"
		# (ringw512's and ringw1024's source starts inside its picture: its first word is black, 1 bad)
		m=$(grep '^wr check:' $B/$l.log); n=0; [[ $l = ringw512 || $l = ringw1024 ]] && n=1
		[[ $m =~ ^wr\ check:\ [1-9][0-9]*\ writes,\ $n\ bad$ ]] && pass "$l: $m" || bad "$l: $m"
		m=$(grep '^wr frame:' $B/$l.log | tail -1); [[ $m == "wr frame: W $w "* ]] && pass "$l: $m" || bad "$l: $m"
		grep -q '^vsync FAIL' $B/$l.log && bad "$l: $(grep -c '^vsync FAIL' $B/$l.log) vsync faults"
		;;
	rtgsw*|sw720*)
		mx=2; [[ $l = rtgsw* ]] && mx=3; [ $l = rtgsw320 ] && mx=4
		m=$(python3 scl_check.py switch $B/$l.log $mx) && pass "$l: $(echo "$m" | tr '\n' ' ')" || bad "$l: $(echo "$m" | tr '\n' ' ')"
		if [[ $l = rtgsw* ]]; then
			md=rtg640x480; hi=31; [ $l = rtgsw320 ] && { md=rtg320x256; hi=63; }
			m=$(python3 nat_model.py compare $md sharp cols $B/${l}_26.hex) && pass "$l: frame 26 $m" || bad "$l: frame 26 $m"
			m=$(python3 scl_check.py ring $B/$l.log 21 2 $hi) && pass "$l: ring $m" || bad "$l: ring $m"
		else
			m=$(python3 rtg_check.py 1280 0 1 $B/$l 12 13) && pass "$l: $m" || bad "$l: $m"
			m=$(python3 scl_check.py ring $B/$l.log 10 2 15) && pass "$l: ring $m" || bad "$l: ring $m"
			m=$(grep '^wr check:' $B/$l.log); [[ $m =~ ^wr\ check:\ [1-9][0-9]*\ writes,\ 0\ bad$ ]] && pass "$l: $m" || bad "$l: $m"
		fi
		m=$(grep '^vsync check' $B/$l.log); [[ $m =~ \ 0\ faults$ ]] && pass "$l: $m" || bad "$l: $m"
		;;
	seqcons)
		m=$(python3 nat_seq.py consistency | tr '\n' ' ') && pass "$l: $m" || bad "$l: $m"
		;;
	rtgpos)
		# rtg640's frame (run with it) moved 8 px right, 6 rows down
		m=$(python3 -c "
import sys, numpy as np, nat_check as C
a, b = C.load(sys.argv[1]).astype(int), C.load(sys.argv[2]).astype(int)
d = np.abs(b[6:, 8:] - a[:-6, :-8]).max()
print('rtg640 moved (8, 6): max difference %d code(s)' % d); sys.exit(int(d > 1))" $B/rtg640_8.hex $B/rtgpos_8.hex) \
			&& pass "$l: $m" || bad "$l: $m"
		grep -q '^vsync FAIL' $B/$l.log && bad "$l: $(grep -c '^vsync FAIL' $B/$l.log) vsync faults"
		;;
	nat31*)
		md=$(python3 nat_model.py fromwr $B/$l.wr $B/$l.log 3632 $B/${l}_src.hex)
		[ $l = nat31vp ] && md=${md}_v8
		k=sharp; [ $l = nat31a ] && k=area
		m=$(python3 nat_model.py compare $md $k $B/${l}_src.hex $B/${l}_8.hex) && pass "$l: $m" || bad "$l: $m"
		m=$(python3 scl_check.py ring $B/$l.log 8 2 31) && pass "$l: ring $m" || bad "$l: ring $m"
		grep -q '^vsync FAIL' $B/$l.log && bad "$l: $(grep -c '^vsync FAIL' $B/$l.log) vsync faults"
		python3 -c "import nat_check as C, sys; from PIL import Image; Image.fromarray(C.load(sys.argv[1])).save(sys.argv[2])" \
			$B/${l}_8.hex $B/$l.png
		;;
	rtg*)
		if [ -n "${NRTG[$l]}" ]; then
			read md k hi t <<< "${NRTG[$l]}"
			m=$(python3 nat_model.py compare $md $k cols $B/${l}_8.hex) && pass "$l: $m" || bad "$l: $m"
			m=$(python3 nat_check.py $md $k $B/${l}_8.hex) && pass "$l: nat_check $(echo "$m" | tail -1 | sed 's/^ *//')" \
				|| bad "$l: nat_check $m"
			m=$(python3 scl_check.py ring $B/$l.log 8 2 $hi) && pass "$l: ring $m" || bad "$l: ring $m"
			grep -q '^vsync FAIL' $B/$l.log && bad "$l: $(grep -c '^vsync FAIL' $B/$l.log) vsync faults"
			python3 -c "import nat_check as C, sys; from PIL import Image; Image.fromarray(C.load(sys.argv[1])).save(sys.argv[2])" \
				$B/${l}_8.hex $B/$l.png
			continue
		fi
		w=1280; dx=0; hi=15
		[ $l = rtg1024 ] && { w=1024; hi=31; }
		[ $l = rtg720c ] && dx=clut
		if [ $l != rtgvsin ]; then
			m=$(python3 rtg_check.py $w $dx 1 $B/$l 8 9) && pass "$l: $m" || bad "$l: $m"
			m=$(python3 scl_check.py ring $B/$l.log 8 2 $hi) && pass "$l: ring $m" || bad "$l: ring $m"
			[ "$(grep -cE '^rtg path (8|9): rtg$' $B/$l.log)" = 2 ] && pass "$l: frames 8, 9 on the rtg path" \
				|| bad "$l: not on the rtg path: $(grep -E '^rtg path (8|9):' $B/$l.log | tr '\n' ' ')"
		fi
		# the writer: every coded pixel once, in order; W x H measured every frame from the third on
		m=$(grep '^wr check:' $B/$l.log); [[ $m =~ ^wr\ check:\ [1-9][0-9]*\ writes,\ 0\ bad$ ]] && pass "$l: $m" || bad "$l: $m"
		# (rtgvsin: its source has 715 lines, rt_y 5..719; S2 lost the line the
		# restart fell in (H 714), the S3 move (top 16) keeps it: H 715 once settled)
		h=" H 720"; n=3; [ $l = rtgvsin ] && { h=" H 715"; n=6; }
		[ $l = rtgvsin ] && { m=$(python3 scl_check.py ring $B/$l.log 8 2 $hi) && pass "$l: ring $m" || bad "$l: ring $m"; }
		m=$(grep '^wr frame:' $B/$l.log | tail -n +$n | sort | uniq -c | tr -s ' ' | tr '\n' ';')
		[ "$(grep '^wr frame:' $B/$l.log | tail -n +$n | grep -vc "W $w top .*$h band")" = 0 ] && pass "$l: $m" || bad "$l: writer frames: $m"
		# the vsync check at the pins (tb_crt_frame.v): one 5-line pulse per HD frame
		grep -q '^vsync FAIL' $B/$l.log && bad "$l: $(grep -c '^vsync FAIL' $B/$l.log) vsync faults, first: $(grep -m1 '^vsync FAIL' $B/$l.log)"
		;;
	nat5*|nat6*|edge*|fillold*)
		read md k c src w <<< "${NCHIP[$l]}"
		f=$src; [ $src = cols ] && f=build/nat_${md:0:6}.hex; [ $src = wide ] && f=build/nat_${md:0:6}_wide.hex
		m=$(python3 nat_model.py compare $md $k $f $B/${l}_8.hex) && pass "$l: $m" || bad "$l: $m"
		if [ $src = cols ]; then
			m=$(python3 nat_check.py $md $k $B/${l}_8.hex) && pass "$l: nat_check $(echo "$m" | tail -1 | sed 's/^ *//')" \
				|| bad "$l: nat_check $m"
		fi
		# the lit width within 2 px: wide, of row 360; the old scaler's frame,
		# of every row (crop: wider than the screen, from x 1 on, as the old)
		if [ $src != cols ]; then
			m=$(python3 -c "
import sys, numpy as np, nat_check as C
a = C.load(sys.argv[1]).max(2)
r = a[360] if sys.argv[2] == 'wide' else a.max(0)
c = np.nonzero(r)[0]; w = c[-1] - c[0] + 1
ok = c[0] <= 1 and w >= 1270 if sys.argv[3] == 'crop' else abs(w - float(sys.argv[3])) <= 2
print('lit x %d..%d, %d px (want %s)' % (c[0], c[-1], w, sys.argv[3])); sys.exit(int(not ok))" $B/${l}_8.hex $src $w) \
				&& pass "$l: $m" || bad "$l: $m"
		fi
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
