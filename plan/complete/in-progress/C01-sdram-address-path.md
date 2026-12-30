# C01 Shorter address path into the SDRAM

Worst path of m6a: Agnus bitplane control (`bplcon0_delayed`) -> bus decision -> address mux -> `sdram_ctrl` `sdaddr`, 30 levels in two clk_114 clocks, 0.005 ns to spare.
Only the last part is ours to change now: in `rtl/sdram/sdram_ctrl.v` the ph0 choice between chip (`chip_dma`, `chipRW`, `chipAddr`), refresh, write buffer, CPU, host, audio, RTG.

- Decide everything that does not depend on Agnus one clock earlier, in registers, so that `chipAddr` and `chip_dma` meet one 2-input choice.
- The commands and addresses on the SDRAM pins stay the same in every clock: prove it (old and new controller side by side, random requests on every port, compared at every clock),
  with planted errors that the comparison finds.  `sim/sdram_coherency`, `sim/sdram_timing`, `sim/cpu_cache_sdram` stay green.
- Measure: synthesis with yosys is enough for a first look at the levels (before and after, from `chipAddr`/`chip_dma` to `sdaddr`, `ba`, `sd_cs`...); the coordinator measures in Vivado.
- The rules in `fpga/openaars/aars_v5.0/xc7a100t/wizard.xdc` for these registers must still name the right cells: check every `get_cells`/`get_pins` that names one.
Done when: the comparison passes, the levels have gone down by 3 or more, no LUT more than 30.

## Progress

2026-12-30, branch `cc-c01`:

- The choice is in state ph1, not ph0 (it is on the pins in ph2).  In m6a eight of the 30 levels are in `sdram_ctrl`, from `chip_dma` to `sdaddr[10]`.
- The chipset's inputs are read in ph1 and no earlier: they are loaded on the dll_28 edge that begins ph0 (Rule 1 of `wizard.xdc`), so there is nothing of
  Agnus's to take into a register before ph1.  The other ports may also raise a request in ph1 itself, so deciding between them in ph0 would
  change the pins.  Instead ph1 chooses between all others as if there were no chipset, and `chip_slot` (`at_ph1`, a register, with `init_done`, `chip_dma`,
  `chipRW`) overrides that at the end of the block.  A loser's side effects (refresh taken, write buffer hold and data, line, blitter) are guarded by `chip_rq`.
- `wizard.xdc`, `cpu.xdc`, `cpu_r1.xdc`, `cpu_r2.xdc` name `sdram/*` or clocks, no single register of it: nothing to change.  `at_ph1` reads `clk7_en`, one cycle
  by Rule 2 (its `-to` is the clock); no other chipset signal reaches it.

Proof (`sim/sdram_ctrl_ab`):
- `formal.sh`: every register and output of old and new equal, by induction in yosys, for the image (WAYS WCOMB BLIT = 0 0 0), 1 1 0 (the defaults), 0 1 0, 0 1 1 and 1 1 1.
  Two planted errors are not proven, as they must be.  It assumes both start equal, which `run.sh` shows.
- `run.sh`: 12 legs of 200,000 clocks (image, default, blitter; with protocol and with every input random at every clock; two seeds), all equal.
  `run.sh mutants`: 14 of 14 planted errors found.
- `sim/sdram_coherency`, 2 rounds: default parameters PASS; image parameters 9 failures in F1-F6, with the old controller too
  (`linebuf.sh` says that F5 fails with WCOMB=0; which of the six these nine are was not looked up).  Old and new give the same result text.
- `sim/sdram_timing`: did not compile before (old CPU port); repaired, slow and fast sg7: the same text with the old and the new controller, all reads right.
- `sim/chip32` (not asked for): started on the VM, no result yet; its controller has parameters that the induction covers.
- `sim/cpu_cache_sdram` holds file lists only, there is no bench to run.

Levels (LUT and MUXF, `levels.sh`) from the chipset's inputs, and LUTs of the whole of `sdram_ctrl`, before -> after:

| Mapping | Image: `sdaddr` | any register | LUTs | Default parameters: `sdaddr` | LUTs |
|---|---:|---:|---:|---:|---:|
| gates as in the RTL (nearest to Vivado's 8) | 6 -> 3 | 6 -> 4 | 643 -> 624 | 6 -> 3 | 1,662 -> 1,683 |
| yosys' own, all inputs equally early | 7 -> 5 | 7 -> 5 | 614 -> 607 | 7 -> 5 | 1,894 -> 1,945 |
| chipset's inputs known to be late (abc9) | 3 -> 1 | 3 -> 1 | 573 -> 601 | 5 -> 3 | 1,573 -> 1,561 |

So "3 or more" holds in the first row only; the Vivado image decides.  In the image's parameters no row costs more than 28 LUTs.

## After the critic (2026-12-30): the RTL stands, the proof was repaired
- `formal.sh` did not compare the write data and its enables (`sdata_out`, `sdata_oe_n`, the write buffer's registers), and a failed proof ended with status 0.  Both repaired;
  `formal.sh all` proves the six parameter sets that can be built, `formal.sh mutants` plants four errors in the write data, all found.
- The nine failures of `sdram_coherency` with the image's parameters are F5 (CPU reset during a write, WCOMB = 0), the same with the old controller.
- Images n1a / n1b (with C01, B01, N01): WNS +0.027 / +0.085 ns; no path from the chipset into `sdram` is among the worst any more (m6a: the worst, 30 levels, +0.005).
- `chip32` (7 legs, default parameters) passes, 80 minutes.
