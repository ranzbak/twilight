# The AP68080 of an image as a functional netlist, from its final checkpoint, every module with the prefix n_:
#   vivado -mode batch -source core_netlist.tcl -tclargs <final.dcp> <core_net.v>
# For the core's syn/netlist_regress.sh NET=<core_net.v>.  A pin that is no port of the core stops the simulator's build there.
lassign $argv dcp out
open_checkpoint $dcp
set c [get_cells openaars_virtual_top/tg68k/g_ap040.g_080.cpu/core]
puts "core: [llength [get_pins -of $c]] pins, DONT_TOUCH [get_property DONT_TOUCH $c]"
rename_ref -prefix_all n_
write_verilog -mode funcsim -force -cell $c $out
puts "CORE NETLIST DONE"
