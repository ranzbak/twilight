#!/bin/bash
# The card's firmware (lance.c) against UAE's A2065.
#   ./run.sh [bench options]            the stand-in (standin.c): the bench itself
#                                       without options: directed, random, and the real driver's script
#   LANCE=<path>/lance.c ./run.sh ...   the real one; net_hw.h is taken from beside it
#   ./run.sh --build                  compile only, print the path of the program
#   ./run.sh --mutants                  every planted error of the stand-in and of the logic must be found by the check that is named here
# NO_UAE=1: without the reference, for a machine that has no UAE: only the directed tests, --directed or --mutants.
# RTL=<path>/a2065.v: the real register file (Verilator) runs beside the model of it, and every access is compared.
# UAE_SRC: the src/ directory of an FS-UAE or WinUAE source tree.  Its a2065.cpp is compiled from there, not copied.
set -e
here=$(cd "$(dirname "$0")" && pwd); cd "$here"
UAE_SRC=${UAE_SRC:-$HOME/work/fsuae-openaars/src}
LANCE=${LANCE:-$here/standin.c}
[ -n "$NO_UAE" ] || [ -f "$UAE_SRC/a2065.cpp" ] || { echo "no a2065.cpp in UAE_SRC=$UAE_SRC" >&2; exit 2; }
hw=${NET_HW:-$(dirname "$(realpath "$LANCE")")}; [ -f "$hw/net_hw.h" ] || hw=$here/../../fw/ctrl/net
[ -f "$hw/net_hw.h" ] || { echo "net_hw.h: neither beside $LANCE nor in fw/ctrl/net; set NET_HW" >&2; exit 2; }
hw=$(realpath "$hw")
b=$here/build/$(echo "$LANCE $hw $NO_UAE $RTL" | md5sum | cut -c1-8); mkdir -p "$b/stub/uae"
for h in sysconfig sysdeps options uae/memory custom newcpu a2065 ethernet crc32 savestate autoconf; do echo '#include "uae_stub.h"' > "$b/stub/$h.h"; done
# The enumerations of card.h have the names of net_hw.h's macros: only the functions are wanted in C++.
printf '%s\n' '#include "net_hw.h"' '#undef EV_INIT' '#undef EV_STRT' '#undef EV_STOP' '#undef EV_TDMD' '#undef EV_RESET' > "$b/stub/net_hw_c.h"
F="-O1 -g -Wall -Wextra -fsanitize=address,undefined -fno-sanitize-recover=undefined -fexceptions -DNET_MODEL -iquote $here -I$b/stub -I$hw"
V=; if [ -n "$RTL" ]; then
	verilator --cc -O3 -Wno-fatal -Wno-lint -Wno-style --top-module a2065 --prefix Va2065 -y "$(dirname "$(realpath "$RTL")")" --Mdir "$b/vl" "$(realpath "$RTL")" >&2
	make -s -C "$b/vl" -f Va2065.mk Va2065__ALL.a verilated.o verilated_threads.o OPT_FAST=-O2 >&2
	V="$b/vl/Va2065__ALL.a $b/vl/verilated.o $b/vl/verilated_threads.o"
	R=$(sed -n 's/^VERILATOR_ROOT = //p' "$b/vl/Va2065.mk"); g++ -std=c++20 -O2 -g -iquote "$here" -isystem "$R/include" -I"$b/vl" -c "$here/rtl_card.cpp" -o "$b/rtl_card.o"; V="$b/rtl_card.o $V"
	F="$F -DRTL"
fi
( cd "$b"
  g++ -std=c++20 -O1 -g -w -fsanitize=address -iquote "$here" -I"$b/stub" ${NO_UAE:+-DNO_UAE} -DUAE_CPP="\"$UAE_SRC/a2065.cpp\"" -c "$here/uae_ref.cpp" -o uae_ref.o & p1=$!
  g++ -std=c++20 $F -c "$here/bench.cpp" -o bench.o & p2=$!
  g++ -std=c++20 $F -c "$here/card.cpp" -o card.o
  gcc $F -c "$(realpath "$LANCE")" -o lance.o
  wait $p1; wait $p2
  g++ -fsanitize=address,undefined uae_ref.o bench.o card.o lance.o $V -pthread -o bench )
[ "$1" = --build ] && { echo "$b/bench"; exit; }
[ $# -gt 0 ] || { "$b/bench"; exec "$b/bench" --play scripts/driver.txt; }
[ "$1" = --mutants ] || exec "$b/bench" "$@"

one() {
	bug=$1 check=$2
	case $check in random:*) [ -z "$NO_UAE" ] || exit 0
		out=$("$b/bench" --bug "$bug" --random --count "${COUNT:-60}" 2>&1 || true); hit="FAIL random seed [0-9]*: ${check#random:}:";;
	*) out=$("$b/bench" --bug "$bug" --test "$check" 2>&1 || true); hit="FAIL $check:";; esac
	if grep -q "$hit" <<<"$out"; then echo "found     $bug: $(grep -m1 "$hit" <<<"$out" | cut -c1-170)"
	else echo "NOT FOUND $bug by $check: $(grep FAIL <<<"$out" | cut -c1-120)"; exit 1; fi
}
export -f one; export b
xargs -P "${JOBS:-1}" -L 1 bash -c 'one "$0" "$1"' < mutants.txt
