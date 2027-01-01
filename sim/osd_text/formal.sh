#!/usr/bin/env bash
# F01: osd_text with its live palette in LUT RAM, copied an entry a clock, has in every clock the outputs of commit REF's,
# which copied the 16 entries at once into flip-flops: for every input, by induction (yosys, yices), from power-up on.
# Assumed (osd_text_tb.v checks the first two on the generator, in every leg):
#   the lines round a frame pulse are not the picture's: ny >= 720 from 12 clocks before it to the end of the copy
#   two frame pulses are more than 16 clocks apart
#   the firmware does not write the staging palette from the commit's toggle to the end of the copy (osd_text.v, "Write side")
# The cell and the font RAM are the same free values in both (their addresses are proven equal).
#   ./formal.sh      the proof, then planted faults, each of which must give a counterexample
set -eo pipefail
cd "$(dirname "$0")"; mkdir -p build/f; F=rtl/openaars/adv7511/osd_text.v; REF=${REF:-e88883d4}; B=build/f
S=$HOME/.cache/simslot.sh; [ ! -x "$S" ] || [ -n "$INSLOT" ] || INSLOT=1 exec "$S" "$PWD/${0##*/}" "$@"
R="s_commit:2 r_ack:1 live_cfg:40 c_en:1 c_s2:1 c_x0:12 c_y0:12 c_cgt:1 c_rgt:1 c_wid:11 c_hei:11 hs_p:1 de_p:1 hcnt:12 cal:12 nx0:12 nx:12 ny:12 lcnt:12 vcal:12 vseen:1 xi:12 yi:12 dx:12 dy:12 x_ok:1 y_ok:1 col:6 row:5
 gcol3:3 glin3:4 hin:1 vin:1 ok3:1 c_q:16 c_qq:16 f_q:8 f_qq:8 win4:1 glin4:4 glin5:4 gcol4:3 gcol5:3 gcol6:3 gcol7:3 win5:1 win6:1 win7:1 win8:1 win9:1 win10:1 bit8:1 idx9:4 me11:2 g_lat0.me12:2 attr[1]:8 attr[2]:8 attr[3]:8"
P="pm10:2 pc10:24 pc11:24 g_lat0.pc12:24"
git show "$REF:$F" > $B/old.v; cp ../../rtl/openaars/adv7511/osd_font.mem $B/ 2> /dev/null || true
half() { # file, module's new name: the two RAMs read from ports
	sed -E "s/^module osd_text\b/module $2/; s/^( *input +i_frame,.*)/\1\n  input [15:0] f_cells, input [7:0] f_font, output [22:0] f_adr,/; s/^(\/\/ \+12: the blend)/assign f_adr = {row, col, c_qq[7:0], glin5};\n\1/; s/c_q +<= cells\[.*/c_q <= f_cells;/; s/f_q +<= font\[.*/f_q <= f_font;/; /^initial .readmemh\(FONT/d" "$1" |
	perl -0pe 's/(initial for \(i = .*?)(?=\n\S|\ninitial)/$n++; my $t = $1; $t =~ s{\bi\b}{i$n}g; "integer i$n; $t"/gse'; }
ports() { # instance prefix, memories: wires and connections for the registers above
	local r; for r in $R $P; do echo "wire [${r#*:}-1:0] $1_$(echo "${r%:*}" | tr '.[]' ___);"; done; }
