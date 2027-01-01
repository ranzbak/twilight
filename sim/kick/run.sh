#!/usr/bin/env bash
# run.sh [AP080=0|1] [ROM=<path>|memtest|blitf|chipspd|chip8m|honig|natty|nattyco|nattyfill|eaga|eagatest|earegs|copper|cophonig|copnatty|cophcrit|copall|slots|pip|critpic] [DDR3=0|1] [HONIG=0|1 [EAGA=0|1] [COH=0|1 [ECOH=0|1: with EAGA [CMAP=0|1]]] [NATTY=0|1: with EAGA [NCOH=0|1] [ECHIP=0|1: EAGA_CHIP]]] [POST=0|1: DDR3_POST] [LINE64=0|1: DDR3_LINE64] [LINEW=0|1: DDR3_LINEW] [L2=0|1: SDRAM_L2] [WC=0|1: SDRAM_WCOMB] [CHIP8M=0|1] [THREADS=n] [BUILD=0|1] [RUN=0|1] [TAG=name] [+plusarg...]
# Kickstart from reset to the first disk access; the last lines say KICK PASS or KICK FAIL (README.md).
# Log: build/kick/<TAG>.log. In the environment: JOBS=n compile jobs (3), CORE080=<folder> another AP68080 (COH=1 needs one with EXT_WRITER, ECOH=1 one with EXT_SCREEN, CMAP=1 one with EXT_MAP, NCOH=1 one with EXT_SOUND),
# EXTRA=<files> more sources (sim/agnus_uae/tap.sv).
set -euo pipefail
cd "$(dirname "$0")"
R=$(cd ../.. && pwd)
AP080=0 DDR3=0 POST=${POST:-0} LINE64=${LINE64:-0} LINEW=${LINEW:-0} B2B=${B2B:-0} L2=${L2:-1} WC=${WC:-1} THREADS=1 BUILD=1 RUN=1 TAG=run HONIG=0 EAGA=0 COH=0 ECOH=0 CMAP=0 NATTY=0 NCOH=0 CHIP8M=0 ECHIP=0
ROM=/home/paul/work/amiga/sdcard/kickstart/Kickstart-v3.1-rev-40.68-1993-Commodore-A1200.rom
[ -f "$ROM" ] || ROM=$R/vm_rom/$(basename "$ROM")      # on the VM
plant() { # <variable with a file's name> <sed arguments>: that file, edited, in a copy
	local f=${!1} o; o=$B/$(basename "$f")
	sed "${@:2}" "$f" > "$o"
	! cmp -s "$f" "$o" || { echo "run.sh: the edit of FAULT=$FAULT found nothing"; exit 1; }
	declare -g "$1=$o"
}
lib() { [ -d "$R/lib/$1/rtl" ] && echo "$R/lib/$1" || echo "$R/vm_lib/$1"; }
PLUS=() FAULT=
for a in "$@"; do case $a in
	AP080=[01]|DDR3=[01]|POST=[01]|LINE64=[01]|LINEW=[01]|B2B=[01]|HONIG=[01]|COH=[01]|ECOH=[01]|CMAP=[01]|EAGA=[01]|NATTY=[01]|NCOH=[01]|L2=[01]|WC=[01]|CHIP8M=[01]|ECHIP=[01]|THREADS=[0-9]*|BUILD=[01]|RUN=[01]|TAG=*|ROM=*|FAULT=*) declare "$a" ;;
	+*) PLUS+=("$a") ;;
	*) echo "run.sh: unknown argument $a"; exit 2 ;;
