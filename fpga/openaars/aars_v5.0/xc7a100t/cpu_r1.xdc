# CPU timing exceptions at clock ratio 1: the AP68080 on clk_114 itself (TG68K.vhd ap080 = 1,
# cpu_clk_ratio = 1; amiga_clk_xilinx CPU_CLK_DIVIDE = 10).  tools/vivado/build_ap040.tcl uses
# this file INSTEAD of cpu.xdc and cpu_r2.xdc for such a build (AP080=1).
#
# There is NO exception on the core, on its memory port or on the router behind it: core, port,
# router, sequencers and controllers are one clock, and a path between any two of them is one
# period, 8.815 ns.  cpu_r2.xdc's phase-marker rule is gone because the marker is (cpu_ph
# toggles on clk_114); clk_38 has no loads.
#
# What stays is one rule about TG68K.vhd's 7 MHz chipset machine, which is not part of the core.
# The pattern names the register exactly (addr_reg*), so that nothing of the core can match it.

# Endpoint filter: flip-flops, distributed RAM and block RAM.
set tg68_seq {IS_SEQUENTIAL || PRIMITIVE_TYPE =~ "DMEM.*" || PRIMITIVE_TYPE =~ "BMEM.*"}
set cpu_wrapper openaars_virtual_top/tg68k
set tg68_mem    [get_cells -hier -filter "(NAME =~ openaars_virtual_top/sdram/* || \
                                           NAME =~ openaars_virtual_top/minimig/* || \
                                           NAME =~ openaars_virtual_top/g_ddr3_fastram.ddr3_fastram_i/*) && ($tg68_seq)"]

# Wrapper address registers feeding the memory side: as in cpu_r2.xdc, NOT ratio
# dependent.  `addr` is the 7 MHz chipset machine's address register (clk_114, loaded on
# ena7WRreg and held for the whole chip cycle), so the two-cycle rule is about that machine,
# not about the island.  (The first ratio-2 build left it out: 3 paths to sdram/sdaddr_reg and
# cpu_cache failed at -0.48 ns.)
set_multicycle_path -setup -start 2 -from [get_cells -quiet -hier -filter "NAME =~ $cpu_wrapper/addr_reg* && ($tg68_seq)"] -to $tg68_mem
set_multicycle_path -hold  -start 1 -from [get_cells -quiet -hier -filter "NAME =~ $cpu_wrapper/addr_reg* && ($tg68_seq)"] -to $tg68_mem
# The same two cycles into EVERY dll_28 cell, by clock: Vivado renames some chipset RAMs out
# of openaars_virtual_top/minimig (bpd1/bplpt*_reg LUTRAMs, PORT0/g_port1.PORT1 SECBUF BRAMs),
# so $tg68_mem missed them and 164 endpoints stayed at 8.815 ns (build scaler_s6hi: -0.173).
# addr launches on the clk_114 edge after ena7WRreg (sdram ph14), which is a dll_28 edge:
# MEASURED 4 cycles to the next dll_28 edge, 32 to the first clk7_en write strobe
# (sim/chip32 -DBR_MON, std + fast; findings/timing/cpu-chip-bplpt.md).  2 <= 4.
set_multicycle_path -setup -start 2 -from [get_cells -quiet -hier -filter "NAME =~ $cpu_wrapper/addr_reg* && ($tg68_seq)"] -to [get_clocks dll_28]
set_multicycle_path -hold  -start 1 -from [get_cells -quiet -hier -filter "NAME =~ $cpu_wrapper/addr_reg* && ($tg68_seq)"] -to [get_clocks dll_28]
