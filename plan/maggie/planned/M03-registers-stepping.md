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
