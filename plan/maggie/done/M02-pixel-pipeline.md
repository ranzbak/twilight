# M02 Pixel pipeline: texel, light, depth, blend

## Goal
`rtl/maggie/maggie_tex.v` (texture cache of 16-byte lines, DXT1 decode, mip address) and `maggie_pix.v` (filter, light, depth, blend, line
buffers for depth and target), one pixel a clock when nothing misses. Parameters `BILINEAR`, `BLEND`, `MIP`, default 1.

## Needs
M01 (rules and vectors).

## Tests first
`sim/maggie/pix`: Verilator against M01's vectors, with random waits on every port. Mutants: depth compare turned round, one line buffer flush
left out, a see-through texel drawn, a wrong rounding.

## Acceptance
All vectors equal. `tools/vivado/ooc_maggie/run.tcl` in the style of `tools/vivado/ooc_blit/run.tcl`, 8.73 ns, with and without `BILINEAR`; the
main session runs it. Complete: 2,500 LUTs or less and +0.5 ns.

## If the gate fails
Once more pipelined; then `BILINEAR` = 0; then stop and tell the owner.

## Plan (2026-12-29)
Texture side and address side take each pixel at the same time and run apart, so a waiting texture does not stop the reads of depth and target.
- `maggie_tex`: look-up with a FIFO behind it ("fill" entries between the pixels), so up to 14 lines are under way while pixels wait. The cache is
  indexed by texel coordinates: no address arithmetic for a hit. Four memories by texel parity: the filter's 2 x 2 texels need no multiplexers.
- `maggie_line` (twice: depth, target): fetches lines ahead, holds a line back while a write to it can be under way, gathers writes.
- Multipliers in place of LUTs: DXT1 mix, filter, light, blend and the shift by the texture size are all DSP blocks.
- The bench links the model of M01, so it makes its own work and needs no vector file.

## Result (2026-12-29)
Files: `rtl/maggie/maggie_{fifo,lod,tex,line,pix,draw}.v`, `sim/maggie/pix/`, `tools/vivado/ooc_maggie/run.tcl`. Interface: `README.md`, "Pixels".
- `sim/maggie/pix/vm.sh`: four builds (BILINEAR BLEND MIP = 111, 011, 101, 000), each 20,000 random batches, 10.4 M pixels: memory equal to the
  model's after every batch. Random waits on every port (accept 1 in 1 to 12 clocks, answers after up to 200), gaps between pixels, spans on the
  same lines, texture and depth changed by the CPU between jobs, resets while idle. `run.sh 200` with JOBS=2: 36 s.
- 20 planted errors, among them the four of this task: all found. "Equal depth passes" was not found at first; the bench now draws at equal depth.
- `maggie_lod` against the model: 200,000 pairs of steps, exact powers of two included.
- Clocks a pixel with a memory that never waits (`tb 0 1 speed`): 1.21 point sampled at 1:1, 1.28 bilinear, 1.05 bilinear enlarged 4 times. A pixel takes
  one clock; a texture line that has to be fetched costs 2 more, a further line that the filter newly reaches 1. **So bilinear is not quite one pixel
  a clock at a line's edge even without a miss**; memory (4 to 5 clocks a pixel, S5) is far slower.
- Size, yosys only, a rough figure (LUTs with those used as memory and shift registers):

  | BILINEAR BLEND MIP | LUT | FF | DSP | RAMB36 + RAMB18 |
  |---|---|---|---|---|
  | 1 1 1 | about 1,630 | 2,890 | 29 | 4 + 1 |
  | 0 1 1 | about 1,340 | 2,110 | 14 | 1 + 1 |
  | 1 0 1 | about 1,620 | 2,680 | 26 | 4 + 1 |
  | 0 0 0 | about 1,310 | 1,890 | 11 | 1 + 1 |

  More block RAM and DSP than STUDY.md 3 expected (1 to 2, and 18), fewer LUTs.
- **Open: the gate.** Timing and the real size need Vivado: `vivado -mode batch -source tools/vivado/ooc_maggie/run.tcl -tclargs <outdir> [BILINEAR=0]`.
- Not checked: a reset while pixels are under way; a blend with a target step other than 2 or 4 (one position twice in a row reads the old value); X
  propagation (Verilator has none; registers started at random values).
- 2026-12-29, gate (Vivado 2023.2, out of context, 8.73 ns, `tools/vivado/ooc_maggie/run.sh`): complete 1,343 LUTs, 2,755 FF, 4 RAMB36 + 1 RAMB18, 28 DSP, +1.104 ns;
  without `BILINEAR` 1,093 LUTs, 2,141 FF, 1 + 1, 13 DSP, +0.430 ns (the worst path ends at the output `px_ready`, inside it is 1.7 ns). **Passed** with the complete unit.
