#!/bin/bash
# FS-UAE with the OpenAARS's network card beside its own.
#   FSUAE=<built FS-UAE source tree, a copy of its own> LANCE=<path>/lance.c ./make.sh
# Afterwards: A2065_CARD=lance in the environment gives our card, anything else UAE's; A2065_TRACE=<file> writes every access as a script.
set -e
here=$(cd "$(dirname "$0")" && pwd)
FSUAE=${FSUAE:-$HOME/work/fsuae-net}
LANCE=$(realpath "${LANCE:-$here/../standin.c}")
hw=${NET_HW:-$(dirname "$LANCE")}; [ -f "$hw/net_hw.h" ] || hw=$here/../../../fw/ctrl/net
[ -f "$FSUAE/Makefile" ] || { echo "$FSUAE is not a configured FS-UAE" >&2; exit 2; }
[ "$(realpath "$FSUAE")" != "$(realpath -m "$HOME/work/fsuae-openaars")" ] || { echo "not in fsuae-openaars: others use it" >&2; exit 2; }
grep -q line_before "$FSUAE/src/a2065.cpp" || patch -d "$FSUAE" -p1 < "$here/a2065.patch"
o=$FSUAE/a2065-openaars; mkdir -p "$o"
printf '%s\n' '#include "net_hw.h"' '#undef EV_INIT' '#undef EV_STRT' '#undef EV_STOP' '#undef EV_TDMD' '#undef EV_RESET' > "$o/net_hw_c.h"
F="-O2 -g -Wall -DNET_MODEL -fexceptions -I$here -iquote $here/.. -I$hw -I$o"
gcc $F -c "$LANCE" -o "$o/lance.o"
g++ -std=c++20 $F -c "$here/../card.cpp" -o "$o/card.o"
g++ -std=c++20 $F -c "$here/glue.cpp" -o "$o/glue.o"
g++ -std=c++20 $F -c "$here/line.cpp" -o "$o/line.o"
cd "$FSUAE"
# The one changed file and the link, with the Makefile's own commands: a full make would build everything again.
depbase=src/.deps/a2065; cc=$(make -n src/a2065.o 2>/dev/null | grep '^g++'); cc=${cc#g++}; cc=${cc%%&&*}; eval "g++ -I$here ${cc%;*}"
ar r libuae.a src/a2065.o; ranlib libuae.a
ld=$(make -n fs-uae 2>/dev/null | grep '^g++.*-o fs-uae '); eval "${ld/-o fs-uae /-o fs-uae $o/glue.o $o/line.o $o/card.o $o/lance.o }"
ls -l "$FSUAE/fs-uae"
