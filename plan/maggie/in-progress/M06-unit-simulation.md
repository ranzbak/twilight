# M06 The whole unit in simulation

## Goal
`rtl/maggie/maggie.v` joins M02, M03 and M04; `sim/maggie/run.sh` runs register writes in, pictures out.

## Acceptance
M01's vectors through the real registers and the DDR3 model with the display on. A recorded register stream of a textured scene of 2,000 triangles gives
the model's picture. Pixels a second within 30 % of the 30 million of S5. One mutant per block found. Out of context: LUTs and timing of the whole unit.

## Notes
- 2026-12-29: M02 1,343 LUTs (+1.10 ns), M03 137 (+3.0), M04 459 (+1.36), each alone. M04 found that texture, depth and target reads have to run about 32 pixels ahead of the
  pixel being drawn (8, 16, 32: 18.4, 29.4, 35.6 M pixels a second); whether M02 does that is the first thing to measure. Both demo sessions ask for low clocks a job first (I03).

## Plan (2026-12-29)
- `rtl/maggie/maggie.v`: the four blocks joined. Beyond wiring: the status (`busy`) and a job with new texture registers also wait for `maggie_mem`'s
  write queues (`z_idle`, `d_idle`), else a picture just drawn could be read too early by the CPU, or as a texture.
- Bench: `sim/rtg_ddr3/rtg_ddr3_tb.v` as M04 uses it (real controller, DDR3 model, display checked word by word, blitter, CPU). Its `mg_mem.vh` is
  replaced by one with the unit in it. `sim/maggie/unit/gen.c` links `model.c` and writes the work as a text stream: memory, register writes, expected
  memory, check points, measuring marks. So the same stream runs in Verilator and iverilog.
- Streams: random batches (all modes, resets while pixels are under way, addresses outside DDR3, a target used as a texture right after), the scene of 2,000 triangles, the
  speed cases. First measure the unit as the blocks are, then fix what limits it.
