#!/usr/bin/env bash
# NATTY = 0 changes nothing, and Natty silent changes no sound.  yosys and ghdl, about two minutes.
#   ./same.sh [commit [commit]]   against that commit (default: core-complete, the last without NATTY_COH and S09; it must have all other changes to these files,
#                          so give a newer one after the next merge), and natty_mem.v against the second (the last without the bit for 8 MB of Chip RAM)
# 1  minimig.v and minimig_virtual_top.v with NATTY = 0: the netlist of each module by itself, its instances left as they are, is the
#    one of the commit, up to the names of wires; the new inputs and switches are 0, the new outputs go nowhere (netcmp.py)
#    The core's wrapper with irq_v20 = 0: the same (the core with ipl_v20 = 0: tb/run_same.sh there); so TG68K.vhd (GHDL's Verilog) with
#    natty = 0 and nothing given for nt_irq
# 2  honig_port (TG68K.vhd) with natty = 0, and natty_mix with zeros beside AudioMix.vhd: proven by induction
# 3  NATTY = 1 with 2 MB of Chip RAM: natty_mem with chip8m = 0 is the one of the second commit, every register and output (yosys equiv)
cd "$(dirname "$0")"; mkdir -p build
S=$HOME/.cache/simslot.sh; [ ! -x $S ] || [ -n "$INSLOT" ] || INSLOT=1 exec $S "$PWD/${0##*/}" "$@"
BASE=${1:-cd7c7674}; MEMBASE=${2:-a96492a4}; R=../../rtl; rc=0
# BASEDIR=<folder> with <commit>/rtl/.. of both, where there is no git
base() { if [ -n "$BASEDIR" ]; then cat "$BASEDIR/${2:-$BASE}/$1"; else git show "${2:-$BASE}:$1"; fi; }
say() { if [ "$1" = 0 ]; then echo "same:  $2"; else echo "FAIL:  $2 differs"; rc=1; fi; }
net() { yosys -q -p "read_verilog -sv -D SOC_SIM -I $R/soc -I $R/minimig $1; hierarchy -top $2 $4; proc; opt_expr; opt_clean -purge; write_json $3" > $3.log 2>&1 || { tail -3 $3.log; return 1; }; }
now() { if [ $1 = soc ]; then sed -f ../eaga/hn_off.sed $R/$1/$2.v; else cat $R/$1/$2.v; fi > build/$2.v; }      # (S09 step 3: ../eaga/cop_same.sh)
netsame() { # file, top, parameters, words
  base rtl/$1/$2.v > build/base_$2.v; now $1 $2
  net build/base_$2.v $2 build/base_$2.json "$3" && net build/$2.v $2 build/now_$2.json "$3" && python3 -I netcmp.py build/base_$2.json build/now_$2.json; say $? "$2, NATTY = 0$4"
}
BOARD="-chparam SD_ENGINE 1 -chparam NET_A2065 1"
netsame soc minimig_virtual_top "-chparam ap080 1 -chparam HONIG 1 -chparam EAGA 1 -chparam RTG_DDR3 1 -chparam havertg 1 -chparam haveddr3 1 -chparam haveaudio 1 $BOARD" ", as on the board with HONIG, EAGA and the network card"
netsame soc minimig_virtual_top
netsame minimig minimig "$BOARD -chparam Z3RAM3_DDR3 1 -chparam Z3RAM3_DDR3_LOG2 27 -chparam Z3RAM3_EXTRA 3 -chparam RTG_DDR3 1" ", as on the board"
netsame minimig minimig
V20="; proc; opt_expr; opt_dff"               # (the constant register goes)
wrap() { sed 's/= irq_v20 /= 1'"'"'b0 /' $R/soc/ap68080_minimig.sv | sed "${1:-}" | sed '1i `define AP080_V20' > build/wrap.sv; net build/wrap.sv ap68080_minimig build/wrap.json "$V20" && python3 -I netcmp.py build/base_wrap.json build/wrap.json; }
base rtl/soc/ap68080_minimig.sv > build/base_wrap.sv; net build/base_wrap.sv ap68080_minimig build/base_wrap.json "$V20" && wrap; say $? "ap68080_minimig, irq_v20 = 0"
# nt_irq, which the commit may not have, becomes a constant with the value the port has when nothing is connected
tg() { # name, honig; TG68K.vhd on stdin, or of the commit
  rm -rf build/w_$1; mkdir -p build/w_$1; sed '/^\t\tnt_irq /{h;d}; /^ARCHITECTURE logic OF TG68K IS/{G;s/\n\t\tnt_irq *: in /\nconstant nt_irq : /}' > build/w_$1/TG68K.vhd
  ghdl --synth --std=08 -fsynopsys --workdir=build/w_$1 --out=verilog -gap040_free_core=1 -gap040_has_mmu=0 -gcpu_clk_ratio=1 -gap080=1 -ghonig=$2 -gnatty=0 -ghavertg=true -ghaveaudio=false -ghavec2p=false \
    $R/soc/ap040_ram_seq.vhd $R/akiko/cornerturn.vhd $R/akiko/akiko.vhd build/w_$1/TG68K.vhd -e TG68K > build/$1.v 2> build/$1.ghdl && net build/$1.v TG68K build/$1.json "; flatten; proc; opt"; }
