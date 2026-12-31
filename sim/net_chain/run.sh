#!/usr/bin/env bash
# run.sh -- the network card's whole chain (README.md).
#   run.sh build [0|1]            firmware, card image, simulator with (1) and without (0) the card; both without an argument
#   run.sh boot  <0|1>            starts the machine and leaves it, booted, in the background; its log is build/m<0|1>/machine.log
#   run.sh leg   <0|1> <leg,...>  the legs, each from that same booted state
#   run.sh prof  <1> <leg>        after a leg: where the network code spends its time, in % of the RISC-V
#   run.sh stop  <0|1>
#   run.sh power                  the PC program is there from power-up
#   run.sh teeth                  the planted faults: each must be found (needs "boot 1")
#   run.sh all
# In the environment: MS=<length of a measurement in ms, 40>, CUT=<sectors copied of each half of the Kickstart, 8; 0 = all>, F=<fault from the start>.
# M=<name>: a second machine of the same kind beside the first, in build/m<0|1><name>.
# Without the RISC-V compiler (another PC): copy build/fw and build/card to prebuilt/ here, "build" then takes them from there.
# Everything that computes runs through SLOT (default ~/.cache/simslot.sh if it is there).  Output in build/.
set -euo pipefail
M=${M:-}
cd "$(dirname "$0")"
HERE=$PWD R=$(cd ../.. && pwd) B=$PWD/build
SLOT=${SLOT-$([ -x ~/.cache/simslot.sh ] && echo ~/.cache/simslot.sh || true)}
NM=${RV_GCC_DIR:-$HOME/opt/xpack-riscv-none-elf-gcc-15.2.0-1}/bin/riscv-none-elf-nm; [ -x "$NM" ] || NM=nm
mkdir -p "$B"

hook() { sed -i.was -E "$2" "$S/$1"; ! cmp -s "$S/$1" "$S/$1.was" || { echo "run.sh: the edit \"$2\" of $1 found nothing"; exit 1; }; rm "$S/$1.was"; }

