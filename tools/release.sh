#!/usr/bin/env bash
# release.sh - pack a built image for people without Vivado: bitstream, flash file, SD card files, Amiga files.
#
#   BOARD=<as for the build> tools/release.sh <bitstream> <version>      build/release/twilight-<version>-<BOARD>.zip
#
# Run it in the checkout the bitstream was built from, at the commit that gets the release's tag: the firmware is built
# here, and the boot loader in the bitstream refuses one that does not fit.  Publishes nothing.
set -euo pipefail
[ $# = 2 ] && [ -s "$1" ] || { sed -n 2,7p "$0"; exit 1; }
T=$(cd "$(dirname "$0")/.." && pwd); bit=$(readlink -f "$1") v=$2 b=${BOARD:-qmtech}
case $b in qmtech|qmtech-aars-v4) mb=16;; qmtech-v01|qmtech-v01-aars-v4) mb=8;; *) echo "BOARD=$b?"; exit 1;; esac      # as in flash.tcl
cd "$T"
[ -z "$(git status --porcelain --untracked-files=no)" ] || [ "${DIRTY:-0}" = 1 ] || { echo "uncommitted changes: a release must be a commit (DIRTY=1: a trial)"; exit 1; }
n=twilight-$v-$b O=$T/build/release; D=$O/$n; rm -rf "$D" "$O/$n.zip"; mkdir -p "$D"/{sdcard,amiga} "$O/fw"
make -C fw/ctrl B="$O/fw" > "$O/fw.log" 2>&1 || { tail "$O/fw.log"; exit 1; }
cp "$bit" "$D/twilight.bit"
echo "write_cfgmem -force -format mcs -size $mb -interface SPIx4 -loadbit {up 0x0 $D/twilight.bit} -file $D/twilight.mcs" > "$O/mcs.tcl"
tools/vivado/viv -mode batch -nolog -nojournal -source "$O/mcs.tcl" > "$O/mcs.log" 2>&1 || { tail "$O/mcs.log"; exit 1; }
[ -s "$D/twilight.mcs" ] || { tail "$O/mcs.log"; exit 1; }; rm -f "$D/twilight.prm"
cp "$O/fw/RV32OSDB.BIN" "$D/sdcard/"
cp sw/mkdrivesounds/drivesnd.bin "$D/sdcard/DRIVESND.BIN"
for e in art bal cop; do cp amiga_sw/boingball/minimig.$e "$D/sdcard/MINIMIG.${e^^}"; done
cp amiga_sw/rtg/minimig.card amiga_sw/Set68080/Set68080 "$D/amiga/"      # not MinimigUtils.adf: programs of others are in it
cp LICENSE "$D/"
sed -e "s/@V@/$v/; s/@B@/$b/; s/@C@/$(git rev-parse HEAD)/; s/@S@/$(git submodule status lib/AP68080 | tr -d ' +-' | cut -c1-40)/" doc/release-readme.txt > "$D/README.txt"
(cd "$D" && find . -type f ! -name SHA256SUMS | sort | xargs sha256sum > SHA256SUMS)
(cd "$O" && zip -qr -X "$n.zip" "$n")
# nothing of somebody else's may be in it
! find "$D" -type f | grep -iE 'kick|rom\.key|extended\.rom|\.hdf|68040\.library|toccata|roadshow' || { echo "NOT TO BE PUBLISHED"; rm -f "$O/$n.zip"; exit 1; }
unzip -l "$O/$n.zip"; echo "$O/$n.zip"
