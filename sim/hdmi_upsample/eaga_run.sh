#!/bin/bash
# sim/hdmi_upsample: EAGA's raster (rtl/eaga/eaga_raster.v, S03) into the HDMI
# scaler: tb_crt_frame built with EAGA=1 (its +size= ...), the chipset's picture
# and its vertical blank pulse from the bench.  Sizes: see eaga_check.py.
#
#   sN_free   Apollo's size N, the chipset with NTSC fields: the raster by itself
#   sN_312    in step with 312-line pictures     sN_313   ... with 313 lines
#   sN_lace   ... with 312 and 313 in turn
#             each: HD frames of one length (free, 312: 750 +-1; 313: 752 +-1; lace: the two in turn), no vsync
#             fault, the scaler measures the size's W x H, every pixel stored once and in order (first column
#             included), the ring never read wrong; the picture the same in every HD frame and in all four legs
#   c8_N      8 bit, one clock a pixel: as 16 bit
#   jit       10, every third picture of the chipset a line longer than 313: never in step again
#   palntsc   13 (1024x768) in step, NTSC from field 10, PAL again from 18
#   stop      10 (1280x720), the chipset's pulses stop at field 10, come back at 18
#   aga       the chipset, size 10 at field 4, the chipset again at 12: its picture comes back (= leg pal)
#   p96       the driver's 1280x720, size 5 at field 4, the driver's again at 12
#   sizes     size 5 at field 1, size 10 at 10
# Mutants, must fail:  m_free (never in step, 313 lines), m_tap (the first column), m_stb (8 bit with the strobe of 16 bit)
# Usage: eaga_run.sh [leg ...] (default all; "quick": a leg of each kind).
# CRTC_JOBS simulations at a time (default 1); SIM: a prefix for each.
set -e
cd "$(dirname "$0")"
EAGA=1 ./crt_build.sh > /dev/null
B=build/eaga; mkdir -p $B
V=build/tb_crt_frame_eaga/Vtb
args() {
	local n=${1#s}; n=${n%%_*}
	local base="+crtc +crtcon=1000 +size=$n +first=${F:-9} +frames=1"
	case $1 in
	s*_free) echo "$base +ntsc +vbloff=0" ;;
	s*_312)  echo "$base" ;;
	s*_313)  echo "$base +long" ;;
	s*_lace) echo "$base +lace" ;;
	c8_*)    echo "+crtc +crtcon=1000 +size=${1#c8_} +clut8 +first=10 +frames=1" ;;
	palntsc) echo "+crtc +crtcon=1000 +size=13 +long +swfrom=10 +swto=18 +first=34 +frames=1" ;;
	jit)     echo "+crtc +crtcon=1000 +size=10 +long +jit +first=20 +frames=1" ;;
	stop)    echo "+crtc +crtcon=1000 +size=10 +long +vbloff=10 +vblon=18 +first=34 +frames=1" ;;
	aga)     echo "+crtc +crtcon=1000 +size=10 +sizeon=4 +size2=0 +size2on=12 +first=22 +frames=1" ;;
	pal)     echo "+crtc +crtcon=1000 +first=22 +frames=1" ;;
	p96)     echo "+crtc +crtcon=1 +size=5 +sizeon=8 +size2=0 +size2on=16 +long +first=26 +frames=1" ;;
	sizes)   echo "+crtc +crtcon=1000 +size=5 +size2=10 +size2on=10 +long +first=20 +frames=1" ;;
	m_free)  echo "+crtc +crtcon=1000 +size=10 +long +nofollow +first=12 +frames=1" ;;
	m_tap)   echo "+crtc +crtcon=1000 +size=18 +badtap +first=10 +frames=1" ;;
	m_stb)   echo "+crtc +crtcon=1000 +size=20 +clut8 +oldstb +first=10 +frames=1" ;;
	*) echo "unknown leg $1" >&2; return 1 ;;
	esac
}
legs=("$@")
[ "$1" = quick ] && legs=(s10_free s10_312 s10_313 s10_lace s18_313 s13_lace c8_20 jit stop aga pal m_free m_tap m_stb)
if [ ${#legs[@]} -eq 0 ]; then
	for n in $(seq 21); do for k in free 312 313 lace; do legs+=(s${n}_$k); done; done
	legs+=(c8_17 c8_18 c8_20 jit palntsc stop aga pal p96 sizes m_free m_tap m_stb)
fi
for l in "${legs[@]}"; do a=$(args $l); echo "$l $a"; done | \
	xargs -P ${CRTC_JOBS:-1} -L 1 bash -c 'l=$0; ${SIM:-nice -n 19} '$V' "$@" > '$B'/$l.log 2>&1 || echo "$l: simulation failed"'
python3 eaga_check.py $B "${legs[@]}"
