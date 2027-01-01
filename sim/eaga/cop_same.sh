#!/usr/bin/env bash
# The Copper above $DFF1FF (S09, plan/complete/S09-design.md) changes nothing when it is off.  yosys and ghdl.
#   ./cop_same.sh                  against this tree without S09, made out of git's history (mkbase)
#   ./cop_same.sh base <folder>    (its whole path) only makes that; then BASEDIR=<folder> ./cop_same.sh where there is no git
# 1  EAGA = 0: agnus_copper is the commit's, every register and output (yosys equiv).  agnus.v only has lines more.  minimig.v, minimig_virtual_top.v and TG68K.vhd by themselves,
#    their instances left as they are, have the commit's netlist: the new switch is 0 and the new pins are tied to 0 or go nowhere (../natty/netcmp.py)
#    What is in akiko, eaga_tap and denise: ./regs.sh same (EAGA = 0) and ./regs.sh quiet (EAGA = 1, bit 4 off; denise with pl_we at 0, as EAGA = 0 has it)
# 2  EAGA = 1 and no write that sets bit 4 of FMODE with bits 13 to 5 clear: the Copper is the commit's, every register and output in every clock (by induction)
# 3  EAGA = 1: each word of a MOVE goes to the address that it was fetched with, or to the next one, on the register bus or by far_we and far_a, never by both, and far_we comes with a cycle
#    of the Copper's own only (by induction)
# 4  No word for Honig: with far_we at 0 eaga_tap never says hn_hit, and with x_hit at 0 honig_regs takes nothing (both by induction) and is the commit's, every register and output (yosys equiv).
#    The same for Natty: nt_hit, and natty.v with x_hit at 0.  And for the pointers: pt_hit, and rtg_sprite with EAGA = 1.
#    So mg_cop stays 0 in minimig_virtual_top.v, which 1 compares without it (hn_off.sed)
# Then a fault in each must show.
cd "$(dirname "$0")"; B=build/cop; mkdir -p $B
S=$HOME/.cache/simslot.sh; [ ! -x "$S" ] || [ -n "$INSLOT" ] || INSLOT=1 exec "$S" "$PWD/${0##*/}" "$@"
R=../../rtl; rc=0
# S09 went in by 371c8c53 (step 1) and, behind ff1e02e8, by steps 2 to 4 up to 30767f5e.  So: ff1e02e8 with step 1's merge taken back, and on it what has come since 30767f5e, by whomever.
# A later change to S09's own lines is a conflict here: then the last commit moves on to that change.
mkbase() { # folder
  local f r t=$B/mk; mkdir -p $t
  for f in akiko/akiko.vhd honig/honig_regs.v minimig/agnus.v minimig/agnus_copper.v minimig/minimig.v natty/natty.v rtg/rtg_sprite.v soc/TG68K.vhd soc/minimig_virtual_top.v; do
    git show ff1e02e8:rtl/$f > $t/a && git show 371c8c53:rtl/$f > $t/b && git show 371c8c53^1:rtl/$f > $t/c && git show 30767f5e:rtl/$f > $t/s09 || exit 2
    git merge-file -p -q $t/a $t/b $t/c > $t/o; r=$?       # a conflict in two files: S09's pins (they go) beside ddr3_cal (it stays)
    [ $r = 0 ] || { [ $r = 1 ] && grep -q ddr3_cal $t/o && sed -i '/^<<<<<<< /,/^>>>>>>> /{/ddr3_cal/!d}' $t/o; } || { echo "FAIL:  no base for $f"; exit 2; }
    mkdir -p "$1/rtl/${f%/*}"; git merge-file -p -q $t/o $t/s09 $R/$f > "$1/rtl/$f" || { echo "FAIL:  no base for $f: S09's lines have changed since 30767f5e"; exit 2; }
  done; }
