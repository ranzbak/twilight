#!/usr/bin/env bash
# EAGA_CHIP = 0 (S08, plan/complete/in-progress/S08-chip-ram-pictures.md) is the commit BASE, proven by yosys; a commit, or a folder with its rtl.
#   ./chip_same.sh          eaga_pixel with what is under it, and natty_mem, every register and output; and natty_mem with PIC = 1 while no picture asks
#                           minimig_virtual_top around them: EAGA=1 CHIP8M=1 BASE=8e604572 ./whole.sh minimig_virtual_top
#   ./chip_same.sh faults   EAGA_CHIP = 1 in place of 0, and each new line by itself: each must show
#   ./chip_same.sh size     the LUTs of the blocks: BASE, 0 and 1
cd "$(dirname "$0")"; B=build/chip; mkdir -p $B
S=$HOME/.cache/simslot.sh; [ ! -x "$S" ] || [ -n "$INSLOT" ] || INSLOT=1 exec "$S" "$PWD/${0##*/}" "$@"
BASE=${BASE:-8e604572}; R=../../rtl; rc=0
old() { if [ -d "$BASE" ]; then cat "$BASE/rtl/$1"; else git show "$BASE:rtl/$1"; fi; }
P() { [ $1 = eaga_pixel ] && echo "-set SIZE_LOG2 27 -set EXTRA 3" || echo "-set DDR3 1 -set SIZE_LOG2 27 -set EXTRA 3 -set COH 1"; }
src() { # folder, module: its files there
  case $2 in eaga_pixel) ls $1/eaga_{pixel,rows,fetch,unpack,yuv}.v ;; *) ls $1/natty_mem.v ;; esac; }
mkdir -p $B/old $B/new
for f in eaga/eaga_{pixel,rows,fetch,unpack,yuv} natty/natty_mem; do old $f.v > $B/old/${f#*/}.v || exit 2; cp $R/$f.v $B/new/; done
same() { # module, its new switch, the switch's value: equal?
  yosys -p "read_verilog -sv $(src $B/old $1 | tr '\n' ' '); chparam $(P $1) $1; hierarchy -top $1; proc; flatten; $5 opt -full; memory; opt -full; opt_clean -purge; rename -top gold; design -stash g
    read_verilog -sv $(src $B/new $1 | tr '\n' ' '); chparam $(P $1) -set $2 $3 $1; hierarchy -top $1; proc; flatten; $4 opt -full; memory; opt -full; opt_clean -purge; rename -top gate; design -stash n
    design -copy-from g -as gold gold; design -copy-from n -as gate gate; equiv_make gold gate eq; hierarchy -top eq; opt -full; equiv_simple -undef; equiv_induct -undef; equiv_status -assert" > $B/$1.log 2>&1; }
# the new inputs are inputs of both: proven for every value of them.  With a planted fault (an unprovable case without an end) they have the values that show it
both() { if [ -z "$2" ]; then same eaga_pixel CHIP $1 "delete -port o:c_req o:c_addr;" "add -input chip8m 1; add -input prog_hi 3; add -input c_fill 1; add -input c_d 16;"
  else same eaga_pixel CHIP $1 "delete -port i:chip8m i:prog_hi i:c_fill i:c_d o:c_req o:c_addr; cd eaga_pixel; connect -set chip8m 1'b1; connect -set prog_hi 3'b000; cd ..;"; fi; }
mem()  { local tie="delete -port i:pic_req; cd natty_mem; connect -set pic_req 1'b${2:-0}; cd ..; opt -full -nodffe -nosdff; opt_dff -sat -nodffe -nosdff;" new="add -input pic_req 1;"; [ -n "$2" ] && new= || tie=      # $2: the picture asks never (then pic_r stays at its start value 0, opt_dff), always; else as it likes
  same natty_mem PIC ${1:-0} "delete -port o:pic_fill; $tie" "add -input pic_addr 20; $new"; }
proven() { grep -o 'Found [0-9]* .equiv cells' $B/$1.log | tail -1; }
case $1 in
faults)
  hit() { if [ $2 != 0 ] && grep -q "unproven .equiv cells in 'equiv_status\|Unproven .equiv" $B/$3.log; then echo "found:  $1"; else echo "MISSED  $1"; rc=1; fi; }
  both 1 shown; hit "eaga_pixel, CHIP = 1" $? eaga_pixel; mem 1 1; hit "natty_mem, PIC = 1" $? natty_mem
  f() { sed "$3" $R/$1/$2.v > $B/new/$2.v; cmp -s $R/$1/$2.v $B/new/$2.v && { echo "MISSED  $3 changes nothing"; rc=1; return; }
    if [ $1 = eaga ]; then both 0 shown; hit "$3" $? eaga_pixel; else mem 0 1; hit "$3" $? natty_mem; fi; cp $R/$1/$2.v $B/new/; }
  f eaga eaga_fetch "s/in_chip = CHIP != 0 && chip/in_chip = chip/"
  f eaga eaga_pixel "s/in_chip  = CHIP != 0 && /in_chip  = /"
  f natty natty_mem "s/pic  = PIC != 0 && pic_r/pic  = pic_r/;s/if (PIC != 0) pic_r/pic_r/"
  exit $rc ;;
size)
  count() { yosys -q -p "read_verilog -sv $(src $1 $2 | tr '\n' ' '); chparam $(P $2) $3 $2; synth_xilinx -family xc7 -flatten -top $2; tee -o $B/size.txt stat -tech xilinx" > $B/size.log 2>&1 || { tail -3 $B/size.log; exit 2; }
    awk -v t="$2 $4" '/number of LCs/ {n = $NF} $1 == "RAM32M" {r = $2} $1 ~ /^FD/ {f += $2} $1 == "RAMB18E1" {b = $2} END {printf "%-22s %4d LUTs, %4d flip-flops, %d half block RAM\n", t, n + 4 * r, f, b}' $B/size.txt; }
  for m in eaga_pixel:CHIP natty_mem:PIC; do s=${m#*:} m=${m%:*}; count $B/old $m "" BASE; count $B/new $m "-set $s 0" "$s = 0"; count $B/new $m "-set $s 1" "$s = 1"; done; exit ;;
esac
both 0; r=$?; [ $r = 0 ] && echo "same:  eaga_pixel, CHIP = 0: $(proven eaga_pixel)" || { echo "FAIL:  eaga_pixel"; rc=1; }
mem;  r=$?; [ $r = 0 ] && echo "same:  natty_mem, PIC = 0: $(proven natty_mem)" || { echo "FAIL:  natty_mem"; rc=1; }
mem 1 0; r=$?; [ $r = 0 ] && echo "same:  natty_mem, PIC = 1, no picture asks: $(proven natty_mem)" || { echo "FAIL:  natty_mem, PIC = 1"; rc=1; }
exit $rc
