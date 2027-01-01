#!/usr/bin/env bash
# run.sh ref [commit]        the Denise files of a commit (default a7f83091, before G06) into ref/, renamed o_*; needs git
# run.sh build               build/ab.  FAULT='<file> <sed command>' plants a fault in the new one; CHIPSET_LUTRAM=1: with its registers in LUT RAM (F01)
# run.sh run <class> <seeds> [jobs]    scenes 1..<seeds> of a class (ab.cpp).  "none", "wrong", "not L3" must not appear; "open where it was closed" is a finding
set -euo pipefail
cd "$(dirname "$0")"; mkdir -p build; M=../../rtl/minimig
case $1 in
ref) rm -rf ref; mkdir ref; c=${2:-a7f83091}
	for f in $(git ls-tree --name-only "$c" $M/ | grep '/denise'); do git show "$c:./$f" | sed 's/\bdenise/o_denise/g' > "ref/o_$(basename "$f")"; done ;;
build) B=${BIN:-build/ab}.d; rm -rf "$B"; mkdir -p "$B"; cp $M/agnus*.v $M/denise*.v ref/o_*.v "$B/"
	[ "${CHIPSET_LUTRAM:-0}" = 0 ] || sed -i 's/CHIPSET_LUTRAM = 0/CHIPSET_LUTRAM = 1/' "$B"/denise*.v
	sed -E -i 's/^(\s+(copjmp1|copjmp2|strobe1|strobe2|strobe)) = /\1 <= /' "$B/agnus_copper.v"
	if [ -n "${FAULT:-}" ]; then f=${FAULT%% *}; cp "$B/$f.v" "$B/was"; sed -E -i -e "${FAULT#* }" "$B/$f.v"; ! cmp -s "$B/$f.v" "$B/was" || { echo "FAULT changed nothing"; exit 1; }; fi
	verilator --cc --exe --build -j 2 --top-module ab --Mdir "$B/obj" -o ab -O3 --x-assign fast --x-initial fast --no-timing -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-STMTDLY -Werror-IMPLICIT \
		-MAKEFLAGS "OPT_FAST=-O2 OPT_SLOW=-O0" ../agnus_ab/ab.vlt ab.sv "$B"/agnus*.v "$B"/denise*.v "$B"/o_*.v ../../rtl/sdram/dpram_inf_generic.v ab.cpp > "$B/log" 2>&1 || { grep -A4 "%Error\|error:" "$B/log" | head -40; exit 1; }
	mv "$B/obj/ab" "${BIN:-build/ab}" ;;
run) [ "$2" != 2 ] || exec "${BIN:-build/ab}" 2
	j=${4:-6} n=$(( ($3 + ${4:-6} - 1) / ${4:-6} ))
	seq 0 $((j - 1)) | xargs -P "$j" -I{} bash -c "${BIN:-build/ab} $2 \$(({} * $n + 1)) $n" |
		awk '/dots, /{d += $1; next} /^ *[0-9]+  /{c = $1; sub(/^ *[0-9]+  /, ""); k = $0; n[k] += c; next} !(k in f) || /^      / && !(k in g) {if (/^      /) g[k] = $0; else f[k] = $0}
			END {print d " dots"; for (k in n) printf "%9d  %s\n%s\n%s\n", n[k], k, f[k], g[k]}' ;;
esac
