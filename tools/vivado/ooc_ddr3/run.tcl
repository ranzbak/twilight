# run.tcl -- DDR3 step 1, S2.1: the island + fast RAM back end on their own
# (ooc_ddr3_top.v), synthesised, placed and routed for xc7a100tfgg676-2.
#
#   vivado -mode batch -source run.tcl -tclargs <outdir> <clk114: 1|0> [newctrl 1|0] [rtgports 1|0]
#
# Run through go.sh (tools/vivado/viv: libtinfo shim, no -stack; nice 19, 3 threads).
# 1 = the new clocking (ddr3.xdc only), 0 = the old island (ddr3.xdc +
# ddr3_clk100.xdc).  Writes util.rpt, util_hier.rpt, timing.rpt,
# clocks.rpt, pulse.rpt, drc.rpt and summary.txt into <outdir>.
set outdir [file normalize [lindex $argv 0]]
set clk114 [lindex $argv 1]
set newctrl [expr {[llength $argv] > 2 ? [lindex $argv 2] : 1}]
set rtgports [expr {[llength $argv] > 3 ? [lindex $argv 3] : 1}]
set here [file dirname [file normalize [info script]]]
set R [file normalize $here/../../..]
set X $R/fpga/openaars/aars_v5.0/xc7a100t
file mkdir $outdir
set_param general.maxThreads 3

read_verilog -sv [list $R/lib/core_ddr3_controller/src_v/ddr3_core.sv \
                       $R/lib/core_ddr3_controller/src_v/ddr3_dfi_seq.sv]
read_verilog [list $R/lib/core_ddr3_controller/src_v/phy/xc7/ddr3_dfi_phy.v \
    $R/rtl/ddr3/ddr3_pll.v $R/rtl/ddr3/ddr3_bist.v $R/rtl/ddr3/ddr3_top.v $R/rtl/ddr3/ddr3_sched.v \
    $R/rtl/ddr3/ddr3_fastram.v $R/rtl/ddr3/ddr3_cdc.v \
    $R/rtl/sdram/cpu_cache_new.v $R/rtl/sdram/dpram_256x32.v $R/rtl/sdram/dpram_be_1024x32.v $R/rtl/sdram/dpram_inf_generic.v \
    $R/rtl/clock/amiga_clk_xilinx.v $here/ooc_ddr3_top.v]
synth_design -top ooc_ddr3_top -part xc7a100tfgg676-2 -generic CLK114=$clk114 -generic NEWCTRL=$newctrl -generic RTGPORTS=$rtgports
report_utilization -file $outdir/util_synth.rpt

# clocks.xdc's two lines that matter here, then the board's DDR3 file(s)
create_clock -period 20.000 -name clk_50 [get_ports clk_50]
set_property -dict {PACKAGE_PIN U22 IOSTANDARD LVTTL} [get_ports clk_50]
set_property IOSTANDARD LVTTL [get_ports led]
create_generated_clock -name clk_114 [get_pins amiga_clk_i/clk_main/CLKOUT0]
create_generated_clock -name dll_28  [get_pins amiga_clk_i/clk_main/CLKOUT2]
read_xdc $X/ddr3.xdc
if {!$clk114} { read_xdc $X/ddr3_clk100.xdc }

opt_design
place_design
phys_opt_design
route_design
report_utilization -file $outdir/util.rpt
report_utilization -hierarchical -file $outdir/util_hier.rpt
report_timing_summary -max_paths 5 -report_unconstrained -file $outdir/timing.rpt
report_clocks -file $outdir/clocks.rpt
report_clock_interaction -delay_type min_max -file $outdir/interaction.rpt
report_pulse_width -file $outdir/pulse.rpt
report_drc -file $outdir/drc.rpt
report_methodology -file $outdir/methodology.rpt
report_timing -from [get_clocks clk_114] -to [get_clocks clk_ddr] -max_paths 3 -file $outdir/x_114_ddr.rpt
report_timing -from [get_clocks clk_ddr] -to [get_clocks clk_114] -max_paths 3 -file $outdir/x_ddr_114.rpt
report_timing -from [get_clocks clk_114] -to [get_clocks clk_ddr] -hold -max_paths 3 -file $outdir/x_114_ddr_hold.rpt
report_timing -from [get_clocks clk_ddr] -to [get_clocks clk_114] -hold -max_paths 3 -file $outdir/x_ddr_114_hold.rpt

set fh [open $outdir/summary.txt w]
foreach c [get_clocks] {
    set s [get_timing_paths -to $c -setup -max_paths 1 -nworst 1]
    set h [get_timing_paths -to $c -hold  -max_paths 1 -nworst 1]
    puts $fh [format "%-14s period %7.3f  WNS %s  WHS %s" $c [get_property PERIOD $c] \
        [expr {$s ne "" ? [get_property SLACK $s] : "-"}] [expr {$h ne "" ? [get_property SLACK $h] : "-"}]]
}
foreach cell {ddr3_island ddr3_fastram_i} {
    set c [get_cells $cell]
    puts $fh "$cell: see util_hier.rpt"
}
close $fh
puts "=== OOC_DDR3 DONE clk114=$clk114"
