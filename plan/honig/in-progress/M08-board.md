# M08 On the board

## Goal
Apollo's `maggie.library`, unmodified, with the sample `Windowed` (it shows its picture through RTG alone), then a program of ours that draws into an
RTG screen's own memory. A table of pictures a second with the unit and with the library's software spans.

## Acceptance
Pictures as the software spans give, but for the documented differences (filter, blending); 30 minutes without a fault; the four demos still run.

## The test picture (Paul, 2026-12-29)
`tools/honig/flag.png`, the resistor colour code as a Progress flag, is the standard picture for Honig: `python3 tools/honig/png2dds.py tools/honig/flag.png flag.dds`.
Straight and slanted edges, ten flat colours in known order and digits: a swapped colour, a shifted block or a wrong mip level is seen at once.
Source, credit and licence (CC BY-SA 4.0): `tools/honig/flag.md`; that file goes wherever the picture or its texture goes.

## The first program on the board
`amiga_sw/HonigFlag` (its README says what each line means): the busy bit, nine kinds of job against the model's sums in fast RAM and on the card, the CPU's cache, the speed of
a register write and of a job, then the flag. `HonigFlag STATS`, then `HonigFlag HIRES STATS`. In the simulated unit the flag takes 1.02 M clocks a picture (112 a second at most),
in 1280x720x16 2.80 M (40 a second).

## Measured on the board
| Image | Date | 640x360x32 | HIRES 1280x720x16 | Tests |
|---|---|---|---|---|
| m1a | 2026-12-29 | 66.7 fps, 14.7 ms | 25.5 fps, 38.8 ms | all ok but "without a flush of the CPU's cache" (Fast RAM and card), expected without `HONIG_COH` |
| m2c | 2026-12-29 | **56.6 fps, 17.4 ms** (m1a was quicker) | not known, some 22 to 26 fps (see below) | **all ok**, the cache lines too |

m2c, HIRES (1280x720x16), million pixels a second: copy 56.4, bilinear 52.7, bilinear and depth 29.7, multiply 42.1, add 42.1, bilinear multiply 39.8.
A register write 71 ns (8 clocks), a job of 1 pixel 214 ns (24), a run of 16 pixels 266 ns (30). The last picture: 17,078 jobs, 1,843,522 pixels.

The program printed 60.1 pictures a second and 16.3 ms there, which cannot be: at the speeds above the picture takes 36 ms at least. Its sums of 32 bits run over
after 100.9 minutes; one run over in a run of 2.7 to 2.9 hours, with 44 to 39 ms a picture, gives these two figures. That is worked out, not measured: a short run has to tell.
HonigFlag starts its sums again every 50 minutes since then.

The unit alone in simulation: 9.0 and 24.7 ms.

m2c, 640x360x32, million pixels a second: copy 41.1, bilinear 39.5, bilinear and depth 26.3, multiply 29.2, add 29.2, bilinear multiply 27.9. A register write 8 clocks,
a job of 1 pixel 24, a run of 16 pixels 41. The last picture: 8,544 jobs, 460,880 pixels.

**Slower than m1a by 2.8 ms a picture**, some 37 clocks a job. Probable cause, not proven: with `HONIG_COH` the CPU's stores go to memory while the unit is in use, and a job
starts when they are there; the flag's inner loop has four stores a job (two spilled registers, two counters). The line `... and 4 stores` of HonigFlag measures it.
If it is so: keep stores out of the loop that hands over the jobs, and weigh idea I04 again.

## Demos on the board
| Demo | Image | Date | Result |
|---|---|---|---|
| Intrinsic Gravity, the torus ("donut") drawn by the unit | m2c | 2026-12-29 | **74 % quicker** than before (Paul's report). Still to come: pictures a second before and after, with which image, and whether the picture is right |
