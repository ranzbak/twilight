# B02 Scaler: some mode changes never recover

Found by B01's critic, old and new RTL alike.  After some switches the restart settles inside the picture and the sequencer accepts the geometry it measures there.
- 800x600 to 1280x720 60 Hz (757 lines): H is measured as 719, about 470 of 719 rows stay wrong until the next switch; 1 of 19 settled switches into this mode.
- Also 960x502 in 837 lines, and 525 lines at 31 kHz with VPOS -106.
Likely cause, read and not proven: the restart line held samples.  Prove it, then reject such a geometry and restart again.
