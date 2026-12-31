# S03 EAGA: raster

What, test and gate: `plan/complete/eaga.md` section 7, row S03.

## Plan

`rtl/eaga/eaga_raster.v`, with `EAGA = 1` in place of `rtl/rtg/rtg_crtc.v` (which stays as it is for `EAGA = 0`): the same registers for the driver, and

| Part | How |
|---|---|
| Table | 21 rows, picked by the size: clocks a line, lines, first shown clock and line, clocks a pixel, width. The syncs are at one place for all (hsync clocks 16 to 80, vsync lines 5 to 7). A multiplexer behind the driver's registers, which keep their values |
| Taking a mode over | `size` (from S05, 0 = none) is taken at a frame start only, so no line is made of two modes. In step that is the chipset's own frame start: the change from and to the chipset's picture falls into both blanks |
| Following | a counter of the chipset's picture length; from eight good ones in a row on (312 or 313 lines) the pulse puts the raster at the start of its blank. Else it runs free. The driver's raster never follows |
| Late address | the pixel path's frame start is held until one line before the first shown one (last blank line, where the shown part would begin). The driver's pictures not: there it is `rtg_crtc`'s frame start, clock for clock |
| One interrupt a picture | in step the raster ends before the pulse and begins twice; only the pulse counts for the interrupt and for taking a mode |

Rasters: chosen by `sim/eaga/raster_table.py`: 0 to 1392 clocks shorter than 312 chipset lines (a line is a multiple of 16 clocks, which makes the table small; `eaga.md` said within 400), the scaler's lines-per-line inside its genlock band (then nothing is cut), 0.7 ms of blank or more (1080p: 0.47).
So in step the blank is up to 1,392 clocks longer with 312 lines and up to 8,656 with 313; the vsync comes at 10,256 clocks or later, so always after the pulse.

The colour: one strobe a pixel (`VGA_PIXEL`), the colour at the scaler's tap one clock after it. Since the merge of `cc-clut` that holds in 8 bit as well, on Apollo's sizes too (`rtg_pal` picks the late strobe).
In 16 bit at one clock a pixel the first column is black for another reason (the blank ends a clock after the first pixel): repaired for Apollo's modes.

Tests: first `sim/hdmi_upsample` (scaler) with the raster in step at 312, 313 and interlace. Then all sizes free and in step, changes between modes, PAL, NTSC, DblPAL, no pulse;
`sim/eaga` `raster`: the raster and the pixel path cut out of the top, two-buffer flips in both orders. Planted faults for each. `zero` for `EAGA = 0`.

## Progress

- 12-30: first test: 1280x720 in step with 312, 313 and both in turn goes through the scaler. Table, late address, taking a size over; benches `raster` and `eaga_run.sh`.
- 12-30: the raster was 149 LUTs over `rtg_crtc`. One register (`apollo`) saves about 60.
- 12-30: final sets on the final RTL, S02's `same`, `pixel`, `decode` again too, and 5 of its 31 planted faults.
- 12-30: all 21 sizes through the scaler. Sizes 3, 4 and 16 had less than its two lines of margin: new rasters.
- 12-30: `core-complete` merged (`cc-clut`: the 256-colour strobe comes with its colour). Modulo and format are taken two clocks later, or a new format would hit the last pixel of a palette picture. The raster bench now shows 8 bit on all 21 sizes.
- 12-31: the critic's nine points repaired, see below.

## Sizes 3, 4 and 16: rasters changed

The scaler reads a line when the next one is complete, two lines behind the writer (`scl_check.py ring`). These three came up to 0.07 of a line short of that. No wrong pixel was read, but the rule is there for a reason.

| Size | Raster before | after | Refresh by itself, before / after | Least distance before | after |
|---|---|---|---|---|---|
| 3: 320x256 | 8,240 clocks x 275 lines | 8,064 x 281 | 50.061 / 50.061 Hz | 1.99 lines | 2.12 |
| 4: 640x400, 16: 640x200 doubled | 5,344 x 424 | 5,408 x 419 | 50.064 / 50.062 Hz | 1.93 lines | 2.80 |

Can a program see it? The old rasters were never in an image, so nothing changes for anyone. Against a real Apollo:

