# run.tcl -- size and timing of the RTG blit engine on its own
# (findings/rtg-review/blit-engine2.md): out of context, synthesised, placed
# and routed, clk at 8.73 ns (a little under clk_114's 8.815).
#
#   vivado -mode batch -source run.tcl -tclargs <outdir> <new|old> [NAME=VALUE ...]
#
#   NAME=VALUE: rtg_blit2 parameters (findings/rtg-review/hw-hooks.md), e.g.
#   FASTREG=0 TMPL=0 PATT=0 P2C=0 LINE=0 for the engine without the hooks
#
#   new  rtl/rtg/rtg_blit2.v (BLIT2 = 1)
#   old  rtg_blit.v + rtg_blit_ddr3.v (ooc_blit_old.v, BLIT2 = 0)
# Results in <outdir>: util.rpt, timing.rpt, summary.txt (LUT FF RAMB36 RAMB18 LUTRAM WNS).
set outdir [file normalize [lindex $argv 0]]
set which  [lindex $argv 1]
set gens   [lrange $argv 2 end]
set here [file dirname [file normalize [info script]]]
set repo [file normalize $here/../../..]
file mkdir $outdir
if {$which eq "new"} {
    read_verilog $repo/rtl/rtg/rtg_blit2.v
    set top rtg_blit2
} else {
    read_verilog $repo/rtl/rtg/rtg_blit.v $repo/rtl/rtg/rtg_blit_ddr3.v $here/ooc_blit_old.v
    set top ooc_blit_old
}
set gargs {}
foreach g $gens { lappend gargs -generic $g }
synth_design -top $top -part xc7a100tfgg676-2 -mode out_of_context {*}$gargs
create_clock -period 8.73 -name clk [get_ports clk]
set_input_delay  2.0 -clock clk [get_ports -filter {DIRECTION == IN && NAME != clk}]
set_output_delay 2.0 -clock clk [get_ports -filter {DIRECTION == OUT}]
opt_design
place_design
route_design
report_utilization -file $outdir/util.rpt
report_timing_summary -max_paths 5 -file $outdir/timing.rpt
set u [report_utilization -return_string]
proc cell {u pat} { if {[regexp "\\| $pat\\s+\\|\\s+(\\d+)" $u -> v]} { return $v }; return ? }
set f [open $outdir/summary.txt w]
puts $f "$which $gens LUT [cell $u {Slice LUTs\*?}] FF [cell $u {Slice Registers}] RAMB36 [cell $u {  RAMB36/FIFO\*?}]\
 RAMB18 [cell $u {  RAMB18}] LUTRAM [cell $u {LUT as Memory}] WNS [get_property SLACK [get_timing_paths -max_paths 1 -setup]]"
close $f
