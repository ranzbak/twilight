# RTG lores modes: 320x240 and 320x256 (2026-12-21)

Branch `rtg-lores` (from rtg-push, card 0.8). Why: Metropolice (Ghostown &
RNO, 2010) finds the card, then dies with guru #80000005 (divide by zero) on
a black RTG screen. Our mode list started at 640x480. The guess is that the
demo wants a mode near 320x240 / 320x256 and divides by a zero it gets back.
Paul: "add the modes".

**Result:** six new modes, settings file only. No driver change (the card
stays 0.8) and no FPGA rebuild. Proven in simulation, not yet on the board.

## 1. How a P96 mode reaches the HDMI picture

- **ModeInfo to registers.** `SetGC` (minimig.card.asm) stores the mode;
  in CrtcMode `SetCrtc` writes the CRTC in clk_114 clocks (113.4375 MHz):
  - clocks per pixel `k` = divider + 1 (HiColor, 32-bit) or (divider + 1) / 2
    (CLUT);
  - HTOTAL = HorTotal x k - 1, active = Width x k, hsync from HorSyncStart x k;
  - VTOTAL = VerTotal - 2, so a frame is VerTotal - 1 lines, active = Height,
    vsync VerSyncStart .. + VerSyncSize.

  `ResolvePixelClock` snaps the clock to the driver's list. The slowest
  entry is 16.205 MHz (7 clk_114 a pixel) in all three formats:
  `$800d` CLUT, `$0006` HiColor, `$0006` A8R8G8B8.
- **The driver's limits.** VerTotal - Height <= 127: SetGC puts it in the
  7-bit `rtg_vbend` field of the control word. MaxHorValue / MaxVerValue are
  4095. There is no minimum resolution, and neither the driver nor the CRTC
  has GMF_DOUBLESCAN, pixel doubling or zoom: nothing doubles. The DUAL
  fallback (NOCRTC) also needs HorTotal x 100 / 457 <= 255 colour clocks at
  16.2 MHz (Agnus HTOTAL is 8 bits).
- **The scaler** (`pal_to_hd_upsample.sv`, native-scaler-plan.md 2.3) scales
  any RTG frame to 1280x720 with square pixels: d = max(W/1280, H/720) input
  pixels per HD pixel, centred. The HD frame is genlocked to the RTG frame,
  so the RTG frame must last one 750-line HD frame (2,266,516 clk_114 +- 3022).
  Two limits matter for small modes:
  1. **The genlock band.** The reader eats q = T_HD / T input lines per HD
     line (T = clk_114 a line). Showing d lines per row drifts the ring lag
     by 720 (q - d) lines a frame. That must stay within D - 6 = 58 lines
     (D = 64 lines for W <= 512), otherwise the sequencer clamps d and the
     picture comes out the wrong size.
  2. **T <= 8190.** `r_vp_cyc` / `r_tlen` (the line time) are 13 bits and
     saturate at 8191.

  So with 15 kHz-class lines the picture fills the height exactly. At
  31 kHz q is twice d and the picture is clamped to about half size.

## 2. Chosen timing

The same raster for every depth and both heights: 16.205 MHz, a 1148-pixel
line (8036 clk_114, 14.12 kHz), VerTotal 283 (282 lines), 50.06 Hz,
749.9 HD lines.

| field (Picasso96Mode) | 320x240 | 320x256 |
|---|---|---|
| Clock | 16.20 MHz | 16.20 MHz |
| hor. FrameSize / BorderSize / Position / SyncSize | 1148 / 0 / 16 / 64 | 1148 / 0 / 16 / 64 |
| vert. FrameSize / BorderSize / Position / SyncSize | 283 / 0 / 12 / 5 | 283 / 0 / 12 / 5 |
| flags (il, ds, syncpol) | none | none |
| vertical blank (VerTotal - Height) | 43 | 27 |
| depths | 8 (clock=0x80 divide=0xd), 16 and 32 (clock=0x0 divide=0x6) | same |
| display ID | 0x500c1000 | 0x500d1000 |
| HD picture | 960x720 (3x), x 160..1119 | 900x720 (2.81x), centred |
| ring drift 720 (q - d) | 30.8 lines (sim: lag 2..33) | 14.8 lines |
| DUAL fallback | 251 colour clocks x 282 = 749.5 HD lines | same |

