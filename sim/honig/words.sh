#!/usr/bin/env bash
# honig_regs beside a CPU and a Copper that write whatever they like, resets too: no word is lost behind the register that holds one, each goes in unchanged (its upper half too), and
# the two never in one clock.  A proof by induction, yosys, a few seconds.  The CPU keeps honig_port's rule: a strobe where reg_busy is low, or was low the clock before.
#   ./words.sh     then planted faults, each MUST be found
cd "$(dirname "$0")"; B=build/words; mkdir -p $B; S=../../rtl/honig/honig_regs.v; rc=0
cat > $B/props.v <<'V'
  reg f_on = 0, f_bp = 0, f_p = 0; reg [21:0] f_w; reg [15:0] f_u;
  always @(posedge clk) begin
    f_on <= 1; f_bp <= reg_busy && reset_n; f_p <= reset_n && (reg_we || x_we);
    f_w <= x_we ? {1'b0, x_a, x_d} : {reg_long, reg_a, reg_d[15:0]};
    f_u <= x_we ? (x_a[5:2] == 4'h9 ? {16{x_d[15]}} : x_d) : reg_a[5:2] == 4'h9 ? {16{reg_d[15]}} : reg_long ? reg_d[31:16] : reg_d[15:0];
  end
  always @(*) begin assume (!reg_we || !reg_busy || !f_bp); assume (!job_taken || job); end
  always @(*) if (f_on) begin
    assert (!(reg_we && x_we));
    assert (!(w_v && job && (reg_we || x_we)));
    assert (!f_p || (w_v && {w_long, w_a, w_d} == {f_w[21:16], f_u, f_w[15:0]}));
  end
endmodule
V
prove() { sed '/^endmodule/d' "$1" | cat - $B/props.v > $B/p.v
  yosys -p "read_verilog -sv -formal $B/p.v; hierarchy -top honig_regs; proc; memory_map; opt; async2sync; dffunmap; opt_clean; sat -prove-asserts -set-assumes -tempinduct -seq 2 -maxsteps 6 -verify" > $B/log 2>&1; }
if prove $S && grep -q "Induction step proven" $B/log; then echo "proven: no word lost or changed"; else echo "FAIL: see $B/log"; rc=1; fi
fault() { sed "$2" $S > $B/f.v; cmp -s $B/f.v $S && { echo "MISSED $1: changes nothing"; rc=1; return; }; if prove $B/f.v || ! grep -q "proof did fail" $B/log; then echo "MISSED $1"; rc=1; else echo "found: $1"; fi; }
fault "the Copper does not wait for the CPU"          's/ \&\& !reg_we \&\& !reg_busy/ \&\& !reg_busy/'
fault "nor for a job that waits"                      's/ \&\& !reg_we \&\& !reg_busy/ \&\& !reg_we/'
fault "the step's sign out of the CPU's word"         's/{16{in_lo\[15\]}}/{16{reg_d[15]}}/'
fault "the upper half out of the CPU's word"          's/reg_d\[31:16\] : in_lo, in_lo}/reg_d[31:16] : reg_d[15:0], in_lo}/'
fault "the step told by the CPU's address"            's/in_dmod = in_a\[5:2\]/in_dmod = reg_a[5:2]/'
fault "a word of the Copper's as long as the CPU's"   's/in_long = reg_long \&\& !x_we/in_long = reg_long/'
exit $rc
