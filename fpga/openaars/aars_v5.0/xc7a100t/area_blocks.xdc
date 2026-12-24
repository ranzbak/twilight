# Blocks synthesised for area (build_ap040.tcl AREA_BLOCKS).  For the whole
# design that saves 4,000 LUTs but misses timing by 1.7 ns: the CPU's fetch and
# sequencer, the SDRAM path and what feeds it (Agnus and Paula's DMA requests),
# the OSD CPU and the DDR3 controller have no slack for it.  These have.
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/tg68k/g_ap040.g_fast.ap040/core/be/fpif/fpu]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells -quiet openaars_virtual_top/tg68k/g_ap040.g_fast.ap040/core/be/g_ammx.ammx]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells -quiet openaars_virtual_top/g_blit2.myblit2]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/myspr]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/minimig/kbd]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/minimig/USERIO1]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/minimig/CIAA1]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/minimig/CIAB1]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/minimig/CPU1]
