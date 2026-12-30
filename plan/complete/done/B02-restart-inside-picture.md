# B02 Scaler: some mode changes never recover

Found by B01's critic, old and new RTL alike.  After some switches the restart settles inside the picture and the sequencer accepts the geometry it measures there.
- 800x600 to 1280x720 60 Hz (757 lines): H is measured as 719, about 470 of 719 rows stay wrong until the next switch; 1 of 19 settled switches into this mode.
- Also 960x502 in 837 lines, and 525 lines at 31 kHz with VPOS -106.
Likely cause, read and not proven: the restart line held samples.  Prove it, then reject such a geometry and restart again.

## Result (2026-12-30)

Cause (traced, 800x600 to 1280x720): RTG's first line TOP and its lines H were counted from the restart itself.
A restart inside the picture, which a mode change can give, therefore measures TOP 0 and an H of its own making, the next move L follows from that,
and L either runs to its clamp of 100, where "the geometry holds" is true (a wrong picture for good), or goes back and forth for ever (a black picture, for example 1280x720 to 320x256).
Of 64 random switches 12 never recovered.
Second cause: a mode that needs a move of more than 100 lines (960x502 in 837 lines, 525 lines at 31 kHz with VPOS -106 or 100) got 100, and that was accepted.
The firmware's own VPOS limit is 64, so the 31 kHz case cannot be reached from the OSD.

Fix (`pal_to_hd_upsample.sv`, "The picture's place"): H is the run of lines with samples between two blank ones, TOP its first line counted from the real vsync, whatever the restart does.
A field without a blank line is one picture.  The move has 11 bits and no clamp.  Rejecting a geometry and restarting again was not used: it would loop for a picture without blank lines.
The chipset at 15 kHz does not use any of this.

Check: `scaler_run.sh rtgsw320` (640x480 to 1280x720 to 320x256) fails with the RTL before, passes now.

Known limit, better than before but not right: a picture whose first line comes before the restart has its first 4 to 13 of 720 rows wrong (before: 265 to 352 wrong, or black).
That needs very little blanking, and few lines of it after the vsync: 834x322 in 336 lines with 3 lines after the vsync (TOP 3, move -8), 512x1214 in 1220, 816x1115 in 1121, 640x754 without any.
The table of line places is numbered from the restart, so these rows are looked up a frame late; not repaired, it would cost LUTs.

LUT cells (yosys, the scaler alone), before and after: 2591 -> 2560; -nowidelut 2579 -> 2462; -abc9 2098 -> 2071; -nodsp 5577 -> 5608.
Random switches (12 seeds of the critic's bench): 101 settled pictures the same, of 11 that were wrong or black before 9 are right now and 2 (834x322, the same mode twice) have the 13 wrong rows above; none worse.

The whole set on the VM (107 legs, RTL of 426cb455 against 0a782610): 103 legs have pictures and were compared frame by frame, 99 are the same; the other four (`seqcons`, `tables`, `unitlin`, `natmodel`) only calculate, and pass.
- `off`, `sw`: one frame at the switch differs.
- `rtgvsin`: frames 2 to 4 after the start; the new RTL shows the settled picture from frame 4, the old one from 5.  The settled pictures are the same.
- `rtgsw320`: the case repaired.
- `rtgsw`, `sw720`, `sw720b` show the same picture although TOP now comes from the new place (14 for 13, 17 for 13): the old restart found its way there.  The stuck 1280x720 picture is proven by the random switches only (seed 322: 470 rows wrong, now 0), not by a leg of the set.
Only `rtgsw320` with the old RTL, and the five crtc legs below with both, fail.

## Beside it: 256 colours at 75.62 and 113.44 MHz (the five crtc legs m6, m7, m14, m19, m20)

It is the card's RTL, not the bench's copy of it.  `sim/eaga/run.sh`'s cut of `minimig_virtual_top.v`, run with those modes and a picture whose byte at x is x, gives where the scaler samples:

| Modes | Clocks a pixel | Sampled | EAGA = 0 and 1 |
|---|---:|---|---|
| 1440x900, 1280x1024 | 1 | black, 0, 1, 2, 3 | every pixel one to the right, the last one lost |
| 1280x800, 1344x768, 1152x864 | 1.5 | 0, 0, 2, 2, 4, 4 | half the pixels lost |
| 1024x768, 800x600 | 2, 3 | 0, 1, 2, 3 | right |

Cause: the palette's register (`akiko.vhd`, `clut_rgb`) brings the colour one clock later than in the 16-bit modes, `VGA_PIXEL` does not know that.
From two clocks a pixel on the sample still falls inside the pixel.

Proposal, not applied (`minimig_virtual_top.v`, one flip-flop and about one LUT): the strobe of the 256-colour modes a clock later.

    reg rtg_clut_stb;   // 256 colours: the palette's register comes one clock later
    always @(posedge CLK_114) rtg_clut_stb <= rtg_pixel_d | rtg_clut_pixel;
    assign VGA_PIXEL=rtg_ena ? (rtg_clut ? rtg_clut_stb : rtg_pixel_d) : vga_strobe;

In the same run all seven modes are then right, with EAGA = 0 and 1.  The 16-bit and 32-bit modes keep their strobe.  Two things change on the screen: the three modes get their full detail, and 1440x900 and 1280x1024 move one pixel left.
Not looked at: the mouse sprite in these five modes; other boards that take `VGA_PIXEL` for their dither.  With it `tb_crt_frame.v`'s copy, `rtg720c` and the expectations below change too.

Until then `crtc_run.sh` expects what the card gives (`+wrdx=1`, `+wrdup=1`), and two planted faults (`dx2`, `dup0`) must fail.  The 1:1 check of the 1280-wide modes is for 1280x720 only: 800 and 1024 lines are scaled down and never could pass it.

### Done on branch `cc-clut` (2026-12-30), to be merged when Paul agrees

The strobe as proposed.  Changed on the screen: 1280x800, 1344x768 and 1152x864 get all their pixels, 1440x900 and 1280x1024 move one pixel left; the last column is no longer lost.
- Every other output is the same: `BASE=e02a85a4 STROBE=1 sim/eaga/run.sh zero` finds one difference of 84, `VGA_PIXEL`; with that left out in 256 colours only, nothing differs, for EAGA = 0 and 1.
  So 15, 16, 24 and 32 bit, the colours, blanks and DDR3 requests are proven unchanged.
- `sim/eaga/run.sh strobe` (new): the 40 different rasters of the P96 modes in 8, 16 and 32 bit, EAGA = 0 and 1, read where the scaler samples: each pixel once and in order, none lost at the row's ends, black on every clock outside, the mouse sprite on exactly its pixels (left edge, right edge, over the top).
  Planted faults found: `early` (the old strobe), `sprite` (the sprite counts with the late strobe), `blank` (a colour one clock into the blank).
- The sprite does not take `VGA_PIXEL`: it keeps counting with the undelayed strobe and is laid over the picture before the scaler samples it, so it was on the right pixel before too.  `sim/rtg_sprite` has the 1.5-clock case now (`cl15`).
- Through the scaler: `crtc_run.sh pN` compares the HDMI picture of every 256-colour mode with the model, `m13` (1280x720) 1:1; the offset is 0 everywhere.  `dx2`, `dup0`, and `stb1`, `stb15` (the old strobe) must fail.
- Cost: one flip-flop, about one LUT (yosys, the scan-out's own logic: 101 -> 100 with EAGA = 0, 72 -> 73 with EAGA = 1).

HD column 0 is black in every mode, as before (`signal_generator.sv`).  `minimig_mist_top.v` has its own copy of the old strobe, not changed.
