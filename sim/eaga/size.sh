#!/usr/bin/env bash
# The size of EAGA's pixel path beside the scan-out it replaces, with yosys as
# plan/complete/eaga.md section 8 counts: "Estimated number of LCs" + 4 for each
# RAM32M.  That packs two small LUTs into one where it may; "raw" is every LUT
# cell by itself, the most it can take.  The gate of S02: at most +110 LCs.  Both with their registers and the
# colour multiplexer of minimig_virtual_top.v.
#   ./size.sh            the two and the difference; exit 1 over the gate
#   ./size.sh -v         and EAGA's blocks one by one
#   ./size.sh raster     S03: the raster beside rtl/rtg/rtg_crtc.v (gate +130), and what stands around it in
#                        minimig_virtual_top.v once S05 sets a size (selectors, modulo and format held)
#   ./size.sh regs       S05: the registers, their port, palette and pointer, each with EAGA less without (gate +360)
cd "$(dirname "$0")"
mkdir -p build
cat > build/size.v <<'V'
module old_path (input clk, rrst_n, reset_n, we, input [7:1] a, input [15:0] d, input clut, f16, sel_d,
  output vreq, output [31:0] vaddr, input vaccept, vvalid, input [127:0] vdata, output low, input line_end, rdreq, pre, output [23:0] rgb, output [7:0] idx);
