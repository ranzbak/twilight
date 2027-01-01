#!/usr/bin/env bash
# mix.sh [mutant]: volume 64 and the sum behind it (mix_tb.v); mutant: the jump to 0 or -1 at an overflow, which must FAIL
cd "$(dirname "$0")"; R=../../rtl; OLD=${OLD:-../../vm_lib/oldrtl/rtl/minimig}; B=build/mix; mkdir -p $B
for m in paula_audio_mixer paula_audio_volume; do sed "s/paula_audio_mixer/&_old/; s/paula_audio_volume/&_old/" $OLD/$m.v > $B/${m}_old.v; done
sed "${1:+s/{15{!sum/{15{sum/}" $R/natty/natty_mix.v > $B/natty_mix.v
iverilog -g2012 -o $B/tb mix_tb.v $B/*_old.v $R/minimig/paula_audio_{mixer,volume}.v $B/natty_mix.v && vvp -n $B/tb
