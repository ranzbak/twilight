# C01 Shorter address path into the SDRAM

Worst path of m6a: Agnus bitplane control (`bplcon0_delayed`) -> bus decision -> address mux -> `sdram_ctrl` `sdaddr`, 30 levels in two clk_114 clocks, 0.005 ns to spare.
Only the last part is ours to change now: in `rtl/sdram/sdram_ctrl.v` the ph0 choice between chip (`chip_dma`, `chipRW`, `chipAddr`), refresh, write buffer, CPU, host, audio, RTG.

- Decide everything that does not depend on Agnus one clock earlier, in registers, so that `chipAddr` and `chip_dma` meet one 2-input choice.
- The commands and addresses on the SDRAM pins stay the same in every clock: prove it (old and new controller side by side, random requests on every port, compared at every clock),
  with planted errors that the comparison finds.  `sim/sdram_coherency`, `sim/sdram_timing`, `sim/cpu_cache_sdram` stay green.
- Measure: synthesis with yosys is enough for a first look at the levels (before and after, from `chipAddr`/`chip_dma` to `sdaddr`, `ba`, `sd_cs`...); the coordinator measures in Vivado.
- The rules in `fpga/openaars/aars_v5.0/xc7a100t/wizard.xdc` for these registers must still name the right cells: check every `get_cells`/`get_pins` that names one.
Done when: the comparison passes, the levels have gone down by 3 or more, no LUT more than 30.
