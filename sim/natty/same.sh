#!/usr/bin/env bash
# NATTY = 0 changes nothing, and Natty silent changes no sound.  yosys and ghdl, about two minutes.
#   ./same.sh [commit]     against that commit (default: core-complete, the last without Natty's bit for 8 MB of Chip RAM;
#                          it must have all other changes to these files, so give a newer one after the next merge)
# 1  minimig.v and minimig_virtual_top.v with NATTY = 0: the netlist of each module by itself, its instances left as they are, is the
#    one of the commit, up to the names of wires; the new inputs and switches are 0, the new outputs go nowhere (netcmp.py)
# 2  honig_port (TG68K.vhd) with natty = 0, and natty_mix with zeros beside AudioMix.vhd: proven by induction
# 3  NATTY = 1 with 2 MB of Chip RAM: natty_mem with chip8m = 0 is the one of the commit, every register and output (yosys equiv)
cd "$(dirname "$0")"; mkdir -p build
S=$HOME/.cache/simslot.sh; [ ! -x $S ] || [ -n "$INSLOT" ] || INSLOT=1 exec $S "$PWD/${0##*/}" "$@"
BASE=${1:-a96492a4}; R=../../rtl; rc=0
# BASEDIR=<folder> with rtl/.. of that commit, where there is no git
base() { if [ -n "$BASEDIR" ]; then cat "$BASEDIR/$1"; else git show "$BASE:$1"; fi; }
say() { if [ "$1" = 0 ]; then echo "same:  $2"; else echo "FAIL:  $2 differs"; rc=1; fi; }
net() { yosys -q -p "read_verilog -sv -D SOC_SIM -I $R/soc -I $R/minimig $1; hierarchy -top $2 $4; proc; opt_expr; opt_clean -purge; write_json $3" > $3.log 2>&1 || { tail -3 $3.log; return 1; }; }
netsame() { # file, top, parameters, words
  base rtl/$1/$2.v > build/base_$2.v
  net build/base_$2.v $2 build/base_$2.json "$3" && net $R/$1/$2.v $2 build/now_$2.json "$3" && python3 -I netcmp.py build/base_$2.json build/now_$2.json; say $? "$2, NATTY = 0$4"
}
BOARD="-chparam SD_ENGINE 1 -chparam NET_A2065 1"
netsame soc minimig_virtual_top "-chparam ap080 1 -chparam HONIG 1 -chparam EAGA 1 -chparam RTG_DDR3 1 -chparam havertg 1 -chparam haveddr3 1 -chparam haveaudio 1 $BOARD" ", as on the board with HONIG, EAGA and the network card"
netsame soc minimig_virtual_top
netsame minimig minimig "$BOARD -chparam Z3RAM3_DDR3 1 -chparam Z3RAM3_DDR3_LOG2 27 -chparam Z3RAM3_EXTRA 3 -chparam RTG_DDR3 1" ", as on the board"
netsame minimig minimig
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
base rtl/natty/natty_mem.v | sed 's/module natty_mem/module nm_old/' > build/nm_old.v
grep -q "chip8m," build/nm_old.v && { echo "FAIL:  $BASE has the 8 MB in natty_mem.v already"; exit 1; }
mem8() { # natty_mem.v, value of chip8m
  sed 's/module natty_mem/module nm_new/' $1 > build/nm_new.v
  printf 'module gold (%s); nm_old #(.DDR3(1), .SIZE_LOG2(27), .EXTRA(3)) u (.aud_addr(aud_addr[22:0]), .*); assign aud_addr[23] = 1'"'b0"'; endmodule
module gate (%s); nm_new #(.DDR3(1), .SIZE_LOG2(27), .EXTRA(3)) u (.chip8m(%s), .*); endmodule\n' "$P8" "$P8" "$2" > build/nm_top.sv
  yosys -p "read_verilog -sv build/nm_old.v build/nm_new.v build/nm_top.sv; hierarchy; proc; flatten; opt_clean; equiv_make gold gate eq; hierarchy -top eq; equiv_simple; equiv_induct; equiv_status -assert" > build/mem8.log 2>&1; }
mem8 $R/natty/natty_mem.v "1'b0"; say $? "natty_mem, chip8m = 0: $(grep -o 'Found [0-9]* .equiv cells' build/mem8.log | tail -1)"
# ... and a fault in each must show.  First a pin or a switch of Natty that is not off
fault() { sed "$2" $R/soc/minimig_virtual_top.v > build/bad.v; cmp -s build/bad.v $R/soc/minimig_virtual_top.v && { echo "MISSED $1: changes nothing"; rc=1; return; }
  net build/bad.v minimig_virtual_top build/bad.json || { rc=1; return; }
  if python3 -I netcmp.py build/base_minimig_virtual_top.json build/bad.json > build/bad_$1.log; then echo "MISSED $1"; rc=1; else echo "found: $1:$(head -1 build/bad_$1.log | tr -s ' ')"; fi; }
fault NATTY1   "s/\.NATTY(NATTY)/.NATTY(1)/"
fault natty1   "s/\.natty(NATTY)/.natty(1)/"
fault nt_busy  "s/\.nt_busy(nt_busy)/.nt_busy(1'b1)/"
fault rst_out  "s/\.rst_out      (chipset_reset/.rst_out      (reset_out/"
fault clk_114  "s/^    \.clk_114 *(CLK_114 *)/    .clk_114(CLK_l14)/"
sed 's/paula_data_in     = custom_data_in;/paula_data_in     = paula_q;/' $R/minimig/minimig.v > build/bad.v; net build/bad.v minimig build/bad.json; python3 -I netcmp.py build/base_minimig.json build/bad.json > build/bad.log && { echo "MISSED minimig"; rc=1; }
sed 's/== old\[15\] ?/== old[14] ?/' $R/natty/natty_mix.v > build/bad.v; prove mix "build/AudioMix.v build/bad.v" w:toggle && { echo "MISSED mixer"; rc=1; }
sed 's/== 2.b00/== 2'"'"'b01/;s/16.h0264/16'"'"'h0266/' build/port_b.v > build/bad.v; cmp -s build/bad.v build/port_b.v && sed "0,/n[0-9]*_o = ~/s//&~/" build/port_b.v > build/bad.v; prove port "build/port_a.v build/bad.v" "$ST" && { echo "MISSED port"; rc=1; }
mem8 $R/natty/natty_mem.v "1'b1" && { echo "MISSED chip8m"; rc=1; }
sed 's/(!bank || chip8m)/1'"'b1"'/' $R/natty/natty_mem.v > build/bad.v; cmp -s build/bad.v $R/natty/natty_mem.v || mem8 build/bad.v "1'b0" && { echo "MISSED natty_mem"; rc=1; }
exit $rc
