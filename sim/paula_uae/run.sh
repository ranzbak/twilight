#!/usr/bin/env bash
# run.sh <adf>...   each program on an A500 (1 MB), from a ROM of ../agnus_uae/loader.s (KS=1: from its disk under Kickstart 1.3, as vAmiga's pictures and the
# photos were made; five times slower; also for boot blocks that mkrom.py does not know), once on UAE alone and once with our Paula and CIAs in it (build/chips.so).
# Leaves build/<set>/<name>.ppm (the picture) and .log (what a program sees of the chips, uae.patch) with <set> = uae or $SET (chips); compare.py compares.
# In the environment: SET and CHIPS another shared object (chips.sh with a fault), OCS=1 the old Agnus and Denise, ONLY=uae or ONLY=chips, FROM the frame after the start of the program (60), SPEED of the drive (800 per cent), X more options for uae.py.
set -euo pipefail
cd "$(dirname "$0")"
export UAE=${UAE:-$HOME/.cache/g05/fsuae/fs-uae}
ROM=${ROM:-$HOME/work/amiga/kickstart/Kickstart-v1.3-rev34.5-1987-Commodore-A500-A1000-A2000-CDTV.rom}
SET=${SET:-chips} FROM=${FROM:-60}
C=${CHIPS:-$PWD/build/$SET.so}
[ -s ../agnus_uae/build/loader.bin ] || ../agnus_uae/run.sh build loader
one() { # set name adf
	mkdir -p "build/$1"
	local rom=$PWD/build/$1/$2.rom disk=(-c floppy_drive_count=0)
	if [ -n "${KS:-}" ] || ! python3 -I ../agnus_uae/mkrom.py ../agnus_uae/build/loader.bin "$3" "$rom" 2> /dev/null; then
		rm -f "$rom"; rom=$ROM; disk=(-c floppy_drive_count=1 -c "floppy_drive_0 = $3" -c "floppy_drive_speed = ${SPEED:-800}")
	fi
	G05_LOG="$PWD/build/$1/$2.log" G05_PIC="$PWD/build/$1/$2.ppm" ../agnus_uae/uae.py A500 "$rom" "$PWD/build/$1/$2.dma" -f "$FROM" -t $((FROM+1)) -s 110 "${disk[@]}" \
		-c 'chip_memory = 512' -c 'slow_memory = 512' ${OCS:+-c 'uae_chipset = ocs'} ${X:-} || echo "$2: no end on $1"
	rm -f "$PWD/build/$1/$2.rom" "$PWD/build/$1/$2.dma"
}
for a; do
	n=$(basename "$a" .adf)
	[ "${ONLY:-uae}" != uae ] || CHIPS='' one uae "$n" "$a"
	[ "${ONLY:-chips}" != chips ] || CHIPS=$C one "$SET" "$n" "$a"
done
