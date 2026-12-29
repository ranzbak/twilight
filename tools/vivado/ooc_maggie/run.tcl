# run.tcl -- size and timing of the Maggie pixel pipeline (rtl/maggie/maggie_draw.v) on its own, out of context: synthesised,
# placed and routed, clk at 8.73 ns (a little under clk_114's 8.815).  As ooc_blit/run.tcl.
#
#   vivado -mode batch -source run.tcl -tclargs <outdir> [NAME=VALUE ...]        BILINEAR, BLEND, MIP (default 1)
#
# Gate (plan/maggie/M02): 2,500 LUTs or less, slack 0.5 ns or more.
# Results in <outdir>: util.rpt, util_hier.rpt, timing.rpt, summary.txt.
set outdir [file normalize [lindex $argv 0]]
set gens   [lrange $argv 1 end]
set here [file dirname [file normalize [info script]]]
set repo [file normalize $here/../../..]
file mkdir $outdir
foreach m {fifo lod tex line pix draw} { read_verilog $repo/rtl/maggie/maggie_$m.v }
set gargs {}
foreach g $gens { lappend gargs -generic $g }
synth_design -top maggie_draw -part xc7a100tfgg676-2 -mode out_of_context {*}$gargs
create_clock -period 8.73 -name clk [get_ports clk]
set_input_delay  2.0 -clock clk [get_ports -filter {DIRECTION == IN && NAME != clk}]
set_output_delay 2.0 -clock clk [get_ports -filter {DIRECTION == OUT}]
opt_design
place_design
route_design
report_utilization -file $outdir/util.rpt
report_utilization -hierarchical -file $outdir/util_hier.rpt
report_timing_summary -max_paths 10 -file $outdir/timing.rpt
set u [report_utilization -return_string]
proc cell {u pat} { if {[regexp "\\| $pat\\s+\\|\\s+(\\d+)" $u -> v]} { return $v }; return ? }
set f [open $outdir/summary.txt w]
puts $f "maggie_draw $gens LUT [cell $u {Slice LUTs\*?}] FF [cell $u {Slice Registers}] RAMB36 [cell $u {  RAMB36/FIFO\*?}]\
 RAMB18 [cell $u {  RAMB18}] LUTRAM [cell $u {LUT as Memory}] DSP [cell $u {DSPs}] WNS [get_property SLACK [get_timing_paths -max_paths 1 -setup]]"
close $f
