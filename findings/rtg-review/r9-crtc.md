# R9: an own CRTC for the RTG card (design note, 2026-12-19)

Review point R9 of `findings/rtg-review/report.md`: the RTG picture's raster
from counters in the RTG block, programmed by minimig.card, instead of
BEAMCON0's DUAL bit and the AGA beam counter. Branch `rtg-crtc` (off
`rtg-wcomb` 2ac6bd21).

## 1. What changes

| | before (DUAL) | R9 (CRTC) |
|---|---|---|
| RTG on | VBL server writes BEAMCON0 with DUAL every frame | SetSwitch writes `ON` once |
| RTG raster | Agnus: HTOTAL in colour clocks (16 px at 56.72 MHz), VTOTAL locked while DUAL | `rtl/rtg/rtg_crtc.v`: clk_114 units, any length |
| Chipset raster while RTG shows | the RTG mode's (VBlank, CIA TOD, audio-paced code follow it) | PAL / NTSC, untouched |
| RTG-to-RTG mode change | VTOTAL write ignored while DUAL is set (R14) | SetGC writes the registers; a total written below the counter ends the line / frame there |
| VBlank interrupt (P96 SoftInterrupt) | VERTB server | INT2 (PORTS) server on the raster's own frame start |
| SetDisplay | nothing | `DISP`: picture black, raster running |
| Scaler input | the chipset's syncs | the CRTC's syncs while `ON` (mux in `minimig_virtual_top.v`) |

Unchanged: the fetch (`VideoStream.vhd`, base address, `rtg_pixelctr`), the
pixel formats, the CLUT, the sprite, `pal_to_ddr` / the scaler itself, and the
whole DUAL path (it stays as the fallback, bit for bit).

## 2. Register map

`akiko.vhd` decodes `$B80160-$B8017F` (`addr(10:5) = 001011`) as the CRTC's
window and keeps the old RTG registers out of it (they decoded only
`addr(4:1)`, so `$B80160` aliased the framebuffer address). Word writes; a
read anywhere in the window returns the status.

| address | name | meaning |
|---|---|---|
| `$B80160` (read) | STATUS | `{$C7, 0000, IE, ON, pending, vblank}` |
| `$B80168` | HTOTAL | last clock of a line (clk_114, 14 bit) |
| `$B8016A` | HACT | last blank clock; active from HACT+1 to HTOTAL |
| `$B8016C` / `$B8016E` | HSSTRT / HSSTOP | hsync from the clock after HSSTRT to HSSTOP |
| `$B80170` | VTOTAL | last line of a frame (12 bit) |
| `$B80172` | VACT | last blank line; active from VACT+1 to VTOTAL |
| `$B80174` / `$B80176` | VSSTRT / VSSTOP | vsync lines, switched at the hsync start (as Agnus) |
| `$B80178` | ON | bit 0: RTG on this raster (and the RTG picture on) |
| `$B8017A` | DISP | bit 0: picture shown, else black (1 after reset) |
| `$B8017C` | IE | bit 0: vertical-blank interrupt on INT2 |
| `$B8017E` | ACK | any write: the pending interrupt cleared |

The writable registers sit at `addr(4:1) >= 4`: a core without the block
ignores writes there (`others => null`). The driver writes nothing in the
window before it has read the `$C7` signature (an old core reads `$8320`).
The CPU reset clears ON and IE, so a reboot returns to the chipset picture.

Line 0 / clock 0 start right after the active area, as the DUAL path
programs Agnus (`hbstrt = vbstrt = 0`): the vertical blank, the frame-start
pulse that reloads VideoStream, and the interrupt all start there.

## 3. Pixel clock and the genlock

- **Pixel clock.** Unchanged: the fetch divider in akiko's control word on
  clk_114 (113.4375 MHz). The CRTC counts clk_114 clocks, so the driver
  multiplies P96's pixels by the clocks per pixel (the fetch's clocks, half
  that in CLUT). This removes the colour-clock (16-pixel) step and also gets
  the odd CLUT dividers right (25.21 MHz CLUT = 4.5 clocks a pixel).