wire f32, ln_next, f_we; wire [25:1] la; wire [11:0] lw; wire [15:0] wd, q; wire [10:0] lv; wire [23:0] rgb32;
rtg_linegen lg (clk, rrst_n, reset_n, we, a, d, f32, la, lw, ln_next);
rtg_fetch_ddr3 f (clk, reset_n, 1'b1, la, lw, ln_next, vreq, vaddr, vaccept, vvalid, vdata, f_we, wd, lv, low);
rtg_fifo ff (clk, reset_n, f_we, wd, lv, lw, line_end, rdreq, pre, f32, q, rgb32);
assign idx = sel_d ? q[7:0] : q[15:8];
assign rgb = f32 ? rgb32 : f16 ? {q[15:11], q[15:13], q[10:5], q[10:9], q[4:0], q[4:2]} : {q[14:10], q[14:12], q[9:5], q[9:7], q[4:0], q[4:2]};
endmodule
// as minimig_virtual_top.v has it today: the driver's picture alone, no second reader
module new_path (input clk, rrst_n, reset_n, we, input [7:1] a, input [15:0] d, input clut, f16,
  output vreq, output [31:0] vaddr, input vaccept, vvalid, input [127:0] vdata, output low, input line_end, adv, output [23:0] rgb, output black);
wire f32; wire [23:1] st, sb; wire [15:1] str; wire [11:0] w, sp;
eaga_regs r (.clk(clk), .reset_n(rrst_n), .we(we), .a(a), .d(d), .start(st), .sbase(sb), .stride(str), .words(w), .split(sp), .fmt32(f32));
eaga_pixel p (.clk(clk), .reset_n(reset_n), .z3_base(0), .z3_ena(0), .card_ena(1'b1), .base({8'h40, st, 1'b0}), .in_drv(1'b1), .fmt(clut ? 3'd1 : f32 ? 3'd5 : f16 ? 3'd2 : 3'd3),
  .dense(1'b0), .width(w), .unit(2'd1), .step_own(1'b1), .step({str, 1'b0}), .split(sp), .sbase({sb, 1'b0}), .twice(1'b0), .vreq(vreq), .vaddr(vaddr), .vaccept(vaccept), .vvalid(vvalid),
  .vdata(vdata), .low(low), .aux_req(1'b0), .aux_addr(24'd0), .adv(adv), .line_end(line_end), .rgb(rgb), .black(black));
endmodule
// everything S05 will use: any picture, any board, the second reader
module full_path (input clk, rrst_n, reset_n, we, input [7:1] a, input [15:0] d, input [31:0] zb, input [3:0] ze, input ce, input [31:0] base, input [2:0] fmt, input dense, input [11:0] width,
  input [1:0] unit, input own, input [15:0] step, output vreq, output [31:0] vaddr, input vaccept, vvalid, input [127:0] vdata, output low, input ar, input [27:4] aa, output ac, av,
  input line_end, adv, output [23:0] rgb, output black, output f32, output [23:1] st, output [15:1] str, output [11:0] w);
wire [23:1] sb; wire [11:0] sp;
eaga_regs r (.clk(clk), .reset_n(rrst_n), .we(we), .a(a), .d(d), .start(st), .sbase(sb), .stride(str), .words(w), .split(sp), .fmt32(f32));
eaga_pixel p (.clk(clk), .reset_n(reset_n), .z3_base(zb), .z3_ena(ze), .card_ena(ce), .base(base), .in_drv(1'b0), .fmt(fmt),
  .dense(dense), .width(width), .unit(unit), .step_own(own), .step(step), .split(sp), .sbase({sb, 1'b0}), .twice(1'b0), .vreq(vreq), .vaddr(vaddr), .vaccept(vaccept), .vvalid(vvalid),
  .vdata(vdata), .low(low), .aux_req(ar), .aux_addr(aa), .aux_accept(ac), .aux_valid(av), .adv(adv), .line_end(line_end), .rgb(rgb), .black(black));
endmodule
// the lines of minimig_virtual_top.v that take the raster's size: beside eaga_pixel's and the driver's signals
module glue (input clk, take, input [4:0] size, cur, input [3:0] apw, input [11:0] aw, input [31:0] ab, input [15:0] am, input [2:0] af, input clut, f32, f16, input [3:0] dpw,
  input [23:1] st, input [15:1] str, input [11:0] w, sp, output app, pal, half, own, dense, output [3:0] pw, output [31:0] base, output [2:0] fmt, output [11:0] width, split, output [1:0] unit, output [15:0] step);
reg [15:0] m; reg [2:0] f;
always @(posedge clk) if (take) {m, f} <= {am, size == cur ? af : 3'd0};
assign app = cur != 0, pal = app ? f == 1 : clut, half = clut && !app, own = !app, pw = app ? apw : dpw, dense = pw == 0;
assign base = app ? ab : {8'h40, st, 1'b0}, fmt = app ? f : clut ? 3'd1 : f32 ? 3'd5 : f16 ? 3'd2 : 3'd3;
assign width = app ? aw : w, split = app ? 12'hfff : sp, unit = !app ? 2'd1 : f == 1 ? 2'd0 : f == 4 ? 2'd2 : f == 5 ? 2'd3 : 2'd1, step = app ? m : {str, 1'b0};
endmodule
V
size() {   # top module: LCs + 4 x RAM32M, and what else there is   [other sources, options of read_verilog, a command after it]
  yosys -q -p "read_verilog -sv $3 ${2:-../../rtl/rtg/rtg_linegen.v ../../rtl/rtg/rtg_fetch_ddr3.v ../../rtl/rtg/rtg_fifo.v ../../rtl/rtg/rtg_crtc.v ../../rtl/eaga/*.v build/size.v}; $4 synth_xilinx -family xc7 -flatten -top $1; tee -o build/size_$1.txt stat -tech xilinx" > /dev/null
  awk -v t="$1" '/number of LCs/ {n = $NF} $1 ~ /^LUT[1-6]$/ {l += $2} $1 == "RAM32M" {r = $2} $1 ~ /^FD/ {f += $2} $1 == "RAMB18E1" {b = $2} $1 == "RAMB36E1" {b += 2 * $2} $1 == "DSP48E1" {d = $2} $1 == "CARRY4" {c = $2}
    END {printf "%-12s %4d LUTs (%d + 4 x %d RAM32M), %4d raw, %4d flip-flops, %d CARRY4, %d half block RAM, %d DSP\n", t, n + 4 * r, n, r, l + 4 * r, f, c, b, d}' build/size_$1.txt
}
if [ "$1" = regs ]; then
  n() { awk '{print $2}' <<< "$1"; }
  s=0; two() { local d=$(( $(n "$2") - $(n "$1") )); echo "$1"; echo "$2"; echo "    +$d"; s=$((s + d)); }
  for e in 0 1; do     # (akiko without its chunky-to-planar half, whose multiplexers yosys maps 50 LUTs smaller with EAGA than without)
    sed -n '/^-- BEGIN honig_port/,/^-- END honig_port/p' ../../rtl/soc/TG68K.vhd > build/size_port.vhd
    ghdl --synth --std=08 --out=verilog -geaga=$e build/size_port.vhd -e honig_port > build/size_port_$e.v 2> build/size_ghdl.log || { cat build/size_ghdl.log; exit 2; }
    ghdl --synth --std=08 -fsynopsys --out=verilog -ghavec2p=false -geaga=$([ $e = 1 ] && echo true || echo false) ../../rtl/akiko/cornerturn.vhd ../../rtl/akiko/akiko.vhd -e akiko > build/size_akiko_$e.v 2> build/size_ghdl.log || { cat build/size_ghdl.log; exit 2; }
  done
  two "$(size honig_port build/size_port_0.v)" "$(size honig_port build/size_port_1.v)"
  two "$(size akiko build/size_akiko_0.v)" "$(size akiko build/size_akiko_1.v)"
  two "$(size rtg_sprite ../../rtl/rtg/rtg_sprite.v)" "$(size rtg_sprite ../../rtl/rtg/rtg_sprite.v "" "chparam -set EAGA 1 rtg_sprite;")"
  for m in eaga_prog eaga_tap; do x=$(size $m); echo "$x"; s=$((s + $(n "$x"))); done
  size glue
  echo "S05: +$s LUTs without the selectors of minimig_virtual_top.v (gate +360)"
  [ $s -le 360 ]; exit
fi
if [ "$1" = raster ]; then
  o=$(size rtg_crtc); r=$(size eaga_raster); g=$(size glue); echo "$o"; echo "$r"; echo "$g"
  d=$(( $(awk '{print $2}' <<< "$r") - $(awk '{print $2}' <<< "$o") ))
  echo "S03: $d LUTs over rtg_crtc (gate +130), $(( d + $(awk '{print $2}' <<< "$g") )) with the selectors"
  [ $d -le 130 ]; exit
fi
old=$(size old_path); new=$(size new_path); full=$(size full_path)
echo "$old"; echo "$new"; echo "$full"
[ "$1" != -v ] || for m in eaga_regs eaga_rows eaga_fetch eaga_unpack eaga_yuv; do size $m; done
n() { awk '{print $2}' <<< "$1"; }
d=$(( $(n "$full") - $(n "$old") ))
raw() { sed 's/.*, *\([0-9]*\) raw, *\([0-9]*\) flip.*/\'$2/ <<< "$1"; }
echo "raw LUT cells: +$(( $(raw "$full" 1) - $(raw "$old" 1) )), flip-flops: +$(( $(raw "$full" 2) - $(raw "$old" 2) ))"
echo "S02: $d LUTs over the present path with everything in (gate +110), $(( $(n "$new") - $(n "$old") )) as the image has it today"
[ $d -le 110 ]
