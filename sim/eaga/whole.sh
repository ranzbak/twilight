#!/usr/bin/env bash
# Without EAGA the three files S05 wires are what they were in the commit (or the directory) BASE, proven by yosys: TG68K.vhd
# with what is under it, minimig.v and minimig_virtual_top.v.  The modules below these two and the core are black boxes turned
# inside out: every input of theirs is an output of the design and is compared, every output a free input.  An input that only
# one side has is named (NEW: a pin that S04 or S05 added; GONE is a failure).
#   BASE=<commit> ./whole.sh [TG68K] [minimig] [minimig_virtual_top]
# The parameters are the image's (tools/vivado/build_ap040.tcl); NATTY=0 without the audio unit, CHIP8M=1 with 8 MB of chip RAM, on both sides.
#   EAGA=1 BASE=<commit> ./whole.sh         ... with EAGA on both sides, for a change that must not show until its new inputs (tied to 0) do something;
#                              S07: with SED for the one difference on purpose (\$DFF3AC, eaga.md section 2a)
#   BASE=<commit> ./whole.sh ddr3_fastram ddr3_sched ddr3_top   the DDR3's side, not with the others: for H02 (DDR3_POST = 0, DDR3_LINE64 = 0; POST=1: DDR3_POST = 1 on both sides)
#   BASE=<commit> ./whole.sh faults     one at an input of a module below: each MUST FAIL
set -e; export LC_ALL=C NATTY=${NATTY:-1} CHIP8M=${CHIP8M:-0} EAGA=${EAGA:-0}
cd "$(dirname "$0")"; mkdir -p build/whole
SLOT=${SLOT-$HOME/.cache/simslot.sh}; [ -x "$SLOT" ] || SLOT=
ROOT=$(cd ../.. && pwd)
if [ "$1" = faults ]; then rc=0
  for f in "TG68K TG68K.vhd s/mem_burst *=> [a-z0-9_]*/mem_burst => '0'/" "TG68K TG68K.vhd s/ext_addr *=> [a-z0-9_]*/ext_addr => (others => '0')/" "TG68K TG68K.vhd s/(q_req AND x_akiko)/(x_req AND x_akiko)/" \
    "minimig minimig.v s/\.reg_address_in(reg_address)/.reg_address_in(8'd0)/" "minimig minimig.v s/\.clk7_en(clk7_en)/.clk7_en(1'b0)/" \
    "minimig_virtual_top minimig_virtual_top.v s/\.we(rtg_crtc_we & havertg)/.we(1'b0)/" "minimig_virtual_top minimig_virtual_top.v s/\.clut(rtg_pal)/.clut(1'b0)/" \
    "minimig_virtual_top minimig_virtual_top.v s/\.mg_ext_busy(mg_ext_busy | eaga_hold)/.mg_ext_busy(1'b0)/" "minimig_virtual_top minimig_virtual_top.v s/\.line_end(rtg_line_end)/.line_end(1'b0)/" \
    "1TG68K TG68K.vhd s/16#3A8# TO/16#3A9# TO/" "1TG68K TG68K.vhd s/natty = 0 AND eaga = 0/natty = 1/" "1minimig_virtual_top minimig_virtual_top.v s/{mean_r\[8:1\]/{mean_r[7:0]/" \
    "1minimig_virtual_top minimig_virtual_top.v s/spr_half ? rtg_pic : rtg_top/spr_half ? rtg_top : rtg_pic/" "1minimig_virtual_top minimig_virtual_top.v s/: rtg_top;/: spr_rgb;/"; do
    read -r m file e <<< "$f"
    if EAGA=$([ ${m:0:1} = 1 ]; echo $((1 - $?))) FILE=$file SED=$e "$0" ${m#1} > build/whole/fault.log 2>&1; then echo "MISSED $f"; rc=1
    elif grep -q "TB: FAIL" build/whole/fault.log; then echo "found  $f: $(grep -h "^GONE\|^first\|^ERROR" build/whole/fault.log | cut -c1-160 | tr "\n" " ")"; else echo "BROKEN $f"; tail -3 build/whole/fault.log; rc=1; fi
  done; exit $rc
fi
side() {   # gold|gate, the directory with its rtl, module: build/whole/<module>_<side>.il
  local s=$1 T=$2 m=$3 o=build/whole/$3_$1 p=() libs f
  case $m in
  TG68K)
    ghdl --synth --std=08 -fsynopsys --out=verilog -gap080=1 -gap040_free_core=1 -gap040_has_mmu=0 -gcpu_clk_ratio=1 -ghavertg=true -ghonig=1 -geaga=$EAGA -gnatty=$NATTY -ghaveaudio=true -ghavec2p=false -ghaveddr3=true -gz3ram3_size_log2=27 \
      -gddr3_extra_boards=3 -grtg_ddr3=1 -gz3ram_stripe=0 $([ ${POST:-0} = 0 ] || echo -gddr_post=1) $T/rtl/soc/ap040_ram_seq.vhd $T/rtl/akiko/cornerturn.vhd $T/rtl/akiko/akiko.vhd $T/rtl/soc/TG68K.vhd -e TG68K > $o.v 2> $o.ghdl.log || { tail $o.ghdl.log; exit 2; }
    python3 whole.py $T/rtl/soc/TG68K.vhd ap68080_minimig ap040_bus16_adapter > $o.lib.v; libs=$o.lib.v ;;
  minimig) cp $T/rtl/minimig/minimig.v $o.v; python3 whole.py $T/rtl/audio/AudioMix.vhd AudioMix > $o.lib.v; { for f in toccata/toccata pcf2123/rtc_spi_clock; do sed -n '/^module /,/^ *);/p' $T/rtl/openaars/$f.sv; echo endmodule; done; } >> $o.lib.v; libs="$o.lib.v $T/rtl/net/a2065.v $(ls $T/rtl/{minimig,natty,eaga}/*.v | grep -v /minimig.v)"; p=(-set NATTY $NATTY -set NET_A2065 1 -set RTG_DDR3 1 -set Z3RAM3 1 -set Z3RAM3_DDR3 1 -set Z3RAM3_DDR3_LOG2 27 -set Z3RAM3_EXTRA 3 -set SD_ENGINE 1 -set CHIP8M $CHIP8M) ;;
  ddr3_fastram) cp $T/rtl/ddr3/ddr3_fastram.v $o.v; libs="$T/rtl/ddr3/ddr3_cdc.v $T/rtl/sdram/cpu_cache_new.v"; p=(-set L2 0 $([ ${POST:-0} = 0 ] || echo -set POST 1) -set RTG_WIN "4'hF") ;;
  ddr3_sched) cp $T/rtl/ddr3/ddr3_sched.v $o.v; libs= ;;
  ddr3_top) cp $T/rtl/ddr3/ddr3_top.v $o.v; libs="$(ls $T/rtl/ddr3/*.v | grep -v /ddr3_top.v) $ROOT/lib/core_ddr3_controller/src_v/ddr3_core.sv $ROOT/lib/core_ddr3_controller/src_v/phy/xc7/ddr3_dfi_phy.v"; p=(-set BIST 0) ;;
  minimig_virtual_top) cp $T/rtl/soc/minimig_virtual_top.v $o.v
    { python3 whole.py $T/rtl/soc/TG68K.vhd TG68K; python3 whole.py $T/rtl/host/cfide.vhd cfide; python3 whole.py $T/rtl/audio/AudioMix.vhd AudioMix; python3 whole.py $T/rtl/rtg/VideoStream.vhd VideoStream; python3 whole.py $T/rtl/host/host_bridge.vhd host_bridge; sed -n '/^module ap68080_reset/,/^endmodule/p' $T/rtl/soc/ap68080_minimig.sv; } > $o.lib.v
    libs="$o.lib.v $T/rtl/clock/amiga_clk.v $T/rtl/sdram/sdram_ctrl.v $T/rtl/soc/fpga_temp.v $T/rtl/host/sdcard_spi.v $(ls $T/rtl/minimig/minimig.v $T/rtl/{rtg,eaga,ddr3,honig,natty}/*.v)"; p=(-set NATTY $NATTY -set EAGA $EAGA -set havertg 1 -set HONIG 1 -set RTG_DDR3 1 -set haveddr3 1 -set ap080 1
      -set NET_A2065 1 -set SDRAM_L2 0 -set SDRAM_WCOMB 0 -set DDR3_L2 0 $([ ${POST:-0} = 0 ] || echo -set DDR3_POST 1) -set SD_ENGINE 1 -set z3ram3_size_log2 27 -set ddr3_extra_boards 3 -set haveaudio 1 -set havec2p 0 -set CHIP8M $CHIP8M) ;;
  esac
  libs=$(echo $libs)
  yosys -q -l $o.log -p "$([ -z "$libs" ] || echo "read_verilog -sv -lib -I$ROOT/fpga/openaars -I$T/rtl/soc $libs;") read_verilog -sv -DSOC_SIM -I$ROOT/fpga/openaars -I$T/rtl/soc $o.v; $([ ${#p[@]} = 0 ] || echo "chparam ${p[*]} $m;")
    hierarchy -check -top $m; proc; flatten; opt -full; rename -hide w:n*_* w:*.n*_*; memory -nomap; memory_map; async2sync; opt -full; expose -evert t:* t:\$* %d t:\$paramod* %u; delete =A:blackbox
    tee -q -o $o.outs select -list o:*; tee -q -o $o.ins select -list i:*; rename -top $s; write_rtlil $o.il" > $o.out 2>&1 || { tail -5 $o.out; exit 2; }
  sed -i 's/genblk[0-9]*\.//g' $o.il $o.outs $o.ins
  sed 's/.*\///; s/$/ (in)/' $o.ins > $o.names; sed 's/.*\///' $o.outs >> $o.names; sort -o $o.names $o.names
}
rc=0; b=${BASE:?a commit or a directory}
[ -d "$b" ] || { rm -rf build/whole/base; mkdir -p build/whole/base; (cd $ROOT; git archive "$b" rtl) | tar x -C build/whole/base; b=build/whole/base; }
N=$ROOT; [ -z "$SED" ] || { N=build/whole/new; rm -rf $N; mkdir -p $N; cp -r $ROOT/rtl $N/; f=$(ls $N/rtl/*/$FILE); cp $f build/whole/was; sed -i "$SED" $f; ! cmp -s $f build/whole/was || { echo "the edit found nothing"; exit 2; }; }
[ -z "$SLOT" ] || [ -n "$IN_SLOT" ] || IN_SLOT=1 exec $SLOT "$0" "$@"
for m in ${*:-TG68K minimig minimig_virtual_top}; do
  side gold "$b" $m; side gate $N $m
  o=build/whole/$m
  gone=$(comm -23 ${o}_gold.names ${o}_gate.names | tr '\n' ' '); new=$(comm -13 ${o}_gold.names ${o}_gate.names)
  cut=$(sed -E 's/^(.*) \(in\)$/delete -port gate\/i:\1; '"$([ $EAGA = 0 ] || echo 'cd gate; connect -nounset -set \1 0; cd ..;')"'/; t; s/^(.+)$/delete -port gate\/o:\1;/' <<< "$new" | tr '\n' ' ')      # nothing may hang on a new input
  yosys -q -l $o.log -p "read_rtlil ${o}_gold.il; read_rtlil ${o}_gate.il; $cut equiv_make gold gate eq; hierarchy -top eq; opt -full; equiv_simple -undef; equiv_induct -undef; equiv_status -assert" > $o.out 2>&1 && r=PASS || r=FAIL
  [ -z "$gone" ] || r=FAIL
  echo "WHOLE TB: $r $m: $(grep -vc '(in)' ${o}_gold.names) outputs and inputs of the modules below, by name; $(grep -h 'Of those cells\|Found .* cells' $o.log | tail -1 | sed 's/^ *//')"
  [ -z "$gone" ] || echo "GONE $gone"; [ -z "$new" ] || echo "NEW $(tr '\n' ',' <<< "$new")"
  [ $r = PASS ] || { rc=1; echo "first: $(grep -m3 Unproven $o.log | sed 's/^ *//' | tr '\n' ' ')"; tail -2 $o.out; }
done
exit $rc
