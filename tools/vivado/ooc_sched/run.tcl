# run.tcl -- ddr3_sched on its own, out of context: synthesised, placed and
# routed for xc7a100tfgg676-2 at 8.73 ns (findings/rtg-review/sched-tuning.md).
#
#   vivado -mode batch -source run.tcl -tclargs <outdir> <ddr3_sched.v> [NAME=value ...]
#
# Results in <outdir>: util.rpt, timing.rpt, summary.txt (LUT FF LUTRAM WNS).
set outdir [file normalize [lindex $argv 0]]
set src    [file normalize [lindex $argv 1]]
set gen {}
foreach g [lrange $argv 2 end] { lappend gen -generic $g }
file mkdir $outdir
set_param general.maxThreads 3
read_verilog $src
synth_design -top ddr3_sched -part xc7a100tfgg676-2 -mode out_of_context {*}$gen
create_clock -period 8.73 -name clk [get_ports clk_i]
set_input_delay  2.0 -clock clk [get_ports -filter {DIRECTION == IN && NAME != clk_i}]
set_output_delay 2.0 -clock clk [get_ports -filter {DIRECTION == OUT}]
opt_design
place_design
route_design
report_utilization -file $outdir/util.rpt
report_timing_summary -max_paths 5 -file $outdir/timing.rpt
set u [report_utilization -return_string]
proc cell {u pat} { if {[regexp "\\| $pat\\s+\\|\\s+(\\d+)" $u -> v]} { return $v }; return ? }
set f [open $outdir/summary.txt w]
puts $f "[file tail $outdir] LUT [cell $u {Slice LUTs\*?}] FF [cell $u {Slice Registers}] LUTRAM [cell $u {LUT as Memory}]\
 WNS [get_property SLACK [get_timing_paths -max_paths 1 -setup]]"
close $f
