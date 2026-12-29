# run_span.tcl -- size and timing of Maggie's registers and span stepping (rtl/maggie/maggie_regs.v, maggie_span.v) on their own:
# out of context, synthesised, placed and routed, clk at 8.73 ns (a little under clk_114's 8.815).
#
#   vivado -mode batch -source run_span.tcl -tclargs <outdir>
#
# Twice: the accumulators in DSP blocks (ACC_DSP = yes) and in LUTs (no).
# Results in <outdir>: util_<yes|no>.rpt (by hierarchy), timing_<yes|no>.rpt, summary.txt.
set outdir [file normalize [lindex $argv 0]]
set repo [file normalize [file dirname [file normalize [info script]]]/../../..]
file mkdir $outdir
read_verilog $repo/rtl/maggie/maggie_regs.v $repo/rtl/maggie/maggie_span.v $repo/rtl/maggie/maggie_lod.v $repo/sim/maggie/span/tb_top.v
proc cell {u pat} { if {[regexp "\\| $pat\\s+\\|\\s+(\\d+)" $u -> v]} { return $v }; return ? }
set f [open $outdir/summary.txt w]
foreach dsp {yes no} {
    synth_design -top tb_top -part xc7a100tfgg676-2 -mode out_of_context -generic ACC_DSP=$dsp
    create_clock -period 8.73 -name clk [get_ports clk]
    set_input_delay  2.0 -clock clk [get_ports -filter {DIRECTION == IN && NAME != clk}]
    set_output_delay 2.0 -clock clk [get_ports -filter {DIRECTION == OUT}]
    opt_design
    place_design
    route_design
    report_utilization -hierarchical -file $outdir/util_$dsp.rpt
    report_timing_summary -max_paths 5 -file $outdir/timing_$dsp.rpt
    set u [report_utilization -return_string]
    set p [get_timing_paths -max_paths 1 -setup]
    puts $f "ACC_DSP=$dsp LUT [cell $u {Slice LUTs\*?}] FF [cell $u {Slice Registers}] DSP [cell $u {DSPs}]\
 LUTRAM [cell $u {LUT as Memory}] WNS [get_property SLACK $p] levels [get_property LOGIC_LEVELS $p]"
    close_design
}
close $f