[ "$1" != base ] || { mkbase "${2:?folder}"; exit; }
[ -n "$BASEDIR" ] || { BASEDIR=$B/base; mkbase $BASEDIR; }
base() { cat "$BASEDIR/$1"; }
say() { if [ "$1" = 0 ]; then echo "same:  $2"; else echo "FAIL:  $2"; rc=1; fi; }
hit() { if [ $2 != 0 ] && grep -q "$4" $3; then echo "found: $1"; else echo "MISSED $1"; rc=1; fi; }      # name, result, log, what it must say
mkdir -p $B/old $B/new; base rtl/minimig/agnus_copper.v > $B/old/agnus_copper.v
fresh() { cp $R/minimig/agnus_copper.v $B/new/; [ -z "$1" ] || { sed -i "$1" $B/new/agnus_copper.v; ! cmp -s $B/new/agnus_copper.v $R/minimig/agnus_copper.v || echo "FAIL:  the fault $1 changes nothing"; }; }

cop_off() {
  yosys -p "read_verilog -sv $B/old/agnus_copper.v; prep -top agnus_copper; opt -full; rename agnus_copper gold; design -stash g
    read_verilog -sv $B/new/agnus_copper.v; chparam -set EAGA 0 agnus_copper; prep -top agnus_copper; delete -port agnus_copper/i:aga agnus_copper/o:far_*; opt -full; opt_clean -purge; rename agnus_copper gate; design -stash n
    design -copy-from g -as gold gold; design -copy-from n -as gate gate; equiv_make gold gate eq; hierarchy -top eq; opt -full; equiv_simple -undef; equiv_induct -undef; equiv_status -assert" > $B/off.log 2>&1; }
fresh; cop_off; say $? "agnus_copper, EAGA = 0: $(grep -o 'Found [0-9]* .equiv cells' $B/off.log | tail -1)"

net() { yosys -q -p "read_verilog -sv -D SOC_SIM -I $R/soc -I $R/minimig $1; hierarchy -top $2 $4; proc; opt_expr; opt_clean -purge; write_json $3" > $3.log 2>&1 || { tail -3 $3.log; return 1; }; }
now() { if [ $1 = soc ]; then sed -f hn_off.sed $R/$1/$2.v; else cat $R/$1/$2.v; fi > $B/$2.v; }
netsame() { # folder, top, parameters, words
  base rtl/$1/$2.v > $B/base_$2.v; now $1 $2
  net $B/base_$2.v $2 $B/base_$2.json "$3" && net $B/$2.v $2 $B/now_$2.json "$3" && python3 -I ../natty/netcmp.py $B/base_$2.json $B/now_$2.json; say $? "$2, EAGA = 0$4"; }
BOARD="-chparam SD_ENGINE 1 -chparam NET_A2065 1"
sed -E -e 's/^(module agnus) #\(parameter EAGA = 0\)/\1/; s/^(  output hblank_out),$/\1/; /^  output (\[10:1\] )?far_/d; s/^(agnus_copper) #\(\.EAGA\(EAGA\)\) cp1/\1 cp1/' \
  -e '/^agnus_copper cp1/,/^\);/{/\.aga\(aga\),/d; /\.far_/d}' $R/minimig/agnus.v > $B/agnus.v; base rtl/minimig/agnus.v | diff - $B/agnus.v; say $? "agnus.v without the Copper's switch and its three new pins"
netsame soc minimig_virtual_top "-chparam ap080 1 -chparam HONIG 1 -chparam NATTY 1 -chparam RTG_DDR3 1 -chparam havertg 1 -chparam haveddr3 1 -chparam haveaudio 1 $BOARD" ", else as on the board"
netsame soc minimig_virtual_top
netsame minimig minimig "$BOARD -chparam NATTY 1 -chparam Z3RAM3_DDR3 1 -chparam Z3RAM3_DDR3_LOG2 27 -chparam Z3RAM3_EXTRA 3 -chparam RTG_DDR3 1" ", else as on the board"
netsame minimig minimig
tg() { # name, akiko.vhd, TG68K.vhd, words
  rm -rf $B/w_$1; mkdir -p $B/w_$1
  ghdl --synth --std=08 -fsynopsys --workdir=$B/w_$1 --out=verilog -gap040_free_core=1 -gap040_has_mmu=0 -gcpu_clk_ratio=1 -gap080=1 -ghonig=1 -gnatty=1 -geaga=0 -ghavertg=true -ghaveaudio=false -ghavec2p=false \
    $R/soc/ap040_ram_seq.vhd $R/akiko/cornerturn.vhd $2 $3 -e TG68K 2> $B/$1.ghdl | sed -E 's/\bakiko_[0-9a-f]{40}\b/akiko_x/' > $B/$1.v && net $B/$1.v TG68K $B/$1.json "$4; blackbox akiko*; flatten"; }
OFF="; proc; delete -port TG68K/i:eaga_pal*; cd TG68K; connect -set eaga_pal_tgl 1'b0; connect -set eaga_pal 32'd0; cd .."
base rtl/soc/TG68K.vhd > $B/base_TG68K.vhd; base rtl/akiko/akiko.vhd > $B/base_akiko.vhd
tg tg_a $B/base_akiko.vhd $B/base_TG68K.vhd "" && tg tg_b $R/akiko/akiko.vhd $R/soc/TG68K.vhd "$OFF" && python3 -I ../natty/netcmp.py $B/tg_a.json $B/tg_b.json; say $? "TG68K, eaga = 0, nothing given for the Copper's colours"

# both Coppers with their registers as pins, so that the induction may use that these are equal
IN="input clk7_en, reset, ecs, aga, ackdma, enadma, sof, blit_busy, input [7:0] vpos, input [8:0] hpos, input [15:0] data_in, input [8:1] reg_address_in"
REGS="cop1lch cop1lcl cop2lch cop2lcl cdang ir1 ir2 copper_state strobe1 strobe2 strobe skip_flag beam_match beam_match_wait bus_ena bus_blk copjmp1 copjmp2"
W=$(sed -n 's/^\t*reg\t*\(\[[0-9:]*\]\)\? *\([a-z0-9_]*\);.*/\2 \1/p' $R/minimig/agnus_copper.v)
wires() { for r in $REGS; do echo "$W" | awk -v r=$r -v p=$1 '$1 == r {print "wire " $2 " " p r ";"; exit}'; done; }
pins()  { for r in $REGS; do echo ".$r($1$r), "; done; }
all()   { printf '{'; for r in $REGS; do printf '%s%s, ' $1 $r; done; printf '%sreqdma, %sreg_address_out, %saddress_out}' $1 $1 $1; }
cat > $B/miter.sv <<V
module miter (input clk, $IN);
  wire a_reqdma, b_reqdma, far_we; wire [8:1] a_reg_address_out, b_reg_address_out; wire [22:1] a_address_out, b_address_out; wire [10:1] far_a; wire saga; $(wires a_) $(wires b_)
  cop_old x (.*, $(pins a_) .reqdma(a_reqdma), .reg_address_out(a_reg_address_out), .address_out(a_address_out));
  cop_new y (.*, $(pins b_) .reqdma(b_reqdma), .reg_address_out(b_reg_address_out), .address_out(b_address_out));
  reg on = 0; always @(posedge clk) on <= 1;
  always @(*) assume (!(reg_address_in == 8'hFE && data_in[13:4] == 10'd1));
  wire same = $(all a_) == $(all b_) && !saga && b_copper_state != 3'b001;
  always @(posedge clk) if (!on) assume (same); else assert (same && !far_we);
endmodule
module miter_far (input clk, $IN);
  wire far_we, selreg, third, saga, dma_ack, enable, fetched, high, bus_ena, bus_blk; wire [8:1] reg_address_out; wire [10:1] far_a; wire [15:0] ir2; wire [2:0] copper_state;
  cop_new y (.*, .reqdma(), .address_out());
  reg [15:0] ir; always @(posedge clk) if (reg_address_in == 8'h46) ir <= data_in;        // as fetched
  wire [15:1] to = {1'b0, ir[14:1]} + third; wire far = (saga || third) && to[15:9] != 0;
  wire move = third || copper_state == 3'b101, up = third && !fetched;
  wire inv = !move || (ir2[14:1] == (up ? to[14:1] : ir[14:1]) && ir2[0] == ir[0] && high == (up ? to[15:9] != 0 : ir[14:9] != 0) && (!up || ir2[15] == to[15]) && (up || ir2[15] == ir[15]) && (!(third && fetched) || !enable));
  reg on = 0, h = 0; always @(posedge clk) begin on <= 1; h <= hpos[0]; end
  always @(*) begin
    assume (clk7_en && hpos[0] != h);                                         // what agnus.v does: the counter's lowest bit turns, the Copper's own word is on its bus,
    if (dma_ack) assume (reg_address_in == reg_address_out);
    if (third && !dma_ack) assume (reg_address_in != 8'h46);                   // and in the middle of a move the CPU leaves COPINS alone (sim/agnus_ab writes it there)
    if (!on) assume (inv);
  end
  always @(posedge clk) if (on) begin
    assert (inv);
    if (selreg && enable) assert (reg_address_out == (far ? 8'hFF : to[8:1]));
    assert (far_we == (dma_ack && selreg && far && to[15:11] == 0));
    if (far_we) assert (ackdma && far_a == to[10:1]);
  end
endmodule
V
prove() { # miter, words for expose
  yosys -p "read_verilog -sv $B/old/agnus_copper.v; proc; expose $(printf 'w:%s ' $REGS); rename agnus_copper cop_old; design -stash o
    read_verilog -sv $B/new/agnus_copper.v; chparam -set EAGA 1 agnus_copper; proc; expose $2; rename agnus_copper cop_new; design -stash n; design -copy-from o -as cop_old cop_old; design -copy-from n -as cop_new cop_new
    read_verilog -sv -formal $B/miter.sv; hierarchy -top $1; proc; flatten; opt; async2sync; dffunmap; opt_clean; sat -prove-asserts -set-assumes -tempinduct -seq 1 -maxsteps 8 -verify" > $B/$1.log 2>&1; }
M1="$(printf 'w:%s ' $REGS) w:saga" M2="w:selreg w:third w:saga w:dma_ack w:enable w:fetched w:high w:bus_ena w:bus_blk w:copper_state w:ir2"
fresh; prove miter "$M1"; say $? "the Copper, EAGA = 1, bit 4 of FMODE never set alone$(grep -o 'Induction step proven' $B/miter.log | head -1 | sed 's/^/: /')"
prove miter_far "$M2"; say $? "each word of a MOVE goes where the list says, by one of the two ways$(grep -o 'Induction step proven' $B/miter_far.log | head -1 | sed 's/^/: /')"

base rtl/honig/honig_regs.v > $B/old/honig_regs.v
honig_off() { # honig_regs.v, eaga_tap.v
  yosys -p "read_verilog -sv $1; prep -top honig_regs; delete t:\$mem*; opt_clean; sat -tempinduct -seq 1 -maxsteps 8 -set x_hit 0 -prove x_due 0 -verify" > $B/due.log 2>&1 &&
  yosys -p "read_verilog -sv $2; prep -top eaga_tap; opt_clean; sat -tempinduct -maxsteps 8 -set far_we 0 -prove hn_hit 0 -verify" > $B/hit.log 2>&1 &&
  yosys -p "read_verilog -sv $B/old/honig_regs.v; prep -top honig_regs; memory_map; opt -full; rename honig_regs gold; design -stash g
    read_verilog -sv $1; prep -top honig_regs; delete -port honig_regs/i:x_* honig_regs/o:x_we; cd honig_regs; connect -set x_hit 1'b0; connect -set x_due 1'b0; cd ..; memory_map; opt -full; opt_clean -purge; rename honig_regs gate; design -stash n
    design -copy-from g -as gold gold; design -copy-from n -as gate gate; equiv_make gold gate eq; hierarchy -top eq; opt -full; equiv_simple -undef; equiv_induct -undef; equiv_status -assert" > $B/hregs.log 2>&1; }
base rtl/natty/natty.v | sed '0,/^  output wire \[15:0\]  q,$/s//&\ninput x_tgl, input [7:1] x_a, input [15:0] x_d, x_hi,/' > $B/old/natty.v       # (the new pins, so that both have them)
natty_off() { # natty.v, eaga_tap.v.  The RAM's pins become the module's
  yosys -p "read_verilog -sv $1; blackbox natty_ram; prep -top natty; expose -evert c:ram_*; sat -tempinduct -seq 1 -maxsteps 8 -set x_hit 0 -prove x_due 0 -verify" > $B/ndue.log 2>&1 &&
  yosys -p "read_verilog -sv $2; prep -top eaga_tap; opt_clean; sat -tempinduct -maxsteps 8 -set far_we 0 -prove nt_hit 0 -verify" > $B/nhit.log 2>&1 &&
  yosys -p "read_verilog -sv $B/old/natty.v; blackbox natty_ram; prep -top natty; expose -evert c:ram_*; opt -full; rename natty gold; design -stash g
    read_verilog -sv $1; blackbox natty_ram; prep -top natty; delete -port natty/i:x_hit; cd natty; connect -set x_hit 2'b00; connect -set x_due 1'b0; cd ..; expose -evert c:ram_*; opt -full; opt_clean -purge; rename natty gate; design -stash n
    design -copy-from g -as gold gold; design -copy-from n -as gate gate; equiv_make gold gate eq; hierarchy -top eq; opt -full; equiv_simple -undef; equiv_induct -undef; equiv_status -assert" > $B/nregs.log 2>&1; }
base rtl/rtg/rtg_sprite.v | sed '0,/^    input      \[15:0\] np_d,$/s//&\ninput x_tgl, input [5:1] x_a, input [15:0] x_d,/' > $B/old/rtg_sprite.v
sprite_off() { # rtg_sprite.v, eaga_tap.v
  yosys -p "read_verilog -sv $1; chparam -set EAGA 1 rtg_sprite; prep -flatten -top rtg_sprite; delete t:\$mem*; opt_clean; sat -tempinduct -seq 1 -maxsteps 8 -set x_hit 0 -prove x_due 0 -verify" > $B/sdue.log 2>&1 &&
  yosys -p "read_verilog -sv $2; prep -top eaga_tap; opt_clean; sat -tempinduct -maxsteps 8 -set far_we 0 -prove pt_hit 0 -verify" > $B/shit.log 2>&1 &&
  yosys -p "read_verilog -sv $B/old/rtg_sprite.v; chparam -set EAGA 1 rtg_sprite; prep -flatten -top rtg_sprite; opt -full; memory_map; opt -full; rename rtg_sprite gold; design -stash g
    read_verilog -sv $1; chparam -set EAGA 1 rtg_sprite; prep -flatten -top rtg_sprite; delete -port rtg_sprite/i:x_hit; cd rtg_sprite; connect -set x_hit 1'b0; connect -set x_due 1'b0; cd ..; opt -full; memory_map; opt -full; opt_clean -purge; rename rtg_sprite gate; design -stash n
    design -copy-from g -as gold gold; design -copy-from n -as gate gate; equiv_make gold gate eq; hierarchy -top eq; opt -full; equiv_simple -undef; equiv_induct -undef; equiv_status -assert" > $B/sregs.log 2>&1; }
sprite_off $R/rtg/rtg_sprite.v $R/eaga/eaga_tap.v; say $? "rtg_sprite without a word of the Copper's: $(grep -o 'Found [0-9]* .equiv cells' $B/sregs.log | tail -1)"
natty_off $R/natty/natty.v $R/eaga/eaga_tap.v; say $? "natty without a word of the Copper's: $(grep -o 'Found [0-9]* .equiv cells' $B/nregs.log | tail -1)"
honig_off $R/honig/honig_regs.v $R/eaga/eaga_tap.v; say $? "honig_regs without a word of the Copper's: $(grep -o 'Found [0-9]* .equiv cells' $B/hregs.log | tail -1)"

fresh "s/EAGA != 0 \&\& aga \&\& reg/reg/"; cop_off; hit "agnus_copper, EAGA not looked at" $? $B/off.log "unproven .equiv cells in 'equiv_status"
for f in "s/long  = saga & ir2\[15\]/long  = ir2[15]/" "s/(saga | third) & high/high/" "s/saga <= data_in\[13:4\]==10'h001/saga <= data_in[4]/"; do fresh "$f"; prove miter "$M1"; hit "$f" $? $B/miter.log "proof did fail"; done
for f in "s/(enable & selreg & ~far)/(enable \& selreg)/" "s/dma_ack & selreg & far & /selreg \& far \& /" "s/far & ~|target\[15:11\]/far/" "s/high | &ir2\[8:1\]/high/" "s/(third & fetched)/(third)/"; do fresh "$f"; prove miter_far "$M2"; hit "$f" $? $B/miter_far.log "proof did fail"; done
fault() { now $1 $2; sed "$3" $B/$2.v > $B/bad.v; cmp -s $B/bad.v $B/$2.v && { echo "MISSED $3: changes nothing"; rc=1; return; }
  { net $B/bad.v $2 $B/bad.json && python3 -I ../natty/netcmp.py $B/base_$2.json $B/bad.json; } > $B/bad.log; hit "$2: $3" $? $B/bad.log "that differ$"; }
hoff() { sed "$2" $R/honig/honig_regs.v > $B/h.v; sed "$3" $R/eaga/eaga_tap.v > $B/t.v; cmp -s $B/h.v $R/honig/honig_regs.v && cmp -s $B/t.v $R/eaga/eaga_tap.v && { echo "MISSED $1: changes nothing"; rc=1; return; }
  rm -f $B/{due,hit,hregs}.log; honig_off $B/h.v $B/t.v; local r=$?; cat $B/{due,hit,hregs}.log 2>/dev/null > $B/hoff.log; hit "$1" $r $B/hoff.log "proof did fail\|unproven .equiv cells in 'equiv_status"; }
hoff "honig_regs, x_hit not looked at" "s/x_new ? x_hit/x_new ? 1'b1/"
hoff "honig_regs, the CPU's word" "s/in_long = reg_long \&\& !x_we/in_long = reg_long \&\& !x_new/"
hoff "eaga_tap, the register bus" "" "s/hn_we   = far_we \&\&/hn_we   =/"
noff() { sed "$2" $R/natty/natty.v > $B/h.v; sed "$3" $R/eaga/eaga_tap.v > $B/t.v; cmp -s $B/h.v $R/natty/natty.v && cmp -s $B/t.v $R/eaga/eaga_tap.v && { echo "MISSED $1: changes nothing"; rc=1; return; }
  rm -f $B/{ndue,nhit,nregs}.log; natty_off $B/h.v $B/t.v; local r=$?; cat $B/{ndue,nhit,nregs}.log 2>/dev/null > $B/noff.log; hit "$1" $r $B/noff.log "proof did fail\|unproven .equiv cells in 'equiv_status"; }
noff "natty, x_hit not looked at" "s/(x_new ? x_hit\[0\] ||/(x_new ? 1'b1 ||/"
noff "natty, the CPU's register" "s/g_a   = x_reg ?/g_a   = x_new ?/"
noff "eaga_tap, the register bus, for Natty" "" "s/{2{far_we}} \& //"
soff() { sed "$2" $R/rtg/rtg_sprite.v > $B/h.v; sed "$3" $R/eaga/eaga_tap.v > $B/t.v; cmp -s $B/h.v $R/rtg/rtg_sprite.v && cmp -s $B/t.v $R/eaga/eaga_tap.v && { echo "MISSED $1: changes nothing"; rc=1; return; }
  rm -f $B/{sdue,shit,sregs}.log; sprite_off $B/h.v $B/t.v; local r=$?; cat $B/{sdue,shit,sregs}.log 2>/dev/null > $B/soff.log; hit "$1" $r $B/soff.log "proof did fail\|unproven .equiv cells in 'equiv_status"; }
soff "rtg_sprite, x_hit not looked at" "s/x_seen ? x_hit/x_seen ? 1'b1/"
soff "rtg_sprite, the CPU's word" "s/o_d   = x_col ?/o_d   = x_tgl ?/"
soff "eaga_tap, the register bus, for the pointers" "" "s/pt_hit <= far_we \&\& /pt_hit <= /"
fault soc minimig_virtual_top "s/\.eaga_pal(eaga_pal),/.eaga_pal(rtg_dat),/"
fault minimig minimig "s/^agnus #(\.EAGA(EAGA)) AGNUS1/agnus #(.EAGA(1)) AGNUS1/"
fault minimig minimig "s/^assign eaga_pal     = 32'd0;/assign eaga_pal = custom_data_in;/"
fault minimig minimig "s/^wire         pl_cpu = EAGA != 0 \&\& /wire         pl_cpu = /"
fault minimig minimig "s/^assign pl_we        = 1'b0;/assign pl_we = dbr;/"
exit $rc
