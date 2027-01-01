#!/bin/bash
# Critic: the new comparisons of the scaler's taps (r_tv1) against the old ones, for every i0 and window (yosys sat)
cd "$(dirname "$0")"; mkdir -p build
run() {   # low bit of the comparison with -1 (1: a planted fault), limit of i0
cat > build/taps.sv <<E
module t(input signed [13:0] w_i0, r_e0, r_e1, output ok); wire signed [14:0] w_e0 = w_i0 - r_e0, w_e1 = w_i0 - r_e1;
wire [2:0] o = {w_i0 + 14'sd2 >= r_e0 && w_i0 + 14'sd2 < r_e1, w_i0 + 14'sd1 >= r_e0 && w_i0 + 14'sd1 < r_e1, w_i0 >= r_e0 && w_i0 < r_e1};
wire [2:0] n = {(!w_e0[14] || &w_e0[13:1]) && w_e1[14] && !(&w_e1[13:1]), (!w_e0[14] || &w_e0[13:$1]) && w_e1[14] && !(&w_e1[13:0]), !w_e0[14] && w_e1[14]};
assign ok = o == n || w_i0 >= $2; endmodule
E
yosys -p "read_verilog -sv build/taps.sv; prep -top t; flatten; sat -prove ok 1 t" | grep -q "SAT proof finished - no model found: SUCCESS" && echo same || echo different; }
echo "i0 below 8190: $(run 0 8190)"; echo "planted fault: $(run 1 8190)"; echo "every i0 (the old sum wraps at 8190): $(run 0 9000)"
