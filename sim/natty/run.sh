#!/usr/bin/env bash
# Natty by itself (rtl/natty/natty.v, doc/natty.md) against a model: unit.cpp.  Verilator, about a minute.
#   ./run.sh               the rules, and random legs 1 to 6; 7: long blocks and periods; 8: the Copper's words beside another channel's DMA starts; 9 to 12: random, by CPU and Copper;
#                          13: the Copper's longest wait, distances behind a start, a reset; 14: no list of starts keeps the CPU out;
#                          21 to 25, the critic's: how long a write of the CPU's waits, which PTR a start takes, the next block straight behind a start, a one-shot's end, a reset;
#                          26, by number only: voices off for 16 clocks and less, which no Copper list can do, would keep a write out
#   ./run.sh <seed> ..     legs by number (0: the rules)
#   MUT=<name> ./run.sh    a planted fault, MUST FAIL
#   ./run.sh mutants       all of them
# The size: ./size.sh
set -e
cd "$(dirname "$0")"
B=build${MUT:+/$MUT}; mkdir -p $B
declare -A M=(   # sed-expressions on natty.v
  [per32]="s/qb\[31:21\] == 11'd0/1'b0/"
  [lazyreq]="s/ev_req <= first \&\& run/ev_req <= last \&\& run/"          # asks at the end of a block
  [hold]="s/p_wait <= w_ch || .*/p_wait <= w_ch;/"                         # the next block's PTR taken at a start
  [holdall]="s/p_wait <= w_ch || .*/p_wait <= w_ch || |(dma \& ~run);/"     # any channel's start keeps every write back
  [holdnew]="s/p_wait <= w_ch || /p_wait <= /"                             # the first clock looks at the channel written before
  [clash]="s/ \&\& p_ch != ch;/;/"                                         # (a clash of the ports: only the hardware sees it; see below)
  [seq]="s/qb\[1:0\] == seq1, qb\[17:16\] == seq0/1'b1, 1'b1/"             # a line used before it is there
  [old]="s/first <= 1'b1; ask <= 2'b00/first <= 1'b1/"                     # an old line used in a new block
  [late]="s/late || (latch \&\& !have)/1'b0/"
  [start]="s/ || (latch \&\& !have)//"
  [stereo4]="s/{stereo, once, c16} <= qb\[2:0\]/{stereo, once, c16} <= {qb[2] \&\& qb[0], qb[1:0]}/"
  [swap]="s/{2{lo\[0\] ? half\[7:0\] : half\[15:8\], 8'd0}}/{2{lo[0] ? half[15:8] : half[7:0], 8'd0}}/"
  [byte0]="s/half\[15:8\], 8'd0}/half[15:8], 8'd1}/"
  [vol]="s/ml <= xl \* \$signed({1'b0, vol\[15:8\]})/ml <= xl * \$signed(vol[15:8])/"
  [sides]="s/xl <= qb\[31:16\]; xr <= qb\[15:0\]/xl <= qb[15:0]; xr <= qb[31:16]/"
  [wide]="s/left <= al\[27:8\]/left <= {{4{al[23]}}, al[23:8]}/"
  [len16]="s/last <= qb\[31:1\] == 31'd0/last <= qb[15:1] == 15'd0/"         # leg 7 finds these two
  [per15]="s/due <= !age\[16\]/due <= !age[15]/"
  [len0]="s/last <= qb\[31:1\] == 31'd0/last <= qb == 32'd1/"
  [pair]="s/if (odd \&\& last)/if (last)/"
  [align]="s/{qb\[1\] \&\& !stereo \&\& !c16, 1'b0}/qb[1:0]/"
  [ctrlnow]="s/if (latch) {stereo, once, c16}/{stereo, once, c16}/"        # CTRL in the middle of a block
  [stop]="s/run <= (run | \(.*\)) \& ~clr/run <= (run | \1)/"              # a short stop goes unseen
  [ghost]="s/!(have \&\& run\[ch\])/!have/"                                # a stopped channel still sounds
  [once]="s/ev_req <= 1'b1; ev_end <= 1'b1/ev_req <= 1'b1/"
  [endreq]="s/ev_req <= 1'b1; ev_end <= 1'b1/ev_end <= 1'b1/"
  [inten]="s/irq <= inten \&\& /irq <= /"
  [clrreq]="s/req | g_d\[11:0\] : req \& ~g_d\[11:0\]) : req/g_d[11:0] : req \& ~g_d[11:0]) : req/"
  [carry]="s/{27'd0, fetch \&\& other, /{27'd0, 1'b0, /"                   # the second line is the first once more
  [halfwe]="s/{lng || !a\[1\], lng || a\[1\]}/2'b11/"
  # the Copper's words.  (x_a[7:4] != ch is a clash of the ports, as above)
  [xhold]="s/x_at  = x_due/x_at  = x_due \&\& !p_wait/"                       # the Copper's word waits for a start as the CPU's does (leg 13)
  [xmem]="s/x_hit\[1\] \&\& !f_we \&\& /x_hit[1] \&\& /"
  [xtag]="s/\(x_at  = .*\) \&\& !tag_we;/\1;/"
  [xcpu]="s/ \&\& x_hit\[0\] \&\& !we;/ \&\& x_hit[0];/"                      # both in one clock: the CPU's is lost
  [xpend]="s/p_ch != ch \&\& !x_at;/p_ch != ch;/"                          # the same for a channel
  [xhi]="s/{x_a\[3\] ? x_d : x_hi, x_d}/{2{x_d}}/"
  [xlone]="s/(x_hit\[1\] \&\& (x_a\[3\] || x_a\[1\]))/x_hit[1]/"               # PTR and LEN written by a high word already
  [xnew]="s/({4{x_ch \&\& /({4{1'b0 \&\& /"
  [drift]="s/next <= next + (step/next <= (step ? {now, 3'd0} : next) + (step/"
)
if [ "$1" = mutants ]; then
  one() { if MUT=$1 "$PWD/${0##*/}" 0 1 7 8 9 13 14 > build/mut_$1.log 2>&1; then echo "MISSED  $1"; exit 1
    elif grep -q "TB: FAIL" build/mut_$1.log; then echo "found   $1: $(grep -m1 '^FAIL' build/mut_$1.log)"
    else echo "BROKEN  $1"; tail -3 build/mut_$1.log; exit 1; fi; }
  rc=0; n=0
  for m in "${!M[@]}"; do [ $m = clash ] || one $m & n=$((n + 1)); [ $n -lt 2 ] || wait -n || rc=1; done
  while [ -n "$(jobs -p)" ]; do wait -n || { [ $? = 127 ] && break; rc=1; }; done
  exit $rc
fi
S=$HOME/.cache/simslot.sh; [ ! -x $S ] || [ -n "$INSLOT" ] || INSLOT=1 exec $S "$PWD/${0##*/}" "$@"     # one of this PC's two slots
cp ../../rtl/natty/natty.v $B/natty.v
if [ -n "$MUT" ]; then
  [ -n "${M[$MUT]}" ] || { echo "unknown MUT=$MUT"; exit 2; }
  sed -i "${M[$MUT]}" $B/natty.v
  ! cmp -s $B/natty.v ../../rtl/natty/natty.v || { echo "MUT=$MUT changes nothing"; exit 2; }
fi
verilator --cc --exe --build -j 2 -O3 --x-initial unique --public-flat-rw -Wall -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-MULTIDRIVEN -CFLAGS "-O2 -Wall" --top-module natty --Mdir $B/v \
  $B/natty.v unit.cpp > $B/build.log 2>&1 || { grep -A3 "%Error\|%Warn\|error:" $B/build.log | head -30; exit 2; }
rc=0
for s in ${@:-0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 21 22 23 24 25}; do echo "leg $s:"; $B/v/Vnatty $s | tee $B/leg$s.log; grep -q "TB: PASS" $B/leg$s.log || rc=1; done
exit $rc