- Frame rate: no. In step it is the chipset's (50.05 Hz with 312 lines, 49.89 with 313) whatever the size; by itself the two differ by 0.002 Hz.
- The chipset's beam position (`VPOSR`, `VHPOSR`, Copper): no, Agnus is not touched.
- `$DFF204` (S05), the raster's own line: yes. It counts to 280 instead of 274, and to 418 instead of 423. All 21 sizes have line counts of our own, and line 0 is the first line of the blank, so a program that expects Apollo's own count is off with either table.

## Result

**First test:** a raster can follow the chipset at 312 lines, at 313 and at both in turn (interlace), and the scaler takes it: 750, 753, and 750 / 753 HDMI lines in turn, no sync fault, the same picture in each.

| Command | Result |
|---|---|
| `sim/hdmi_upsample/eaga_run.sh` | 21 sizes: by itself 750 lines a frame, in step 753 with 313 lines and 750 / 753 interlaced; size measured right, every pixel stored once and in order, first column included; line buffer never read wrong, two lines of margin or more; the picture the same in all of a size's legs. With 312 lines alone 750. 84 of 84 legs. PAL, NTSC and back; pulses that stop and return; from and to the chipset's picture and the driver's; size to size |
| `sim/eaga/run.sh raster` | beside Agnus's real beam counter, every pixel against a model: 21 sizes with 312, 313 and both in turn; 40 flips of two buffers in both orders; PAL, NTSC, DblPAL, a stopped beam, in turn |
| `sim/eaga/run.sh driver` | with no Apollo size the raster gives what `rtg_crtc.v` gives, clock for clock, whatever the chipset does: proven by yosys, its frame start included (163 of 163) |
| `EAGA=1 sim/hdmi_upsample/crtc_run.sh m1 m10 m19 sw off pal nomux` | the driver's modes, a mode change and the way back to the chipset, through the new raster into the scaler: pass |
| `BASE=12765fce sim/eaga/run.sh zero` | `EAGA = 0` is the scan-out of that commit: 376 compared points, the inputs of the five blocks in it and the strobe included. Against `f16ff9fe`, from before EAGA: with `STROBE=0` |
| `EAGA=1 SIM=vl sim/rtg_ddr3/run.sh 720p32` | pass, no underrun |

Size (`sim/eaga/size.sh raster`, yosys): raster 173 LUTs against 72 of `rtg_crtc`, **+101 (gate +130)**, +36 flip-flops; the selectors in `minimig_virtual_top.v` between the driver's and Apollo's values 70 LUTs and 19 flip-flops. **Together +171**; no block RAM, no DSP. (Before the critic's repairs 93 + 65 = 158.)
With the inputs tied to 0 the synthesis should remove most of the selectors (not measured). The table of 21 rasters and the selectors are out of S05's row in `eaga.md`.

After the merge of `core-complete` (`71ee0758`): `same`, `pixel`, `strobe`, `decode`, `driver`, `raster` pass; `zero` against `f16ff9fe`, and against `core-complete` with the strobe compared in 256 colours too (85 of 85). In the scaler 13 legs again, 8 bit on sizes 17, 18 and 20 among them: every pixel in its place; and the driver's six fastest 8-bit modes (`EAGA=1 crtc_run.sh m6 m7 m13 m14 m19 m20 p6 p7 sw` and its faults `dx2 dup0 stb1 stb15`). Run again of the planted faults: the three of `strobe`, `address`, `first`, `held`.

Planted faults (`sim/eaga/run.sh mutants <name>`), run again after the critic's repairs, 36 of 36 found:

- S03's own (15 in `raster`, 1 in `driver`): address at the blank's start, never in step, only 312 lines, any length, a stopped beam, vsync too early (720p, 1080p), two interrupts, a size taken in the middle, a wrong table row, first column, format not held, a new format under the last pixel, the 16-bit strobe in 8 bit, rows not doubled, the driver's raster put in step.
- The repairs (5 in `raster`, 1 in `same`): the old size with the new format, the program's address in the driver's last picture, in step again at once, 311 lines followed, the extend bit, the driver's address taken late.
- The driver's screen beneath, and the rest the critic asked for (8): DISP, two pixels a fetch, palette, split line, dense bit, YUV row length, line number, address 40 clocks early.
- 3 wrong block inputs with `EAGA = 0` for `zero`, 3 in `strobe`.

In the scaler bench: never in step, first column, the early strobe: all found.

## The critic's repairs (`49d50920`, benches after it)

| | Fault | Repair | LUTs |
|---|---|---|---:|
| 1 | a mode written in the blank: one picture of the old size with the new address and format | that picture is black (format 0 while `eaga_size` is not `eaga_cur`); over a P96 screen the driver's own | 5 |
| 2 | the driver's address was taken late as well | `rtg_crtc`'s frame start again, proven; the case is back in `same_tb` | 3 |
| 3 | 313, 313, 314 lines: in and out of step for ever | in step after eight good pictures in a row, the first time too (a chipset that runs on is in step before the program starts) | 0 |
| 4 | pictures a little shorter than ours were followed, the last line cut | 312 lines to 313 and 928 clocks | 7 |
| 5 | the driver's extend bit: 1281 pixels a line on sizes 17, 18, 20 | `!eaga_app` | not measured |
| 6 | `zero` compared next to nothing | the blocks' inputs and outputs are compared points; three faults of its own | |
| 7 | the raster bench had an empty driver's screen beneath | everything set beneath every leg but `flip`; formats 1 to 6; hsync, vsync, line number, place of the address | |
| 8 | `eaga_check.py`: a missing pair of brackets | done; interlaced legs still pass | |
| 9 | how long the registers must stand still | three clocks, below | |

**Taking the new size in the same blank:** not worth it. The raster has already run part of the blank with the old line length; begun again later it ends after the chipset's next pulse and loses its last lines (in step it is at most 1,392 clocks shorter than 312 lines, and an interrupt's program writes up to 60,000 clocks late). One black picture becomes one cut picture.