Why these numbers:
- **16.2 MHz** is the slowest clock, so it gives the longest line for the
  fewest pixels. It is also the one clock all three formats share, so one
  raster serves all six modes.
- **Lines per frame N.** N = 282 gives T = 8036 (under 8191, with 155 clocks
  to spare). The 240-line drift is 31 lines, well inside the 58-line band.
  - The zero-drift N would be 250 (240 lines) and 267 (256). Both need
    T > 8191, which the scaler cannot measure.
  - A PAL-like 312-line frame clamps 320x240 (drift 60 > 58). The sim shows
    the picture 954x716 instead of 960x720 (mutant `lo312` below).
- **Blank and sync** as the tuned 50 Hz modes have them (hsync 16 / 64,
  vsync 12 / 5). The blank stays <= 127 and covers the vsync.
- **Pixel aspect** is square (the RTG rule): 320x240 is 4:3 at 3x;
  320x256 is 5:4 at 2.81x, which is narrower than an AGA PAL lowres screen
  (PAR 1.04). Good enough for demos.

**Rejected options:**
- **31 kHz** with doublescan: the CRTC has no doublescan or zoom.
- **31 kHz** without it: half size (clamped, mutant `lo31`).
- **Any RTL change:** none is needed.

## 3. Simulation (Verilator, sim/hdmi_upsample/crtc_run.sh)

The mode legs are read from Picasso96Settings.txt, so m22..m27 are the six
new modes with their exact ModeInfo values, through the CRTC RTL into
pal_to_ddr. New in crtc_run.sh:
- **`pN` legs** (every mode narrower than 640): the same raster with the
  native scaler's cols pattern as the picture. HD frame 10 is compared with
  nat_model.py (+-1 code) and checked by nat_check.py (energy per source
  pixel, every column and line there, centroids on a 3.0 / 2.81 px grid,
  centred at 640 / 360), plus the ring and the vsync.
- **Mutants `lo312` and `lo31`:** the same 320x240 HiColor in a PAL-like
  1038 x 313 frame and in a 31 kHz 574 x 565 frame. Both make 750-line HD
  frames, so only the picture checks can catch them, and they must fail.

Results: see section 6.

## 4. What only the board can prove

- That Picasso96 offers and opens the modes: ScreenMode requesters,
  `BestCModeID` for 320x240 / 320x256. Nothing here ran P96.
- That Metropolice then runs. Its divide by zero may have another cause:
  the black screen means some RTG screen did open. Also, a demo that asks
  for a little-endian 16-bit format (R5G6B5PC) finds none on this card.
- **32-bit at 16.2 MHz** (`$0006` in A8R8G8B8): the sim drives the 32-bit
  modes as HiColor (same raster; the bench has no 32-bit fetch), and on the
  board 32-bit has only run at 28.36 MHz. The fetch at 7 clocks a pixel is
  slower than any tested rate, so the risk is low.
- **CLUT at clk/14** (`$800d`): the sim covers the raster and the writer
  (m22, m25: every pixel once, in order). No CLUT mode this slow ran on the
  board before.
- That the TV takes it: the output is the same 720p50 as every other mode.

## 5. Install

1. Copy `amiga_sw/rtg/Picasso96Settings` to `DEVS:Picasso96Settings`. It
   replaces the screen modes set up on the Amiga; it holds all the earlier
   modes unchanged plus the two new resolutions.
2. The driver needs no change: keep `LIBS:Picasso96/minimig.card` (0.8 or
   any card with the CRTC; the DUAL fallback works too).
3. Reboot. In Picasso96Mode the new resolutions are Minimig:320x240 and
   Minimig:320x256, each in 256 colours, HiColor and TrueAlpha.

