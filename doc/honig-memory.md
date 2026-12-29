# Honig 3D: the memory side, measured

`rtl/honig/honig_mem.v` (plan/honig, M04) in simulation: the real DDR3 controller at 113.44 MHz, the DDR3 model and the display of
`sim/rtg_ddr3`. `sim/honig/mem/run.sh speed` makes these figures again (Verilator, about 2 minutes on 4 cores).

The load is `sim/honig/mem/mg_span.v`, not the real pixel pipeline: long spans, 8 pixels in 8 clocks once their lines are there, two
texture lines, one depth line read and written and one 16-bit target line written for every 8 pixels, reads up to 64 pixels ahead, texture
lines in jumping order. No CPU traffic.

| Million 16-byte lines a second (million pixels a second) | no display | 640x360x16 | 1280x720x16 | 1280x720x32 |
|---|---|---|---|---|
| texture reads alone | 27.2 | 25.0 | 19.6 | 12.7 |
| depth and target, no texture | 21.9 (58.5) | 20.2 (53.9) | 15.5 (41.4) | 11.3 (30.2) |
| all three, 16-bit target | 24.5 (39.2) | 22.3 (**35.8**) | 17.5 (28.0) | 11.7 (18.8) |
| all three, 32-bit target | 23.5 (31.4) | 21.8 (29.1) | 16.7 (22.3) | 11.5 (15.3) |

The controller's peak is 28.4 million lines a second, display included.

| All three, 16 bit, display 640x360x16 | Million pixels a second |
|---|---|
| reads 8 / 16 / 32 / 64 / 128 pixels ahead | 18.4 / 29.4 / 35.6 / 35.8 / 35.8 |
| texture, depth and target in the same DRAM bank | 33.6 |
| the target read too (blending) | 30.4 |
| one texture line for 8 pixels | 43.3 |

With the CPU reading and writing DDR3 without a pause, all buffers in one bank and the widest display (a word a clock): 11.2.

What this asks of the other blocks:
- **Reads must run 32 pixels ahead of the pixel being drawn** (four lines of depth, eight of texture). Waiting for each line costs half the speed.
- One request is taken every second clock at most, over all three clients.
- A write is sent when 16 lines of its client are waiting, when the same client reads a queued line (or one that shares its hash), or 16 clocks
  after the last thing happened. `x_idle` says that all of a client's writes are in the controller.

The display's FIFO (1024 words) stayed above 490 words in every run. `hold` (below 512) was on only at the start of a picture and now and then
with the blitter running as well, so no run shows the display failing without it; that it is obeyed is checked clock by clock.

# The whole unit, measured (M06)

Register writes in, pixels in the DDR3 model, with the display on: `sim/honig/run.sh speed`, then `sim/honig/table.py` (every case, and where its clocks go).
113.44 MHz, 16-bit target, DXT1 texture of 256x256 at 1:1, turned a little; the CPU writes registers as fast as the unit takes them. Ranges: point and bilinear,
multiply and add. A case is short against a picture of the display, so the two 1280x720 columns are good to about 20 % only.

| Million pixels a second | no display | 640x360x16 | 1280x720x16 | 1280x720x32 | 640x360x16, CPU on DDR3 |
|---|---|---|---|---|---|
| 620 pixels, copy | 66 to 67 | 63 to 65 | 50 to 54 | 33 to 38 | 52 |
| 620, multiply or add | 52 to 54 | 48 to 51 | 36 to 41 | 26 to 38 | 38 to 42 |
| 620, copy, depth | 39 to 41 | 35 to 37 | 28 to 34 | 19 | 29 to 30 |
| 620, multiply or add, depth | 30 to 32 | 28 to 29 | 22 to 24 | 16 to 19 | 22 to 24 |

620 pixels as continued runs of 16 are as fast.

| Clocks a job, one after the other | no display | 640x360x16 | 1280x720x16 | 1280x720x32 | 640x360x16, CPU on DDR3 |
|---|---|---|---|---|---|
| 8 pixels, copy | 22 | 22 to 23 | 23 to 24 | 27 to 29 | 23 to 24 |
| 8, multiply or add | 23 to 24 | 24 | 29 | 34 to 43 | 29 to 30 |
| 8, copy, depth | 32 | 35 | 40 to 44 | 58 to 66 | 42 to 44 |
| 8, multiply or add, depth | 42 | 44 to 46 | 53 to 58 | 68 to 85 | 56 |
| 3, copy | 21 | 21 | 21 | 21 | 21 |
| 3, multiply or add | 21 | 21 | 21 to 22 | 28 | 22 |
| 3, copy, depth | 24 to 25 | 25 | 29 | 42 | 29 |
| 3, multiply or add, depth | 27 | 28 to 29 | 33 to 37 | 43 to 54 | 36 to 37 |

- **What a job costs the CPU.** With 60 clocks of other work in each job: 68 clocks a job without depth (5 register writes: 8 clocks), 71 with depth (7 writes: 11), for 3 and
  for 8 pixels: the unit is then never waited for. This is at the unit's own port; the way from the CPU to it (M07) comes on top.
- The 21 clocks of the shortest jobs are the 5 writes and 12 clocks of loading, which do not overlap: while a job waits or is loaded the next write is held.
- **A change of mode and light colour** (8 jobs of 8 pixels between two changes): 31 clocks a job, so about 60 for the change; with TEXTPT written too 36, about 100.
- The scene of 2,000 triangles (65,738 jobs, 619,325 pixels, 640x360x16): 2.04 M clocks = 18 ms, 34.4 M pixels a second, 31 clocks a job.
- A program that drives the registers itself, 512 x 360 pixels, 32 bit, bilinear, depth: 4.7 to 5.8 ms a picture.
- The CPU's own DDR3 accesses (one long written, one read, uncached) take 68 clocks beside the unit at full load, 49 without.

## Turned textures in short jobs (2026-12-29)
The load of the demo in `../still-beta-demo`: 1024x1024 DXT1 with mip levels, bilinear, 32-bit target, jobs of 16 pixels with 6 register writes, 640x360x32 on the screen, no CPU traffic.
Simulated with the whole unit (a case added to `sim/honig/unit/gen.c` in a scratch copy, not in git). Million pixels a second, copy / add:

| texels a pixel, angle | cells of 16x16, a cell at a time | the same jobs, row by row over 512 pixels |
|---|---|---|
| 0.5, 0° | 56.0 / 40.8 | 45.0 / 36.1 |
| 0.5, 45° | 53.7 / 40.5 | 46.0 / 34.8 |
| 0.5, 90° | 52.7 / 38.4 | 40.8 / 31.4 |
| 1, 0° | 52.0 / 36.7 | 42.1 / 32.5 |
| 1, 45° | 48.6 / 36.7 | 36.7 / 25.6 |
| 1, 90° | 48.5 / 36.3 | 37.2 / 27.8 |

Check: the board's own case (HonigFlag: rows of 512, 14°, 1 texel a pixel, copy) gives 40.7 here, 39.5 on the board (m2c). On the board the CPU's 6 writes take 48 clocks a job, more than
the unit needs to copy 16 pixels (32 to 37): there the registers are the limit.