for h in 0 1; do base rtl/soc/TG68K.vhd | tg tg_a$h $h && tg tg_b$h $h < $R/soc/TG68K.vhd && python3 -I netcmp.py build/tg_a$h.json build/tg_b$h.json; say $? "TG68K, natty = 0, honig = $h"; done
port() { sed -n '/^-- BEGIN honig_port/,/^-- END honig_port/p' > build/$1.vhd; ghdl --synth --std=08 --out=verilog build/$1.vhd -e honig_port 2> build/$1.ghdl | sed "s/\bhonig_port\b/$1/" > build/$1.v; }
base rtl/soc/TG68K.vhd | port port_a; port port_b < $R/soc/TG68K.vhd
# (the state's wires become ports, so that the induction may use that they are equal; -gnatty: nothing given, 0)
cat > build/miter.v <<'V2'
module miter_port (input clk, reset, req, we, input [1:0] size, input [31:0] addr, wdata, input wr_idle, reg_busy, input [15:0] reg_q, nt_q, input nt_busy);
  wire [105:0] a, b; wire [81:0] sa, sb; wire nt, top; reg [2:0] on = 0; always @(posedge clk) on <= {on[1:0], 1'b1};
  port_a x (.clk, .reset(reset && on[0]), .req, .we, .size, .addr, .wdata, .wr_idle, .reg_busy, .reg_q, .sel(a[0]), .done(a[1]), .rd_stb(a[2]), .rdata(a[34:3]), .reg_we(a[35]), .reg_long(a[36]), .reg_a(a[41:37]), .reg_d(a[73:42]),
    .st(sa[1:0]), .p(sa[11:2]), .left(sa[14:12]), .wsh(sa[46:15]), .rsh(sa[78:47]), .wr(sa[79]), .done_r(sa[80]), .we_r(sa[81]));
  port_b y (.clk, .reset(reset && on[0]), .req, .we, .size, .addr, .wdata, .wr_idle, .reg_busy, .reg_q, .sel(b[0]), .done(b[1]), .rd_stb(b[2]), .rdata(b[34:3]), .reg_we(b[35]), .reg_long(b[36]), .reg_a(b[41:37]), .reg_d(b[73:42]),
    .nt_we(nt), .nt_a(), .nt_busy, .nt_q, .st(sb[1:0]), .p({top, sb[11:2]}), .left(sb[14:12]), .wsh(sb[46:15]), .rsh(sb[78:47]), .wr(sb[79]), .done_r(sb[80]), .we_r(sb[81]));
  assign a[105:74] = 0, b[105:74] = 0;
  always @(posedge clk) if (on[2]) assert (sa == sb && a[2:0] == b[2:0] && a[35] == b[35] && !nt && (!a[2] || a[34:3] == b[34:3]) && (!a[35] || a[73:36] == b[73:36]));
endmodule
module miter_mix (input clk, input signed [15:0] l1, l2, r1, r2);
  wire signed [15:0] al, ar, bl, br; wire ta, tb; reg [1:0] on = 0; always @(posedge clk) on <= {on[0], 1'b1};
  AudioMix  x (.clk, .reset_n(1'b1), .audio_in_l1(l1), .audio_in_l2(l2), .audio_in_r1(r1), .audio_in_r2(r2), .audio_l(al), .audio_r(ar), .toggle(ta));
  natty_mix y (.clk, .l1, .l2, .r1, .r2, .l3(20'sd0), .r3(20'sd0), .audio_l(bl), .audio_r(br), .toggle(tb));
  always @(posedge clk) begin if (on == 0) assume (ta == tb); else assert (ta == tb); if (&on) assert (al == bl && ar == br); end
endmodule
V2
ghdl --synth --std=08 --out=verilog $R/audio/AudioMix.vhd -e AudioMix > build/AudioMix.v 2> build/mix.ghdl
prove() { yosys -q -p "read_verilog -sv -formal $2; proc; expose $3; read_verilog -sv -formal build/miter.v; hierarchy -top miter_$1; proc; flatten; opt; async2sync; dffunmap; opt_clean
  sat -prove-asserts -set-assumes -tempinduct -seq 1 -maxsteps 20 -verify" > build/sat_$1.log 2>&1; }
ST="w:st w:p w:left w:wsh w:rsh w:wr w:done_r w:we_r"
prove port "build/port_a.v build/port_b.v" "$ST"; say $? "honig_port, natty = 0"
prove mix "build/AudioMix.v $R/natty/natty_mix.v" w:toggle; say $? "the mixer with Natty silent"
# (both in a frame of the same pins, so that their registers have the same names)
P8="input clk, reset_n, rd_req, input [31:4] rd_addr, output f_we, output [2:0] f_idx, output [15:0] f_d, output f_last, input cd_req, input [22:0] cd_addr, output cd_fill, aud_req, input aud_fill,
  input [15:0] aud_d, output sd_req, output [25:0] sd_addr, input sd_fill, input [15:0] sd_d, input [7:0] sd_base, input sd_ena, output x_req, output [27:4] x_addr, input x_accept, x_valid,
  input [127:0] x_data, input [31:0] z3_base, input [3:0] z3_ena, input card_ena, output [23:0] aud_addr"
base rtl/natty/natty_mem.v $MEMBASE | sed 's/module natty_mem/module nm_old/' > build/nm_old.v
grep -q "chip8m," build/nm_old.v && { echo "FAIL:  $MEMBASE has the 8 MB in natty_mem.v already"; exit 1; }
mem8() { # natty_mem.v, value of chip8m
  sed 's/module natty_mem/module nm_new/' $1 > build/nm_new.v
  printf 'module gold (%s); nm_old #(.DDR3(1), .SIZE_LOG2(27), .EXTRA(3)) u (.aud_addr(aud_addr[22:0]), .*); assign aud_addr[23] = 1'"'b0"'; endmodule
module gate (%s); nm_new #(.DDR3(1), .SIZE_LOG2(27), .EXTRA(3)) u (.chip8m(%s), .hurry(1), .snd_ok(1), .wr_took(0), .wr_sent(0), .snd_req(), .snd_ln(), .wr_push(), .pic_req(0), .pic_addr(0), .pic_fill(), .*); endmodule\n' "$P8" "$P8" "$2" > build/nm_top.sv
  yosys -p "read_verilog -sv build/nm_old.v build/nm_new.v build/nm_top.sv; hierarchy; proc; flatten; opt_clean; equiv_make gold gate eq; hierarchy -top eq; equiv_simple; equiv_induct; equiv_status -assert" > build/mem8.log 2>&1; }
mem8 $R/natty/natty_mem.v "1'b0"; say $? "natty_mem, chip8m = 0: $(grep -o 'Found [0-9]* .equiv cells' build/mem8.log | tail -1)"
# ... and a fault in each must show: compared and different, not a file that does not compile.  First a pin or a switch of Natty that is not off
hit() { if [ $2 != 0 ] && grep -q "that differ$\|proof did fail\|unproven .equiv cells in 'equiv_status" $3; then echo "found: $1"; else echo "MISSED $1"; rc=1; fi; } # name, result, log
fault() { now soc minimig_virtual_top; sed "$2" build/minimig_virtual_top.v > build/bad.v; cmp -s build/bad.v build/minimig_virtual_top.v && { echo "MISSED $1: changes nothing"; rc=1; return; }
  { net build/bad.v minimig_virtual_top build/bad.json && python3 -I netcmp.py build/base_minimig_virtual_top.json build/bad.json; } > build/bad.log; r=$?; hit "$1:$(head -1 build/bad.log | tr -s ' ')" $r build/bad.log; }
fault NATTY1   "s/\.NATTY(NATTY)/.NATTY(1)/"
fault natty1   "s/\.natty(NATTY)/.natty(1)/"
fault nt_busy  "s/\.nt_busy(nt_busy)/.nt_busy(1'b1)/"
fault rst_out  "s/\.rst_out      (chipset_reset/.rst_out      (reset_out/"
fault clk_114  "s/^    \.clk_114 *(CLK_114 *)/    .clk_114(CLK_l14)/"
fault nt_irq   "s/\.nt_irq(nt_irq)/.nt_irq(tg68_IPL[2])/"
wrap "s/ipl_r <= v20 ?/ipl_r <= !v20 ?/" > build/bad.log; hit wrapper $? build/bad.log
wrap "s/begin v20_r <= v20/begin v20_r <= ipl_n[0]/" > build/bad.log; hit "wrapper's pin" $? build/bad.log
tgbad() { { sed "$2" $R/soc/TG68K.vhd | tg tg_bad 1 && python3 -I netcmp.py build/tg_a1.json build/tg_bad.json; } > build/bad.log; hit "TG68K, $1" $? build/bad.log; }
tgbad irq_v20 "s/irq_v20 *=> nt_irq/irq_v20 => cpuIPL(2)/"
tgbad "nt_irq's default" "/^\t\tnt_irq /s/'0'/'1'/"
sed 's/paula_data_in     = custom_data_in;/paula_data_in     = paula_q;/' $R/minimig/minimig.v > build/bad.v
{ net build/bad.v minimig build/bad.json && python3 -I netcmp.py build/base_minimig.json build/bad.json; } > build/bad.log; hit minimig $? build/bad.log
sed 's/{15{!sum/{15{sum/' $R/natty/natty_mix.v > build/bad.v; prove mix "build/AudioMix.v build/bad.v" w:toggle; hit mixer $? build/sat_mix.log
sed 's/== 2.b00/== 2'"'"'b01/;s/16.h0264/16'"'"'h0266/' build/port_b.v > build/bad.v; cmp -s build/bad.v build/port_b.v && sed "0,/n[0-9]*_o = ~/s//&~/" build/port_b.v > build/bad.v; prove port "build/port_a.v build/bad.v" "$ST"; hit port $? build/sat_port.log
mem8 $R/natty/natty_mem.v "1'b1"; hit chip8m $? build/mem8.log
sed 's/(!bank || chip8m)/1'"'b1"'/' $R/natty/natty_mem.v > build/bad.v; mem8 build/bad.v "1'b0"; hit natty_mem $? build/mem8.log
exit $rc
