# Blocks synthesised for area (build_ap040.tcl AREA_BLOCKS).  For the whole
# design that saves 4,000 LUTs but misses timing by 1.7 ns: the CPU's fetch and
# sequencer, the SDRAM path and what feeds it (Agnus and Paula's DMA requests),
# the OSD CPU and the DDR3 controller have no slack for it.  These have.
# The CPU: the AP68040 (first two) or the AP68080 (last three); the lines of the core that is not
# built give a critical warning "expects at least one object".  The AP68080 alone, 8.815 ns:
# nothing 27,997 LUTs +0.428 ns, these three 27,324 +0.192, with its FPU (g_fpu.fpif/fpu) 27,045 +0.012.
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells -quiet openaars_virtual_top/tg68k/g_ap040.g_fast.ap040/core/be/fpif/fpu]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells -quiet openaars_virtual_top/tg68k/g_ap040.g_fast.ap040/core/be/g_ammx.ammx]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells -quiet openaars_virtual_top/tg68k/g_ap040.g_080.cpu/core/backend/g_units.units/ammx]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells -quiet openaars_virtual_top/tg68k/g_ap040.g_080.cpu/core/backend/g_units.units/bf]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells -quiet openaars_virtual_top/tg68k/g_ap040.g_080.cpu/core/backend/g_units.units/md]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells -quiet openaars_virtual_top/g_blit2.myblit2]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/myspr]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/minimig/kbd]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/minimig/USERIO1]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/minimig/CIAA1]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/minimig/CIAB1]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/minimig/CPU1]
# 28 December 2026, measured alone, LUTs: FPU -171, exec -110, the two predecoders -100 each, Denise -81, clock chip -29.
# Not my_pal_to_ddr: 90 LUTs smaller alone, 313 larger in the image (crt_post).
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/tg68k/g_ap040.g_080.cpu/core/backend/g_units.units/g_fpu.fpif/fpu]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/tg68k/g_ap040.g_080.cpu/core/backend/exec]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/tg68k/g_ap040.g_080.cpu/core/fetch/u_pd0]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/tg68k/g_ap040.g_080.cpu/core/fetch/u_pd1]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/minimig/DENISE1]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/minimig/myrtc_spi_clock]