esac; done
[ $ECOH$NATTY = 00 ] || EAGA=1
[ $AP080$DDR3 = 11 ] || POST=0 LINE64=0 LINEW=0
B=build/ap080_${AP080}_ddr3_${DDR3}_t${THREADS}$([ $POST = 0 ] || echo _post)$([ $LINE64 = 0 ] || echo _l64)$([ $LINEW = 0 ] || echo _lw)$([ $B2B = 0 ] || echo _b2b)$([ $L2 = 1 ] || echo _l2off)$([ $WC = 1 ] || echo _wcoff)$([ $HONIG = 0 ] || echo _mg)$([ $COH = 0 ] || echo _coh)$([ $EAGA = 0 ] || echo _eaga)$([ $ECOH = 0 ] || echo _ecoh)$([ $CMAP = 0 ] || echo _map)$([ $NATTY = 0 ] || echo _nt)$([ $NCOH = 0 ] || echo _nc)$([ $CHIP8M = 0 ] || echo _c8)$([ $ECHIP = 0 ] || echo _ec)${FAULT:+_$FAULT}
mkdir -p "$B"
if [ "$ROM" = memtest ] || [ "$ROM" = blitf ] || [ "$ROM" = chipspd ] || [ "$ROM" = chip8m ]; then
	S=$ROM D=
	[ $S != blitf ] || S=memtest D=-DBLITF=1
	if [ $S = chip8m ]; then           # the Amiga program behind the ROM's own part; WANTED, WB: chip8m.sh
		D="-DWANTED=${WANTED:-1} -DWB=${WB:-0}"
		{ cat chip8m.s; grep -v "^	section" "$R/amiga_sw/Chip8M/Chip8M.asm"; printf '\torg\t$FFFFF0\n\tdcb.b\t16,0\n'; } > "$B/$TAG.s"
		S=$B/$TAG
	fi
	ROM=$B/$TAG.rom
	[ "$RUN" = 0 ] || "${VASM:-/opt/vbcc/bin/vasmm68k_mot}" -quiet -Fbin -m68040 -no-opt -DM080="$AP080" $D -L "$B/$(basename "$S").lst" -o "$ROM" $S.s
	PLUS=(+own=1 "${PLUS[@]}")
fi
if [ "$ROM" = copall ] || [ "$ROM" = honig ] || [ "$ROM" = honig_coh ] || [ "$ROM" = natty ] || [ "$ROM" = nattyco ] || [ "$ROM" = nattyfill ] || [ "$ROM" = eaga ] || [ "$ROM" = earegs ] || [ "$ROM" = eagatest ] || [ "$ROM" = copper ] || [ "$ROM" = cophonig ] || [ "$ROM" = copnatty ] || [ "$ROM" = cophcrit ] || [ "$ROM" = slots ] || [ "$ROM" = pip ] || [ "$ROM" = critpic ]; then            # honig_coh, eaga, earegs, copper, cophonig: without a cache push around the jobs
	[ $ROM != nattyco ] || PLUS=(+pictures=4 "${PLUS[@]}")
	[ $ROM != nattyfill ] || PLUS=(+fill "${PLUS[@]}")
	[ $ROM != critpic ] || PLUS=(+fill "${PLUS[@]}")
	[ $ROM != eaga ] || PLUS=(+pictures=$([ $CMAP = 0 ] && echo 66 || echo 83) "${PLUS[@]}")
	[ $ROM != copper ] || PLUS=(+pix=1 "${PLUS[@]}")
	[ $ROM != pip ] || PLUS=(+pix=1 "${PLUS[@]}")
	[ $ROM != copall ] || PLUS=(+pix=1 "${PLUS[@]}")
	[ $ROM != cophcrit ] || PLUS=(+unsafe "${PLUS[@]}")      # (the steps from 40 on break Honig's rules: the core counts the changed lines that it loses, and goes on)
	# honig.c needs the m68k compiler of amiga_sw/HonigFlag/Makefile; without it (the VM) the image of an earlier run
	D=$([ $ROM != honig_coh ] || echo -DCOH) S=${ROM%_coh}.c
	T=$R/amiga_sw/HonigFlag/flag.c; [ $ROM != eagatest ] || T="$R/amiga_sw/EagaTest/pic.c $R/amiga_sw/EagaTest/saga.c $R/amiga_sw/EagaTest/cop.c"
	ROM=$R/vm_lib/$ROM.rom
	X=$(ls -d "$HOME"/.vscode/extensions/bartmanabyss.amiga-debug-*/bin/linux/opt/bin 2>/dev/null | tail -1) || true
	[ -z "$X" ] || { mkdir -p "$R/vm_lib"
	python3 "$R/tools/honig/png2dds.py" "$R/tools/honig/flag.png" "$B/flag.dds"
	"$X/m68k-amiga-elf-gcc" $D -std=gnu11 -m68060 -msoft-float -O2 -nostdlib -fomit-frame-pointer -fno-tree-loop-distribute-patterns -Wall -Wextra \
		-Wno-pointer-sign -Wno-array-bounds -Wno-sign-compare -I"$B" -Wa,-I"$B" -Wl,-Ttext=0xf80000,-Tbss=0x48000100,--no-warn-rwx-segments,--oformat=binary \
		honig_start.S $S $T -o "$ROM"
	truncate -s 512K "$ROM"; }
	PLUS=("${PLUS[@]}" +own=1 +param=$((1 + 2 * CMAP + 8 * NCOH)) $([ $S = natty.c ] || [ $S = nattyco.c ] || [ $S = nattyfill.c ] || [ $S = eagatest.c ] || [ $S = slots.c ] || [ $S = critpic.c ] || echo +fmode=3) +w_total=1500)      # (the first one counts)
