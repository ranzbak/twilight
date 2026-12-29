# M06 The whole unit in simulation

## Goal
`rtl/maggie/maggie.v` joins M02, M03 and M04; `sim/maggie/run.sh` runs register writes in, pictures out.

## Acceptance
M01's vectors through the real registers and the DDR3 model with the display on. A recorded register stream of a textured scene of 2,000 triangles gives
the model's picture. Pixels a second within 30 % of the 30 million of S5. One mutant per block found. Out of context: LUTs and timing of the whole unit.

## Notes
- 2026-12-29: M02 1,343 LUTs (+1.10 ns), M03 137 (+3.0), M04 459 (+1.36), each alone. M04 found that texture, depth and target reads have to run about 32 pixels ahead of the
  pixel being drawn (8, 16, 32: 18.4, 29.4, 35.6 M pixels a second); whether M02 does that is the first thing to measure. Both demo sessions ask for low clocks a job first (I03).
