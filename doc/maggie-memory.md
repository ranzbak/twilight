# Maggie 3D: the memory side, measured

`rtl/maggie/maggie_mem.v` (plan/maggie, M04) in simulation: the real DDR3 controller at 113.44 MHz, the DDR3 model and the display of
`sim/rtg_ddr3`. `sim/maggie/mem/run.sh speed` makes these figures again (Verilator, about 2 minutes on 4 cores).

The load is `sim/maggie/mem/mg_span.v`, not the real pixel pipeline: long spans, 8 pixels in 8 clocks once their lines are there, two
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
