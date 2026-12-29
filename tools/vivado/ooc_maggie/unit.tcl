# unit.tcl -- size and timing of the whole Maggie unit (rtl/maggie/maggie.v, plan/maggie M06) on its own, out of context: synthesised,
# placed and routed, clk at 8.73 ns (a little under clk_114's 8.815).  As run.tcl and mem.tcl beside it.
#
#   vivado -mode batch -source tools/vivado/ooc_maggie/unit.tcl -tclargs <outdir> [NAME=VALUE ...]     BILINEAR, BLEND, MIP (default 1)
#
# Results in <outdir>: util.rpt, util_hier.rpt, timing.rpt, summary.txt (the worst path, and the worst one that starts and ends at a flip-flop).
set outdir [file normalize [lindex $argv 0]]
set gens   [lrange $argv 1 end]
set repo [file normalize [file dirname [file normalize [info script]]]/../../..]
file mkdir $outdir
read_verilog $repo/rtl/maggie/maggie.v
foreach m {regs span lod draw tex pix line fifo mem} { read_verilog $repo/rtl/maggie/maggie_$m.v }
set gargs {}
foreach g $gens { lappend gargs -generic $g }
synth_design -top maggie -part xc7a100tfgg676-2 -mode out_of_context {*}$gargs
create_clock -period 8.73 -name clk [get_ports clk]
set_input_delay  2.0 -clock clk [get_ports -filter {DIRECTION == IN && NAME != clk}]
set_output_delay 2.0 -clock clk [get_ports -filter {DIRECTION == OUT}]
opt_design
place_design
route_design
report_utilization -file $outdir/util.rpt
report_utilization -hierarchical -file $outdir/util_hier.rpt
report_timing_summary -max_paths 10 -file $outdir/timing.rpt
report_timing -from [all_registers] -to [all_registers] -max_paths 10 -append -file $outdir/timing.rpt
set u [report_utilization -return_string]
proc cell {u pat} { if {[regexp "\\| $pat\\s+\\|\\s+(\\d+)" $u -> v]} { return $v }; return ? }
set in [get_timing_paths -from [all_registers] -to [all_registers] -max_paths 1 -setup]
set f [open $outdir/summary.txt w]
puts $f "maggie $gens LUT [cell $u {Slice LUTs\*?}] LUTRAM [cell $u {  LUT as Memory}] FF [cell $u {Slice Registers}]\
 RAMB36 [cell $u {  RAMB36/FIFO\*?}] RAMB18 [cell $u {  RAMB18}] DSP [cell $u {DSPs}]\
 WNS [get_property SLACK [get_timing_paths -max_paths 1 -setup]]\
 inside [get_property SLACK $in] levels [get_property LOGIC_LEVELS $in] from [get_property STARTPOINT_PIN $in] to [get_property ENDPOINT_PIN $in]"
close $f
puts [exec cat $outdir/summary.txt]