- **What the genlock is.** clk_hdmi (148.6486 MHz) and clk_114 come from the
  same 50 MHz oscillator through two MMCMs, and nothing adjusts either. The
  "genlock" is `signal_generator`'s restart of its 750-line CEA frame at each
  input frame end (`pal_to_hd_upsample` `o_frame_end`, from the input vsync
  through the VPOS / sequencer machinery). It locks to whatever frame drives
  the scaler's sync inputs. Before R9 that was the chipset's frame bent to
  the RTG mode by DUAL; with R9 it is the CRTC's frame, through the mux. The
  chipset's own frame now runs beside it, independent (it is not shown).
- **So the RTG frame must stay ~50 Hz.** A 750-line HD frame lasts 19.9800 ms
  = 2,266,516 clk_114. An RTG frame of P clocks makes HD frames of P / 3022
  lines (the restart trims or stretches the last). CEA-clean 750 +- 1 lines
  needs P within about one HD line (3022 clk_114) of that. The 60 Hz raster
  (frame_freq.sv, input period 12.5..19.5 ms) has the same rule at 16.67 ms.
- **The tuned modes stay valid unchanged.** The driver keeps the DUAL path's
  frame of VerTotal - 1 lines (Agnus's VTOTAL was VerTotal - 2) and the
  tuned modes' HorTotal are whole colour clocks, so their periods are the
  same clock for clock (`python3 sim/rtg_crtc/frames.py --table
  amiga_sw/rtg/Picasso96Settings.txt` prints both, and the HD lines):

| mode (Picasso96Settings.txt) | clk_114 / frame | HD lines | as DUAL |
|---|---|---|---|
| 640x480 HiColor 1096 x 518 @ 28.36 | 2,266,528 | 750.0 | same |
| 800x600 HiColor 912 x 623 @ 28.36 | 2,269,056 | 750.9 | same |
| 1280x720 HiColor / CLUT 1504 x 754 @ 56.72 | 2,265,024 | 749.5 | same |
| 960x540 HiColor 2000 x 568 @ 56.72 | 2,268,000 | 750.5 | same |

- **The other 15 mode lines** (55-65 Hz and 38-48 Hz) never were 750-line
  frames: they make HD frames of 696..975 lines on the 50 or 60 Hz raster,
  before and after R9 (their periods move by up to 1.3% now that the line
  is exact: 640x480 CLUT 800 px at 25.21 MHz was 3584 clock lines, now
  3600). Those at 63-65 Hz are shorter than the 720 visible rows. Retuning
  them is a p96settings.py job, easier now that any HorTotal works (keep
  whole colour clocks while the DUAL fallback matters). Paul approved the
  retune (12-19); it is done after the merge, on R10/R12's mode list, and
  checked with frames.py --table (every mode 'ok').
- **Sync polarity** (ModeInfo flags) no longer reaches the scaler: the CRTC
  gives the syncs the way pal_to_ddr wants them. Under DUAL a VPOLARITY mode
  (1440x900, 1280x1024, 1152x864) inverted the scaler's vsync.

## 4. The vertical-blank interrupt

VERTB is the chipset's frame now, not the RTG frame: 50.050 Hz against the
RTG mode's 49.99..50.08 Hz, a beat of one frame every 1..40 s, so a P96
double-buffer flip timed by VERTB would tear on the RTG picture once a beat.
So the CRTC has its own: `IE` set, the frame start sets `pending`, `irq`
drives `minimig.v`'s `ext_int2` (it was tied 0; Paula's INT2 input is a
level, OR'ed with the CIA-A and Gayle), held until `ACK`. In CrtcMode the
driver adds its HardInterrupt to the PORTS chain (CRTC_ISR): it checks
`pending` (INT2 is shared), writes ACK, Causes the SoftInterrupt, and always
returns Z set so the CIA-A and Gayle servers still run. SetInterrupt writes
IE. In the DUAL fallback the VERTB server stays as it was.

An ACK whose write meets a frame start does not eat that frame's interrupt
(the set wins; the write acts once, at its first clock).

`WaitVerticalSync` stays a bare rts by default. Tool type `WAITVSYNC`
(CrtcMode only) makes it poll the status's vblank bit: out of the current
blank, then into the next, each phase bounded at 2^18 reads (tens of ms),
so it returns whatever the raster does. Its safety on the 68040 is not
proven (the VPOSR wait that crashed was never explained); keep it off until
Paul tries it.

## 5. Fallback

- **Run time:** tool type `NOCRTC` on the monitor icon: the driver keeps the
  DUAL path (VERTB server, SetHardware every frame), as before R9. The
  hardware does both: RTG is on when DUAL is set or ON is set; the CRTC's
  raster drives the picture only while ON.
- **Build time:** `localparam RTG_CRTC = 1` in `minimig_virtual_top.v`. 0
  leaves the block out; the window then reads `$8320`, so the driver falls
  back by itself.

## 6. Clock domains and timing

- The CRTC, its registers (akiko's bus, one register stage), the fetch and
  the scaler's input (`pal_to_ddr` `r_pal_hs_dly`) are all clk_114. The
  sync mux replaces a CLK_28 source (Agnus's `hs_reg`) by a clk_114 one.
- Two signals leave clk_114 for CLK_28: `crtc_irq` into Paula (`ext_int2`)
  and `crtc_on` into userio's OSD status. CLK_28 is clk_114 / 4 from the same
  MMCM, phase-aligned, so Vivado times these as synchronous paths, as it does
  for `aud_int` (`ext_int6`) today. No new asynchronous crossing, no
  constraint change.
- Riskiest paths: the `rtg_blank` mux (`crtc_on ? ... : ...`) adds a LUT
  level in front of `rtg_pixel` -> `rtg_pixelctr` / VideoStream's `rdreq`
  (an existing clk_114 path, short); the VGA_HS / VGA_VS mux into
  `r_pal_hs_dly` (one LUT); akiko's read mux gets one more term. The CRTC's
  14-bit compares are carry chains, far inside 8.8 ns.

## 7. Cost

`yosys synth_xilinx` of `rtg_crtc.v`: 100 LUT, 159 FF, 10 CARRY4. Glue (akiko
decode and read mux, the top's blank / vblank / reset / colour / sync muxes):
an estimated 30-40 LUT. About 140 LUT and 160 FF; no block RAM, no DSP.
Not measured in Vivado (no build was run for this branch).

## 8. Tests

- `sim/rtg_crtc/run.sh` (iverilog): the CRTC against all 20 mode lines of
  Picasso96Settings.txt beside `agnus_beamcounter` (PAL): frame period =
  SetCrtc's arithmetic, Height active lines of Width x clocks per pixel,
  hsync / vsync widths; the chipset's vbl_int every 2,266,368 clk_114 and
  DUAL never set throughout; the interrupt protocol. Mutants: the RTL's line
  one clock long (`RTG_CRTC_MUTANT`), and the DUAL path's per-frame beam
  writes (`+dualdriver`): both must fail.
- `sim/hdmi_upsample/crtc_run.sh` (Verilator, tb_crt_frame `+crtc`): the CRTC
  RTL with the top's RTG path copied around it into `pal_to_ddr`: every mode
  (genlock, vsync, the writer's W x H and pixel order, the ring, 1:1 for the
  1280-wide modes), an RTG-to-RTG change 1280x720 -> 640x480 -> back, RTG
  off back to the chipset picture, and the mutant without the sync mux.
- Results: see the commit message and section 9.

## 9. Results (2026-12-19)

**sim/rtg_crtc/run.sh** (iverilog): ALL TESTS PASSED.
- All 20 mode lines `ok`: the frame period is SetCrtc's arithmetic to the
  clock (e.g. 640x480 HiColor 2,266,528, 1280x720 2,265,024, 640x480 CLUT
  1,897,200 clk_114), Height active lines of Width x clocks per pixel, the
  hsync / vsync widths of the mode.
- Interrupt / status `ok`: $C7 signature, pending after a frame start with
  IE, ACK clears it, an ACK on the frame start's clock keeps it, nothing with
  IE off, the vblank bit live.
- Chipset: 79 vbl_int periods of 2,266,368 clk_114 (PAL 312 x 227 CCK)
  while 20 RTG modes ran, 0 wrong, DUAL never set.
- Mutant `RTG_CRTC_MUTANT` (line one clock long): fails all 20 modes.
  Mutant `+dualdriver` (the DUAL path's per-frame beam writes): fails the
  chipset check: DUAL set, 111 of 111 frames not PAL (1,888,768 clk_114).
- Bench fix on the way: Agnus's hpos / vpos have no reset, so in iverilog
  they stayed X and the first run measured no chipset frame at all (and the
  dual mutant "failed" for the wrong reason). The bench now writes VHPOSW /
  VPOSW at start, and run.sh checks each mutant fails for its own reason.

**sim/hdmi_upsample/crtc_run.sh** (Verilator, the CRTC into the scaler):
ALL TESTS PASSED, the 15 untuned modes' failures reported as xfail.
- The 5 tuned modes (m2 640x480, m9 800x600, m10 / m11 1280x720 HiColor /
  CLUT, m19 960x540): HD frames 750 / 751 lines (CEA), 0 vsync faults, the
  writer's W x H the mode's every frame, every coded pixel stored once in
  order (m10 5,068,800 writes, 0 bad), ring lag 2..5 (1280x720), m10 and m11
  1:1 (every pixel, every source line once).
- The untuned modes that fit (m0, m1, m7, m8, m13..m16): genlock holds at
  one length (754, 782, 975, 780, 768, 738, 777 lines: not CEA), the writer
  and pixel checks pass; m7 (975-line frames) fails the ring lag: xfail.
- The modes taller than the HD raster or far off 50 Hz (m3..m6, m12, m17,
  m18): genlock / writer / ring failures, xfail (wrong on HDMI under DUAL as
  well). They need the retune (frames.py --table is the check: every mode
  'ok').
- `sw` (1280x720 -> 640x480 -> 1280x720, SetGC only): each switch settles in
  1..2 HD frames of another length (allowed 3), then steady 750; one or two
  black frames while the writer re-measures; frames 28, 29 1:1; ring lag
  2..5. At ON (from the chipset raster) one HD frame of 1476 lines: the
  restart misses one frame end when the sync source changes (a TV may
  re-lock once; the DUAL path cut a field instead).
- `off`: HD frames 22..25 after ON is cleared are the chipset picture, pixel
  hash identical to `pal` (the CRTC never on); vsync 0 faults in both.
- Mutant `nomux` (chipset syncs with the CRTC picture): fails 2 of 2 checks
  (the writer measures W 3184 H 298, the 1:1 picture).
- Bench fixes: the writer check's CLUT offset is 0 (every P96 mode has 2+
  clk_114 a pixel; the old 1-pixel rule is for the bench's 1-clock CLUT
  raster); `scl_check.py switch` lets black frames of the settled length
  count with the odd ones (within the first four), since the CRTC settles
  the length at once and the writer then holds the picture a frame.

**Regression** (`scaler_run.sh`, `run.sh`: the non-RTG and DUAL paths, the
tb without `+crtc`): both ALL TESTS PASSED, among them rtgsw, sw720 and sw720b
(the DUAL path's switches) under the changed switch check.

**Not checked:** no Vivado build (LUT / FF are yosys numbers, timing not
closed); the driver never ran on a 68040 (assembles clean; SetCrtc's
arithmetic is the benches' formula, not executed m68k code); WAITVSYNC;
the INT2 server under load; the register window must stay cache-inhibited
under the MMU for the status reads (it is chip-register space, as $B80100's
other registers).