fi
if [ "$BUILD" = 1 ]; then
exec 8> "$B/lock"; flock 8        # two ROMs, one machine: the same folder
if [ "$AP080" = 1 ]; then
	C=${CORE080:-$(lib AP68080)} G="-gap080=1 -gap040_has_mmu=0 -gcpu_clk_ratio=1"
	W=$R/rtl/soc/ap68080_minimig.sv
	case $FAULT in
	norstreq) plant W -e "s/^\t\.rst_req .*/\t.rst_req(1'b0),/" -e "s/else if (rst_ack ||/else if (1'b1 ||/" ;;
	nosnoop)  plant W -e "s/^\t\.snoop_stb .*/\t.snoop_stb(1'b0),/" ;;
	ntv20)    plant W -e "s/^\t\.ipl_v20 .*/\t.ipl_v20(1'b0),/" ;;
	ntfirst)  plant W -e 's/irq_v20 \&\& ipl_n\[2\]/irq_v20/' ;;
	nthide6)  plant W -e "s/irq_v20 \&\& ipl_n\[2\]/irq_v20 \&\& (ipl_n[2] || ipl_n == 3'b001)/" ;;
	snoop8)   plant W -e "s/^\t\.snoop_addr .*/\t.snoop_addr(snoop_addr \& 32'hFF1FFFFF),/" ;;
	noack)    plant W -e "s/^\t\.rst_ack .*/\t.rst_ack(),/" ;;
	scroff)   plant W -e "s/^\t\.EXT_SCREEN .*//" ;;
	mapoff)   plant W -e "s/^\t\.EXT_MAP .*//" ;;
	mark)     D=$B/ap68080_dcache.sv; sed "s/^\t\t\tassign mark = .*/\t\t\tassign mark = 1'b0;/" "$C/rtl/ap68080_dcache.sv" > "$D"; cmp -s "$D" "$C/rtl/ap68080_dcache.sv" && exit 1 ;;
	dropped)  D=$B/ap68080_dcache.sv; sed "s/dirty_q\[w\] & {4{tq\[w\]\[TW\]}}/dirty_q[w]/" "$C/rtl/ap68080_dcache.sv" > "$D"; cmp -s "$D" "$C/rtl/ap68080_dcache.sv" && exit 1 ;;
	scrany)   D=$B/ap68080_dcache.sv; sed "s/^\t*names = /&1'b1 || /" "$C/rtl/ap68080_dcache.sv" > "$D"; cmp -s "$D" "$C/rtl/ap68080_dcache.sv" && exit 1 ;;
	esac
	CORE="$(cd "$C" && for f in $(bash tools/rtl_files.sh); do echo "$C/$f"; done) $W tap080.sv"
	[ "$FAULT" != scrany ] && [ "$FAULT" != mark ] && [ "$FAULT" != dropped ] || CORE=${CORE/$C\/rtl\/ap68080_dcache.sv/$D}
	[ $LINE64 = 0 ] || grep -qw LONG_LINE "$C/rtl/ap68080.sv" || { echo "run.sh: LINE64=1 needs a core with LONG_LINE"; exit 2; }
	[ $LINEW = 0 ] || grep -qw LINE_WB "$C/rtl/ap68080.sv" || { echo "run.sh: LINEW=1 needs a core with LINE_WB"; exit 2; }
	[ $B2B = 0 ] || grep -qw STORE_B2B "$C/rtl/ap68080.sv" || { echo "run.sh: B2B=1 needs a core with STORE_B2B"; exit 2; }
	[ -n "$FAULT" ] || CORE="$CORE ../ap080_port/tg68k_rules.sv"
	[ $DDR3 = 0 ] || CORE="$CORE +define+STORE_RULES ../ap080_port/store_rules.sv"
else
	C=$(lib AP68040-faster) G="-gap040_faster=1 -gcpu_clk_ratio=2"
	CORE="$C/rtl/ap68040_pkg.sv $C/rtl/gen/ap68040_upkg.sv $(ls "$C"/rtl/*.sv "$C"/rtl/fpu/*.v | grep -v _pkg.sv) $R/rtl/soc/ap68040_minimig.sv tap040.sv"
