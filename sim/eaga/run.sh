#!/usr/bin/env bash
# EAGA's pixel path (rtl/eaga, plan/complete/eaga.md S02) by itself; with the
# real DDR3 controller and other traffic: EAGA=1 ../rtg_ddr3/run.sh and
# EAGA=1 ../honig/mem/run.sh.  Verilator.
#
#   ./run.sh               all of it (some minutes; the raster is the long part)
#   ./run.sh same          today's driver's pictures: the old path and this one
#                          side by side, cut out of minimig_virtual_top.v
#   ./run.sh pixel         every format and start against a model (pixel_tb.sv)
#   ./run.sh strobe        the P96 modes with the mouse sprite, where the scaler samples them: every pixel,
#                          the sprite on its pixel, black outside (strobe_tb.sv)
#   ./run.sh raster        S03: the raster with the pixel path behind it, beside Agnus's beam counter (raster_tb.sv), and its
#                          table (raster_table.py); LEGS="flip modes_0_2" for some of it, JOBS at a time.  Into the HDMI scaler:
#                          ../hdmi_upsample/eaga_run.sh
#   ./run.sh show          S05: who is shown and with what, from the registers to the pixels: a program's address and format over a
#                          P96 screen, its own size, both ways back (show_tb.sv)
#   ./run.sh driver        S03: with no Apollo size the raster is rtl/rtg/rtg_crtc.v clock for clock, proven by yosys
#   ./run.sh decode        the address translation against TG68K.vhd's (ghdl)
#   BASE=<commit> [EAGA=1] ./run.sh zero   EAGA = 0 is the scan-out of minimig_virtual_top.v in that commit (from
#                          before EAGA), proven by yosys; the blocks in it are the same files.  EAGA=1: that
#                          path against its own in that commit (not across S03: another raster).  The strobe VGA_PIXEL is
#                          left out in 256 colours: it comes a clock later since 2026-12-30 (STROBE=1 compares it too)
#   MUT=<name> ./run.sh <same|pixel|strobe|driver|decode>   a planted fault, MUST FAIL; the names are below
#   ./run.sh mutants [name ..]  these or all of them, each in the test named with it
# The size: ./size.sh
set -e
cd "$(dirname "$0")"
R=../../rtl; B=build${MUT:+/$MUT}
mkdir -p $B
SLOT=${SLOT-$HOME/.cache/simslot.sh}; [ -x "$SLOT" ] || SLOT=
declare -A M=(   # test file sed-expression
  [modulo]="pixel eaga_rows s/step_in\[15\] \&\& !step_own/1'b0/"                    # the modulo taken as unsigned
  [stride]="same eaga_rows s/!more \&\& !step_own;/!more;/"                       # the driver's stride taken as a modulo
  [split]="same eaga_rows s/left == 12'd0/left == 12'd1/"
  [stride15]="same eaga_rows s/step_in\[15\] \&\& !step_own/step_in[15]/"          # a stride from 32 KB on taken as negative
  [split0]="same eaga_regs s/split <= 12'hfff/split <= 12'h000/"                   # a split at row 0 after a reset
  [split8]="same eaga_rows s/left == 12'd0/left[7:0] == 8'd0/"
  [rowlen]="same eaga_fetch s/\&n\[8:1\]/\&n[6:1]/"                                # a row ends after 1 KB
  [card]="same eaga_fetch s/ | {4{card}}//"                                        # over the card's end into board 0
  [low]="pixel eaga_fetch s/low  <= .*/low  <= 1'b0;/"
  [lowblack]="pixel eaga_fetch s/reset_n \&\& show \&\& used/reset_n \&\& used/"   # a black picture holds up Honig and the blitter
  [lines]="pixel eaga_fetch s/{8'd0, off != 4'd0, off - 4'd1}/13'd15/"             # a row's start forgotten when its lines are counted
  [epoch]="pixel eaga_fetch s/ \&\& tag\[5\] == epoch//"                           # answers from before the frame start shown
  [aux]="pixel eaga_fetch s/vvalid \&\& !tag\[6\] \&\& /vvalid \&\& /"             # the second reader's lines shown
  [auxadr]="pixel eaga_fetch s/aux_req ? aux_addr : {/{/"
  [room]="pixel eaga_fetch s/used\[6:3\] != 4'hF/1'b1/"                            # the FIFO overrun
  [mark]="pixel eaga_fetch s/wi\[1\] ? mark\[4\] : mark\[0\]/mark[0]/"
  [start]="pixel eaga_unpack s/rptr\[1:0\] <= q\[35:34\]/rptr[1:0] <= 2'd0/"
  [twice]="pixel eaga_rows s/ \&\& !(twice \&\& !again)//"                         # 640x200 not doubled
  [behind]="pixel eaga_unpack s/ \&\& (st == HEAD || st == SKIP);/ \&\& 1'b0;/"      # a row lost while the FIFO was dry
  [behind1]="pixel eaga_unpack s/behind + {.*;/missed || (behind != 3'd0 \&\& !thrown);/"   # only one of them remembered
  [stream]="same eaga_unpack s/line_end \&\& !stream/line_end/"
  [size24]="pixel eaga_unpack s/fmt == 3'd4 ? 3'd3/fmt == 3'd4 ? 3'd4/"
  [green]="same eaga_unpack s/is15 ? g6\[4:3\]/1'b0 ? g6[4:3]/"
  [uv]="pixel eaga_unpack s/u  <= cur\[23:16\]/u  <= cur[7:0]/;s/vv <= cur\[7:0\]/vv <= cur[23:16]/"
  [bt709]="pixel eaga_yuv s/CRV = 11'sd409/CRV = 11'sd459/"
  [luma]="pixel eaga_yuv s/ - 16 \* CY//"                                          # Y 0 to 255 taken as full range
  [round]="pixel eaga_yuv s/ + 19'sd128//"
  [clamp]="pixel eaga_yuv s/x\[17:16\] != 2'b00 ? 8'hFF : //"
  [board]="decode eaga_pixel s/OFF\[3:0\] |/(OFF[3:0] ^ {3'd0, g == 2}) |/"
  [show]="pixel eaga_pixel s/(in_board || in_card || in_drv) \&\& //"                     # an address outside the DDR3 read all the same
  [dense]="pixel eaga_pixel s/ \&\& !(f32 \&\& dense)//"
  # S03, raster:leg
  [size0]="driver eaga_raster s/wire        want    = .*/wire        want    = 1'b1;/"                   # the driver's raster put in step too
  [address]="raster:flip eaga_raster s/else if (h == ha \&\& v == va) frame_n/else if (h == 14'd40) frame_n/"     # the address taken at the blank's start
  [nofollow]="raster:sizes_10_10 eaga_raster s/good <= fits;/good <= 1'b0;/"
  [only312]="raster:sizes_9_9 eaga_raster s/len\[21:14\] == 8'd138/len[21:11] == 11'd1106/"
  [any]="raster:modes_0_2 eaga_raster s/wire        fits  = .*/wire        fits  = 1'b1;/"                    # NTSC and the rest followed too
  [still]="raster:modes_3_5 eaga_raster s/wire        over  = .*/wire        over  = 1'b0;/"                  # still in step with a beam that stands
  [vsync]="raster:sizes_10_10 eaga_raster s/12'd5  : vsstrt/12'd1  : vsstrt/;s/12'd7  : vsstop/12'd2  : vsstop/"   # before the latest pulse
  [vsync1080]="raster:sizes_17_17 eaga_raster s/12'd5  : vsstrt/12'd3  : vsstrt/"
  [twoirq]="raster:sizes_10_10 eaga_raster s/(eof \&\& !(follow \&\& want))/eof/"
  [atonce]="raster:sizes_10_11 eaga_raster s/end else if (picture) begin/end else begin/"                     # a size taken in the middle of a picture
  [row]="raster:sizes_9_9 eaga_raster s/row( 304,  224/row( 304,  223/"
  [first]="raster:sizes_18_18 path s/eaga_app \&\& !rtg_pal ? rtg_blank_d :/1'b0 ? rtg_blank_d :/"            # the first column black at a clock a pixel
  [held]="raster:sizes_10_11 path s/if (EAGA != 0 \&\& eaga_open \&\& rtg_blank_d2)/if (1)/"
  [lastpal]="raster:sizes_18_19 path s/eaga_open \&\& rtg_blank_d2)/eaga_open)/"                        # a new format under the last pixel of a palette picture
  [late8]="raster:sizes_18_18 path s/(rtg_pal ? rtg_clut_stb : rtg_pixel_d)/rtg_pixel_d/"             # Apollo's 8 bit a pixel to the right                              # modulo and format changed in a running picture
  [no2x]="raster:sizes_16_16 eaga_raster s/cur == 5'd16/1'b0/"
  [alpha]="same eaga_pixel s/ base\[0\] | f32_r/ base[0]/"
  # S05's wiring (t_show)
  [use]="show path s/eaga_use ? eaga_base\[23:0\] : //"                          # the driver's place in the program's board
  [drv]="show path s/\.in_drv(!eaga_use)/.in_drv(1'b0)/"                            # the driver's picture looked for at the program's address
  [ownfmt]="show path s/\.fmt(eaga_own ?/.fmt(eaga_app ?/"                         # RiVA's format
  [ownpal]="show path s/rtg_pal  = eaga_own/rtg_pal  = eaga_app/"
  [ownstb]="show path s/(rtg_half || !eaga_own)/1'b1/"          # two samples of each 8-bit pixel over a 16-bit screen
  [ownsplit]="show path s/eaga_app || eaga_use_q/eaga_app/"                         # the driver's lower half under a program's picture
  [moving]="show path s/(eaga_moving || eaga_cutoff)/1'b0/"                          # a picture begun in the clock of a write
  [cutoff]="show path s/eaga_cutoff ? 3'd7 : eaga_fmt/eaga_fmt/"                 # after 16 clocks of writes a picture of whatever is there
  [nolimit]="show path s/ \&\& !eaga_late\[4\]//"                                     # as long as the writes go on
  # in the cut of minimig_virtual_top.v (t_strobe)
  [early]="strobe path s/(rtg_pal ? rtg_clut_stb : rtg_pixel_d)/(rtg_pixel_d | (rtg_clut_pixel \& rtg_half))/"                                                             # the 256 colours' strobe as in 16 bit
  [sprite]="strobe path s/\.pix_adv(rtg_pixel_d | (rtg_clut_pixel & rtg_half))/.pix_adv(VGA_PIXEL)/"                                                            # the sprite counts with the late strobe
  [blank]="strobe path s/ : rtg_blank_d2) \&\& crtc_disp/ : rtg_blank_d2 \& rtg_blank_d) \&\& crtc_disp/"                                                             # the row's colour a clock into the blank
)
if [ "$1" = mutants ]; then
  rc=0
  shift; [ $# -gt 0 ] || set -- "${!M[@]}"
  for m in "$@"; do read -r t _ <<< "${M[$m]}"
    if MUT=$m LEGS=${t#*:} "$0" ${t%:*} > build/mut_$m.log 2>&1; then echo "MISSED  $m ($t)"; rc=1
    elif grep -q "TB: FAIL" build/mut_$m.log; then echo "found   $m ($t): $(grep -m1 '^FAIL' build/mut_$m.log)"
    else echo "BROKEN  $m ($t)"; tail -3 build/mut_$m.log; rc=1; fi
  done
  exit $rc
fi
mutate() { cp $1 $1.was; sed -i "$e" $1; ! cmp -s $1 $1.was || { echo "MUT=$MUT changes nothing"; exit 2; }; }
SRC=""
for f in $R/eaga/*.v; do cp $f $B/; SRC="$SRC $B/$(basename $f)"; done
if [ -n "$MUT" ]; then
  [ -n "${M[$MUT]}" ] || { echo "unknown MUT=$MUT"; exit 2; }
  read -r _ f e <<< "${M[$MUT]}"
  [ $f = path ] || mutate $B/$f.v
fi
vl() {   # top files..
  $SLOT verilator --binary --timing -j 2 -Wno-fatal -Wno-lint -Wno-style -Werror-IMPLICIT -Werror-PINMISSING -DSOC_SIM --top-module $1 --Mdir $B/$1 "${@:2}" > $B/$1.build.log 2>&1 \
    || { grep -A3 "%Error\|error:" $B/$1.build.log | head -30; exit 2; }
  $SLOT $B/$1/V$1 $ARGS | tee $B/$1.log
  grep -q "TB: PASS" $B/$1.log && ! grep -q "^FAIL\|ERROR" $B/$1.log
}
raster_path() {   # the same with what eaga_prog.v drives there as ports, for raster_tb
  cut_path
  sed -i -E '/^assign eaga_(size|base|modulo|fmt|use) =/d; /^wire .* eaga_(size|base|modulo);/d; s/^  input \[1:0\] spr_we/  input [4:0] eaga_size, input [31:0] eaga_base, input [15:0] eaga_modulo, input [2:0] e_fmt,\n&/
    s/^assign rgb = /assign eaga_use = eaga_size != 5'"'"'d0 \&\& eaga_size == eaga_cur, eaga_fmt = eaga_use ? e_fmt : 3'"'"'d0;\n&/' $B/path.v
}
show_path() {   # the same with eaga_prog.v as it stands in minimig_virtual_top.v, for show_tb
  cut_path
  sed -n '/^generate if (EAGA != 0) begin : g_eaga_prog/,/^end endgenerate/p' $R/soc/minimig_virtual_top.v > $B/prog.v
  sed -i -E '/^assign eaga_(size|base|modulo|fmt|use|moving) =/d; s/^(assign eg_spr_we = 0), .*/\1;/; /^wire \[46:0\] cpu_boards/d; s/^  input \[1:0\] spr_we/  input eg_we, eg_hold, eaga_t_tgl, input [6:1] eg_ra, input [5:1] mg_a, eaga_t_a, input [31:0] mg_d, input [15:0] eaga_t_d, input [46:0] cpu_boards, output [15:0] eg_q, output eaga_scr, eaga_hold,\n&/' $B/path.v
  sed -i "/^assign rgb = /{
    r $B/prog.v
    N }" $B/path.v
}
cut_path() {   # the scan-out of minimig_virtual_top.v as module path, with what stands around it there as ports
  local T=${1:-$R/soc/minimig_virtual_top.v}
  { echo '`timescale 1ns / 1ps
module path #(parameter EAGA = 0, havertg = 1, RTG_DDR3 = 1, z3ram3_size_log2 = 27, ddr3_extra_boards = 3) (
  input CLK_114, CLK_28, tg68_rst_114, reg_we, crtc_we, ena_mm, rtg_clut, rtg_16bit, rtg_ext, hbl, vbl,
  input [1:0] spr_we, input [7:0] tg68_host_addr, input [15:0] tg68_host_d, input [3:0] rtg_pixelwidth,
  output DDR3_VID_REQ_VALID, output [31:0] DDR3_VID_REQ_ADDR, input DDR3_VID_REQ_ACCEPT, DDR3_VID_RESP_VALID, input [127:0] DDR3_RTG_RESP_RDATA,
  output VGA_PIXEL, output [23:0] rgb, output blank);
wire [46:0] cpu_boards = 1 << 44;   // the card
wire _15khz = 1, cs = 0, vs = 0, hs = 0; reg cs_reg, vs_reg, hs_reg; wire [7:0] red = 0, green = 0, blue = 0; reg [7:0] red_reg, green_reg, blue_reg;'
    sed -n '/^\/\/ RTG support\.\.\./,/^\/\/ R11 write combining/p' $T |
      sed -E '/^wire (rtg_clut|rtg_16bit|rtg_ext);/d; /^wire \[3:0\] rtg_pixelwidth;/d'
    grep '^assign rtg_ena = ' $T
    sed -n '/^wire rtg_show = /,/^end/p' $T
    echo 'assign rtg_ena_mm = ena_mm, hblank_out = hbl, vblank_out = vbl, rtg_vbend = 0, rtg_crtc_we = crtc_we, rtg_spr_we = {reg_we, spr_we}, rtg_baseaddr = 0, rtg_fromram = 0, rtg_fill = 0;
reg [23:0] pal; always @(posedge CLK_114) pal <= {rtg_clut_idx, ~rtg_clut_idx, rtg_clut_idx[3:0], rtg_clut_idx[7:4]};   // akiko.vhd: a clock
assign {rtg_clut_r, rtg_clut_g, rtg_clut_b} = pal;
'; ! grep -q 'wire .*eaga_use;' $T || echo "assign eg_spr_we = 0, eg_ptr_we = 0, eg_ptr_y = 0, eg_ptr_d = 0;   // no program (rtl/eaga/eaga_prog.v)
assign eaga_size = 5'd0;
assign eaga_base = 32'd0;
assign eaga_modulo = 16'd0;
assign eaga_fmt = 3'd0;
assign eaga_use = 1'd0;
assign eaga_moving = 1'd0;"; echo '
assign rgb = {red_reg, green_reg, blue_reg}; assign blank = rtg_blank_d3x; reg rtg_blank_d3x; always @(posedge CLK_114) rtg_blank_d3x <= !rtg_show;
endmodule'; } > $B/path.v
  [ "$f" != path ] || mutate $B/path.v
}
RTG="$R/rtg/rtg_crtc.v $R/rtg/rtg_linegen.v $R/rtg/rtg_fetch_ddr3.v $R/rtg/rtg_fifo.v $R/rtg/rtg_sprite.v"
t_same()   { cut_path; vl same_tb same_tb.sv vid_mem.sv $B/path.v $RTG $SRC; }
t_strobe() {
  cut_path
  # depth, width, line, hsync, control word as ResolvePixelClock picks it (as sim/hdmi_upsample/crtc_run.sh)
  awk '$1 == "mode" { for (i = 2; i <= NF; i++) { split($i, k, "="); m[k[1]] = k[2] }; c = m["depth"] == 8
    print m["depth"], m["width"], m["htotal"], m["hsyncstart"], m["hsyncsize"], int((c ? 2 : 1) * 113440000 / m["pixelclock"] + 0.5) - 1 }' ../../amiga_sw/rtg/Picasso96Settings.txt | sort -u > build/modes.txt
  vl strobe_tb strobe_tb.sv $B/path.v $RTG $SRC
}
t_zero() {
  git show ${BASE:?a commit}:rtl/soc/minimig_virtual_top.v > $B/top_base.v
  cut_path $B/top_base.v; mv $B/path.v $B/path_base.v; cut_path
  sed -i "s/parameter EAGA = 0/parameter EAGA = ${EAGA:-0}/" $B/path_base.v $B/path.v
  [ -n "$STROBE" ] || sed -i 's/^assign VGA_PIXEL=\(.*\);/assign VGA_PIXEL = !rtg_clut \&\& (\1);/' $B/path_base.v $B/path.v
  local old="$RTG $([ "$EAGA" != 1 ] || echo $SRC)"
  $SLOT yosys -q -l $B/zero.log -p "read_verilog -sv -lib $old; read_verilog -sv $B/path_base.v; prep -flatten -top path; rename path gold; design -stash g
    read_verilog -sv -lib $old; read_verilog -sv $B/path.v; prep -flatten -top path; rename path gate; design -stash n
    design -copy-from g -as gold gold; design -copy-from n -as gate gate
    equiv_make gold gate eq; hierarchy -top eq; opt -full; equiv_simple -undef; equiv_induct -undef; equiv_status -assert" \
    && echo "ZERO TB: PASS $(grep -h 'Found .* cells' $B/zero.log | tail -1)" || { tail -5 $B/zero.log; echo "ZERO TB: FAIL"; return 1; }
}
# with no Apollo size the raster is the driver's (rtl/rtg/rtg_crtc.v) clock for clock, whatever the chipset does; frame_n's rise is new
t_driver() {
  echo 'module crtc_n (input clk, reset_n, we, input [4:1] a, input [15:0] d, input vbl, output [15:0] q, output on, disp, hs, vs, hblank, vblank, irq);
eaga_raster r (.clk(clk), .reset_n(reset_n), .we(we), .a(a), .d(d), .q(q), .size(5'"'"'d0), .vbl(vbl), .on(on), .disp(disp), .hs(hs), .vs(vs), .hblank(hblank), .vblank(vblank), .irq(irq)); endmodule
module crtc_o (input clk, reset_n, we, input [4:1] a, input [15:0] d, input vbl, output [15:0] q, output on, disp, hs, vs, hblank, vblank, irq);
rtg_crtc r (.clk(clk), .reset_n(reset_n), .we(we), .a(a), .d(d), .q(q), .on(on), .disp(disp), .hs(hs), .vs(vs), .hblank(hblank), .vblank(vblank), .irq(irq)); endmodule' > $B/crtc_two.v
  $SLOT yosys -q -l $B/driver.log -p "read_verilog -sv $R/rtg/rtg_crtc.v $B/eaga_raster.v $B/crtc_two.v; prep -flatten -top crtc_o; opt -full; rename crtc_o gold; design -stash g
    read_verilog -sv $B/eaga_raster.v $R/rtg/rtg_crtc.v $B/crtc_two.v; prep -flatten -top crtc_n; opt -full; memory_map; opt -full; opt_dff -sat; opt -full; clean -purge; cd crtc_n; rename r.eof r.eof_eol; cd ..; rename crtc_n gate; design -stash n
    design -copy-from g -as gold gold; design -copy-from n -as gate gate
    equiv_make gold gate eq; hierarchy -top eq; opt -full; equiv_simple -undef; equiv_induct -undef; equiv_status -assert" \
    && echo "DRIVER TB: PASS $(grep -h 'Found .* cells' $B/driver.log | tail -1)" || { tail -5 $B/driver.log; echo "DRIVER TB: FAIL"; return 1; }
}
# the raster (raster_tb.sv): one program, its legs side by side (JOBS at a time, default 2)
RASTER="sizes_1_4 sizes_5_8 sizes_9_12 sizes_13_16 sizes_17_18 sizes_19_21 flip modes_0_2 modes_3_5 modes_6_8 modes_9_11"
raster_leg() { local t f n; IFS=_ read -r t f n <<< "$1"; $SLOT $B/raster_tb/Vraster_tb +test=$t ${f:++from=$f +to=$n} > $B/raster_$1.log; }
t_raster() {
  python3 raster_table.py $B/eaga_raster.v | tail -1 | tee $B/table.log
  raster_path
  $SLOT verilator --binary --timing -j 2 -Wno-fatal -Wno-lint -Wno-style -Werror-IMPLICIT -Werror-PINMISSING -DSOC_SIM --top-module raster_tb --Mdir $B/raster_tb \
    ../kick/kick.vlt raster_tb.sv vid_mem.sv $B/path.v $R/rtg/rtg_sprite.v $R/minimig/agnus_beamcounter.v $SRC > $B/raster_tb.build.log 2>&1 || { grep -A3 "%Error\|error:" $B/raster_tb.build.log | head -30; exit 2; }
  export -f raster_leg; export SLOT B
  local legs=${LEGS:-$RASTER} l rc=0
  echo $legs | xargs -n 1 -P ${JOBS:-2} bash -c 'raster_leg $0'
  for l in $legs; do grep -h "^FAIL\|^RASTER" $B/raster_$l.log; grep -q "TB: PASS" $B/raster_$l.log || { echo "$l: FAIL"; rc=1; }; done
  grep -q PASS $B/table.log && [ $rc = 0 ] && echo "RASTER TB: PASS" || { echo "RASTER TB: FAIL"; return 1; }
}
t_show()   { show_path; vl show_tb show_tb.sv vid_mem.sv $B/path.v $RTG $SRC; }
t_pixel()  { vl pixel_tb pixel_tb.sv vid_mem.sv $SRC; }
t_decode() {
  sed -n '/^-- BEGIN z3_ddr3_decode/,/^-- END z3_ddr3_decode/p' $R/soc/TG68K.vhd > $B/z3_ddr3_decode.vhd
  ghdl --synth --std=08 --workdir=$B --out=verilog -gsize_log2=27 -gextra=3 $B/z3_ddr3_decode.vhd -e z3_ddr3_decode > $B/z3_ddr3_decode.v 2> $B/ghdl.log
  vl decode_tb decode_tb.sv $B/z3_ddr3_decode.v $SRC
}
for t in ${*:-driver same pixel strobe show raster decode}; do t_$t; done
