# mem.tcl -- size and timing of rtl/maggie/maggie_mem.v on its own (plan/maggie
# M04): out of context, synthesised, placed and routed, clk at 8.73 ns (a
# little under clk_114's 8.815), as tools/vivado/ooc_blit/run.tcl.
#
#   vivado -mode batch -source tools/vivado/ooc_maggie/mem.tcl -tclargs <outdir>
#
# Results in <outdir>: util.rpt, timing.rpt, summary.txt (LUT, of these as RAM, FF, WNS).
set outdir [file normalize [lindex $argv 0]]
set repo [file normalize [file dirname [file normalize [info script]]]/../../..]
file mkdir $outdir
read_verilog $repo/rtl/maggie/maggie_mem.v
synth_design -top maggie_mem -part xc7a100tfgg676-2 -mode out_of_context
create_clock -period 8.73 -name clk [get_ports clk]
set_input_delay  2.0 -clock clk [get_ports -filter {DIRECTION == IN && NAME != clk}]
set_output_delay 2.0 -clock clk [get_ports -filter {DIRECTION == OUT}]
opt_design
place_design
route_design
report_utilization -file $outdir/util.rpt
report_timing_summary -max_paths 10 -file $outdir/timing.rpt
set u [report_utilization -return_string]
proc cell {u pat} { if {[regexp "\\| $pat\\s+\\|\\s+(\\d+)" $u -> v]} { return $v }; return ? }
set f [open $outdir/summary.txt w]
puts $f "maggie_mem LUT [cell $u {Slice LUTs\*?}] LUTRAM [cell $u {  LUT as Memory}] FF [cell $u {Slice Registers}]\
 WNS [get_property SLACK [get_timing_paths -max_paths 1 -setup]]"
close $f
puts [exec cat $outdir/summary.txt]