fi
[ "$DDR3" = 1 ] && G="$G -ghaveddr3=true -gz3ram3_size_log2=27 -gddr3_extra_boards=3 -grtg_ddr3=1 -gz3ram_stripe=0" \
	|| G="$G -ghaveddr3=false -gz3ram3_size_log2=24 -gz3ram_stripe=8"
# TG68K.vhd, its generics fixed here
SEQ=$R/rtl/soc/ap040_ram_seq.vhd TG=$R/rtl/soc/TG68K.vhd TOP=$R/rtl/soc/minimig_virtual_top.v AK=$R/rtl/akiko/akiko.vhd MOD= CP=()
case $FAULT in
decode) plant TG  -e 's/^\(\t*a16_req <= x_req\) AND x_req_q/\1/' ;;
bytes)  plant SEQ -e 's/^\(\t*u_bs_r   <= bs_v\);/\1 OR "0001";/' ;;
hold)   plant TOP -e 's/if (!cpu_rst_req) held/held/' ;;
hold8)  plant TOP -e 's/ziiram_active(cpu_boards\[43\]  /ziiram_active(cpu_boards[43] \& ~chip8m/' ;;
top8)   MOD=$R/rtl/minimig/minimig_sram_bridge.v; plant MOD -e 's/^assign address\[23\] = chiphi;/assign address[23] = chiphi \& ~\&address[22:20];/' ;;
tg8)    plant TOP -e "/not held like the boards/s/(chip8m /(1'b0 /" ;;
aga8)   MOD=$R/rtl/minimig/minimig.v; plant MOD -e '/CHIP8M && /s/ && userio_chipset_config\[4\]//' ;;
mem8)   MOD=$R/rtl/minimig/minimig.v; plant MOD -e '/CHIP8M && /s/ && (&userio_memory_config\[1:0\])//' ;;
hurry)  plant TOP -e "s/ & ~cpu_rst_hurry/ \& 1'b1/" ;;
mgbusy)  plant TG  -e 's/ OR mg_dmaconr;/;/' ;;
mgresp)  plant TOP -e 's/\.resp_rd(DDR3_RTG_RESP_RD)/.resp_rd(1'"'b1"')/' ;;
mgstb)   plant TOP -e 's/\.mg_ext_stb(mg_ext_stb)/.mg_ext_stb(1'"'b0"')/' ;;
ntask)   MOD=$R/rtl/natty/natty_mem.v; plant MOD -e "s/^\( *wire *may *= \).*/\11'b1;/" ;;                # reads without an answer
ntpush)  MOD=$R/rtl/natty/natty_mem.v; plant MOD -e "s/wr_push <= out.*/wr_push <= 1'b0;/" ;;      # a line of the SDRAM that the CPU stores into without a pause stays open
nthurry) MOD=$R/rtl/natty/natty_mem.v; plant MOD -e "s/if (hurry || (&held) || /if (/" ;;      # waits for an answer as long as it takes
ntfence) MOD=$R/rtl/natty/natty_mem.v; plant MOD -e "s/wr_took\[at\[0\]\]/1'b1/;s/wr_sent\[at\[0\]\]/1'b1/" ;;      # ... with stores still on their way
mgclose) plant TOP -e '/mg_ext_stb  <= /s/ && DDR3_RTG_REQ_ACCEPT//' ;;
nt8)     plant TOP -e "/nt_reset_n/s/\.chip8m(chip8m)/.chip8m(1'b0)/" ;;
ntaddr)  plant TOP -e 's/(rtg_addr_mangled | nt_sd_addr)/(rtg_addr_mangled)/' ;;
bltlong) plant TOP -e "s/DDR3_POST != 0 ? blt_past\[2\] : ddr3_wr_idle/ddr3_wr_idle/" ;;
bltnone) plant TOP -e "s/blt_past\[2\] : ddr3_wr_idle/blt_past[1] : ddr3_wr_idle/" ;;
mgfence) plant TOP -e 's/\.mg_wr_idle(ddr3_wr_idle)/.mg_wr_idle(1'"'b1"')/' ;;
postidle) MOD=$R/rtl/ddr3/ddr3_fastram.v; plant MOD -e 's/ && bstate != B_WRITE && !wc_v;/ \&\& bstate != B_WRITE;/' ;;
scrlow)  plant TOP -e "s/\.eaga_scr(eaga_scr)/.eaga_scr(1'b0)/" ;;
allow)   plant TOP -e "s/\.eaga_all(eaga_all)/.eaga_all(1'b0)/" ;;
scrhold) plant TOP -e "s/ | eaga_hold)/)/" ;;
# the wiring of EAGA's registers and pointer (earegs.c)
eboards) plant TOP -e 's/e_z3_base <= {cpu_boards\[0 +: 24\], /e_z3_base <= {cpu_boards[0 +: 8], cpu_boards[8 +: 16], /' ;;
ecard)   plant TOP -e "s/\(e_card *<= \)cpu_boards\[44\];/\11'b1;/" ;;
efmt)    plant TOP -e 's/\.f16(rtg_16bit), \.fmt32(rtg_fmt32)/.f16(rtg_fmt32), .fmt32(rtg_16bit)/' ;;
eline)   plant TOP -e "s/\.line(eaga_line), \.in_board/.line(12'd0), .in_board/" ;;
etear)   plant TOP -e "s/\.p_hold(eg_hold)/.p_hold(1'b0)/" ;;
eapp)    plant TOP -e "s/\.app(eaga_app)/.app(1'b0)/" ;;
edoors)  plant TOP -e 's/\.col_we(eg_spr_we\[0\])/.col_we(eg_spr_we[1])/;s/\.pimg_we(eg_spr_we\[1\])/.pimg_we(eg_spr_we[0])/' ;;
enpwe)   plant TOP -e "s/\.np_we(eg_np_we)/.np_we(1'b0)/" ;;
enpwin)  plant TOP -e "s/\.np_win(eg_np_win)/.np_win(1'b0)/" ;;
enpa)    plant TOP -e "s/eg_np_a = {nt_a, mg_a}/eg_np_a = {5'd0, mg_a}/" ;;
ehalf)   plant TOP -e "s/\.half(spr_half)/.half()/;s/^wire        spr_half; /wire        spr_half = 1'b0; /" ;;
enpend)  plant TG  -e 's/THEN e_sel <= we; END IF;/THEN NULL; END IF;/' ;;
eprst)   plant TOP -e "s/prog_n <= tg68_rst_114 \&\& !chipset_reset;/prog_n <= 1'b1;/" ;;
erst)    plant TOP -e "s/prog_n <= tg68_rst_114 \&\& !chipset_reset;/prog_n <= tg68_rst_114;/" ;;
edbr)    MOD=$R/rtl/minimig/minimig.v; plant MOD -e "s/\.dbr(dbr), \.reg_address(reg_address), \.reg_data(custom_data_in), \.tgl/.dbr(1'b1), .reg_address(reg_address), .reg_data(custom_data_in), .tgl/" ;;
# the Copper above $1FF (copper.c; the palette port's wait is ../eaga/regs.sh's pwait: here the CPU would have to meet it in one clock); cbus: a unit that drives the data bus while no register is named
cfar)    CP=(-e 's/\(enable & selreg & ~far\)/(enable \& selreg)/') ;;
cbits)   CP=(-e "s/data_in\[13:4\]==10'h001/data_in[4]/") ;;
clong)   CP=(-e 's/long  = saga & ir2\[15\]/& \& |ir2[14:9]/') ;;
ctap)    MOD=$R/rtl/minimig/minimig.v; plant MOD -e "s/\.far_we(far_we), \.far_a(far_a), \.pal/.far_we(1'b0), .far_a(far_a), .pal/" ;;
cbus)    MOD=$R/rtl/minimig/minimig.v; plant MOD -e "s/{14'd0, reg_address == 8'h0B, 1'b0}/{14'd0, reg_address == 8'hFF, 1'b0}/" ;;
cpal)    plant TOP -e "s/\.eaga_pal(eaga_pal),/.eaga_pal({eaga_pal[31:8], eaga_pal[15:8]}),/" ;;
cpl)     MOD=$R/rtl/minimig/minimig.v; plant MOD -e "s/  \.pl_we(pl_we),$/  .pl_we(1'b0),/" ;;
cbit4)   MOD=$R/rtl/minimig/minimig.v; plant MOD -e "/ pl_adr <= /s/ && sel_reg/ \&\& AGNUS1.bpd1.fmode[4]&/" ;;      # the CPU's only with bit 4
crest)   MOD=$R/rtl/minimig/minimig.v; plant MOD -e 's/\.aen(sel_reg && !pl_cpu)/.aen(sel_reg)/' ;;                             # COLOR00 and 01 as well
cmirror) MOD=$R/rtl/minimig/minimig.v; plant MOD -e "s/{cpu_address_out\[15:2\], 2'b00} == 16'hF380/cpu_address_out[9:2] == 8'hE0/" ;;
cnext)   MOD=$R/rtl/minimig/minimig.v; plant MOD -e "s/{cpu_address_out\[15:2\], 2'b00} == 16'hF380/{cpu_address_out[15:3], 3'd0} == 16'hF380/" ;;
cread)   MOD=$R/rtl/minimig/minimig.v; plant MOD -e '/^wire         pl_cpu/s/ && (cpu_hwr || cpu_lwr)//' ;;
cecs)    MOD=$R/rtl/minimig/minimig.v; plant MOD -e '/ pl_adr <= /s/chipset_config\[4\] && //' ;;
# the critic's of S08 and X01 (../crit_s08/all.sh)
kdrv)    MOD=$R/rtl/eaga/eaga_pixel.v; plant MOD -e 's/chip <= in_chip \&\& !in_drv;/chip <= in_chip;/' ;;      # the driver's picture from chip RAM while a program's address there is left over
klow)    MOD=$R/rtl/eaga/eaga_fetch.v; plant MOD -e 's/show \&\& !in_chip \&\& used/show \&\& used/' ;;          # Honig and the RTG blitter wait for a picture in chip RAM
k8m)     plant TOP -e '/EAGA_CHIP)) mypixel/,/prog_hi/s/\.chip8m(chip8m)/.chip8m(1'"'b1"')/' ;;              # $200000 on counts as chip RAM with 2 MB too
k8n)     plant TOP -e '/EAGA_CHIP)) mypixel/,/prog_hi/s/\.chip8m(chip8m)/.chip8m(1'"'b0"')/' ;;
kcn)     MOD=$R/rtl/eaga/eaga_fetch.v; plant MOD -e "s/assign c_addr     = blk\[23:4\]/assign c_addr     = {2'b00, blk[21:4]}/" ;;
kcard)   MOD=$R/rtl/eaga/eaga_fetch.v; plant MOD -e "s/we <= c_fill \&\& cn\[0\];/we <= c_fill \&\& cn[0] \&\& cn != 3'd7;/" ;;   # a line's last word lost
kfpage)  MOD=$R/rtl/minimig/minimig.v; plant MOD -e "s/cpu_address_out\[15:8\] == 8'hF3/cpu_address_out[11:8] == 4'h3/" ;;   # other copies of the page too
kflate)  MOD=$R/rtl/minimig/minimig.v; plant MOD -e "s/^reg          fence = 1'b0;/reg fence = 1'b0, fe_a = 1'b0, fe_b = 1'b0, fe_c = 1'b0; always @(posedge clk) {fe_c, fe_b, fe_a} <= {fe_b, fe_a, fence};/" -e 's/{8{fence}}/{8{fe_c}}/' ;;
kfshown) plant TOP -e 's/\.eaga_scr     (eaga_scr /.eaga_scr     (crtc_on /' ;;             # as shown, not as written
kfe4)    MOD=$R/rtl/minimig/minimig.v; plant MOD -e "s/7'b1110_00?/7'b1110_0??/" ;;
kfbyte)  MOD=$R/rtl/minimig/minimig.v; plant MOD -e "s/{8{fence}}/{8{fence \&\& cpu_lwr}}/" ;;            # a byte at an even address gets through
# the overlay windows' registers (pip.c)
fnone)   MOD=$R/rtl/minimig/minimig.v; plant MOD -e 's/ | {8{fence}})/)/' ;;
fgate)   MOD=$R/rtl/minimig/minimig.v; plant MOD -e 's/EAGA != 0 \&\& eaga_scr \&\& sel_reg/EAGA != 0 \&\& sel_reg/' ;;
fwide)   MOD=$R/rtl/minimig/minimig.v; plant MOD -e "s/7'b1011_???, /7'b101?_???, /" ;;
fkey)    MOD=$R/rtl/minimig/minimig.v; plant MOD -e "s/7'b1110_00?, //" ;;
fpal)    MOD=$R/rtl/minimig/minimig.v; plant MOD -e "s/, 7'b1000_11?:/:/" ;;
fwr)     MOD=$R/rtl/minimig/minimig.v; plant MOD -e 's/{8{fence}})/{8{fence \&\& !cpu_rd}})/' ;;
fpage)   MOD=$R/rtl/minimig/minimig.v; plant MOD -e "s/cpu_address_out\[15:8\] == 8'hF3/cpu_address_out[8]/" ;;
fscr)    plant TOP -e "s/\.eaga_scr     (eaga_scr /.eaga_scr     (1'b0 /" ;;
# Honig's words (cophonig.c)
hxhit)   plant TOP -e "s/\.x_hit(eaga_hn_hit)/.x_hit(1'b0)/" ;;
hxa)     MOD=$R/rtl/eaga/eaga_tap.v; plant MOD -e "s/<= far_we ? far_a\[5:1\] : reg/<= reg/" ;;
hxstb)   plant TOP -e "s/mg_busy \&\& !mg_cop \&\& DDR3/mg_busy \&\& DDR3/" ;;
hxall)   plant TOP -e "s/(eaga_all | mg_cop)/(eaga_all)/" ;;
hxname)  plant TOP -e "s/mg_cop | (eaga_all ?/(eaga_all ?/" ;;
hxend)   plant TOP -e "s/mg_x_we || (mg_cop \&\& mg_busy)/mg_x_we/" ;;
hxstay)  plant TOP -e "s/(mg_cop \&\& mg_busy)/mg_cop/" ;;
hxdrop)  MOD=$R/rtl/honig/honig_regs.v; plant MOD -e "s/x_new ? x_hit : x_due \&\& !x_we/x_new \&\& x_hit/" ;;                       # a word does not wait for a job
hxtwice) MOD=$R/rtl/honig/honig_regs.v; plant MOD -e "s/x_due \&\& !x_we)/x_due)/" ;;                                                     # a word is taken again and again
# the pointers' (copper.c)
pxhit)   plant TOP -e "s/\.x_hit(eaga_pt_hit)/.x_hit(1'b0)/" ;;
pxa)     plant TOP -e "s/\(\.x_hit(eaga_pt_hit), \.x_a(\)eaga_t_a/\1{eaga_t_a[5:2], 1'b0}/" ;;
# Natty's (copnatty.c)
ntxhit)  plant TOP -e "s/\.x_hit(eaga_nt_hit)/.x_hit(2'b00)/" ;;
ntxhi)   plant TOP -e "s/\.x_hi(eaga_pal\[31:16\])/.x_hi(eaga_pal[15:0])/" ;;
ntxa)    plant TOP -e "s/\.x_a({eaga_nt_a, eaga_t_a})/.x_a({2'b11, eaga_t_a})/" ;;
""|norstreq|nosnoop|snoop8|noack|scroff|scrany|mapoff|mark|dropped|ntv20|ntfirst|nthide6) ;;
*) echo "run.sh: unknown FAULT=$FAULT"; exit 2 ;;
esac
ghdl --synth --std=08 -fsynopsys --out=verilog -gap040_free_core=1 -ghavertg=$([ $HONIG = 1 ] && echo true || echo false) -ghonig=$HONIG -gddr_post=$POST -gddr_line64=$LINE64 -gddr_linew=$LINEW -geaga=$EAGA -gnatty=$NATTY -ghaveaudio=false -ghavec2p=false $G \
	"$SEQ" "$R/rtl/akiko/cornerturn.vhd" "$AK" "$TG" -e TG68K \
	> "$B/tg68k.v" 2> "$B/ghdl.log" || { tail "$B/ghdl.log"; exit 1; }
