#!/bin/bash
# FS-UAE with the OpenAARS's network card and its serial line (wire.cpp).   FSUAE=<a built FS-UAE source tree, a copy of its own> ./make.sh
set -e
here=$(cd "$(dirname "$0")" && pwd); root=$here/../../../..; uae=$root/sim/net_uae; net=${NET:-$root/fw/ctrl/net}
FSUAE=${FSUAE:-$HOME/work/fsuae-n06}
[ -f "$FSUAE/Makefile" ] || { echo "$FSUAE is not a configured FS-UAE" >&2; exit 2; }
for shared in fsuae-openaars fsuae-net; do [ "$(realpath "$FSUAE")" != "$(realpath -m "$HOME/work/$shared")" ] || { echo "not in $shared: others use it" >&2; exit 2; }; done
grep -q line_before "$FSUAE/src/a2065.cpp" || patch -d "$FSUAE" -p1 < "$uae/fsuae/a2065.patch"
o=$FSUAE/a2065-n06; mkdir -p "$o"
printf '%s\n' '#include "net_hw.h"' '#undef EV_INIT' '#undef EV_STRT' '#undef EV_STOP' '#undef EV_TDMD' '#undef EV_RESET' > "$o/net_hw_c.h"
F="-O2 -g -Wall -DNET_MODEL -fexceptions -I$uae/fsuae -iquote $uae -I$net -I$o"
gcc $F -c "$net/lance.c" -o "$o/lance.o"
gcc $F -c "$net/link.c" -o "$o/link.o"
g++ -std=c++20 $F -c "$uae/card.cpp" -o "$o/card.o"
g++ -std=c++20 $F -c "$here/wire.cpp" -o "$o/wire.o"
cd "$FSUAE"
# The one changed file and the link, with the Makefile's own commands: a full make would build everything again.
depbase=src/.deps/a2065; cc=$(make -n -W src/a2065.cpp src/a2065.o 2>/dev/null | grep '^g++'); cc=${cc#g++}; cc=${cc%%&&*}; eval "g++ -I$uae/fsuae ${cc%;*}"
ar r libuae.a src/a2065.o; ranlib libuae.a
rm -f fs-uae
ld=$(make -n fs-uae 2>/dev/null | grep '^g++.*-o fs-uae '); eval "${ld/-o fs-uae /-o fs-uae $o/wire.o $o/card.o $o/lance.o $o/link.o }"
ls -l "$FSUAE/fs-uae"
