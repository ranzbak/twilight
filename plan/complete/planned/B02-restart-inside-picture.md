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

Known limits, better than before but not right: a picture that leaves less than about 2 % of the field blank (512x1214 in 1220 lines, 816x1115 in 1121, 640x754 without any blank line)
has 4 to 13 of 720 rows wrong (before: 265 to 352), because it begins before the restart.