conn() { local r; for r in $R $P; do printf ', .\\%s (%s_%s)' "${r%:*}" "$1" "$(echo "${r%:*}" | tr '.[]' ___)"; done; }
{	cat <<'V'
module top (input clk, input [10:0] txt_adr, input pal_we, input [5:0] pal_adr, input [7:0] pal_dat, input [39:0] txt_cfg, input txt_commit, i_frame, i_pe, i_hs, i_vs, i_de, input [23:0] i, input [15:0] f_cells, input [7:0] f_font);
V
	ports a; ports b
	echo 'wire [26:0] oa, ob; wire [4:0] r_copy;'
	for m in a b; do for k in m:2 r:8 g:8 b:8; do echo "wire [${k#*:}-1:0] ${m}_stg_${k%:*} [0:15];"; done; done
	echo 'wire [1:0] a_lm [0:15]; wire [23:0] a_lc [0:15]; wire [25:0] b_l [0:15];'
	C=".wclk(clk), .clk(clk), .txt_we(1'b0), .txt_lane(2'b0), .txt_adr(txt_adr), .txt_dat(16'b0), .font_we(1'b0), .font_adr(12'b0), .font_dat(8'b0), .pal_we(pal_we), .pal_adr(pal_adr), .pal_dat(pal_dat), .txt_cfg(txt_cfg), .txt_commit(txt_commit), .i_frame(i_frame), .i_pe(i_pe), .i_hs(i_hs), .i_vs(i_vs), .i_de(i_de), .i_r(i[23:16]), .i_g(i[15:8]), .i_b(i[7:0]), .f_cells(f_cells), .f_font(f_font)"
	for m in a b; do
		echo "osd_$m $m ($C, .o_r(o$m[7:0]), .o_g(o$m[15:8]), .o_b(o$m[23:16]), .o_hs(o$m[24]), .o_vs(o$m[25]), .o_de(o$m[26]) $(conn $m)"
		for ((k = 0; k < 16; k++)); do
			for x in m r g b; do printf ', .\\stg_%s[%d] (%s_stg_%s[%d])' $x $k $m $x $k; done
			[ $m = a ] && printf ', .\\live_m[%d] (a_lm[%d]), .\\live_c[%d] (a_lc[%d])' $k $k $k $k || printf ', .\\live[%d] (b_l[%d])' $k $k
		done
		[ $m = a ] || printf ', .r_copy(r_copy)'
		echo ');'
	done
	cat <<'V'
  reg [9:0] in = 10'h3ff;            // the line was the picture's, 1 .. 10 clocks ago
  always @(posedge clk) in <= {in[8:0], a_ny < 720};
  reg [4:0] cp = 16;           // the copy's place, counted here: what is assumed must not hang on the new unit
  always @(posedge clk) if (i_frame && a_s_commit[1] != a_r_ack) cp <= 0; else if (!cp[4]) cp <= cp + 1;
  wire copy = !cp[4];
  integer k;
  always @(*) begin
    if (i_frame || copy) assume (a_ny >= 720);
    if (i_frame) assume (in == 0 && !copy);
    if (copy || txt_commit != a_r_ack || a_s_commit[1] != a_r_ack || a_s_commit[0] != a_r_ack) assume (!pal_we);
    assert (oa == ob);
V
	for r in $R; do n=$(echo "${r%:*}" | tr '.[]' ___); echo "    assert (a_$n == b_$n);"; done
	cat <<'V'
    if (a_win10) assert (a_pm10 == b_pm10 && a_pc10 == b_pc10);
    if (a_me11 != 2) assert (a_pc11 == b_pc11);
    if (a_g_lat0_me12 != 2) assert (a_g_lat0_pc12 == b_g_lat0_pc12);
    assert (r_copy == cp);
    if (copy) assert (in == 0);
    assert (!(a_y_ok && !in[1]) && !(a_yi < 720 && !in[0]) && !(a_ok3 && !in[2]) && !(a_win4 && !in[3]) && !(a_win5 && !in[4]) && !(a_win6 && !in[5]) && !(a_win7 && !in[6]) && !(a_win8 && !in[7]) && !(a_win9 && !in[8]));
    for (k = 0; k < 16; k = k + 1) begin
      assert (a_stg_m[k] == b_stg_m[k] && a_stg_r[k] == b_stg_r[k] && a_stg_g[k] == b_stg_g[k] && a_stg_b[k] == b_stg_b[k]);
      if (copy) assert ({a_lm[k], a_lc[k]} == {a_stg_m[k], a_stg_r[k], a_stg_g[k], a_stg_b[k]});
      if (k < cp) assert ({a_lm[k], a_lc[k]} == b_l[k]);
    end
  end
endmodule
V
} > $B/top.v
ex() { local r; for r in $R $P; do printf '%s/w:%s ' "$1" "${r%:*}"; done; }
prove() { # the new file
	half $B/old.v osd_a > $B/a.v; half "$1" osd_b > $B/b.v; rm -f $B/*.log
	yosys -q -l $B/y.log -p "read_verilog $B/a.v $B/b.v; chparam -set LAT 0 -set PE_PHASE 1 osd_a osd_b; proc; memory_map; opt_clean
		expose $(ex osd_a) $(ex osd_b) osd_a/w:stg_?[*] osd_a/w:live_?[*] osd_b/w:stg_?[*] osd_b/w:live[*] osd_b/w:r_copy
		read_verilog -sv -formal $B/top.v; hierarchy -check -top top; proc; flatten; opt_clean; async2sync; dffunmap; setundef -zero -init; write_smt2 -wires $B/o.smt2" > /dev/null || { tail -3 $B/y.log; return 2; }
	yosys-smtbmc --noprogress -s yices -t 24 $B/o.smt2 > $B/b.log && yosys-smtbmc --noprogress -s yices -i -t 1 $B/o.smt2 > $B/i.log && echo proven
}
U=../../$F; r=$(prove $U) || { echo "NOT proven: $r"; exit 1; }; echo "osd_text: $r"
while IFS='|' read -r n f; do
	sed -E "$f" $U > $B/bad.v; ! cmp -s $B/bad.v $U || { echo "$n: changes nothing"; exit 1; }
	prove $B/bad.v > /dev/null && { echo "fault NOT FOUND: $n"; exit 1; }
	grep -q "Assert failed in top" $B/b.log $B/i.log && echo "fault found: $n" || { echo "$n: no verdict"; exit 1; }
done <<'F'
the last entry left out|s/if \(!r_copy\[4\]\)/if (r_copy < 15)/
green and blue changed over|s/stg_g\[r_copy\[3:0\]\], stg_b\[r_copy\[3:0\]\]/stg_b[r_copy[3:0]], stg_g[r_copy[3:0]]/
copied at each frame, without a commit|s/^( *)r_copy   <= 5'd0;/\1end if (i_frame) begin r_copy <= 5'd0;/
mode 0 at power-up|s/live\[i\] = \{2'd2, 24'd0\}/live[i] = 26'd0/
F
