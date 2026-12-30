# S03 EAGA: raster

What, test and gate: `plan/complete/eaga.md` section 7, row S03.

## Plan

`rtl/eaga/eaga_raster.v`, with `EAGA = 1` in place of `rtl/rtg/rtg_crtc.v` (which stays as it is for `EAGA = 0`): the same registers for the driver, and

| Part | How |
|---|---|
| Table | 21 rows, picked by the size: clocks a line, lines, first shown clock and line, clocks a pixel, width. The syncs are at one place for all (hsync clocks 16 to 80, vsync lines 5 to 7). A multiplexer behind the driver's registers, which keep their values |
| Taking a mode over | `size` (from S05, 0 = none) is taken at a frame start only, so no line is made of two modes. In step that is the chipset's own frame start: the change from and to the chipset's picture falls into both blanks |
| Following | a counter of the chipset's picture length; two good ones (312 or 313 lines) and the pulse puts the raster at the start of its blank. Else it runs free. The driver's raster never follows |
| Late address | the pixel path's frame start is held until one line before the first shown one (last blank line, where the shown part would begin). The driver's pictures get this too: a start address written in the blank is shown at once, not a picture later |
| One interrupt a picture | in step the raster ends before the pulse and begins twice; only the pulse counts for the interrupt and for taking a mode |

Rasters: chosen by `sim/eaga/raster_table.py`: 0 to 1392 clocks shorter than 312 chipset lines (a line is a multiple of 16 clocks, which makes the table small; `eaga.md` said within 400), the scaler's lines-per-line inside its genlock band (then nothing is cut), 0.7 ms of blank or more (1080p: 0.47).
So in step the blank is up to 1,392 clocks longer with 312 lines and up to 8,656 with 313; the vsync comes at 10,256 clocks or later, so always after the pulse.

Assumed of the colour: one strobe a pixel (`VGA_PIXEL`), 16-bit colour at the scaler's tap one clock after it. Whole clocks a pixel only (1 to 16), so B02's fault (the palette one clock late) touches just the sizes with one clock a pixel
in 8 bit (1280x1024, 1440x900, 1920x1080: one pixel to the right). Nothing here relies on it or corrects it.
In 16 bit at one clock a pixel the first column is black for another reason (the blank ends a clock after the first pixel): repaired for Apollo's modes.

Tests: first `sim/hdmi_upsample` (scaler) with the raster in step at 312, 313 and interlace. Then all sizes free and in step, changes between modes, PAL, NTSC, DblPAL, no pulse;
`sim/eaga` `raster`: the raster and the pixel path cut out of the top, two-buffer flips in both orders. Planted faults for each. `zero` for `EAGA = 0`.

## Progress

## Result