# the top, in a copy: no generics on TG68K (they are fixed above), the two hooks for the planted faults
sed -e '/^TG68K #($/,/^) tg68k (/c TG68K tg68k (' \
	-e "s/^    \.IPL          (tg68_IPL  /    .IPL          (tb_kick.f_vbl \&\& tg68_IPL == 3'b100 ? 3'b111 : tg68_IPL  /" \
	-e 's/^    \.dtack        (tg68_dtack & /    .dtack        ((tg68_dtack | tb_kick.f_dtack) \& /' "$TOP" > "$B/top.v.new"; mv "$B/top.v.new" "$B/top.v"
[ "$(diff "$TOP" "$B/top.v" | grep -c '^>')" = 3 ] || { echo "run.sh: the edit of minimig_virtual_top.v failed"; exit 1; }
# two files write flip-flops with "=" that other clocked blocks read on the same edge: hardware sees "<=", Verilator loses the copper's restart
cop() { sed -E -e 's/^(\s+(copjmp1|copjmp2|strobe1|strobe2|strobe)) = /\1 <= /' "$@" "$R/rtl/minimig/agnus_copper.v"; }
cop "${CP[@]}" > "$B/agnus_copper.v"
[ ${#CP[@]} = 0 ] || ! cmp -s <(cop) "$B/agnus_copper.v" || { echo "run.sh: the edit of FAULT=$FAULT found nothing"; exit 1; }
sed -E 's/^(\s+out)=mem/\1<=mem/' "$R/rtl/minimig/paula_floppy_fifo.v" > "$B/paula_floppy_fifo.v"
[ "$(cat "$B/agnus_copper.v" "$B/paula_floppy_fifo.v" | grep -cE '^\s+(copjmp[12]|strobe[12]?|out) ?<= ?')" = 10 ] || { echo "run.sh: the edit of agnus_copper.v or paula_floppy_fifo.v failed"; exit 1; }
verilator --cc --exe --build -j "${JOBS:-3}" --threads "$THREADS" -O3 --x-assign fast --x-initial fast --no-timing \
	-Wno-fatal -Werror-PINMISSING -Werror-IMPLICIT -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-STMTDLY -Wno-TIMESCALEMOD \
	--top-module tb_kick -GAP080="$AP080" -GDDR3="$DDR3" -GPOST="$POST" -GLINE64="$LINE64" -GLINEW="$LINEW" -GL2="$L2" -GWCOMB="$WC" -GCHIP8M="$CHIP8M" -GHONIG="$HONIG" -GEAGA="$EAGA" -GNATTY="$NATTY" -GNCOH="$NCOH" -GECHIP="$ECHIP" $([ $HONIG = 0 ] || echo +define+XILINX_SIMULATOR) $([ $COH = 0 ] || echo +define+HONIG_COH) $([ $ECOH = 0 ] || echo +define+EAGA_COH) $([ $CMAP = 0 ] || echo +define+CORE_MAP) $([ $NCOH = 0 ] || echo +define+NATTY_COH) $([ $LINE64 = 0 ] || echo +define+CORE_LONG_LINE=1) $([ $B2B = 0 ] || echo +define+CORE_STORE_B2B=1) $(grep -qsw LINE_WB "$C/rtl/ap68080.sv" && echo +define+CORE_LINE_WB=$LINEW || true) $(grep -qsw chip8m "$C/rtl/ap68080.sv" && echo +define+AP080_CHIP8M || true) $(grep -qs ipl_v20 "$C/rtl/ap68080.sv" && echo +define+AP080_V20 || true) --Mdir "$B/obj" -o kick -CFLAGS "-DAP080=$AP080" \
	-MAKEFLAGS "OPT_FAST='-O2 -march=native' OPT_SLOW=-O1 OPT_GLOBAL=-O2" \
	-I"$C/rtl" -I"$C/rtl/fpu" -I"$C/rtl/gen" -I"$R/rtl/soc" -I"$R/fpga/openaars" \
	kick.vlt -y "$R/rtl/minimig" -y "$R/rtl/sdram" -y "$R/rtl/rtg" -y "$R/rtl/fifo" -y "$R/rtl/io" -y "$R/rtl/clock" -y "$R/rtl/ddr3" -y "$R/rtl/honig" -y "$R/rtl/natty" -y "$R/rtl/eaga" \
	-y "$R/rtl/openaars/pcf2123" +libext+.v+.sv "$R/rtl/openaars/pcf2123/spi_master.v" "$R/rtl/soc/openaars_defines.vh" \
	"$R/rtl/sdram/dpram_inf_generic.v" "$R/rtl/minimig/minimig_autoconfig_rom.v" $CORE "$(lib AP68040)/rtl/ap040_bus16_adapter.v" \
	"$B/tg68k.v" "$B/top.v" "$B/agnus_copper.v" "$B/paula_floppy_fifo.v" $MOD ${EXTRA:-} tb_kick.sv kick.cpp > "$B/verilate.log" 2>&1 || { grep -A4 "%Error\|error:" "$B/verilate.log" | head -60; exit 1; }
exec 8>&-
fi
[ "$RUN" = 1 ] || exit 0
O=$R/build/kick; mkdir -p "$O"
"$B/obj/kick" +rom="$ROM" +ring="$O/$TAG.ring.txt" "${PLUS[@]}" | tee "$O/$TAG.log"
