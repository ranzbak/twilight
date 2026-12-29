# M05 The CPU's cache against the unit's writes

## Goal
The data cache is copyback on the DDR3 boards: a dirty line written late would wipe the unit's pixels, and a line read early shows old ones.
Design (S3, "Cache coherency"): while the unit is in use the DDR3 boards are write-through, a job starts when the store buffer is empty
(`cpu_wr_idle`), and the unit's writes drop matching lines in the data cache and in `ddr3_fastram`.

## Needs
T082 (same files of the core), M04. The first use needs one push of all dirty lines; how that is started is the first thing to work out.

## Tests first
In the core's cache bench and in `sim/ddr3_cpu`: clear a buffer with CPU stores, draw, read back; CPU stores beside pixels of the unit in one line; a
read during a job. Mutants: no fence, no drop, dirty lines left behind.

## Acceptance
No lost pixel; the CPU's speed without the unit in use is unchanged (Dhrystone and memory loops, clock for clock); LUTs and timing out of context.

## Notes
- 2026-12-29: the core's half is T083 in the repository AP68080 (branch t083); it does not wait for T082. The images are built with `DDR3_L2=0`, so `ddr3_fastram` holds no
  data; what it does hold (a read buffer, writes under way) counts. This file's superproject half (fence, wiring) follows with M07.
- 2026-12-29: the graphics card's memory (board 1, $40000000) is in the core's data cache too, write-through (`region()` and `dc_cb` in ap68080.sv). No dirty line can
  wipe the unit's pixels there, but the CPU can read old ones after a job: the drop of matching lines must cover the card. Until it does, a program calls `CacheClearU()`
  before it reads pixels that a job drew.
- 2026-12-29: both halves are in (`EXT_WRITER` of the core, `MAGGIE_COH=1` here). On the board without it (m1a) MaggieFlag reads old pixels in Fast RAM and on the card, as expected;
  image m2c has it and boots. MaggieFlag on m2c (2026-12-29): both lines "without a flush of the CPU's cache" say ok. **Done.**
