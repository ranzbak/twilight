# More blocks synthesised for area (build_ap040.tcl AREA_BLOCKS=2: area_blocks.xdc and these; task F02).
# A trial: none is measured yet.  Keep a line only if tools/vivado/area_diff.py shows a gain and the image meets
# its timing.  A block synthesised this way keeps its border, so a block with many tied inputs can grow.
# Left out on purpose: fetch, decode, issue, commit, agen, exec, the data cache, the bus interface to the SDRAM,
# Agnus, Paula's audio (its DMA requests), the OSD CPU, the DDR3 scheduler (+0.148 ns in i13a).
# The chipset side (28 MHz)
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/minimig/GAYLE1]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/minimig/PAULA1/pf1]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/minimig/PAULA1/pu1]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/minimig/autoconfig]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/minimig/g_eaga_tap.myeagatap]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/minimig/g_net.A2065]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/minimig/g_sdc.SDCGAYLE1]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/minimig/mytoccata]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/g_raster.myraster]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells my_joystick_ports]
# The SoC (113 MHz)
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/g_blit2.g_honig.myhonig]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/tg68k/g_mg.mg_port]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/g_eaga.mypixel]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/g_eaga_prog.myprog]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/g_natty.mynatty]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/g_natty.mynatty_mem]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/g_sdc.sdc_spi]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/mycfide]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/tg68k/myakiko]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/tg68k/g_ddr_seq.ram_seq_ddr]
# The screen (148 MHz)
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells my_pal_to_ddr/my_beamh]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells my_pal_to_ddr/my_osd_text]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells my_pal_to_ddr/myupsample/seq]
# The AP68080 (the whole FPU interface, not only its arithmetic)
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/tg68k/g_ap040.g_080.cpu/core/backend/g_units.units/g_fpu.fpif]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/tg68k/g_ap040.g_080.cpu/core/backend/g_units.units/slow]
set_property BLOCK_SYNTH.STRATEGY {AREA_OPTIMIZED} [get_cells openaars_virtual_top/tg68k/g_ap040.g_080.cpu/core/snoop]
