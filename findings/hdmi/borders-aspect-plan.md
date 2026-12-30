# HDMI borders, offset and aspect: diagnosis and plan (2026-12-18)

Status: plan only, nothing implemented. Measurements: sim/hdmi_upsample
tb_crt_frame (Verilator, built in a scratch dir), HD frame 3 (chipset) /
frame 7 (RTG), Video Pos 0.

## 1. How the picture is captured (pal_to_hd_upsample.sv)

- Chipset and "other" RTG modes: by TIME. The write side samples from the
  input hsync's falling edge to its next rising edge (:258-268, write gate
  :366): everything except the sync pulse goes into the line buffer, hblank
  and porches included (as black). No DE / blank / DIW is used anywhere.
- Sample step = (line_count/64) / (H_RES>>8) - 1 quarter clocks (:239-263):
  50 Hz: 105/6 -> one sample per 5 clk_114 = 3.2 HD px per lowres pixel;
  60 Hz: 105/7 -> 4.5 clk_114 = 3.556 HD px per lowres pixel.
- Vertical: one buffer per input line; line rate shows 2.4 (PAL) / 2.88
  (NTSC) HD rows per line, Scaling Sharp/Area exactly 2.5 / 3.
- RTG 1:1 (:317-401): only for RTG frames of 736..775 input lines. One ring
  word per RTG pixel strobe, width W = widest line of the last frame,
  centred with x0 = (1280 - W)/2 (:619). Vertical: line 0 on HD row 0 only
  if the first active line is 17 lines after the vsync's end (RTG_VB50,
  calibrated for 1504 x 754, vsync 12 lines after the picture).

## 2. Measured geometry (1280x720 output)