Known and left:

- A program that ends while the raster runs by itself (NTSC and the like) loses the very last pixel of its last picture (in 8 bit at one clock a pixel the last two); over a driver's screen with the extend bit that row may end with one black pixel more instead.
- Back into step: one cut picture and up to 3 HDMI frames of another length, as the design says.

Not checked: Vivado (fit, timing), the board, the whole machine with `EAGA = 1`. The driver's modes: 8 of 41 through the new raster into the scaler (the proof covers the raster itself). How much of a 1080p picture the scaler cuts or shrinks: its scale lies outside the scaler's range, as designed.

## For S05

In `minimig_virtual_top.v` four wires are tied to 0 (`assign eaga_size = ...` and the next three): put the registers there. All in clk_114.

| Wire | |
|---|---|
| `eaga_size` [4:0] | Apollo's size 1 to 21 while his picture is to show, else 0. May change at any time; taken at the next frame start. 22 to 31 show as 1280x720: do not pass them on |
| `eaga_base` [31:0] | address; taken as `eaga_take` falls |
| `eaga_modulo` [15:0], `eaga_fmt` [2:0] | signed bytes; 1 to 6. Taken while `eaga_take` is 1 (from its third clock on), then held |
| `eaga_take` | 1 from the frame start to a line before the picture; in the driver's raster (`eaga_cur` 0) for line 0 and one clock |

**Stand still:** size, address, format and modulo must not change in the **last two clocks of `eaga_take` and the one after it, three in all**. The size and the format are a clock ahead of the address in the pixel path (`eaga_fmt_q`, `show`), the address is added a clock after the end (`eaga_rows`). A change there gives one wrong picture, nothing worse.

**While `eaga_cur` differs from `eaga_size`** the picture is not the program's:

| `eaga_cur` | `eaga_size` | Shown until the next frame start | S05 delivers |
|---|---|---|---|
| 0 (P96 screen) | a size | the driver's picture, all of it | the driver's address: what chooses a program's address in the driver's raster (S05's `eaga_use`) must be 0, the board address bits the card's. Format: nothing to do, `eaga_fmt_q` is 0. Row step and split are the driver's by `eaga_app` |
| a size | 0 or another | black | nothing: format 0 is latched whatever the rest is |

| Wire | |
|---|---|
| `eaga_cur` [4:0], `eaga_app` | the size shown now; Apollo's picture is on |
| `eaga_line` [11:0] | for `$DFF204`: the raster's line, 0 is the blank's first, the picture is at the end. It runs for the driver's raster too |

Apollo's size goes before the driver's picture; the driver's registers keep their values and its picture comes back. The interrupt and `ON` are the driver's as before.
Size 16 is shown as 640x400 with each row twice (`eaga_twice`). The sprite (`rtg_sprite`) follows the picture's pixels, not checked on Apollo's sizes.
