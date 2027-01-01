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
#   ./run.sh ends          how a program ends: the split line, NOCRTC, a new screen's first picture; ptr: the pointer over Apollo's sizes;
#                          storm: writes by all three without a rule, each picture must be of one moment
#   ./run.sh new           S07: Apollo's new pointer from the CPU's bus to the pixels (newptr_tb.sv), every pixel and clock against a
#                          model in Python (newptr.py); LEGS="doors live" for some of it, JOBS at a time
#   ./run.sh driver        S03: with no Apollo size the raster is rtl/rtg/rtg_crtc.v clock for clock, proven by yosys
#   ./run.sh decode        the address translation against TG68K.vhd's (ghdl)
#   BASE=<commit or file> ./run.sh zero   EAGA = 0 is the scan-out of minimig_virtual_top.v in that commit, proven by yosys: every
#                          output, register and input of the five blocks in it (the same files) is a compared point.
#                          STROBE=0 for a commit from before cc-clut (12765fce): the strobe VGA_PIXEL left out in 256 colours,
#                          since it comes a clock later on purpose.  Its own mutants need BASE as well
#   MUT=<name> ./run.sh <same|pixel|strobe|driver|decode>   a planted fault, MUST FAIL; the names are below
#   JOBS_M=<n> ./run.sh mutants [name ..]  these or all of them, each in the test named with it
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
  [progadr]="decode eaga_pixel s/prog_hi\\[/base[/g"                                      # in_card about the picture that is shown, not the program's
  [show]="pixel eaga_pixel s/(in_board || in_card || in_drv) \&\& //"                     # an address outside the DDR3 read all the same
  [dense]="pixel eaga_pixel s/ \&\& !(f32 \&\& dense)//"
  # S03, raster:leg
  [size0]="driver eaga_raster s/wire        want    = .*/wire        want    = 1'b1;/"                   # the driver's raster put in step too
  [address]="raster:flip eaga_raster s/apollo ? h == ha \&\& v == va :/apollo ? h == 14'd40 :/"     # the address taken at the blank's start
  [nofollow]="raster:sizes_10_10 eaga_raster s/goods + 3'd1/3'd0/"
  [only312]="raster:sizes_9_9 eaga_raster s/len\[21:13\] == 9'h100/len[21:11] == 11'h400/"
  [any]="raster:modes_0_2 eaga_raster s/wire        fits  = .*/wire        fits  = 1'b1;/"                    # NTSC and the rest followed too
  [still]="raster:modes_3_5 eaga_raster s/wire        over  = .*/wire        over  = 1'b0;/"                  # still in step with a beam that stands
  [vsync]="raster:sizes_10_10 eaga_raster s/12'd5  : vsstrt/12'd1  : vsstrt/;s/12'd7  : vsstop/12'd2  : vsstop/"   # before the latest pulse
  [vsync1080]="raster:sizes_17_17 eaga_raster s/12'd5  : vsstrt/12'd3  : vsstrt/"
  [twoirq]="raster:sizes_10_10 eaga_raster s/(eof \&\& !(follow \&\& want))/eof/"
  [atonce]="raster:sizes_10_11 eaga_raster s/end else if (picture) begin/end else begin/"                     # a size taken in the middle of a picture
  [row]="raster:sizes_9_9 eaga_raster s/row( 304,  224/row( 304,  223/"
  [first]="raster:sizes_18_18 path s/eaga_app \&\& !rtg_pal ? rtg_blank_d :/1'b0 ? rtg_blank_d :/"            # the first column black at a clock a pixel
  [held]="raster:sizes_10_11 path s/if (EAGA != 0 \&\& (eaga_first || (eaga_open \&\& rtg_blank_d2)))/if (1)/"           # modulo and format changed in a running picture
  [lastpal]="raster:sizes_18_19 path s/(eaga_open \&\& rtg_blank_d2)/eaga_open/"                        # a new format under the last pixel of a palette picture
  [late8]="raster:sizes_18_18 path s/(rtg_pal ? rtg_clut_stb : rtg_pixel_d)/rtg_pixel_d/"             # Apollo's 8 bit a pixel to the right
  # what the critic of S03 found
  # (the old size with the new address or format, the program's address in the driver's last picture: eaga_prog.v has them now, regs.sh garble, and [use] below)
  [late]="same eaga_raster s/: hblank \&\& !hblank_d \&\& !first) frame_n/: h == ha \&\& v == va) frame_n/"   # the driver's address taken late too
  [relock]="raster:jit eaga_raster s/goods == 3'd7/goods[0]/"                                              # in step again at once
  [line311]="raster:dual eaga_raster s/len\[21:13\] == 9'h100/len[21:13] == 9'h100 || len[21:13] == 9'h0FF/"     # 311 lines followed, and what is shorter than the raster
  [ext]="raster:sizes_18_18 path s/ \&\& rtg_ext \&\& !eaga_app/ \&\& rtg_ext/"                             # the driver's extend bit: a pixel more
  # the driver's screen beneath
  [disp]="raster:sizes_9_9 eaga_raster s/drv_disp || apollo/drv_disp/"
  [half]="raster:sizes_9_9 path s/rtg_clut \&\& !eaga_app;/rtg_clut;/"
  [palsel]="raster:sizes_9_9 path s/eaga_own ? eaga_fmt_q == 3'd1 : rtg_clut;/rtg_clut || (eaga_own \&\& eaga_fmt_q == 3'd1);/"
  [dsplit]="raster:sizes_9_9 path s/\.split(eaga_app || eaga_use_q ? 12'hfff : e_split)/.split(e_split)/"
  [ddense]="raster:sizes_9_9 path s/\.dense(rtg_pw == 4'd0)/.dense(rtg_pixelwidth == 4'd0)/"
  [yuvrow]="raster:sizes_6_6 path s/eaga_fmt_q == 3'd5 ? 2'd3 : 2'd1)/eaga_fmt_q >= 3'd5 ? 2'd3 : 2'd1)/"      # YUV rows of 4 bytes a pixel
  [lineno]="raster:sizes_9_9 eaga_raster s/assign line = v;/assign line = {v[10:0], 1'b0};/"
  [early40]="raster:sizes_9_9 eaga_raster s/apollo ? h == ha \&\&/apollo ? h == ha - 14'd40 \&\&/"
  # the proof zero itself: an input of one of the blocks in it
  [z_we]="zero path s/\.we(rtg_crtc_we & havertg)/.we(1'b0)/"
  [z_sprite]="zero path s/(rtg_clut_pixel & rtg_half)/rtg_clut_pixel/;s/\.clut(rtg_pal)/.clut(1'b0)/"
  [z_frame]="zero path s/crtc_fstart || crtc_l0 ||/crtc_l0 ||/"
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
  [first3]="ends path s/wire        eaga_first = .*/wire        eaga_first = 1'b0;/"      # an ended program's format in the first picture of a new screen
  [nocrtc]="ends eaga_prog s/{mm, ena_mm}/{mm, 1'b0}/"                          # its address under a screen on the chipset's raster
  [lower]="ends eaga_prog s/ \&\& !(on \&\& same)//"                               # the split line lost after its end
  [opened]="storm path s/wire        eaga_first = .*/wire        eaga_first = 1'b0;/"
  # S07, the new pointer (t_new); more of them: regs.sh, ../rtg_sprite/run.sh
  [n_x16]="new:doors rtg_sprite s/lrst \& asl, 3'd0/1'b0, 3'd0/"
  [n_y8]="new:doors rtg_sprite s/{8'd0, as, 3'd1}/12'd1/"
  [n_rep]="new:sizes_16_16 path s/\.rep(eaga_app \&\& eaga_twice \&\& eaga_line\[0\])/.rep(1'b0)/"      # half as high in 640x200
  [n_repodd]="new:sizes_16_16 path s/eaga_twice \&\& eaga_line\[0\]/eaga_twice \&\& !eaga_line[0]/"
  [n_half]="new:doors path s/spr_half ? rtg_pic/1'b0 ? rtg_pic/"
  [n_mean]="new:doors path s/{mean_r\[8:1\]/{mean_r[7:0]/"
  [n_solid]="new:doors rtg_sprite s/v \& !l\[25\]/v \& l[25]/"
  [n_zero]="new:doors rtg_sprite s/seen  <= |pix\[7:0\]/seen  <= 1'b1/"                           # colour 0 seen
  [n_app]="new:doors rtg_sprite s/np ? pa || app :/np ? pa :/"                              # the driver's place in Apollo's size
  [n_pa]="new:doors rtg_sprite s/np ? pa || app :/np ? 1'b1 :/"                                   # never the driver's place
  [n_hid]="new:doors rtg_sprite s/\&\& (pa || (np \&\& app))/\&\& pa/"
  [n_zoom]="new:doors rtg_sprite s/zoom \&\& !ap \&\& !np/zoom \&\& !ap/"
  [n_clut]="new:formats_1_1 rtg_sprite s/clut ? vis1 : v0/v0/"
  [n_clutx]="new:formats_1_1 rtg_sprite s/clut ? rx\[4:0\] : rx_d\[4:0\]/rx_d[4:0]/"
  [n_row]="new:doors rtg_sprite s/{1'b0, ryn\[4:0\], n\[5:3\]}/{1'b0, ryn[4:0] + 5'd1, n[5:3]}/"
  [n_at]="new:doors rtg_sprite s/at    <= n\[5:1\]/at    <= n[5:1] + 5'd1/"
  [n_high]="new:doors rtg_sprite s/npl \& ryn\[11:5\] == 7'd0/npl \& ryn[11:6] == 6'd0/"
  [n_or]="new:doors rtg_sprite s/npl ? l\[23:0\] : 24'd0/l[23:0]/"                                 # its colours in the old pointer's
  [n_both]="new:doors rtg_sprite s/enal \& !npl \&/enal \&/"
  [n_now]="new:live rtg_sprite s/if (vblank \&\& lrst) begin/if (lrst) begin/"                   # a move torn
  [n_fill]="new:doors rtg_sprite s/if (lrst \&\& !n\[0\]) line/if (!n[0]) line/"                    # the row buffer filled while it is shown
  [n_neg]="new:formats_3_3 eaga_prog s/ \&\& w_d\[15:11\] != 5'h1F//"                              # gone where the hot spot is at a negative place
  [n_win]="new:live honig_port s/np_win <= NOT addr(13)/np_win <= '0'/"
  [n_p10]="new:live honig_port s/natty = 0 AND eaga = 0/natty = 0/"                               # the image's upper half lost without Natty
  # what the critic of S07 found
  [n_demo]="new:demo rtg_sprite s/ap || (pa \&\& app)/ap/"                                   # a program without an image has no pointer
  [n_mouse]="new:demo rtg_sprite s/(reg_we_r \&\& !app) || (app_d/reg_we_r || (app_d/"         # ... or only until the system's mouse moves
  [n_mouse1]="new:demo rtg_sprite s/(reg_we_r \&\& !app) || img/reg_we_r || img/"              # Apollo's old one too
  [n_busy]="new:busy rtg_sprite s/(img_we_r \&\& !app) ||/img_we_r ||/"
  [n_over]="new:end rtg_sprite s/pimg_we_r || (app_d \&\& !app)) np/pimg_we_r) np/"
  [n_overpa]="new:demo rtg_sprite s/!app) || (app_d \&\& !app)) pa/!app)) pa/"                # hidden after a program that hid it
  [n_apnp]="new:doors rtg_sprite s/ || img_we_r || np_img) ap/ || img_we_r) ap/"             # the old one back after it
  [n_offx]="new:hidden rtg_sprite s/(offx || offy)/offy/"
  [n_offy]="new:hidden rtg_sprite s/(offx || offy)/offx/"
  [n_alpha]="new:doors rtg_sprite s/{n_d\[7\],/{n_d[0],/"                                      # bit 0 for bit 7
  [n_nprst]="new:doors rtg_sprite s/if (!reset_n || (img_we_r/if ((img_we_r/"
  [n_parst]="new:doors rtg_sprite s/if (!reset_n || (reg_we_r \&\& !app) || (app_d/if ((reg_we_r \&\& !app) || (app_d/"
  [n_392]="new:doors rtg_sprite s/n_a == 5'h08/n_a[5:2] == 4'h4/"
  # in the cut of minimig_virtual_top.v (t_strobe)
  [early]="strobe path s/(rtg_pal ? rtg_clut_stb : rtg_pixel_d)/(rtg_pixel_d | (rtg_clut_pixel \& rtg_half))/"                                                             # the 256 colours' strobe as in 16 bit
  [sprite]="strobe path s/\.pix_adv(rtg_pixel_d | (rtg_clut_pixel & rtg_half))/.pix_adv(VGA_PIXEL)/"                                                            # the sprite counts with the late strobe
  [blank]="strobe path s/ : rtg_blank_d2) \&\& crtc_disp/ : rtg_blank_d2 \& rtg_blank_d) \&\& crtc_disp/"                                                             # the row's colour a clock into the blank
)
if [ "$1" = mutants ]; then
  rc=0
  shift; [ $# -gt 0 ] || set -- "${!M[@]}"
  [ $# -le 1 ] || [ "${JOBS_M:-1}" = 1 ] || { printf '%s\n' "$@" | xargs -n 1 -P $JOBS_M "$0" mutants; exit; }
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
  case $f in
    path|honig_port) ;;                                       # where they are cut out
    rtg_sprite) cp $R/rtg/rtg_sprite.v $B/; mutate $B/rtg_sprite.v; SPRITE=$B/rtg_sprite.v ;;
    *) mutate $B/$f.v ;;
  esac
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
  sed -i -E '/^assign eaga_(size|base|modulo|fmt|use|moving) =/d; s/^(assign eg_spr_we = 0), .*/\1;/; /^wire \[46:0\] cpu_boards/d; /^(assign|wire .*) eaga_t_[ad]( =|;)/d; s/^  input \[1:0\] spr_we/  input chipset_reset, eg_we, eg_hold, eaga_t_tgl, input [6:1] eg_ra, input [5:1] mg_a, eaga_t_a, input [31:0] mg_d, input [15:0] eaga_t_d, input [46:0] cpu_boards, output [15:0] eg_q, output [6:0] eaga_n, output eaga_scr, eaga_hold, eaga_all,\n&/' $B/path.v
  sed -i "/^assign rgb = /{
    r $B/prog.v
    N }" $B/path.v
}
cut_path() {   # the scan-out of minimig_virtual_top.v as module path, with what stands around it there as ports
  local T=${1:-$R/soc/minimig_virtual_top.v}
  { echo '`timescale 1ns / 1ps
module path #(parameter EAGA = 0, EAGA_CHIP = 0, havertg = 1, RTG_DDR3 = 1, z3ram3_size_log2 = 27, ddr3_extra_boards = 3) (
  input CLK_114, CLK_28, tg68_rst_114, reg_we, crtc_we, ena_mm, rtg_clut, rtg_16bit, rtg_ext, hbl, vbl,
  input [1:0] spr_we, input [7:0] tg68_host_addr, input [15:0] tg68_host_d, input [3:0] rtg_pixelwidth,
  output DDR3_VID_REQ_VALID, output [31:0] DDR3_VID_REQ_ADDR, input DDR3_VID_REQ_ACCEPT, DDR3_VID_RESP_VALID, input [127:0] DDR3_RTG_RESP_RDATA,
  output VGA_PIXEL, output [23:0] rgb, output blank);
wire [46:0] cpu_boards = 1 << 44;   // the card
wire chip8m = 0, ddr3_rst = 0; wire [15:0] aud_fromram = 0;
wire _15khz = 1, cs = 0, vs = 0, hs = 0; reg cs_reg, vs_reg, hs_reg; wire [7:0] red = 0, green = 0, blue = 0; reg [7:0] red_reg, green_reg, blue_reg;'
    sed -n '/^\/\/ RTG support\.\.\./,/^\/\/ R11 write combining/p' $T |
      sed -E '/^wire (rtg_clut|rtg_16bit|rtg_ext);/d; /^wire \[3:0\] rtg_pixelwidth;/d'
    grep '^assign rtg_ena = ' $T
    sed -n '/^wire rtg_show = /,/^end/p' $T
    echo 'assign rtg_ena_mm = ena_mm, hblank_out = hbl, vblank_out = vbl, rtg_vbend = 0, rtg_crtc_we = crtc_we, rtg_spr_we = {reg_we, spr_we}, rtg_baseaddr = 0, rtg_fromram = 0, rtg_fill = 0;
reg [23:0] pal; always @(posedge CLK_114) pal <= {rtg_clut_idx, ~rtg_clut_idx, rtg_clut_idx[3:0], rtg_clut_idx[7:4]};   // akiko.vhd: a clock
assign {rtg_clut_r, rtg_clut_g, rtg_clut_b} = pal;
'; ! grep -q 'nt_x_req,' $T || echo "assign nt_x_req = 0, nt_x_addr = 0;                 // Natty, the second reader, is silent"
    ! grep -q 'wire .*pic_fill;' $T || echo "assign pic_fill = 0;                 // (chip RAM: chip_port.sh)"
    ! grep -q 'wire .*eaga_use;' $T || echo "assign eg_spr_we = 0, eg_ptr_we = 0, eg_ptr_y = 0, eg_ptr_d = 0;   // no program (rtl/eaga/eaga_prog.v)
assign eaga_size = 5'd0;
assign eaga_base = 32'd0;
assign eaga_modulo = 16'd0;
assign eaga_fmt = 3'd0;
assign eaga_use = 1'd0;
assign eaga_moving = 1'd0;"
    ! grep -q 'wire .*eg_np_we' $T || echo "assign eg_np_we = 0, eg_np_win = 0, eg_np_a = 0, eg_np_d = 0;"
    ! grep -q 'wire .*eaga_pt_hit' $T || echo "assign eaga_hn_tgl = 0, eaga_pt_hit = 0;                 // no word of the Copper's for the pointers (regs.sh ptr)
assign eaga_t_a = 0, eaga_t_d = 0;"; echo '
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
  local blocks="t:rtg_crtc t:rtg_linegen t:rtg_fetch_ddr3 t:rtg_fifo t:rtg_sprite" p t=$f
  if [ -f "${BASE:?a commit or its minimig_virtual_top.v}" ]; then cp "$BASE" $B/top_base.v; else git show $BASE:rtl/soc/minimig_virtual_top.v > $B/top_base.v; fi
  f=; cut_path $B/top_base.v; mv $B/path.v $B/path_base.v; f=$t; cut_path      # the planted fault in the new one alone
  [ "$STROBE" != 0 ] || sed -i 's/^assign VGA_PIXEL=\(.*\);/assign VGA_PIXEL = !rtg_clut \&\& (\1);/' $B/path_base.v $B/path.v
  # the blocks' inputs become outputs, their outputs inputs; a block's name may hold numbers of generate blocks
  for p in path_base path; do
    $SLOT yosys -q -p "read_verilog -sv -lib $RTG; read_verilog -sv $B/$p.v; prep -flatten -top path; expose -evert $blocks; rename path $p; delete =A:blackbox; write_rtlil $B/$p.il" || return 1
    sed -i 's/genblk[0-9]*\.//g' $B/$p.il
  done
  $SLOT yosys -q -l $B/zero.log -p "read_rtlil $B/path_base.il; read_rtlil $B/path.il; equiv_make path_base path eq; hierarchy -top eq; opt -full; equiv_simple -undef; equiv_induct -undef; equiv_status -assert" > /dev/null 2>&1 && t=0 || t=1
  grep "^ *Unproven" $B/zero.log | sed 's/.*: /FAIL not the same: /' | sort -u | head -4
  echo "ZERO TB: $([ $t = 0 ] && echo PASS || echo FAIL) $(grep -o '[0-9]* are proven and [0-9]* are unproven' $B/zero.log | tail -1) (compared points)"
  return $t
}
# with no Apollo size the raster is the driver's (rtl/rtg/rtg_crtc.v) clock for clock, whatever the chipset does; frame_n is what
# minimig_virtual_top.v makes of its fstart (crtc_l0)
t_driver() {
  echo 'module crtc_n (input clk, reset_n, we, input [4:1] a, input [15:0] d, input vbl, output [15:0] q, output on, disp, hs, vs, hblank, vblank, irq, frame_n);
eaga_raster r (.clk(clk), .reset_n(reset_n), .we(we), .a(a), .d(d), .q(q), .size(5'"'"'d0), .vbl(vbl), .on(on), .disp(disp), .hs(hs), .vs(vs), .hblank(hblank), .vblank(vblank), .irq(irq), .frame_n(frame_n)); endmodule
module crtc_o (input clk, reset_n, we, input [4:1] a, input [15:0] d, input vbl, output [15:0] q, output on, disp, hs, vs, hblank, vblank, irq, frame_n);
rtg_crtc r (.clk(clk), .reset_n(reset_n), .we(we), .a(a), .d(d), .q(q), .on(on), .disp(disp), .hs(hs), .vs(vs), .hblank(hblank), .vblank(vblank), .irq(irq), .fstart(fstart));
wire fstart; reg l0 = 0, hb_d = 0; assign frame_n = !(fstart || l0);
always @(posedge clk) begin hb_d <= hblank; if (fstart) l0 <= 1; else if (hblank && !hb_d) l0 <= 0; end endmodule' > $B/crtc_two.v
  $SLOT yosys -q -l $B/driver.log -p "read_verilog -sv $R/rtg/rtg_crtc.v $B/eaga_raster.v $B/crtc_two.v; prep -flatten -top crtc_o; opt -full; rename crtc_o gold; design -stash g
    read_verilog -sv $B/eaga_raster.v $R/rtg/rtg_crtc.v $B/crtc_two.v; prep -flatten -top crtc_n; opt -full; memory_map; opt -full; opt_dff -sat; opt -full; clean -purge; cd crtc_n; rename r.eof r.eof_eol; cd ..; rename crtc_n gate; design -stash n
    design -copy-from g -as gold gold; design -copy-from n -as gate gate
    equiv_make gold gate eq; hierarchy -top eq; opt -full; equiv_simple -undef; equiv_induct -undef; equiv_status -assert" \
    && echo "DRIVER TB: PASS $(grep -h 'Found .* cells' $B/driver.log | tail -1)" || { tail -5 $B/driver.log; echo "DRIVER TB: FAIL"; return 1; }
}
# the raster (raster_tb.sv): one program, its legs side by side (JOBS at a time, default 2)
RASTER="mix jit dual sizes_1_4 sizes_5_8 sizes_9_12 sizes_13_16 sizes_17_18 sizes_19_21 flip modes_0_2 modes_3_5 modes_6_8 modes_9_11"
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
t_ends()   { ARGS=+test=ends t_show; }
t_ptr()    { ARGS=+test=ptr t_show; }
t_storm()  {   # two of the sizes made small, never in step with the chipset: 300 pictures in minutes
  show_path; cp $B/eaga_raster.v $B/whole_raster
  sed -i -E "s/row\( 320,  200, 16, 10208,  222\)/row( 320, 20, 2, 800, 48)/; s/row\( 320,  240, 16,  8784,  258\)/row( 320, 24, 2, 800, 52)/
    s/wire        fits  = .*/wire        fits  = 1'b0;/; s/wire        lock  = .*/wire        lock  = 1'b0;/" $B/eaga_raster.v
  ARGS=+test=storm vl show_tb show_tb.sv vid_mem.sv $B/path.v $RTG $SRC;
  cp $B/whole_raster $B/eaga_raster.v; }                         # (the tests after this one want the real sizes)
t_pixel()  { vl pixel_tb pixel_tb.sv vid_mem.sv $SRC; }
new_path() {   # show_path with the pointers' doors as ports, for newptr_tb
  show_path
  sed -i -E '/^assign eg_(spr|np)_we = 0/d; /^wire .* eg_(spr_we|np_we|np_a|np_d)[,;]/d; s/^  input chipset_reset,/  input eg_np_we, eg_np_win, input [10:1] eg_np_a, input [15:0] eg_np_d, input [1:0] eg_spr_we,\n&/' $B/path.v
}
# half of the legs with the port as it is with Natty: its address bit 10 comes another way
NEW="doors demo busy end hidden mode load_18 load_17 live p96 formats_1_2 formats_3_4 formats_5_6 sizes_1_4 sizes_5_8 sizes_9_13 sizes_14_17 sizes_18_21 random_1 random_2 random_3 random_4 random_5 random_6 randomcrit_11_100 randomcrit_12_100"      # randomcrit_<seed>_<rounds>: the second reader's model of what a user must see
new_leg() {
  local l=$1 d=$B/new_$1 s=; mkdir -p $d; [[ $l != random* ]] || s=_small
  python3 -I newptr.py gen $l $d && $SLOT $B/newptr_tb$s/Vnewptr_tb +dir=$d > $d/log 2>&1; python3 -I newptr.py check $l $d > $B/new_$l.log 2>&1 || echo "FAIL $l" >> $B/new_$l.log; rm -r $d
}
t_new() {
  local s l rc=0 legs=${LEGS:-$NEW}; new_path
  for s in "" _small; do
    [[ $legs = *random* || -z $s ]] && [[ -n $s || $legs =~ (^| )[^r] ]] || continue
    sed -n '/^-- BEGIN honig_port/,/^-- END honig_port/p' $R/soc/TG68K.vhd > $B/honig_port.vhd; [ "$f" != honig_port ] || { sed -i "$e" $B/honig_port.vhd; }
    ghdl --synth --std=08 -geaga=1 -gnatty=$([ -z "$s" ]; echo $?) --workdir=$B --out=verilog $B/honig_port.vhd -e honig_port > $B/honig_port$s.v 2> $B/ghdl.log || { cat $B/ghdl.log; exit 2; }
    cp $B/eaga_raster.v $B/raster$s.v
    # small screens: hundreds of pictures in a minute
    [ -z "$s" ] || sed -i -E "s/row\( 320,  200, 16, 10208,  222\)/row( 320, 40, 2, 800, 60)/; s/row\( 320,  240, 16,  8784,  258\)/row( 320, 40, 1, 448, 60)/; s/row\( 640,  400,  8,  5408,  419\);   \/\/ 640x200/row( 320, 48, 2, 800, 67);   \/\/ 640x200/" $B/raster$s.v
    $SLOT verilator --binary --timing -j 2 -Wno-fatal -Wno-lint -Wno-style -Werror-IMPLICIT -Werror-PINMISSING -DSOC_SIM --top-module newptr_tb --Mdir $B/newptr_tb$s newptr_tb.sv vid_mem.sv $B/path.v $B/honig_port$s.v $B/raster$s.v \
      ${SPRITE:-$R/rtg/rtg_sprite.v} ${SRC/ $B\/eaga_raster.v/} > $B/newptr_tb$s.build.log 2>&1 || { grep -A3 "%Error\|error:" $B/newptr_tb$s.build.log | head -30; exit 2; }
  done
  export -f new_leg; export SLOT B
  echo $legs | xargs -n 1 -P ${JOBS:-2} bash -c 'new_leg $0'
  for l in $legs; do cat $B/new_$l.log; grep -q "^NEWPTR.*PASS" $B/new_$l.log && ! grep -q ^FAIL $B/new_$l.log || rc=1; done
  [ $rc = 0 ] && echo "NEW TB: PASS" || { echo "NEW TB: FAIL"; return 1; }
}
t_decode() {
  sed -n '/^-- BEGIN z3_ddr3_decode/,/^-- END z3_ddr3_decode/p' $R/soc/TG68K.vhd > $B/z3_ddr3_decode.vhd
  ghdl --synth --std=08 --workdir=$B --out=verilog -gsize_log2=27 -gextra=3 $B/z3_ddr3_decode.vhd -e z3_ddr3_decode > $B/z3_ddr3_decode.v 2> $B/ghdl.log
  vl decode_tb decode_tb.sv $B/z3_ddr3_decode.v $SRC
}
for t in ${*:-driver same pixel strobe show ends ptr storm new raster decode}; do t_$t; done
