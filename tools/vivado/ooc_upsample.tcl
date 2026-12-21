# ooc_upsample.tcl -- size and timing of the HDMI scaler (rtl/openaars/
# adv7511/pal_to_hd_upsample.sv) on its own: out-of-context synthesis,
# place and route, the board's part, clk_in = clk_114 (113.4375 MHz) and
# clk_out = clk_148 (148.5 MHz), unrelated as in the design (wizard.xdc
# bounds the few static crossings).  Before/after numbers of a scaler
# change; ooc_pal_to_ddr.tcl is the whole chain (synthesis only).
#
#   LD_LIBRARY_PATH=$HOME/lib/tinfo5 LC_ALL=C \
#     /opt/Xilinx/Vivado/2023.2/bin/vivado -mode batch -nojournal -log build/ooc_upsample/vivado.log \
#       -source tools/vivado/ooc_upsample.tcl [-tclargs <outdir> [<scaler .sv>]]
#
# Run from the repo root (mkdir -p build/ooc_upsample first for the -log).
# <outdir> defaults to build/ooc_upsample (git-ignored): util.rpt,
# timing.rpt (post-route summary).  A few minutes.
set here [file dirname [file normalize [info script]]]
set repo [file normalize $here/../..]
set A $repo/rtl/openaars/adv7511
set outdir [file normalize [expr {[llength $argv] > 0 ? [lindex $argv 0] : "$repo/build/ooc_upsample"}]]
set src [expr {[llength $argv] > 1 ? [lindex $argv 1] : "$A/pal_to_hd_upsample.sv"}]
set part xc7a100tfgg676-2
file mkdir $outdir

read_verilog -sv $src
read_verilog $A/bram_tdp.v
synth_design -top pal_to_hd_upsample -part $part -mode out_of_context
create_clock -name clk_in  -period 8.815 [get_ports clk_in]
create_clock -name clk_out -period 6.734 [get_ports clk_out]
set_clock_groups -asynchronous -group clk_in -group clk_out
opt_design
place_design
route_design
report_utilization -file $outdir/util.rpt
report_timing_summary -max_paths 5 -file $outdir/timing.rpt
puts "=== ooc_upsample: $outdir/util.rpt $outdir/timing.rpt"
