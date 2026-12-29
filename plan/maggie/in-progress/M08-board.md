# M08 On the board

## Goal
Apollo's `maggie.library`, unmodified, with the sample `Windowed` (it shows its picture through RTG alone), then a program of ours that draws into an
RTG screen's own memory. A table of pictures a second with the unit and with the library's software spans.

## Acceptance
Pictures as the software spans give, but for the documented differences (filter, blending); 30 minutes without a fault; the four demos still run.

## The test picture (Paul, 2026-12-29)
`tools/maggie/flag.png`, the resistor colour code as a Progress flag, is the standard picture for Maggie: `python3 tools/maggie/png2dds.py tools/maggie/flag.png flag.dds`.
Straight and slanted edges, ten flat colours in known order and digits: a swapped colour, a shifted block or a wrong mip level is seen at once.
Source, credit and licence (CC BY-SA 4.0): `tools/maggie/flag.md`; that file goes wherever the picture or its texture goes.

## The first program on the board
`amiga_sw/MaggieFlag` (its README says what each line means): the busy bit, nine kinds of job against the model's sums in fast RAM and on the card, the CPU's cache, the speed of
a register write and of a job, then the flag. `MaggieFlag STATS`, then `MaggieFlag HIRES STATS`. In the simulated unit the flag takes 1.02 M clocks a picture (112 a second at most),
in 1280x720x16 2.80 M (40 a second).

## Measured on the board
| Image | Date | 640x360x32 | HIRES 1280x720x16 | Tests |
|---|---|---|---|---|
| m1a | 2026-12-29 | 66.7 fps, 14.7 ms | 25.5 fps, 38.8 ms | all ok but "without a flush of the CPU's cache" (Fast RAM and card), expected without `MAGGIE_COH` |

The unit alone in simulation: 9.0 and 24.7 ms.