**By hand in Picasso96Mode** (instead of step 1, keeping your own file):
1. New resolution, 320 x 240 (then the same again for 320 x 256).
2. For each depth (256 colours, HiColor 16-bit, TrueAlpha 32-bit) set:
   - Clock 16.20 MHz; no interlace, no doublescan, no sync polarity;
   - horizontal FrameSize 1148, BorderSize 0, Position 16, SyncSize 64;
   - vertical FrameSize 283, BorderSize 0, Position 12, SyncSize 5.
3. Picasso96Mode shows 14.12 kHz / 49.88 Hz (the frame is really 282 lines,
   50.06 Hz). Save.

The file is built from `Picasso96Settings.txt` by `p96settings.py`. The
check that only the modes were added:
- the old file (465f28b6..., 1626 bytes) is rebuilt byte-identical from the
  old text;
- the new file (28874d1d..., 1966 bytes) has the old 37 IFF chunks
  byte-identical as its prefix, plus RSHD, 3 MIHD, RSHD, 3 MIHD;
- the FORM size is right.

## 6. Results
Full runs on 2026-12-21, one simulation at a time.

**sim/rtg_crtc/run.sh** (iverilog, the CRTC beside Agnus, every mode of the
file): ALL TESTS PASSED.
- 28 modes, 0 failed (the new ones are 22..27).
- The chipset stays PAL throughout (116 frames).
- Both mutants fail: the line-one-clock-long mutant on all 28 modes, and
  the DUAL mutant.

**sim/hdmi_upsample/crtc_run.sh** (Verilator), the new legs all pass:

| leg | what | result |
|---|---|---|
| m22 / m23 / m24 | 320x240 at 8 / 16 / 32 bit | HD frames 750 (CEA) every frame, 0 vsync faults, writer W 320 H 240 every frame, 422,400 writes 0 bad, ring lag 2..33 of 63 |
| m25 / m26 / m27 | 320x256 at 8 / 16 / 32 bit | the same, 450,560 writes 0 bad, lag 2..17 |
| p22..p27 | the cols pattern, HD frame 10 | **0 codes** off nat_model.py (bit exact), nat_check PASS; 320x240 lit x 160..1119, rows 0..719 (960x720, 3.000 px per source px) |
| lo312 (mutant) | PAL-like 1038 x 313 | **fails** both picture checks: 954x716 at x 163, rows 2..717 (d clamped), 200,502 pixels off |
| lo31 (mutant) | 31 kHz 574 x 565 | **fails** both: 476x358 at x 402, rows 181..538 (half size), nat_check (a) (b) (c) |

The whole script still prints FAILURES, but only for m6, m7, m14, m19 and
m20: wr check, and 1:1 for m7 / m19. Those are the modes with sync
polarity flags (1440x900, 1280x800, 1344x768, 1280x1024, 1152x864). They
were already open in c6de6523, before these modes, and nothing here
touches them. Every other old leg (m0..m21, sw, off, pal, nomux) passes.

The RTL is unchanged (no LUTs, no build), so scaler_run.sh and run.sh
were not re-run.

## 7. Mid-size modes: 640x400, 512x384, 400x300, 640x360

Added the same day, each in 256 colours, HiColor and TrueAlpha (12 modes,
display IDs 0x500e1000 .. 0x50111000). Again settings only: no driver
change, no RTL change.

**Rules used:**
- **Clock 28.36 MHz** (4 clk_114 a pixel) in all three depths: `$8007`
  CLUT (clock=0x80 divide=0x7), `$0003` HiColor and A8R8G8B8 (divide=0x3).
  It is the one clock on the driver's list that the board has already run
  in all three formats (640x480, 720x480, 800x600, 832x480). So one raster
  serves each resolution.
- **Zero drift.** The scaler fills the 720 lines with square pixels, d = H
  / 720. N lines a frame make q = T_HD / T = N / 750 input lines per HD
  line. So the zero-drift frame has N = 750 H / 720 lines, about H x 1.04.
- **HorTotal a multiple of 8**, so the DUAL fallback (HTOTAL = HorTotal / 8
  colour clocks) runs the same frame as the CRTC, also within +-1 HD line.
  That costs one HD line on 640x400 and 640x360: their best CRTC-only
  frames (HorTotal 1359 / 1511) would be 750 lines, but under DUAL they would
  be 3.8 / 3.5 lines off. 751-line HD frames are already normal (800x600,
  720x480, 832x480 and 960x540 make them too).
