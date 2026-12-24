# ap080_reports.tcl -- the extra reports of an AP080=1 build, sourced by
# build_ap040.tcl with the routed design open ($out: the report directory,
# try_report: its helper).
#
#   paths.txt           the worst path to each of 400 end points per clock group:
#                       slack, levels, net/data delay, group, from, to
#   cpu_exceptions.txt  proof that no timing exception relaxes a CPU path: every
#                       path from and to the core's cells, counted by start clock,
#                       end clock, requirement and exception; the same for the
#                       paths a false path or clock group takes out
#   cpu_top.rpt         the 20 worst paths of the core in full
set cpu_seq  {(IS_SEQUENTIAL || PRIMITIVE_TYPE =~ "DMEM.*" || PRIMITIVE_TYPE =~ "BMEM.*")}
set cpu_core [get_cells -quiet -hierarchical -filter "NAME =~ openaars_virtual_top/tg68k/g_ap040.g_080.cpu/* && $cpu_seq"]
set cpu_wrap [get_cells -quiet -hierarchical -filter "NAME =~ openaars_virtual_top/tg68k/* && NAME !~ openaars_virtual_top/tg68k/g_ap040.g_080.cpu/* && $cpu_seq"]

try_report paths.txt {
    set fh [open $out/paths.txt w]
    foreach g [get_path_groups -quiet] {
        foreach p [get_timing_paths -quiet -group $g -max_paths 400 -nworst 1 -setup] {
            puts $fh "[get_property SLACK $p] [get_property LOGIC_LEVELS $p] [get_property DATAPATH_NET_DELAY $p]/[get_property DATAPATH_DELAY $p] [get_property GROUP $p] [get_property STARTPOINT_PIN $p] [get_property ENDPOINT_PIN $p]"
        }
    }
    close $fh
}
# count_paths <file handle> <title> <get_timing_paths arguments>
proc count_paths {fh title args} {
    array set n {}; array set worst {}; array set ex {}
    foreach p [get_timing_paths -quiet -max_paths 200000 -nworst 1 {*}$args] {
        set k "[get_property STARTPOINT_CLOCK $p] -> [get_property ENDPOINT_CLOCK $p]  req [get_property REQUIREMENT $p]  exception '[get_property EXCEPTION $p]'"
        if {![info exists n($k)]} { set n($k) 0; set worst($k) [get_property SLACK $p]; set ex($k) "[get_property STARTPOINT_PIN $p] -> [get_property ENDPOINT_PIN $p]" }
        incr n($k)
    }
    puts $fh "\n# $title"
    foreach k [lsort [array names n]] { puts $fh "$n($k) end points  $k  worst slack $worst($k)\n    $ex($k)" }
}
try_report cpu_exceptions.txt {
    set fh [open $out/cpu_exceptions.txt w]
    puts $fh "# cells: core [llength $cpu_core], the rest of tg68k [llength $cpu_wrap]"
    count_paths $fh "from the core, setup"                -from $cpu_core -setup
    count_paths $fh "to the core, setup"                  -to $cpu_core -setup
    count_paths $fh "from the core, hold"                 -from $cpu_core -hold
    count_paths $fh "to the core, hold"                   -to $cpu_core -hold
    # by clock as well: a relaxed path to an end point with a worse one is not in the lists above
    foreach c [get_clocks] {
        if {[get_property NAME $c] eq "clk_114"} { continue }
        count_paths $fh "from the core to [get_property NAME $c], setup" -from $cpu_core -to $c -setup
        count_paths $fh "from [get_property NAME $c] to the core, setup" -from $c -to $cpu_core -setup
    }
    count_paths $fh "from the core, untimed (false path, clock groups)" -user_ignored -from $cpu_core
    count_paths $fh "to the core, untimed (false path, clock groups)"   -user_ignored -to $cpu_core
    count_paths $fh "from the rest of tg68k, setup"       -from $cpu_wrap -setup
    count_paths $fh "to the rest of tg68k, setup"         -to $cpu_wrap -setup
    close $fh
}
try_report exceptions_coverage.rpt {
    report_exceptions -coverage -file $out/exceptions_coverage.rpt
}
try_report cpu_top.rpt {
    report_timing -setup -from $cpu_core -max_paths 20 -nworst 1 -unique_pins -file $out/cpu_top.rpt
    report_timing -setup -to $cpu_core -max_paths 20 -nworst 1 -unique_pins -append -file $out/cpu_top.rpt
}
