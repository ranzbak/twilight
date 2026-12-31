#!/usr/bin/env bash
# One channel of Paula's sound (channel_tb.v) and her mixer (../paula_uae/volume.sv).  iverilog, seconds.
#   ./run.sh         MUT=<name> ./run.sh   a planted fault, MUST FAIL        ./run.sh mutants   all of them
set -e
cd "$(dirname "$0")"; R=../../rtl/minimig; B=build/${MUT:-run}
declare -A M=(   # file, sed-expression
  [len2]="paula_audio_channel /AUDIO_STATE_2: /,/AUDIO_STATE_3: /s/lencount = 1'b0;  .*/lencount = ~lenfin;/"      # as before G07: the first round lacks its last word
  [early]="paula_audio_channel s/AUDxIR = cck;  .*/AUDxIR = 1'b1;/"      # as before G07: the Copper's AUDxDAT is not played
  [never]="paula_audio_channel s/AUDxIR = cck;  .*/AUDxIR = 1'b0;/"
  [vol63]="paula_audio_volume s/14'd64/14'd63/"                            # as before G07: volume 64 plays as 63
)
if [ "$1" = mutants ]; then
  rc=0; for m in "${!M[@]}"; do if MUT=$m ./run.sh > build/mut_$m.log 2>&1; then echo "MISSED  $m"; rc=1; elif grep -q "TB: FAIL" build/mut_$m.log; then echo "found   $m: $(grep -m1 '^FAIL\|^volume' build/mut_$m.log)"; else echo "BROKEN  $m"; cat build/mut_$m.log; rc=1; fi; done; exit $rc
fi
rm -rf "$B"; mkdir -p "$B"; cp $R/paula_audio_{channel,mixer,volume}.v "$B"/
if [ -n "$MUT" ]; then f=$B/${M[$MUT]%% *}.v; cp "$f" "$B/before"; sed -i "${M[$MUT]#* }" "$f"; ! cmp -s "$f" "$B/before" || { echo "MUT=$MUT changes nothing"; exit 2; }; fi
iverilog -g2012 -o "$B/tb" channel_tb.v "$B/paula_audio_channel.v" && vvp -n "$B/tb" | tee "$B/log"
iverilog -g2012 -o "$B/vol" ../paula_uae/volume.sv "$B"/paula_audio_{mixer,volume}.v && vvp -n "$B/vol" | tee "$B/vol.log"
grep -q "difference 0 of" "$B/vol.log" || echo "TB: FAIL (volume)" | tee -a "$B/log"
! grep -q "TB: FAIL" "$B/log" && grep -q "TB: PASS" "$B/log"
