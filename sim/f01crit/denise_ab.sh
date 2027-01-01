#!/usr/bin/env bash
# F01 critic: the whole Denise behind the real Agnus (sim/denise_ab), new beside commit 8e61af11: no dot, no CLXDAT bit, no sprite word may differ.
# ./denise_ab.sh [seeds]     then three faults, which must show
cd "$(dirname "$0")/../denise_ab"; bash run.sh ref 8e61af11; n=${1:-3000}
seed() { nice -n 19 env BIN=$1 bash run.sh run $2 $3 1 | grep -vE "^ *first|^ *line|picture dot (before|in the gap)|blank low"; }
bash run.sh build; for c in 1 0 3; do echo "class $c: $(seed build/ab $c $((c == 1 ? n : n / 4)))"; done
f() { FAULT="$2" BIN=build/fc_$1 bash run.sh build; echo "fault $1: $(seed build/fc_$1 1 200 | tr '\n' ';' | cut -c 1-150)"; }
f sprite_old_half 'denise_bitplane_shifter s/last <= !show_next/last <= !last/'
f part_late "denise_bitplane_shifter s/part <= clk7_en \? 2'd0/part <= clk7_en ? 2'd1/"
f datb_load 'denise_sprites_shifter s/\.wr\(aen && address==DATB\)/.wr(aen \&\& address==DATB \&\& !load)/'
