#!/usr/bin/env bash
# player.sh: player_tb.v with the old clock, the new one, and the new one without C1 and without C3
cd "$(dirname "$0")"; R=../../rtl/minimig; OLD=${OLD:-../../vm_lib/oldrtl/rtl/minimig}; B=build/player; mkdir -p $B
cp $OLD/cia_timerd.v $B/old.v; cp $R/cia_timerd.v $B/new.v
sed 's/ || carry_eq;/;/' $R/cia_timerd.v > $B/noC1.v; sed 's/match_d  <= match;/match_d <= match | wr;/' $R/cia_timerd.v > $B/noC3.v
sed "s/8'b1111_1111;/8'd0;/" $R/cia_timerd.v > $B/alarm0.v     # the alarm 0 after a reset, as WinUAE and vAmiga have it
for m in old new noC1 noC3 alarm0; do
  iverilog -g2012 -o $B/$m player_tb.v $R/ciab.v $R/cia_int.v $R/cia_timera.v $R/cia_timerb.v $B/$m.v || exit 1
  for a in "+tod0=200" "+tod0=0" "+ks=1" "+ks=3" "+os"; do echo "$m $a: $(vvp -n $B/$m $a | grep -v finish | head -8)"; done
done
