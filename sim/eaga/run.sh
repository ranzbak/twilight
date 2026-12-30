#!/usr/bin/env bash
# EAGA's pixel path (rtl/eaga, plan/complete/eaga.md S02) by itself; with the
# real DDR3 controller and other traffic: EAGA=1 ../rtg_ddr3/run.sh and
# EAGA=1 ../honig/mem/run.sh.  Verilator.
#
#   ./run.sh               all of it (about a minute)
#   ./run.sh same          today's driver's pictures: the old path and this one
#                          side by side, cut out of minimig_virtual_top.v
#   ./run.sh pixel         every format and start against a model (pixel_tb.sv)
#   ./run.sh decode        the address translation against TG68K.vhd's (ghdl)
#   MUT=<name> ./run.sh <same|pixel|decode>   a planted fault, MUST FAIL; the names are below
#   ./run.sh mutants       all of them, each in the test named with it
# The size: ./size.sh
set -e
cd "$(dirname "$0")"
R=../../rtl; B=build${MUT:+/$MUT}
mkdir -p $B
SLOT=${SLOT-$HOME/.cache/simslot.sh}; [ -x "$SLOT" ] || SLOT=
declare -A M=(   # test file sed-expression
  [step]="same eaga_rows s/step_own . 17'd0 :/1'b0 ? 17'd0 :/"
)
if [ "$1" = mutants ]; then
  rc=0
  for m in "${!M[@]}"; do set -- ${M[$m]}
    if MUT=$m "$0" $1 > build/mut_$m.log 2>&1; then echo "MISSED  $m ($1)"; rc=1
    elif grep -q "^FAIL\|TB: FAIL" build/mut_$m.log; then echo "found   $m ($1): $(grep -m1 '^FAIL' build/mut_$m.log)"
    else echo "BROKEN  $m ($1)"; tail -3 build/mut_$m.log; rc=1; fi
  done
  exit $rc
fi
SRC=""
for f in $R/eaga/*.v; do cp $f $B/; SRC="$SRC $B/$(basename $f)"; done
if [ -n "$MUT" ]; then
  [ -n "${M[$MUT]}" ] || { echo "unknown MUT=$MUT"; exit 2; }
  read -r _ f e <<< "${M[$MUT]}"
  sed -i "$e" $B/$f.v
  ! cmp -s $B/$f.v $R/eaga/$f.v || { echo "MUT=$MUT changes nothing"; exit 2; }
fi
vl() {   # top files..
  $SLOT verilator --binary --timing -j 2 -Wno-fatal -Wno-lint -Wno-style -Werror-IMPLICIT -Werror-PINMISSING -DSOC_SIM --top-module $1 --Mdir $B/$1 "${@:2}" > $B/$1.build.log 2>&1 \
    || { grep -A3 "%Error\|error:" $B/$1.build.log | head -30; exit 2; }
  $SLOT $B/$1/V$1 $ARGS | tee $B/$1.log
  grep -q "TB: PASS" $B/$1.log && ! grep -q "^FAIL\|ERROR" $B/$1.log
}
cut_path() {   # the scan-out of minimig_virtual_top.v as module path, with what stands around it there as ports
  local T=$R/soc/minimig_virtual_top.v
  { echo '`timescale 1ns / 1ps
module path #(parameter EAGA = 0, havertg = 1, RTG_DDR3 = 1, z3ram3_size_log2 = 27, ddr3_extra_boards = 3) (
  input CLK_114, CLK_28, tg68_rst_114, reg_we, crtc_we, ena_mm, rtg_clut, rtg_16bit, rtg_ext, hbl, vbl,
  input [7:0] tg68_host_addr, input [15:0] tg68_host_d, input [3:0] rtg_pixelwidth,
  output DDR3_VID_REQ_VALID, output [31:0] DDR3_VID_REQ_ADDR, input DDR3_VID_REQ_ACCEPT, DDR3_VID_RESP_VALID, input [127:0] DDR3_RTG_RESP_RDATA,
  output VGA_PIXEL, output [23:0] rgb, output blank);
wire _15khz = 1, cs = 0, vs = 0, hs = 0; reg cs_reg, vs_reg, hs_reg; wire spr_on = 0; wire [23:0] spr_rgb = 0; wire [7:0] red = 0, green = 0, blue = 0; reg [7:0] red_reg, green_reg, blue_reg;'
    sed -n '/^\/\/ RTG support\.\.\./,/^\/\/ The RTG mouse sprite/p' $T |
      sed -E '/^wire (rtg_clut|rtg_16bit|rtg_ext);/d; /^wire \[3:0\] rtg_pixelwidth;/d'
    grep '^assign rtg_ena = ' $T
    sed -n '/^wire rtg_show = /,/^end/p' $T
    echo 'assign rtg_ena_mm = ena_mm, hblank_out = hbl, vblank_out = vbl, rtg_vbend = 0, rtg_crtc_we = crtc_we, rtg_spr_we = {reg_we, 2'"'"'b00}, rtg_baseaddr = 0, rtg_fromram = 0, rtg_fill = 0;
reg [23:0] pal; always @(posedge CLK_114) pal <= {rtg_clut_idx, ~rtg_clut_idx, rtg_clut_idx[3:0], rtg_clut_idx[7:4]};   // akiko.vhd: a clock
assign {rtg_clut_r, rtg_clut_g, rtg_clut_b} = pal;
assign rgb = {red_reg, green_reg, blue_reg}; assign blank = rtg_blank_d3x; reg rtg_blank_d3x; always @(posedge CLK_114) rtg_blank_d3x <= !rtg_show;
endmodule'; } > $B/path.v
}
t_same()   { cut_path; vl same_tb same_tb.sv vid_mem.sv $B/path.v $R/rtg/rtg_{crtc,linegen,fetch_ddr3,fifo}.v $SRC; }
t_pixel()  { vl pixel_tb pixel_tb.sv vid_mem.sv $SRC; }
t_decode() {
  sed -n '/^-- BEGIN z3_ddr3_decode/,/^-- END z3_ddr3_decode/p' $R/soc/TG68K.vhd > $B/z3_ddr3_decode.vhd
  ghdl --synth --std=08 --workdir=$B --out=verilog -gsize_log2=27 -gextra=3 $B/z3_ddr3_decode.vhd -e z3_ddr3_decode > $B/z3_ddr3_decode.v 2> $B/ghdl.log
  vl decode_tb decode_tb.sv $B/z3_ddr3_decode.v $SRC
}
for t in ${*:-same pixel decode}; do t_$t; done
