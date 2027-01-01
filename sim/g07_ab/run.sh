#!/usr/bin/env bash
# run.sh [mutants]: Paula's sound channel and the CIA clock, old (vm_lib/oldrtl or OLD=<rtl/minimig of the base>) against new, and new against models written
# from the manual and the photos.  iverilog, a minute.  Mutants: MUT='<file> <sed command>'.
set -uo pipefail
cd "$(dirname "$0")"; R=../../rtl/minimig; OLD=${OLD:-../../vm_lib/oldrtl/rtl/minimig}; J=${J:-6}
run() { # tag, mutation (file, sed)
	local B=build/$1; rm -rf $B; mkdir -p $B; cp $R/cia_timerd.v $R/paula_audio_channel.v $B/
	if [ -n "${2:-}" ]; then local f=$B/${2%% *}.v; cp $f $B/before; sed -i -E "${2#* }" $f; cmp -s $f $B/before && { echo "$1: BROKEN, the edit changes nothing"; return 1; }; fi
	for m in cia_timerd paula_audio_channel; do sed "s/^module $m/module ${m}_old/" $OLD/$m.v > $B/${m}_old.v; done
	iverilog -g2012 -o $B/tod tod_ab.v $B/cia_timerd.v $B/cia_timerd_old.v && iverilog -g2012 -o $B/aud aud_ab.v $B/paula_audio_channel.v $B/paula_audio_channel_old.v || { echo "$1: BROKEN"; return 1; }
	local s; for s in ${SEEDS:-1 2 3}; do for b in ${BENCH:-tod aud}; do for m in 0 1; do echo "+mode=$m +seed=$s $B/$b"; done; done; done |
		xargs -P $J -I{} bash -c 'set -- {}; vvp -n $3 $1 $2 > $3.$1.$2.log' 
	if [ -z "${2:-}" ]; then cat $B/*.log; else grep -l FAIL $B/*.log | sed "s/.*\/\(...\)\.+mode=\(.\).*/\1 mode \2/" | sort | uniq -c | tr '\n' ' ' | sed "s/^/$1: /"; grep -q FAIL $B/*.log && echo || echo "$1: MISSED"; fi
}
if [ "${1:-}" = mutants ]; then while read -r n e; do [ -z "$n" ] || run "$n" "$e"; done < mutants.txt; else run plain; fi
