#!/bin/bash
# The Toccata sound card (rtl/openaars/toccata) against UAE's behaviour and the
# AD1848 data sheet; see toccata_tb.sv.  Verilator, about half a minute.
#
#   ./run.sh        the card in this tree: every case must pass
#   ./run.sh old    teeth: the card as it was at a4961d8b must fail
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
mode=${1:-new}
run=$HERE/build/$mode
mkdir -p "$run"
src=$ROOT/rtl/openaars/toccata
case $mode in
	new) want=PASS ;;
	old)
		want=FAIL
		mkdir -p "$run/rtl"
		for f in toccata toccata_fifo toccata_playback toccata_volume toccata_capture; do
			git -C "$ROOT" show "a4961d8b:rtl/openaars/toccata/$f.sv" > "$run/rtl/$f.sv"
		done
		# Verilator refuses structs written by both kinds of assignment: make
		# plain signals of them
		python3 - "$run/rtl/toccata.sv" <<-'PY'
			import re, sys
			t = open(sys.argv[1]).read()
			for n in ('fifo', 'cap'):
			    m = re.search(r'struct \{([^}]*)\} ' + n + ';', t)
			    d = re.sub(r'logic\s*(\[[^\]]*\])?\s*(\w+);', lambda k: f'logic {k[1] or ""} {n}_{k[2]};', m[1])
			    t = re.sub(r'(?<![\w.])' + n + r'\.(\w+)', n + r'_\1', t[:m.start()] + d + t[m.end():])
			open(sys.argv[1], 'w').write(t)
		PY
		src=$run/rtl ;;
	*) echo "usage: $0 [new|old]"; exit 2 ;;
esac
verilator --binary --timing -j 2 -Wno-fatal -Wno-lint -Wno-style --top-module toccata_tb \
	--Mdir "$run/obj" "$HERE/toccata_tb.sv" "$src"/toccata*.sv > "$run/compile.log" 2>&1 ||
	{ grep -m5 Error "$run/compile.log"; exit 1; }
"$run/obj/Vtoccata_tb" | tee "$run/run.log" | grep -E '^( |FAIL|=)'
grep -q "^=== $want" "$run/run.log" && echo "$mode: as expected ($want)"
