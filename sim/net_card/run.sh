#!/usr/bin/env bash
# run.sh -- the A2065 network card (rtl/net, plan/complete/net-contract.md).
#   run.sh [all]          card, top, teeth, size
#   run.sh card           a2065.v alone (iverilog): registers, races, serial line; clk_28 on time and 0.3 ns late
#   run.sh top            minimig_virtual_top (Verilator) with and without the card
#   run.sh teeth          every planted fault must be found
#   run.sh size           LUTs, flip-flops, block RAMs of the card (yosys)
# Every leg goes through SLOT (default ~/.cache/simslot.sh if it is there).  Logs in build/.
set -euo pipefail
cd "$(dirname "$0")"
R=$(cd ../.. && pwd)
SLOT=${SLOT-$([ -x ~/.cache/simslot.sh ] && echo ~/.cache/simslot.sh || true)}
mkdir -p build

card() { # <build name> <folder of the sources>
	iverilog -g2012 -Wno-timescale -o "build/$1.vvp" tb_card.sv "$2"/*.v
}
cap() { while [ "$(jobs -rp | wc -l)" -ge 4 ]; do wait -n || true; done; }      # at most 4 legs at once, also without SLOT
leg() { # <log> <command...>
	local l=$1; shift
	$SLOT timeout 600 "$@" > "build/$l.log" 2>&1 || true
	grep "^NET CARD" "build/$l.log" || echo "NET CARD FAIL: $l, no verdict"
}

top_build() { # <build name> <NET> [hooks: the planted faults of tb_top's +F]
	local B=build/$1 V=$R/rtl/soc/minimig_virtual_top.v
	mkdir -p "$B"
	ghdl --synth --std=93c --ieee=synopsys -fexplicit --workdir="$B" -gspimux=false -ghavespirtc=false -ghavei2c=false -ghavevpos=true --out=verilog \
		"$R/sim/host_bridge/verilator/blackbox.vhd" "$R/rtl/host/cfide.vhd" -e cfide > "$B/cfide.v" 2> "$B/ghdl.log" || { tail "$B/ghdl.log"; return 1; }
	# the top, in a copy: the CPU replaced, cfide's generics fixed above
	sed -e '/^TG68K #(/,/^);/c net_cpu tg68k (.clk(CLK_114), .ena7RDreg(tg68_ena7RD), .ena7WRreg(tg68_ena7WR), .dtack(tg68_dtack), .data_read(tg68_dat_in), .addr(tg68_adr), .data_write(tg68_dat_out), .as(tg68_as), .uds(tg68_uds), .lds(tg68_lds), .uds2(tg68_uds2), .lds2(tg68_lds2), .rw(tg68_rw), .nResetOut(tg68_nrst_out));' \
		-e '/^cfide #(/,/^) mycfide (/c cfide mycfide (' "$V" > "$B/top.v"
	[ "$(grep -cE '^(net_cpu tg68k|cfide mycfide) \(' "$B/top.v")" = 2 ] || { echo "run.sh: the edit of minimig_virtual_top.v failed"; return 1; }
	cp "$R"/rtl/minimig/{gary,minimig,minimig_autoconfig}.v "$B"
	if [ "${3:-}" = hooks ]; then
		hook "$B/top.v" "s/&& !hostaddr\[20\];/\&\& (!hostaddr[20] || tb_top.F == 1);/"
		hook "$B/top.v" "s/\.req(host_hwreq & ~net_sel)/.req(host_hwreq \& (~net_sel | tb_top.F == 2))/"
		hook "$B/top.v" "s/{10'd0, net_irq, sdc_irq}/{10'd0, net_irq \&\& tb_top.F != 3, sdc_irq}/"
		hook "$B/top.v" "s/= net_txd_ena ? net_txd/= net_txd_ena || tb_top.F == 4 ? net_txd/"
		hook "$B/minimig_autoconfig.v" "s/ac_next = ac_last; /ac_next = tb_top.F == 5 ? 3'b111 : ac_last; /"
		hook "$B/gary.v" "s/^assign sel_net = cpu_address_in\[23:16\] == net_base_addr_reg/assign sel_net = (cpu_address_in[23:16] | (tb_top.F == 6)) == (net_base_addr_reg | (tb_top.F == 6))/"
		hook "$B/top.v" "s/\.net_rst_n    (reset_out /.net_rst_n    (reset_out || tb_top.F == 8 /"
		hook "$B/gary.v" "s/&& autoconfig_done_reg; \/\/ the A2065/\&\& (autoconfig_done_reg || tb_top.F == 9); \/\/ the A2065/"
		hook "$B/minimig_autoconfig.v" "s/net_base_addr <= data_in\[15:8\]/net_base_addr <= tb_top.F == 10 ? data_in[7:0] : data_in[15:8]/"
		hook "$B/minimig.v" "s/|int2_net/|(int2_net \&\& tb_top.F != 7)/; s/| int2_net/| (int2_net \&\& tb_top.F != 7)/"
	fi
	verilator --binary --timing -j 2 -O3 --x-assign fast --x-initial fast -Wno-fatal -Werror-PINMISSING -Werror-IMPLICIT -Wno-lint -Wno-style \
		-Wno-MULTIDRIVEN -Wno-STMTDLY -Wno-TIMESCALEMOD --top-module tb_top -GNET="$2" --Mdir "$B/obj" -o tb \
		-I"$R/rtl/soc" -I"$R/fpga/openaars" "$R/sim/kick/kick.vlt" -y "$R/rtl/net" -y "$R/rtl/minimig" -y "$R/rtl/sdram" -y "$R/rtl/rtg" -y "$R/rtl/fifo" -y "$R/rtl/io" \
		-y "$R/rtl/clock" -y "$R/rtl/ddr3" -y "$R/rtl/host" -y "$R/rtl/openaars/toccata" -y "$R/rtl/openaars/pcf2123" +libext+.v+.sv \
		"$R/rtl/openaars/pcf2123/spi_master.v" "$R/rtl/soc/openaars_defines.vh" "$R/rtl/sdram/dpram_inf_generic.v" "$R/rtl/minimig/minimig_autoconfig_rom.v" \
		"$B/cfide.v" "$B/top.v" "$B/gary.v" "$B/minimig.v" "$B/minimig_autoconfig.v" tb_top.sv > "$B/verilate.log" 2>&1 \
		|| { grep -A3 "%Error\|error:" "$B/verilate.log" | head -40; return 1; }
}
hook() { sed -i.was "$2" "$1"; ! cmp -s "$1" "$1.was" || { echo "run.sh: the fault \"$2\" found nothing"; exit 1; }; }

t_card() {
	card card "$R/rtl/net"
	for t in regs race uart; do cap; leg card_$t vvp build/card.vvp +T=$t & done
	cap; leg card_regs_skew vvp build/card.vvp +T=regs +SKEW=300 &
	cap; leg card_race_skew vvp build/card.vvp +T=race +SKEW=300 &
	wait
}
t_top() {
	for n in 1 0; do { $SLOT ./run.sh build_top top$n $n > build/top$n.log 2>&1 || cat build/top$n.log; leg top$n build/top$n/obj/tb; } & done
	wait
}
found() { # <name> <log>: that leg must have failed
	if grep -q "^NET CARD FAIL" "build/$2.log"; then echo "NET CARD PASS: fault $1 found: $(grep -m1 FAIL "build/$2.log")"; else echo "NET CARD FAIL: fault $1 not found"; fi
}
plant() { # <name> <leg of tb_card> <file> <sed>
	local D=build/f_$1
	mkdir -p "$D"; cp "$R"/rtl/net/*.v "$D"; hook "$D/$3" "$4"
	card "f_$1" "$D"
	leg "f_$1" vvp "build/f_$1.vvp" +T="$2" > /dev/null
	found "$1" "f_$1"
}
t_teeth() {
	cap; plant ev_lost  race a2065.v "s/^\tif (rst) ev\[3:0\].*/\tif (reg_wr \&\& ha[6:2] == R_EVENT) ev <= ev \& ~hd[4:0];\n&/" &     # the firmware's clear wins over a new STOP
	cap; plant late_fw  race a2065.v "s/^\(wire fw_ok *= \).*/\1 1'b1;/" &
	cap; plant flag_or  race a2065.v "s/^\tflags <= (flags & \(.*\)) | \(({7{fw_set}} & hd\[14:8\])\);/\tflags <= (flags | \2) \& \1;/" &     # the Amiga's clear wins
	cap; plant stopclr  race a2065.v "s/ && !am_stop) stop <=/) stop <=/; s/(rst || (am_stop && !stop))/(rst || (am_stop \&\& !stop \&\& !fw_clr))/" &
	cap; plant stop_ev  race a2065.v "s/ev\[3:0\] <= 4'b0100;/ev[E_STOP] <= 1'b1;/" &
	cap; plant rule8    race a2065.v "s/ & {1'b1, fw_ok, 1'b1, fw_ok, fw_ok});/);/" &                     # a late clear takes a new INIT
	cap; plant rule8r   regs a2065.v "s/ & {1'b1, fw_ok, 1'b1, fw_ok, fw_ok});/);/" &
	cap; plant rule7    regs a2065.v "s/ev\[3:0\] <= 4'b0100;/ev[3:0] <= stop ? ev[3:0] | 4'b0100 : 4'b0100;/" &
	cap; plant twice    race a2065.v "s/ && !hwr_last;/;/; s/ && !lwr_last;/;/" &
	wait
	cap; plant cerr     regs a2065.v "s/^\(wire        intr = \).*/\1 |flags;/" &
	cap; plant csr3     regs a2065.v "s/strt, init, csr3} <= 15'd0;/strt, init} <= 12'd0;/" &
	cap; plant csr3ev   regs a2065.v "s/^\tif (rst) begin\$/\tif (am_stop) csr3 <= 3'd0;\n&/" &              # every STOP clears CSR3
	cap; plant csr2stop regs a2065.v "s/^\tif (rst) begin\$/\tif (am_stop) csr2 <= 8'd0;\n&/" &
	cap; plant chip5000 regs a2065.v "s/addr\[15:2\] == 14'h1000;/{addr[15:13], addr[11:2]} == 13'h800;/" &
	cap; plant rom1000  regs a2065.v "s/addr\[15:6\] == 10'd0/{addr[15:13], addr[11:6]} == 9'd0/" &
	cap; plant ramx     regs a2065_ram.v "s/^\t\([ab]\)_q <= mem\[\1_addr\];/\t\1_q <= a_we \&\& a_en \&\& b_en \&\& a_addr == b_addr ? 8'hxx : mem[\1_addr];/" &
	cap; plant two_low  uart a2065.v "s/(reg_wr && (ha\[6:2\] == R_UDATA || tx_two))/(reg_wr \&\& (ha[6:2] == R_UDATA || (tx_two \&\& |tx_free[11:1])))/" &   # with one place free the second byte goes in
	cap; plant romword  regs a2065.v "s/(addr\[15:6\] == 10'd0 && one_strobe)/(addr[15:6] == 10'd0)/" &
	cap; plant ack      regs a2065.v "s/(s2 && !two_rd)/(s1 \&\& !two_rd)/" &
	cap; plant rxphase  uart a2065_uart.v "s/rx_start ? 13'h1000 : rx_phase/rx_phase/" &
	cap; plant rxfull   uart a2065_uart.v "s/rx_end && rx_s\[1\] && !rx_lvl\[12\];/rx_end \&\& rx_s[1];/" &
	cap; plant txfull   uart a2065_uart.v "s/tx_push && |tx_free;/tx_push;/" &
	cap; plant two_one  uart a2065.v "s/(rx_lvl\[0\] && !two_rd)/rx_lvl[0]/" &
	wait
	$SLOT ./run.sh build_top topf 1 hooks > build/topf.log 2>&1 || cat build/topf.log
	leg topf0 build/topf/obj/tb +F=0
	for f in 1 2 3 4 5 6 7 8 9 10; do cap; { leg topf$f build/topf/obj/tb +F=$f > /dev/null; found "top $f" topf$f; } & done
	wait
}
t_size() {
	$SLOT yosys -q -p "read_verilog $R/rtl/net/a2065.v $R/rtl/net/a2065_uart.v $R/rtl/net/a2065_ram.v; synth_xilinx -family xc7 -top a2065 -flatten; tee -o build/size.log stat -tech xilinx" > build/yosys.log 2>&1
	grep -E "LUT|FD|CARRY|RAMB|LCs" build/size.log
}
case ${1:-all} in
	card|top|teeth|size) t_$1 ;;
	build_top) top_build "${@:2}" ;;                       # one slot for ghdl and Verilator
	all) for t in card top teeth size; do t_$t; done | tee build/all.log; ! grep -q "^NET CARD FAIL" build/all.log && echo "NET CARD: all legs pass" ;;
	*) sed -n 2,8p "$0"; exit 2 ;;
esac
