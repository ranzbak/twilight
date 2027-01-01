#!/usr/bin/env python3
"""mk.py <tb_ap080_port.sv> <crit.svh> <out>: the critic's bench"""
import sys
t, c = open(sys.argv[1]).read(), open(sys.argv[2]).read()
def sub(a, b, n=1):
	global t
	assert t.count(a) == n, (a, t.count(a)); t = t.replace(a, b)
sub("wire lw_req, lw_v, lw_room, lw_on;", "wire lw_req, lw_v, lw_room, lw_on, lw_req_f, snd_push, blt_push, snd_ok; logic snd_req = 0; logic [25:0] snd_ln = 0; wire [2:0] ipl_c; int irq_w = 0;")
sub(".IPL(3'b111)", ".IPL(ipl_c)")
sub(".snd_req(1'b0), .snd_ln(26'd0), .snd_ok()", ".snd_req, .snd_ln, .snd_ok")
sub(".lw_req, .lw_v,", ".lw_req(lw_req_f), .lw_v,")
sub(".wr_push(fence && (nw == 1 || nw == 2))", ".wr_push(snd_push || blt_push || ham || (fence && (nw == 1 || nw == 2)))")
sub(".ziiram_active(1'b0)", ".ziiram_active(1'b1)")
# the SDRAM's other banks: the Zorro II board
sub("if (ram_wadr[24:20] != 0 || (ram_wadr[19] && !chip8m)) complain(\"SDRAM request outside chip RAM\");", "")
sub("wire [21:0] ra = 22'(ram_wadr[19:0]);", "wire [21:0] ra = 22'(ram_wadr[19:0]); logic [15:0] zm [int]; wire z2 = ram_wadr[24:20] != 0 || ram_wadr[19];\n"
	"function automatic logic [15:0] zr(int a); return zm.exists(a) ? zm[a] : 16'd0; endfunction")
sub("\t\tif (ram_we) begin\n", "\t\tif (z2) begin if (ram_we) begin zm[int'(ram_wadr)] = mix(zr(int'(ram_wadr)), ram_wdat[31:16], ram_bs[3], ram_bs[2]); zm[int'(ram_wadr) + 1] = mix(zr(int'(ram_wadr) + 1), ram_wdat[15:0], ram_bs[1], ram_bs[0]); end end\n\t\telse if (ram_we) begin\n")
sub("ram_rdat <= {chip[ra], chip[ra + 1]};", "ram_rdat <= z2 ? {zr(int'(ram_wadr)), zr(int'(ram_wadr) + 1)} : {chip[ra], chip[ra + 1]};")
sub("if (a == 22'(32'hF102 >> 1)) result", "if (a == 22'(32'hF120 >> 1)) irq_w++;\n\tif (a == 22'(32'hF102 >> 1)) result")
# a memory that takes its requests late, by a few clocks, all the time
sub("rnd(63) == 0 ? rnd(4095) : 0;", "rnd(63) == 0 ? rnd(4095) : lat != 0 && req_v && req_acc ? rnd(lat) : 0;")
sub("\t$display(\"%0d SDRAM units,", "\tif (result == 1) crit_end();\n\t$display(\"%0d SDRAM units,")
# +hard +cutbrd: the same moments, but the board's reset: the controller, ddr3_fastram and the CPU at once
# +hard +cutlw: every second reset takes the CPU alone, without a wait for its answer, while a line's blocks have room (the machine does that 2**17 clocks after it has asked in vain); not with +snd
sub("!(stall > 3000 && fr.g_sync.fly > 1); k++)", "!(cutlw ? lw_on && rnd(5) == 0 : stall > 3000 && fr.g_sync.fly > 1); k++)")
sub("\t\t\tif (stall > 3000 && fr.g_sync.fly > 1) nmid++;", "\t\t\tif (cutlw ? lw_on : stall > 3000 && fr.g_sync.fly > 1) nmid++;")
sub("if (POST == 0 && i % 4 == 3) cut <= 1;", "if ((cutlw && !cutb) || (POST == 0 && i % 4 == 3)) cut <= 1;")
sub(".on(memrdy && !hard)", ".on(memrdy && !hard && !(cutlw && (cut || cutq)))")
# (ap040_ram_seq keeps lw_r through the CPU's reset and shows it for a clock behind it; ddr3_fastram takes no long word with lw_on low)
sub("if (lw_v && !lw_on) complain(", "if (lw_v && !lw_on && !cutq) complain(")
c += "bit cutlw, cutb, cutq = 0; initial begin cutb = $test$plusargs(\"cutbrd\") != 0; cutlw = cutb || $test$plusargs(\"cutlw\") != 0; end      // (what was in the dirty cache is lost, rightly; the program begins again)\nalways @(posedge clk) cutq <= cut || (cutb && hard) || (cutq && !(reset && fr.wr_idle));\n"
t = t[:t.rindex("endmodule")] + c + "endmodule\n"
open(sys.argv[3], "w").write(t)
