# M03 Registers, job queue, span stepping

## Goal
`rtl/maggie/maggie_regs.v`: `$DFF250` to `$DFF28F` as long and word writes, one strobe a transfer (as the blitter's `reg_we32`), the waiting job,
`reg_busy`; `$DFF3EA` and `$DFF3FC` read a V4 board and core 12847 (S2), as parameters. `maggie_span.v`: U, V, light, depth and both pointers
stepped a pixel a clock; bit 15 of the length goes on with the last job.

## Needs
M01.

## Tests first
`sim/maggie/span` against M01's vectors: every register in long and word size, two jobs back to back, a write while one waits, continued jobs after
a changed dU and dV. Mutants: the waiting job overwritten; the second-order step forgotten; the depth pointer not carried on.

## Acceptance
All vectors equal; at most 10 clocks for a register write when no job waits.

## Plan (2026-12-29)
- **No third register set.** While a job waits the CPU's next write is held, so what the CPU wrote *is* the waiting job. Two sets: the CPU's in LUT RAM
  (16 longs, one asynchronous read port, two halves of 16 bits: about 24 LUTs, no flip-flops) and the running one.
- **The running set is loaded over one 32-bit bus**, a long a clock, and needs no load multiplexers: every accumulator is `p <= (running ? p : 0) + x`, and the
  bus only ever goes to `x`, first with the start value, then with the step. U is loaded through dU's accumulator (`x -> dU -> U`). One LUT a bit, and
  the form a DSP block has.
- The four registers of the texture (TEXTPT, TEXMIP, TEXMODE, light colour) are loaded only if one was written since the last job, and only while `idle`.
- `maggie_lod` watches dU and dV during the loading; its 2 clocks cost none.
- One posted write in front of the LUT RAM: a wrapper that decides on `reg_busy` a clock before its strobe loses nothing.
- Status register: `$DFF264`, a hole inside the unit's own window that neither the sagadoc nor the library uses.
- Bench: Verilator with `model.c` linked in, hostile random writes, and the vector file of M01.

## Result (2026-12-29)
- `rtl/maggie/maggie_regs.v`, `rtl/maggie/maggie_span.v`; `maggie_lod.v` is M02's file, copied unchanged from maggie-pix 1c071e4c. The interface to the
  wrapper is in `README.md` ("Registers"), status and identity registers in `doc/maggie.md`.
- `sim/maggie/span/run.sh` (10 to 20 s): 80,000 random jobs, 1.3 M pixels, and 400 batches of M01's vector file: every pixel, the texture registers it is drawn
  with, `b_new`, `busy`, status and identity equal. Once with 1,000,000 jobs, 16.7 M pixels: equal. Three CPU speeds, among them a wrapper that strobes a clock after it
  looked at `reg_busy` (15 % of the writes came while it was high); random `px_ready`; a reset while a job is loaded and while it runs.
- `run.sh mut`: 21 planted errors, all found (the three of "Tests first" included). 75 to 210 s here, depending on the load of the machine.
- **Clocks.** A write: 2 (one strobe every 2 clocks) when no job waits or is being loaded. From the strobe of a length in an idle unit to the next strobe allowed, because the
  registers are being read: 15 for a new span, 10 for a continued one, 18 with new texture registers (one more if the wrapper had a write under way). Between two jobs
  the stepping stands still for 13 / 8 / 16 clocks. So "at most 10 clocks" holds for every write but the first after the start of a job.
  A 16-pixel run is 24 clocks here, against about 50 of memory (STUDY 5) and 80 to 110 of the CPU.
- **Size, not measured in Vivado.** Counted by hand: LUT RAM 24, write data 16, light and length 28, control and reading about 60, `maggie_lod` about 50; the seven 32-bit accumulators
  224 in LUTs or 7 DSP blocks (`ACC_DSP`, default `"yes"`). About 180 LUTs with DSP blocks, 400 without; 580 flip-flops, of which up to 224 can move into the DSP blocks.
  yosys, which uses no DSP block for this and does not pair LUTs: 518 LUTs + 24 LUT RAM, 583 flip-flops, 6 LUT levels besides the carry chains.
- `tools/vivado/ooc_maggie/run_span.tcl`: both forms out of context. **Not run.** Whether Vivado puts the accumulators into DSP blocks is to be seen there.

### Guesses
Registers survive a reset; board 5 (V4 Standalone); status at `$DFF264`; and those of `doc/maggie.md` (what a continued job ignores, order of the second-order step).

### For others
- M07: bytes and longs at an address with bit 1 = 1 must not reach `maggie_regs`; the wrapper splits such a long. The library writes neither.
- M05: a fence in front of a job (CPU's writes are in memory) belongs into the start condition in `maggie_span` (`job && !run && ...`), one more input.
- 2026-12-29, Vivado 2023.2, out of context, 8.73 ns (`tools/vivado/ooc_maggie/run_span.tcl`): accumulators in DSP blocks 137 LUTs, 231 FF, 7 DSP; in LUTs 362 LUTs, 586 FF; both +3.0 ns.
  Accepted as it is: the first write after a job start in an idle unit takes 15 clocks, not 10.