common() {
	if [ -d prebuilt ]; then cp -r prebuilt/. "$B"; else software; fi
	hardware
}
software() {
	make -s -C "$R/fw/ctrl" B="$B/fw" > "$B/fw.log" 2>&1 || { tail "$B/fw.log"; exit 1; }
	# the card of sim/l3 with another configuration: 2 MB chip RAM, 8 MB Zorro II, 68020
	local C="$B/card"
	make -s -C "$R/sim/l3/card" hdd B="$C" FWRV="$B/fw/RV32OSDB.BIN" > "$B/card.log" 2>&1 || { tail "$B/card.log"; exit 1; }
	mkdir -p "$C/cfg_net"
	python3 -I - "$R" "$C/cfg_net" <<-'PY'
		import importlib.util, sys
		s = importlib.util.spec_from_file_location('mkcfg', sys.argv[1] + '/sim/l3/gen/mkcfg.py'); m = importlib.util.module_from_spec(s); s.loader.exec_module(m)
		g = m.load_mkcfgbe(); v = m.fields(g, 'cue'); v.update({'memory': 0x33, 'cpu': 3, 'secondaryhardfile[0].enabled': 0})
		open(sys.argv[2] + '/MINMGAA.CFG', 'wb').write(g.pack(v))
	PY
	"$C/cfgconv" --to-rv "$C/cfg_net/MINMGAA.CFG" "$C/cfg_net/MINMGAR.CFG" > /dev/null
	"$R/tools/sim/mkcard.sh" "$C/net.img" 32 "$C/fw/RV32OSDB.BIN" "$C/cfg_net/MINMGAR.CFG" "$C/cfg_net/MINMGAA.CFG" "$C/content/KICK.ROM" "$C/content/SYNTH.HDF" "$C/content/RDB.HDF" > /dev/null
}
hardware() {
	# the RTL, in copies: the unit delays go (their mix with assignments without one is a race of the simulator only)
	S=$B/src; rm -rf "$S"; mkdir -p "$S"
	cp "$R"/rtl/{minimig,sdram,rtg,fifo,io,clock,ddr3,host,net,openaars/toccata,openaars/pcf2123}/*.{v,sv,vh,mem} "$R/rtl/openaars/adv7511/i2c_master.v" "$S" 2>/dev/null || true
	cp "$R"/rtl/host/vexriscv/VexOsd.v "$R"/rtl/soc/{minimig_virtual_top.v,openaars_defines.vh,minimig_defines.vh} "$S"
	sed -i -E 's/<= *#1 /<= /' "$S"/*.v "$S"/*.sv
	# "=" in clocked blocks that other blocks read on the same edge (sim/kick)
	hook agnus_copper.v 's/^(\s+(copjmp1|copjmp2|strobe1|strobe2|strobe)) = /\1 <= /'
	hook paula_floppy_fifo.v 's/^(\s+out)=mem/\1<=mem/'
	hook i2c_master_mmio.sv '/\$monitor/d'
	# the top: another 68k; the VHDL's generics are fixed below; TIMER can run faster
	hook minimig_virtual_top.v '/^TG68K #\(/,/^\);/c net_cpu tg68k (.clk(CLK_114), .nreset(tg68_rst), .ena7RDreg(tg68_ena7RD), .ena7WRreg(tg68_ena7WR), .dtack(tg68_dtack), .data_read(tg68_dat_in), .addr(tg68_adr), .data_write(tg68_dat_out), .as(tg68_as), .uds(tg68_uds), .lds(tg68_lds), .uds2(tg68_uds2), .lds2(tg68_lds2), .rw(tg68_rw), .nResetOut(tg68_nrst_out), .ram_req(tg68_ram_req), .ram_we(tg68_ram_we), .ram_wadr(tg68_ram_wadr), .ram_bs(tg68_ram_bs), .ram_ack(tg68_ram_ack));'
	hook minimig_virtual_top.v '/^cfide #\(/,/^\) mycfide \(/c cfide mycfide ('
	hook minimig_virtual_top.v '/^host_bridge #\(/,/^\) hostcpu/c host_bridge hostcpu'
	hook minimig_virtual_top.v "s/\.tick_in\(aud_tick\)/.tick_in(aud_tick || (tb_chain.tick_fast \&\& aud_ctr[3:0] == 4'd0))/"
	# Verilator's names: one g_core, not one for each branch
	hook rv_hostcpu.v 's/^(    end else .*begin : g_core)$/\1_not/'
	# the planted faults (tb_chain.F), off when it is 0
	hook minimig_virtual_top.v "s/\{10'd0, net_irq, sdc_irq\}/{10'd0, net_irq \&\& tb_chain.F != 1, sdc_irq}/"                         # 1 interrupt line not connected
	hook a2065.v 's/^(.*\.b_d\()hd\[15:8\](\).*)/\1tb_chain.F == 2 ? hd[7:0] : hd[15:8]\2/'                                              # 2 bytes of the RAM window swapped
	hook a2065.v 's/^(.*ram_l .*)$/\1/; s/^(\t\.b_en\(s1\), \.b_we\(hw \&\& !ha\[16\]\), \.b_addr\(ha\[15:2\]\), \.b_d\()hd\[7:0\](\).*)/\1tb_chain.F == 2 ? hd[15:8] : hd[7:0]\2/'
	hook a2065.v 's/h_q <= h_ram;/h_q <= tb_chain.F == 2 ? {h_ram[7:0], h_ram[15:8]} : h_ram;/'
	hook a2065.v "s/(R_UCFG: +\{step, txd_ena\} <= )hd\[11:0\];/\1hd[11:0] + (tb_chain.F == 3 ? 12'd60 : 12'd0);/"                      # 3 baud step 5 % too high
	hook a2065.v "s/(R_MACLO: +mac\[15:0\] +<= )hd;/\1tb_chain.F == 4 ? 16'd1 : hd;/"                                                   # 4 MAC address not there yet when the Amiga starts
	hook a2065.v "s/^(\tif \(am_stop\) +ev\[3:0\] <= 4'b0100;.*)/\tagain <= {again[62:0], reg_wr \&\& ha[6:2] == R_EVENT};\n\tif (tb_chain.F == 5 \&\& again[tb_chain.gap5]) ev[3:0] <= 4'd0;\n\1/; s/^(reg +\[4:0\] ev;)/\1\nreg [63:0] again = 64'd0;/"   # 5 EVENT cleared twice
	hook a2065.v "s/(R_RXLVL: +h_q <= \{3'd0, )rx_lvl\}/\1rx_lvl + 13'(tb_chain.F == 6)}/"                                              # 6 receive level one too high
	hook a2065.v "s/(R_TXFREE: +h_q <= \{tx_busy, 3'd0, )tx_free\}/\1tx_free + (tb_chain.F == 7 ? 12'd64 : 12'd0)}/"                        # 7 free places in the send FIFO 64 too high (one is no fault: a byte leaves before the last is written)
	hook minimig.v 's/\|int2_net\)/|(int2_net \&\& tb_chain.F != 8))/'                                                                    # 8 the card's INT2 not connected
	hook a2065.v 's/^\tif \(rst \&\& !rst_last\) ev/\tif (rst \&\& !rst_last \&\& tb_chain.F != 9) ev/'                                  # 9 no event at the Amiga's reset (not in TEETH: no leg finds it, see the plan file)
	cat > "$B/net_chain.vlt" <<-'VLT'
		`verilator_config
		split_var -module "agnus_beamcounter" -var "hpos"
		split_var -module "agnus" -var "hpos"
	VLT
	# the VHDL (sim/common/hostsim.sh)
	( ROOT=$R; HERE=$R/sim/host_bridge; GHDL=ghdl GHDLFLAGS="--std=93c --ieee=synopsys -fexplicit"
	. "$R/sim/common/hostsim.sh"
	mkdir -p "$B/vhdl/src"; cp "$R"/rtl/host/{cfide,host_bridge}.vhd "$B/vhdl/src"
	HS_DIR=$B/vhdl/out HS_ROM=$R/fw/ctrl_boot/OSDBoot_rv_ROM.vhd HS_VC=cfide.vhd HS_VB=host_bridge.vhd
	hs_ghdl_convert "$B/vhdl" 0 -gspimux=false -ghavespirtc=false -ghavei2c=true -ghavevpos=true )
}
simulator() { # <NET>
	S=$B/src
	verilator --binary --timing -j 2 -O3 --x-assign fast --x-initial fast -Wno-fatal -Werror-IMPLICIT -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-STMTDLY \
		-Wno-TIMESCALEMOD -Wno-PINMISSING -MAKEFLAGS "OPT_FAST='-O2 -march=native' OPT_GLOBAL=-O2" --top-module tb_chain -GNET="$1" $([ "$1" = 1 ] || echo -DNOCARD) --Mdir "$B/obj$1" -o chain \
		-I"$S" -I"$R/fpga/openaars" "$B/net_chain.vlt" -y "$S" +libext+.v+.sv "$S/openaars_defines.vh" "$S/dpram_inf_generic.v" "$S/spi_master.v" \
		"$S/minimig_autoconfig_rom.v" "$S/i2c_master_mmio.sv" "$S/i2c_master.v" "$B/vhdl/out/bridge.v" "$B/vhdl/out/cfide.v" "$S/minimig_virtual_top.v" \
		"$R/sim/common/sd_spi_model.v" tb_chain.sv chain.cpp > "$B/verilate$1.log" 2>&1 || { grep -A3 "%Error\|error:" "$B/verilate$1.log" | head -40; exit 1; }
}
sym() { "$NM" -S "$B/fw/RV32OSDB.elf" | awk -v s="$1" '$NF == s { print $1, $2 }'; }
sim() { # <NET> <directory> <plusargs...>
	local n=$1 d=$B/$2 t; shift 2
	rm -rf "$d"; mkdir -p "$d"; mkfifo "$d/legs" "$d/done"
	t=$(sym trap_entry)
	exec setsid -w stdbuf -oL "$B/obj$n/chain" +SD_IMG="$B/card/net.img" +DIR="$d" +F="${F:-0}" +MS="${MS:-40}" +CUT="${CUT:-8}" +TRAP="${t% *}" \
		+MRET="$(printf %x $((0x${t% *} + 0x${t#* } - 4)))" +NETIRQ="$(sym net_irq | cut -d' ' -f1)" +POLL="$(sym net_poll | cut -d' ' -f1)" \
		+LOOP="$(sym diskstat_loop_pass | cut -d' ' -f1)" +SEND="$(sym SendFileV2 | cut -d' ' -f1)" +WAIT="$(sym WaitTimer | cut -d' ' -f1)" "$@"
}
boot() { # <NET> <directory>: returns when the machine waits for legs; the slot (file 9) is free again then
	local d=$B/$2 p; rm -rf "$d"
	( sim "$1" "$2" ) > "$B/$2.log" 2>&1 9>&- & p=$!
	until [ -e "$d/ready" ]; do kill -0 $p 2>/dev/null || { cat "$B/$2.log"; wait $p || echo "NET CHAIN FAIL boot: exit $?"; exit 1; }; sleep 1; done
	disown $p; grep -v '^r_cmd\|^$\|^SD:' "$B/$2.log"
}
leg() { echo "${MS:-40} $2" > "$B/$1/legs"; cat "$B/$1/done"; }
stop() { [ ! -p "$B/$1/legs" ] || timeout 5 bash -c "echo quit > '$B/$1/legs'" || true; }
# a planted fault must give a FAIL and no PASS: each in the leg named here, 4 from the start (the address is set in the boot)
teeth() {
	local bad=0 l f
	MS=15 leg "m1$M" "$TEETH" > "$B/teeth.log"
	F=4 boot 1 "f4$M" >> "$B/teeth.log"; leg "f4$M" boot >> "$B/teeth.log"; stop "f4$M"
	cp "$B/f4$M/boot.log" "$B/m1$M/boot@4.log"; grep '  FAIL' "$B/f4$M.log" >> "$B/m1$M/boot@4.log"
	for l in ${TEETH//,/ } boot@4; do
		f=$(grep -m1 '  FAIL' "$B/m1$M/$l.log" || true)
		if [ -n "$f" ] && ! grep -q '^NET CHAIN PASS' "$B/m1$M/$l.log"; then echo "found     $l: $f"; else echo "NOT FOUND $l"; bad=1; fi
	done
	return $bad
}
TEETH=diskrx@1,both@2,both@3,reinit@5,both@6,both@7,both@8
case ${1:-all} in
	_build) common; for n in ${2:-1 0}; do simulator "$n"; done ;;
	_boot)  boot "$2" "m$2$M" ;;
	_leg)   leg "m$2$M" "$3" ;;
	_power) sim 1 "power$M" +LEGS=power ;;
	_teeth) teeth ;;
	stop)   stop "m$2$M" ;;
	prof)   { "$NM" "$B/fw/RV32OSDB.elf" | awk '$2 ~ /[tT]/ { print $1, $3 }'; sed 's/$/ */' "$B/m$2$M/$3.prof"; } | awk '{ printf "%08x %s\n", strtonum("0x" $1), substr($0, index($0, " ") + 1) }' | sort -s -k1,1 |
		awk '$3 == "*" { n[f] += $2 / 1e4; next } { f = $2 } END { for (f in n) printf "%5.1f %s\n", n[f], f }' | sort -rn | head -12 ;;
	build|boot|leg|power|teeth) $SLOT ./run.sh "_$1" "${@:2}" ;;
	all)
		./run.sh build
		./run.sh boot 1
		for l in boot,idle,load,nopc,ping,areset,gone,restart rx,tx,both,rx64,tx64,both64,esc busy,busy64,flood64,tdmd,stop,init,reinit \
			disk,diskrx,disktx,diskboth,disk64,diskreal serrx,sertx,serboth,sernet,serdisk; do ./run.sh leg 1 $l; done
		./run.sh teeth
		./run.sh stop 1
		./run.sh boot 0; ./run.sh leg 0 boot,disk; ./run.sh stop 0
		./run.sh power ;;
	*) sed -n 2,15p "$0"; exit 2 ;;
esac
