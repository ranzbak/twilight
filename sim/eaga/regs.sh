#!/usr/bin/env bash
# EAGA's registers and who is shown (plan/complete/eaga.md, S05): regs_tb.sv.  GHDL 5, Verilator 5; `same` needs yosys.
#
#   ./regs.sh                 rows, riva, random, both, pal, ptr, table, reach, same, never, quiet
#   ./regs.sh rows            the tables of eaga.md sections 2 and 6, by hand
#   ./regs.sh riva            RiVA 0.55's own sequence, watched on every clock
#   ./regs.sh random [seed]   against the model
#   ./regs.sh both            CPU and Copper at once, a flip as the raster takes the address, $DFF204
#   ./regs.sh pal             the Copper's $DFF388 (S09), alone and beside a CPU that writes colours without a pause
#   ./regs.sh ptr             the pointers by the Copper (S09), alone and beside a CPU that writes them without a pause
#   ./regs.sh crit [seed]     every word of the Copper's for the pointers goes in once and in time, the CPU at every door, the shared place and number too
#   ./regs.sh table [seed]    $DFF380 (S09), by the Copper and by the CPU, into Denise's two tables, and the Copper's words for Honig, Natty and the pointers: table_tb.sv
#   ./regs.sh reach [seed]    eaga_n and eaga_all, for the marks of the CPU's cache (H01): reach_tb.sv
#   BASE=<commit or directory> ./regs.sh same    without EAGA honig_port, akiko and rtg_sprite are those of that commit, proven
#   BASE5=<commit or directory> ./regs.sh never    with it and no word for the new pointer nor by the Copper rtg_sprite is that of S05, proven
#   BASE9=<commit or directory> ./regs.sh quiet    with it and no word by the Copper above $DFF1FF (FMODE bit 4 off) nor by the CPU to $DFF380 akiko, eaga_tap and denise are those from before S09, proven
#   ./regs.sh mutants [name ..]     planted faults, each in the test named with it, which MUST FAIL (JOBS at a time)
# The size: ./size.sh regs.   The pointer on the screen: ../rtg_sprite/run.sh
set -e
cd "$(dirname "$0")"
R=../../rtl; B=build/regs${MUT:+_$MUT}; mkdir -p $B
SLOT=$HOME/.cache/simslot.sh; [ -x "$SLOT" ] || SLOT=          # (the cloud VM has slots of its own)
declare -A M=(   # test file sed-expression
  # who is shown
  [noon]="rows eaga_prog.v s/ \|\| \(a == 7'h3C && d\[0\]\)//"                              # ON = 1 does not take the screen
  [nopan]="rows eaga_prog.v s/\(a == 7'h01 && on\) \|\| //"                                 # nor a new start address
  [pan]="rows eaga_prog.v s/a == 7'h01 && on/a == 7'h01/"                                   # one with the screen off does
  [close]="rows eaga_prog.v s/a == 7'h3C && d\[0\]\)/a == 7'h3C)/"                          # closing it does
  [forget]="rows eaga_prog.v s/^      own    <= 1'b0;//"                                    # size 0 leaves the program's address on the P96 screen
  [any]="rows eaga_prog.v s/wire        ok      = .*/wire ok = w_d != 16'd0;/"              # any mode counts
  [size22]="rows eaga_prog.v s/<= 5'd21/<= 5'd22/"
  [fmt7]="rows eaga_prog.v s/ && w_d\[3:0\] != 4'd7//"
  [fmt12]="rows eaga_prog.v s/ && \(w_d\[3:2\] != 2'b11 \|\| w_d\[3:0\] == 4'hE\)//"
  [p1080]="rows eaga_prog.v s/w_d\[12:8\] == 5'd17/1'b0/"
  [half]="rows eaga_prog.v s/(w_a == AH\)  )ah     <= w_d;/\1begin ah <= w_d; addr[31:16] <= w_d; end/"      # half an address shown
  [can]="rows eaga_prog.v s/wire        can    = .*/wire can = 1'b1;/"                      # an address outside the DDR3 counts
  [garble]="rows eaga_prog.v s/wire        now    = .*/wire now = 1'b1;/"                   # new values in the old raster
  [mine]="rows eaga_prog.v s/wire        mine   = .*/wire mine = 1'b1;/"
  [modulo]="rows eaga_prog.v s/w_a == MOD\) modulo/w_a == AH) modulo/"
  [again]="riva eaga_prog.v s/^      own    <= 1'b0;/&/;s/^      if \(w_we \&\& w_a == AL\) own <= 1'b1;/&\n      if (w_mode) own <= 1'b0;/"      # the same mode again forgets the address
  [blink]="riva eaga_prog.v s/^        m_fmt  <= black/        m_fmt <= m_fmt == 0 || w_d[2:0] != m_fmt ? w_d[2:0] : 3'd0; if (0) m_fmt  <= black/"      # ... or is black for every second picture
  [stale]="riva eaga_prog.v s/assign hold        = scr \&\& /assign hold        = /"                     # hold after the end
  [halfhold]="rows eaga_prog.v s/half <= 1'b1/half <= 1'b0/"                                 # the hold waits for the address's low word
  [halfend]="rows eaga_prog.v s/ \|\| \(w_mode && !ok\)\) half/) half/"                       # ... and does not end with the mode
  [lower]="rows eaga_prog.v s/ && !\(on && same\)//"                                            # the driver's own address as a program's: its split line is off
  [mm]="rows eaga_prog.v s/ \|\| mm;/;/"                                                    # a screen without ON
  [mmtake]="rows eaga_prog.v s/ \|\| \(mm && !mm_d\)//"
  [prgrst]="rows eaga_prog.v s/if \(!prog_n \|\| take \|\| \(w_mode/if (!reset_n || take || (w_mode/"      # the RESET instruction leaves the mode
  # reads
  [rdmode]="rows eaga_prog.v s/\(!written \|\| \(on && m_fmt == 3'd0\)\)/!written/"
  [rdold]="random eaga_prog.v s/!written \|\| \(on/1'b0 || (on/"                            # a mode from before the driver took the screen
  [rdaddr]="rows eaga_prog.v s/AH\[5:2\] && !wrote/AH[5:2] \&\& 1'b0/"
  [tear]="both eaga_prog.v s/if \(!p_hold\) line_q/line_q/"
  # n and all (H01): the length
  [nceil]="reach eaga_prog.v s/ \+ 31'sd65535//"
  [nblank]="reach eaga_prog.v s/l_r - b_r/l_r/"                                             # the raster's blank lines counted
  [nmod]="reach eaga_prog.v s/16'd0, modulo\}/32'd0}/"
  # ... when it cannot be had
  [nsize]="reach eaga_prog.v s/wire        shown = .*/wire shown = 1'b1;/"
  [nfresh]="reach eaga_prog.v s/ \|\| fresh != 2'b00//"                                      # the raster has the size, the sum is on its way
  [nover]="reach eaga_prog.v s/len\[30:23\] != 8'd0 \|\|//"
  [nback]="reach eaga_prog.v s/ : modulo\[15\]\)/ : 1'b0)/"
  [nmm]="reach eaga_prog.v s/drv \? !drv_on :/drv ? 1'b0 :/"
  # ... who named it
  [ntake]="reach eaga_prog.v s/\(we \&\& a != 7'h3F\)/take/"                                 # the driver taking the screen alone counts
  [nrst]="reach eaga_prog.v s/other  = !prog_n \|\|/other  =/"
  [nmmtake]="reach eaga_prog.v s/ena_mm != mm \|\|//"
  [nlate]="reach eaga_prog.v s/all    <= named/all    <= (named \&\& !young[0])/"             # the driver's word a line late
  [nyoung]="reach eaga_prog.v s/ \&\& young == 2'b00//"
  # ... what ends that, and what changes nothing
  [nlow]="reach eaga_prog.v s/p_we \&\& w_a == AH/p_we \&\& w_a == AL/"
  [nsame]="reach eaga_prog.v s/ena_mm != mm \|\|/(p_we \&\& w_a == MODE) || (ena_mm != mm) ||/"                       # the CPU's same mode again
  [nack]="reach eaga_prog.v s/ \&\& a != 7'h3F//"                                             # the interrupt's end
  [nlist]="reach eaga_prog.v s/\(cop != 6'd0 .*/(cop != 6'd0);/"                             # the Copper's same mode in every picture
  [ncop]="reach eaga_prog.v s/ \|\| \(cop != 6'd0 .*/;/"                                     # its new mode does not count
  [ncopaddr]="reach eaga_prog.v s/w_a\[5:2\] == AH\[5:2\] \|\| \(w_a == MODE/1'b0 || (w_a == MODE/"
  [nfirst]="reach eaga_prog.v s/ \|\| \(w_a == MODE \&\& !scr\)//"
  # CPU and Copper
  [lose]="both eaga_prog.v s/if \(t_we\) t_seen/t_seen/"
  [nodbr]="rows eaga_tap.v s/near_we = dbr \&\& /near_we = /"                                                     # the CPU's reads taken as writes
  [tapadr]="random eaga_tap.v s/reg_address\[8:6\] == 3'b111/reg_address[8:7] == 2'b11/"
  [flip]="both eaga_pixel.v s/top, low24/top, base[23:1], base[0] | f32_r/"                 # half of the old address, half of the new
  # the port
  [answer]="rows honig_port.vhd s/done_r AND NOT quiet/done_r/"
  [page]="rows honig_port.vhd s/eg_we_r <= quiet AND eg_in/eg_we_r <= eg_in/"               # \$DFD1F4 taken as \$DFF1F4
  [swallow]="rows honig_port.vhd s/e_sel <= NOT addr\(11\)/NULL/"
  [dfewr]="rows honig_port.vhd s/THEN e_sel <= NOT we/THEN e_sel <= '1'/"
  [bytes]="rows honig_port.vhd s/X\"0000\" & wsh\(31 DOWNTO 24\) & wsh/X\"0000\" \& X\"00\" \& wsh/"
  [long]="rows honig_port.vhd s/\"00\" AND eg = '0' AND/\"00\" AND/"
  [natty]="random honig_port.vhd s/(in_nt  <= .*) AND eg = '0'/\1/"                          # \$DFD400 written into the audio unit
  [mirror]="random honig_port.vhd s/CASE addr\(31 DOWNTO 12\) IS/CASE std_logic_vector'(X\"00\" \& addr(23 DOWNTO 12)) IS/"
  [palend]="rows honig_port.vhd s/16#388# TO 16#38A#/16#388# TO 16#388#/"
  # the Copper's colours (S09)
  [phi]="pal eaga_tap.v s/far_we \&\& !far_a\[1\]/far_we/"                                  # the high half gone with the low word
  [phinear]="pal eaga_tap.v s/if \(far_we \&\& !far_a\[1\]\)/if (near_we || far_we \&\& !far_a[1])/"
  [pdata]="pal eaga_tap.v s/if \(near_we \|\| far_we\) begin/if (near_we) begin/"
  [padr]="pal eaga_tap.v s/far_a == 10'h38A >> 1/far_a[9:1] == 9'h1C5 \&\& far_a[1]/"
  [paliasl]="pal eaga_tap.v s/far_a == 10'h38A >> 1/far_a[8:1] == 8'hC5/"
  [pword]="pal eaga_tap.v s/far_a == 10'h38A >> 1/far_a[10:2] == 9'h0E2/"                      # each of the two words writes
  [pgate]="pal eaga_tap.v s/far_we  *\&\& far_a ==/far_a ==/"
  [pfar]="quiet eaga_tap.v s/ \&\& reg_address\[5:1\] != 5'h1F//"                          # the resting bus taken as a register
  [pwait]="pal akiko.vhd s/when not eaga or clut_cpu = '1' else/when not eaga or pal_seen = pal_tgl else/"      # does not wait: the CPU's is lost
  [pcpuno]="pal akiko.vhd s/clut_idx_w when not eaga or clut_cpu = '1' else/clut_idx_w when not eaga or pal_seen = pal_tgl else/"      # the CPU's colour at the Copper's number
  [plost]="pal akiko.vhd s/if clut_cpu = '0' then/if true then/"                              # forgotten when it has to wait
  [pown]="pal akiko.vhd s/else pal\(23 downto 0\)/else clut_high \& pal(15 downto 0)/"        # one high half for both
  [pnumber]="pal akiko.vhd s/else pal\(31 downto 24\)/else pal_no/"
  # the chipset's colours by $DFF380 (S09)
  [thigh]="table eaga_tap.v s/far_we \? hi : chi/hi/"                                         # the CPU's with the Copper's high half
  [tshare]="table eaga_tap.v s/^    if \(cpu_we \&\& !cpu_lo\) chi/    if ((cpu_we \&\& !cpu_lo) || (far_we \&\& !far_a[1])) chi/"      # one high half for both
  [tword]="table eaga_tap.v s/cpu_we \&\& cpu_lo\)/cpu_we)/"
  [tcop]="table eaga_tap.v s/far_a == 10'h382 >> 1/far_a[10:2] == 9'h0E0/"                     # each of the Copper's two words writes
  [talias]="table eaga_tap.v s/far_a == 10'h382 >> 1/far_a[8:1] == 8'hC1/"
  [tgate]="table eaga_tap.v s/far_we  *\&\& far_a == 10'h382/far_a == 10'h382/"
  [tham]="table denise_hamgenerator.v s/wr_en \&\& clk7_en/1'b0/"                                     # HAM keeps its old colours
  [trdram]="table denise.v s/\(clut_reg \&\& !rdram\) \|\| pl_we/(clut_reg || pl_we) \&\& !rdram/"
  [tnordram]="table denise.v s/\(clut_reg \&\& !rdram\) \|\| pl_we/clut_reg || pl_we/"         # the registers write with RDRAM
  [tloct]="table denise.v s/loct \&\& !pl_we/loct/"
  [tbank]="table denise.v s/pl_we \? pl\[31:24\]/pl_we ? {bank, pl[28:24]}/"
  [tnibble]="table denise.v s/4'd0, pl\[23:20\], pl\[15:12\]/4'd0, pl[23:20], pl[19:16]/"
  [tbgr]="table denise.v s/pl\[11:8\], pl\[3:0\]\}/pl[3:0], pl[11:8]}/"
  [tearly]="table denise_colortable.v s/wr_en \&\& clk7_en/wr_en/"
  [tearlyh]="table denise_hamgenerator.v s/wr_en \&\& clk7_en/wr_en/"
  # the Copper's words for Honig (S09)
  [hlow]="table eaga_tap.v s/far_a >= 10'h250/far_a >  10'h250/"
  [hhigh]="table eaga_tap.v s/far_a <= 10'h28E/far_a <= 10'h290/"
  [halias]="table eaga_tap.v s/^(  wire        hn_we   = far_we)/  wire        hn_we   = (far_we || near_we)/"      # the register bus rests, or has another address
  [hnear]="table eaga_tap.v s/hn_tgl <= !hn_tgl/hn_tgl <= hn_tgl ^ far_we/"                    # the word below \$1FF comes unseen
  [ha]="table eaga_tap.v s/a      <= far_we \? far_a\[5:1\] : /a      <= /"
  # ... and for Natty
  [nch]="table eaga_tap.v s/far_a\[10:8\] == 3'b100/far_a[10] == 1'b1/"
  [nrg]="table eaga_tap.v s/far_a\[10:4\] == 7'h29/far_a[10:5] == 6'h14/"
  [nalias]="table eaga_tap.v s/\{2\{far_we\}\} & //"
  [nta]="table eaga_tap.v s/nt_a   <= far_a\[7:6\]/nt_a   <= far_a[6:5]/"
  # ... and for the pointers
  [qlow]="table eaga_tap.v s/far_a\[10:6\] == 5'h0E/far_a[10:7] == 4'h7/"                        # \$DFF3C0-3FF too
  [qalias]="table eaga_tap.v s/pt_hit <= far_we \&\& /pt_hit <= /"
  [qhit]="pal rtg_sprite.v s/x_seen \? x_hit :/x_seen ? 1'b1 :/"                             # any word above \$1BF
  [qnp]="ptr rtg_sprite.v s/x_due \&\& !np_we/x_due/"                                          # does not wait for the CPU's: the new pointer's port
  [qreg]="ptr rtg_sprite.v s/ \&\& !reg_we_r \&\& !col/ \&\& !col/"                              # ... the driver's colours
  [qcol]="ptr rtg_sprite.v s/ \&\& !col_we_r//"
  [qimg]="ptr rtg_sprite.v s/ \&\& !pimg_we_r;/;/"                                             # neither of the two is shown
  [q3a0]="ptr rtg_sprite.v s/ \&\& x_a\[2:1\] != 2'd0//"                                         # \$DFF3A0 brings the old pointer back
  [zlost]="crit rtg_sprite.v s/x_due \&\& !x_go;/1'b0;/"
  [znp]="crit rtg_sprite.v s/x_due \&\& !np_we/x_due/"
  [ztwice]="crit rtg_sprite.v s/x_due \&\& !x_go;/x_due;/"
  [qlost]="ptr rtg_sprite.v s/x_due \&\& !x_go;/1'b0;/"                                       # forgotten when it has to wait
  [qtwice]="ptr rtg_sprite.v s/x_due \&\& !x_go;/x_due;/"
  [qwin]="ptr rtg_sprite.v s/n_win = np_win \&\& !x_go/n_win = np_win/"                        # into the place of the CPU's last word
  [qrange]="ptr rtg_sprite.v s/x_a\[5:3\] == 3'b100/x_a[5]/"                                 # the new pointer's colours in the old one's
  # palette and pointer
  [palno]="rows akiko.vhd s/pal_no when eg_on = '1' else/addr(9 downto 2) when eg_on = '1' else/"
  [host]="rows akiko.vhd s/(host_sel <= .*) or eg_on\);/\1);/"
  [imgdoor]="random akiko.vhd s/(img_sel    <= .*) and eg_on = '0'/\1/"                     # a colour writes into the image too
  [plane]="rows rtg_sprite.v s/pimg_we_r && !a_r\[1\]/pimg_we_r \&\& a_r[1]/"
  [col12]="rows rtg_sprite.v s/\{2\{o_d\[11:8\]\}\}/o_d[11:8], 4'd0/"
  [bit13]="rows rtg_sprite.v s/pos_d\[13\]/pos_d[12]/"
  [neg]="rows eaga_prog.v s/ && w_d\[15:11\] != 5'h1F//"                                    # hidden as soon as it stands out at the left or the top
  # the new pointer
  [npend]="rows honig_port.vhd s/THEN e_sel <= we; END IF;    /THEN NULL; END IF;/"                     # a word to \$DFF3AC goes to the chipset
  [npwin]="rows honig_port.vhd s/np_win <= NOT addr\(13\)/np_win <= addr(13)/"
  [np1f4]="rows honig_port.vhd s/np_r <= eg AND NOT quiet/np_r <= eg/"                       # the chipset's registers write into it
  [npinc]="rows rtg_sprite.v s/n_a == 5'h0B\}/n_a == 5'h0A}/"                  # the place goes on behind the first word
  [npkeep]="rows rtg_sprite.v s/ \|\| \(img_we_r && !app\) \|\| o_we/ || o_we/"      # P96's image does not take over
  [npreg]="random rtg_sprite.v s/n_reg \&\& n_a == 5'h14/(x_go || np_we) \&\& n_a == 5'h14/"   # \$DFD0A8 taken as \$DFF3A8
  [npbit]="rows rtg_sprite.v s/wodd  = \{n_d\[7\]/wodd  = {n_d[0]/"
  [npgb]="rows rtg_sprite.v s/np_img \? n_d\[15:8\] : n_d\[7:0\]/n_d[15:8]/"
  [nv_place]="never rtg_sprite.v s/ap \|\| \(pa && app\)/ap || pa/"
  [nv_zoom]="never rtg_sprite.v s/zoom && !ap && !np/zoom \&\& !np/"
  [back]="rows rtg_sprite.v s/\(reg_we_r && !app\) \|\| img_we_r \|\| np_img\) ap /np_img) ap /"
)
if [ "$1" = mutants ]; then
  shift; [ $# -gt 0 ] || set -- "${!M[@]}"; mkdir -p build
  one() { local t; read -r t _ <<< "$3"; if MUT=$2 "$1" $t > build/regsmut_$2.log 2>&1; then echo "MISSED  $2 ($t)"
    elif grep -q "TB: FAIL" build/regsmut_$2.log; then echo "found   $2 ($t): $(grep -m1 '^FAIL' build/regsmut_$2.log)"; else echo "BROKEN  $2 ($t): $(tail -2 build/regsmut_$2.log)"; fi; }
  export -f one
  for m in "$@"; do printf '%s\0%s\0' "$m" "${M[$m]}"; done | xargs -0 -n 2 -P ${JOBS:-2} bash -c 'one "$0" "$1" "$2"' "./regs.sh" | tee build/regsmut.log
  ! grep -qv "^found" build/regsmut.log; exit
fi
sed -n '/^-- BEGIN honig_port/,/^-- END honig_port/p' $R/soc/TG68K.vhd > $B/honig_port.vhd
cp $R/akiko/akiko.vhd $R/eaga/*.v $R/rtg/rtg_sprite.v $R/minimig/denise*.v $B/
if [ -n "$MUT" ]; then
  [ -n "${M[$MUT]}" ] || { echo "unknown MUT=$MUT"; exit 2; }
  read -r _ f e <<< "${M[$MUT]}"; cp $B/$f $B/$f.was; sed -i -E "$e" $B/$f; ! cmp -s $B/$f $B/$f.was || { echo "MUT=$MUT changes nothing"; exit 2; }
fi
vhd() { ghdl --synth --std=08 -fsynopsys --workdir=$B --out=verilog "$@" 2> $B/ghdl.log || { grep error $B/ghdl.log >&2; exit 2; }; }
built=
build() {
  [ -z "$built" ] || return 0; built=1
  vhd -geaga=1 -gnatty=1 $B/honig_port.vhd -e honig_port > $B/honig_port.v
  vhd -geaga=true -ghavec2p=false $R/akiko/cornerturn.vhd $B/akiko.vhd -e akiko > $B/akiko.v
  $SLOT verilator --binary --timing -j 2 -Wno-fatal -Wno-lint -Wno-style -Werror-IMPLICIT -Werror-PINMISSING --top-module regs_tb --Mdir $B/tb \
    regs_tb.sv $B/honig_port.v $B/akiko.v $B/eaga_{tap,prog,regs,pixel,rows,fetch,unpack,yuv}.v $B/rtg_sprite.v > $B/build.log 2>&1 || { grep -A3 "%Error\|error:" $B/build.log | head -30; exit 2; }
}
run() { build; $SLOT $B/tb/Vregs_tb +test=$1 +verilator+seed+${2:-1} | tee $B/$1.log; grep -q "TB: PASS" $B/$1.log && ! grep -q "^FAIL" $B/$1.log; }
t_reach() {   # (the raster takes a size when the bench says: a picture of Apollo's is two million clocks)
  sed -i -E 's/end else if \(picture\) begin/end else if (reach_tb.pic) begin/' $B/eaga_raster.v; grep -q reach_tb.pic $B/eaga_raster.v
  $SLOT verilator --binary --timing -j 2 -Wno-fatal -Wno-lint -Wno-style -Werror-IMPLICIT -Werror-PINMISSING --top-module reach_tb --Mdir $B/reach \
    reach_tb.sv $B/eaga_{prog,regs,raster}.v > $B/build.log 2>&1 || { grep -A3 "%Error\|error:" $B/build.log | head -30; exit 2; }
  $SLOT $B/reach/Vreach_tb +verilator+seed+${1:-1} | tee $B/reach.log; grep -q "TB: PASS" $B/reach.log
}
t_table() {
  $SLOT verilator --binary --timing -j 2 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Werror-IMPLICIT -Werror-PINMISSING --top-module table_tb --Mdir $B/table \
    table_tb.sv $B/eaga_tap.v $B/denise*.v ../../rtl/sdram/dpram_inf_generic.v > $B/build.log 2>&1 || { grep -A3 "%Error\|error:" $B/build.log | head -30; exit 2; }
  $SLOT $B/table/Vtable_tb +verilator+seed+${1:-1} | tee $B/table.log; grep -q "TB: PASS" $B/table.log
}
t_same() {
  local b=${BASE:-ef5f6621} d m rc=0; mkdir -p $B/base
  src() { if [ -d "$b" ]; then cat "$b/$1"; else git show "$b:$1"; fi; }
  src rtl/soc/TG68K.vhd | sed -n '/^-- BEGIN honig_port/,/^-- END honig_port/p' > $B/base/honig_port.vhd
  src rtl/akiko/akiko.vhd > $B/base/akiko.vhd; src rtl/rtg/rtg_sprite.v > $B/base/s_rtg_sprite.v; cp $B/rtg_sprite.v $B/s_rtg_sprite.v
  for d in $B/base $B; do vhd $d/honig_port.vhd -e honig_port > $d/s_honig_port.v; vhd $R/akiko/cornerturn.vhd $d/akiko.vhd -e akiko > $d/s_akiko.v; done
  for m in honig_port akiko rtg_sprite; do                                  # (the new pins left open: nothing may hang on them; ghdl numbers its own names n<i>_o anew)
    $SLOT yosys -q -l $B/same_$m.log -p "read_verilog -sv $B/base/s_$m.v; prep -flatten -top $m; rename -hide $m/w:n*_* $m/w:*.n*_*; memory_map; opt -full; rename $m gold; design -stash g
      read_verilog -sv $B/s_$m.v; prep -flatten -top $m; delete $m/o:eg_* $m/o:sel_ak; delete -port $m/i:eg $m/i:eg_* $m/i:col_we $m/i:pimg_we $m/i:pos_* $m/i:app $m/i:rep $m/i:np_* $m/o:np_* $m/o:half $m/i:x_* $m/i:pal_tgl $m/i:pal; rename -hide $m/w:n*_* $m/w:*.n*_*; memory_map; opt -full; rename $m gate; design -stash n
      design -copy-from g -as gold gold; design -copy-from n -as gate gate
      equiv_make gold gate eq; hierarchy -top eq; opt -full; equiv_simple -undef; equiv_induct -undef; equiv_status -assert" > /dev/null 2>&1 \
      && echo "SAME TB: PASS $m $(grep -h 'Found .* cells' $B/same_$m.log | tail -1)" || { tail -4 $B/same_$m.log; echo "SAME TB: FAIL $m"; rc=1; }
  done; return $rc
}
# with EAGA, over the driver's screen, no word for the new pointer and none that hides: rtg_sprite is that of S05, its registers one by one
t_never() {
  local b=${BASE5:-2463d38a} d; mkdir -p $B/base
  if [ -d "$b" ]; then cat "$b/rtl/rtg/rtg_sprite.v"; else git show "$b:rtl/rtg/rtg_sprite.v"; fi | sed "s/ c2 : c3;/ c2 : idx == 2'd3 ? c3 : 24'd0;/; s/pos_d\[13\]/1'b0/" > $B/base/n_rtg_sprite.v      # (rgb where on is 0: does not matter)
  sed "s/pos_d\[13\]/1'b0/" $B/rtg_sprite.v > $B/n_rtg_sprite.v
  local T="delete -port rtg_sprite/i:app; cd rtg_sprite; connect -set app 1'b0; cd ..;"
  $SLOT yosys -q -l $B/never.log -p "read_verilog -sv $B/base/n_rtg_sprite.v; chparam -set EAGA 1 rtg_sprite; prep -flatten -top rtg_sprite; $T opt -full; memory_map; opt -full; rename rtg_sprite gold; design -stash g
    read_verilog -sv $B/n_rtg_sprite.v; chparam -set EAGA 1 rtg_sprite; prep -flatten -top rtg_sprite; delete -port rtg_sprite/i:np_* rtg_sprite/i:x_* rtg_sprite/i:rep rtg_sprite/o:half; cd rtg_sprite; connect -set np_we 1'b0; connect -set x_due 1'b0; connect -set rep 1'b0; cd ..; $T
    opt -full; memory_map; opt -full; rename rtg_sprite gate; design -stash n; design -copy-from g -as gold gold; design -copy-from n -as gate gate
    equiv_make gold gate eq; hierarchy -top eq; opt -full; equiv_simple -undef; equiv_induct -undef; equiv_status -assert" > $B/never.out 2>&1 \
    && echo "NEVER TB: PASS $(grep -h 'Found .* cells' $B/never.log | tail -1)" || { grep -m4 Unproven $B/never.log; tail -4 $B/never.out; echo "NEVER TB: FAIL"; return 1; }
}
# with EAGA, FMODE bit 4 off: far_we stays 0, so pal_tgl never changes; no write of the CPU's to $DFF380: pl_we is 0
t_quiet() {
  local b=${BASE9:-f8c71d0a} f m rc=0 Q; mkdir -p $B/base
  get() { if [ -d "$b" ]; then cat "$b/$1"; else git show "$b:$1"; fi; }
  for f in rtl/akiko/akiko.vhd rtl/eaga/eaga_tap.v; do get $f > $B/base/q_${f##*/}; done; for f in $R/minimig/denise*.v; do get rtl/minimig/${f##*/} > $B/base/d_${f##*/}; done
  vhd -geaga=true $R/akiko/cornerturn.vhd $B/base/q_akiko.vhd -e akiko > $B/base/q_akiko.v; vhd -geaga=true $R/akiko/cornerturn.vhd $B/akiko.vhd -e akiko > $B/q_akiko.v; cp $B/eaga_tap.v $B/q_eaga_tap.v
  cat $B/denise*.v > $B/q_denise.v; cat $B/base/d_denise*.v > $B/base/q_denise.v; L="read_verilog -lib $R/sdram/dpram_inf_generic.v"      # (the tables' RAM is a box: its pins must be equal)
  for m in akiko eaga_tap denise; do      # (pal_seen starts as pal_tgl does, both 0)
    case $m in
    akiko)    Q="delete -port akiko/i:pal_tgl akiko/i:pal; cd akiko; connect -set pal_tgl 1'b0; connect -set pal_seen 1'b0; cd .." ;;
    eaga_tap) Q="delete -port eaga_tap/i:far_we eaga_tap/i:far_a eaga_tap/i:cpu_* eaga_tap/o:pal* eaga_tap/o:pl* eaga_tap/o:hn_* eaga_tap/o:nt_* eaga_tap/o:pt_hit; cd eaga_tap; connect -set far_we 1'b0; connect -set cpu_we 1'b0; cd .." ;;
    denise)   Q="delete -port denise/i:pl_we denise/i:pl; cd denise; connect -set pl_we 1'b0; cd ..; rename -hide denise/w:*.wr_en denise/w:ham0.clk7_en" ;;      # (they had the write's conditions in them)
    esac
    $SLOT yosys -q -l $B/quiet_$m.log -p "$L; read_verilog -sv $B/base/q_$m.v; prep -flatten -top $m; rename -hide $m/w:n*_* $m/w:*.n*_*; memory_map; opt -full; rename $m gold; design -stash g
      $L; read_verilog -sv $B/q_$m.v; prep -flatten -top $m; $Q; rename -hide $m/w:n*_* $m/w:*.n*_*; opt -full; memory_map; opt -full; rename $m gate; design -stash n; design -copy-from g -as gold gold; design -copy-from n -as gate gate
      equiv_make gold gate eq; hierarchy -top eq; opt -full; equiv_simple -undef; equiv_induct -undef; equiv_status -assert" > $B/quiet.out 2>&1 \
      && echo "QUIET TB: PASS $m $(grep -h 'Found .* cells' $B/quiet_$m.log | tail -1)" || { grep -m4 Unproven $B/quiet_$m.log; tail -4 $B/quiet.out; echo "QUIET TB: FAIL $m"; rc=1; }
  done; return $rc
}
case "${1:-all}" in
  quiet) t_quiet;;
  same) t_same;;
  never) t_never;;
  reach) t_reach $2;;
  table) t_table $2;;
  all) run rows; run riva; run random; run both; run pal; run ptr; run crit; t_table; t_reach; t_same; t_never; t_quiet;;
  *) run $1 $2;;
esac