- **Blank and sync:** hsync 16 / 64 pixels as the tuned modes. The vertical
  blank is only 12..17 lines, so vsync starts 3 lines after the active
  area, 5 lines long. VerTotal - Height is 18 at most (<= 127).

| resolution | HorTotal x VerTotal (lines) | T clk_114 | line / frame | HD picture | HD frame | drift 720 (q - d) | DUAL |
|---|---|---|---|---|---|---|---|
| 640x400 | 1360 x 418 (417) | 5440 | 20.85 kHz / 50.01 Hz | 1152x720 (1.8x), x 64..1215 | +0.65 line (751) | -0.01 (band 26) | 170 cc x 417 = same |
| 512x384 | 1417 x 401 (400) | 5668 | 20.01 kHz / 50.03 Hz | 960x720 (1.875x), x 160..1119 | +0.23 (750) | -0.10 (band 58) | 177 cc x 400, -0.30 line |
| 400x300 | 1816 x 313 (312) | 7264 | 15.62 kHz / 50.05 Hz | 960x720 (2.4x), x 160..1119 | -0.05 (750) | -0.45 (band 58) | 227 cc x 312 = same |
| 640x360 | 1512 x 376 (375) | 6048 | 18.76 kHz / 50.02 Hz | 1280x720 (2x), x 0..1279 | +0.49 (751) | -0.22 (band 26) | 189 cc x 375 = same |

(400x300 has the PAL chipset's line exactly, 7264 clk_114 = 64 us.)

**Simulation.** crtc_run.sh's pN rule is now "W < 640 or H < 480". That
adds the four new resolutions (p28..p39) and no old mode: all the old modes
640 wide are 640x480. The ring bound of the pN legs is now the mode's D - 1
(31 for the 640-wide ones), not a fixed 63. Results (Verilator, on the
Hetzner VM):
- m28..m39: HD frames as in the table every frame, 0 vsync faults, writer
  W x H right every frame, every pixel written once (0 bad), ring lag 2..3.
- p28..p39: **0 codes** off nat_model.py (bit exact); nat_check PASS; lit
  areas as in the table, rows 0..719.
- 640x360 first failed nat_check (a)/(c) on source column 0: HD column 0
  is black in every mode (signal_generator.sv; nat_model.py compare and
  rtg_check.py already allow for it), and only a picture exactly 1280 wide
  reaches it. nat_check.py now leaves a run starting at HD x 1 out of (a)
  and (c). Both lo mutants still fail nat_check (and compare).
- The full crtc_run.sh (all 64 legs) after that: 279 checks pass, and the
  only failures are the five baseline ones (m6, m7, m14, m19, m20, as in
  section 6). p22..p27, sw, off, pal pass; nomux, lo312 and lo31 fail as
  they must.
- sim/rtg_crtc/run.sh (the CRTC beside Agnus, DUAL mutant) was still
  running when this was committed: its result is in section 8.

**Settings file:** md5 e71ba8b46486a54cdecb8ebe738606a1, 2646 bytes. The
check that only the modes were added:
- the previous file (28874d1d..., 1966 bytes) is rebuilt byte-identical
  from its text;
- the new file has its 45 chunks byte-identical as a prefix, plus 4 x
  (RSHD, 3 MIHD);
- the FORM size is 2638 = 2646 - 8.

**Install:** as section 5 (copy the file to `DEVS:Picasso96Settings`,
reboot). The new resolutions appear as Minimig:640x400, Minimig:512x384,
Minimig:400x300 and Minimig:640x360. By hand in Picasso96Mode: Clock
28.36 MHz, no flags; horizontal FrameSize = HorTotal from the table,
BorderSize 0, Position 16, SyncSize 64; vertical FrameSize = VerTotal,
BorderSize 0, Position 3, SyncSize 5.

**Only the board can prove:** that P96 offers and opens them, and that
the 751-line HD frames of 640x400 / 640x360 suit Paul's TV like those of
800x600 do. The DUAL fallback was simulated by sim/rtg_crtc only.
