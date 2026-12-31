#!/usr/bin/env bash
# mix.sh: volume 64 and the sum behind it (mix_tb.v)
cd "$(dirname "$0")"; R=../../rtl; OLD=${OLD:-../../vm_lib/oldrtl/rtl/minimig}; B=build/mix; mkdir -p $B
for m in paula_audio_mixer paula_audio_volume; do sed "s/paula_audio_mixer/&_old/; s/paula_audio_volume/&_old/" $OLD/$m.v > $B/${m}_old.v; done
iverilog -g2012 -o $B/tb mix_tb.v $B/*_old.v $R/minimig/paula_audio_{mixer,volume}.v $R/natty/natty_mix.v && vvp -n $B/tb
