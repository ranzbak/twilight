# A02 Interrupt vector 20 for Natty's channels 4-15 (AP68080)

From A01 (`doc/natty.md`, "Interrupts of channels 4-15"): a V4 program (The Arniex 0.7) puts its handler in vector 20, `VBR + $50`; the level is not known, 4 is our guess.  The core takes autovectors only.
One input beside `ipl_n`, "this level 4 is vector 20", used where the vector is made (`ap68080_commit.sv`, near line 387); about 5 LUTs, default tied off = unchanged core (prove it).
After S04 (same repository, one core change at a time).  Test: both sources at level 4 at once, Paula's first; SR mask 4 and above; the input falling away before the interrupt is taken; STOP.

## Merged (2026-12-31)
Core main 6519121 (cc-a02 7f8eb62), superproject cc-a02 3d0d5f88; `lib/AP68080` points at that core now, which has `chip8m` and `ipl_v20` too.  The critic found no fault in the hardware (160,000 rounds of the interrupt logic, 711 core runs equal); the gaps in the tests (F2, F3, F4, F6) are closed.