| Source | black L | border L | window | border R | black R | rows | px/lowres | PAR |
|---|---|---|---|---|---|---|---|---|
| PAL 15 kHz, line rate | 0..41 | 42..169 | 170..1193 (1024) | 1194..1250 | 1251..1279 | 86..701 | 3.2 x 2.4 | 1.33 |
| PAL, Sharp (default) | same | same | 170..1193 | same | same | 2.5x | 3.2 x 2.5 | 1.28 |
| NTSC 15 kHz | - | 1..112 | 113..1249 (1137) | 1250..1279 | - | from 106 | 3.556 x 2.88 / 3 | 1.23 / 1.19 |
| PAL 31 kHz (scandoubler on, Scaling Line rate, no CRT effect) | 0..34 | 35..150 | 151..1081 (931) | 1082..1134 | 1135..1279 | 82..697 | 2.9 x 2.4 | 1.21 |
| RTG 1648x937 @56.72 (Paul's first mode) | time path | | cols 28..958 (931 = 72.7 %) | | | 470 of 720 lines in rows 208..719 (bench vsync position) | 0.727 x 1.09 | 0.67 |
| RTG 1504x754, vsync +12 | 1:1 path | | cols 1..1279 = x 0..1278 | | | rows 0..719 = lines 0..719 | 1 x 1 | 1.00 |
| RTG 1504x750, vsync +12 | 1:1 path | | same | | | rows 0..715 = lines 4..719 | 1 x 1 | 1.00 |

Correct PAR: PAL lowres 1.04 (16:15 = 1.067 is the usual figure), NTSC 0.857.
So the chipset picture is 20..40 % too wide: the 4:3 raster is stretched over 16:9.
Standard PAL window (320x256) covers 1024x616 (Sharp 1024x640) = 68..71 % of
the frame; its centre is at x 681 (42 px RIGHT of centre) in the 15 kHz path,
x 616 (24 px left, 145 px black on the right) in the 31 kHz path.

## 3. RTG findings

- 1650x937 @ 36.7 Hz (photo 2): 937 lines is outside 736..775 -> time path.
  (1648-42)*2 clk / 64 = 50, /6 = 8, step 2.75 clk_114 = 0.727 HD px per RTG
  pixel -> 931 px = 72.7 % (photo: 72 %). An RTG line lasts 29.06 us against
  the HD line's 26.64 -> 1.09 rows per line, 720 lines need 786 rows -> bottom
  lost. The HD raster is restarted by the RTG vsync: 1022 HD lines per frame
  at 36.7 Hz, not 720p50 at all.
- The driver (amiga_sw/rtg/minimig.card.asm:673-735) rounds the frame to
  colour clocks: HTotal = total*100/(clock/35450): at 56.72 MHz 16 px per
  CCK, so "1511" is 1504 (94 CCK); at 75.62 MHz 2005..2026 are all 94 CCK.
  VBStop = total - height, VSStart = P96's sync start counted from the end of
  the picture.
- Photo 3 (1511x750): the 1:1 path IS on and horizontally pixel exact (the
  test pattern's circles are 1.33:1 ellipses in the source; photo 2 shows
  them 0.91 = 1.37 x 0.727/1.09). Two placement faults:
  (a) the left 384 px are cut and the right 384 px black: 384 = (2047-1280)/2,
      W saturated (r_wcnt 11 bits, :414). r_wcnt is only cleared at a line
      end, and lines inside vsync do not end (:371);
  (b) the picture is ~64 rows up and the next frame's top shows at the
      bottom: the frame restart (vsync end) is not 17 lines before the picture.
  Both fit a vsync pulse that lies inside the active lines (around line 40;
  e.g. a sync start kept from the 937-line mode). To confirm: Paul's
  VerSyncStart / sync size values.
- Mode that is exact today (bench "cal"): 56.72 MHz, 1280x720, total 1504 x
  754, hsync inside the 224-px blank (e.g. start 32, size 64; multiples of
  16), vsync start 12 lines after the picture, size 5. 16-bit calibrated;
  8-bit at 56.72 probably one pixel right (CLUT register), not in the bench.
- 75.62 MHz (8-bit only): pixels are alternately 1 and 2 clk_114 wide and the
  CLUT pixel arrives 2 clocks after its strobe: the tap (RTG_STB_LAT 1) will
  miss/duplicate columns. Not recommended, not bench-covered.

## 4. Pass-through of the RTG raster (Paul's option): not recommended

- RTG pixel clocks are clk_114 / n enables (driver table :1163-1190): 56.72
  (16-bit max), 75.62 and 113.44 (8-bit). No 74.25: 75.62 is +1.85 % (CEA
  allows 0.5 %), and it is not a clock, only an uneven enable.
- The OSD text layer, CEC/AVI setup and the pin timing (hold-limited DDR bus)
  all live on clk_148; a second output clock needs a BUFGMUX, new IO timing,
  the OSD on a second raster, and every chipset <-> RTG screen switch costs a
  sink re-lock (seconds of black).
- The generator fetching RTG pixels itself: VideoStream fetches from SDRAM in
  clk_114 slots at <= 56.72 M words/s; 74.3 MHz 16-bit is beyond that and
  needs a new SDRAM port + CDC. The ring path already gives 1:1 in the bench.

## 5. Plan (ordered, small steps)

A. RTG (answers Paul's photos; no picture change elsewhere)
 1. P96 mode 1504x754 / vsync +12 (above): board check, no build.
 2. pal_to_hd_upsample.sv: in the 1:1 path clear r_wcnt at every input hsync
    (also inside vsync) so W cannot saturate; 2 lines. Bench: new scaler_run
    leg with the vsync inside/next to the active lines (tb needs a vsync
    position plusarg).
 3. Vertical anchor from the first line with strobes instead of the vsync
    position (replaces RTG_VB*), so any 750..754-line mode sits on row 0.
    Bench: rtg legs with back porch 13, 17, 25 all give rows 0..719.
 4. Ship the mode in the P96 settings / document it in the README.
B. Chipset aspect 4:3 (changes every chipset golden)
 5. pal_to_hd_upsample.sv: split the sample divisor from H_RES (new
    parameter, 5 for both rates): one sample per 6 clk_114 = 2.667 HD px per
    lowres pixel -> PAL 2.5x PAR 1.067, NTSC 3x 0.889; 320x256 -> 853x640
    (exactly 4:3 for 320x256), whole unblanked line 1008 px.
    Scratch run (H_RES 1535, offsets 283 / 281): window 214..1066 in PAL and
    NTSC, centre 640. pal_to_ddr.sv: the two offsets.
    Risk: hires 640 -> 853 nearest-neighbour (1,1,2 px columns); judge on
    scl_png renders first. clk_114 timing: constant divide, low risk. BRAM 0.
 6. Vertical centring for line rate (window rows 86..701, 34 low): a VPOS
    bias like RATIO_VB. Sharp/Area already centre.
 7. Optional OSD "Aspect: 4:3 / Fill" (config.scanlines bit 6 is spare;
    crt_cfg one bit wider). Only if Paul wants Fill kept.
 8. Re-record golden (golden.sh, crt_run.sh, scaler_run.sh), one image, board check.
C. InfoFrame
 9. 0x56 = 0x28 in both tables (i2c_sender.vhd:133 has 0x18 = 4:3 picture,
    wrong for a 1280x720 frame we pillarbox ourselves); 0x55 = 0x12 (active
    format valid, underscan) so TVs do not crop. 0x17 = 0x02 stays.
D. Later: 31 kHz input (always feed the HDMI chain 15 kHz), auto-centring
   on the measured window (backlog item 6).

## 6. Not possible on this design

Vertical zoom other than 2.5x / 3x (ring of 16 lines, no frame buffer), and
RTG modes that are not ~50 Hz with <= 26.64 us lines as 1:1.
