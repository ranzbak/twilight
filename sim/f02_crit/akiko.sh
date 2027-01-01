#!/bin/bash
# Critic's proof of 7c77a347 (see akiko_miter.v).  ./akiko.sh [sed expression: a fault in the new file]
set -e
cd "$(dirname "$0")"; B=build/ak${2:-}; rm -rf "$B"; mkdir -p "$B"; R=../..
git show 7c77a347^:rtl/akiko/cornerturn.vhd | sed 's/cornerturn is/ct_old is/; s/of cornerturn/of ct_old/' > $B/old.vhd
sed "s/entity cornerturn/entity ct_new/; s/of cornerturn /of ct_new /;${1:-}" $R/rtl/akiko/cornerturn.vhd > $B/new.vhd
for m in old new; do ghdl --synth --std=08 --workdir=$B --out=verilog $B/$m.vhd -e ct_$m > $B/$m.v; done
# the registers as ports
sed -i 's/^   output ack);/   output ack, output x_req_d, output [3:0] x_wp, x_rp, output [255:0] x_m);/; s/^endmodule/  assign x_req_d = req_d; assign x_wp = wrptr; assign x_rp = rdptr; assign x_m = \\buf ;\nendmodule/' $B/old.v
sed -i 's/^   output ack);/   output ack, output x_done, output [3:0] x_wp, x_nxt, output [2:0] x_cnt, output [15:0] x_col, output [127:0] x_even, x_odd);/; s/^endmodule/  assign x_done = done; assign x_wp = wrptr; assign x_nxt = nxt; assign x_cnt = cnt; assign x_col = col; genvar g; generate for (g = 0; g < 8; g = g + 1) begin : gx assign x_even[16*g +: 16] = even[g]; assign x_odd[16*g +: 16] = odd[g]; end endgenerate\nendmodule/' $B/new.v
for part in inductonly baseonly; do
yosys -l $B/$part.log -p "read_verilog $B/old.v $B/new.v; read_verilog -formal akiko_miter.v; prep -flatten -top miter; memory_map; opt -full; async2sync; chformal -lower; opt -full; setundef -init -zero; sat -tempinduct-$part -maxsteps 1 -prove-asserts -set-assumes -set-init-zero -timeout 50 miter" > /dev/null 2>&1 < /dev/null || true
echo "$part: $(grep "ERROR\|proof failed\|SUCCESS\|Induction step proven\|ase case\|Reached\|nterrupted" $B/$part.log | tail -3 | tr '\n' ' ')"
done
