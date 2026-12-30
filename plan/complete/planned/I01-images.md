# I01 Images

1: C01 + B01 + N01-N03.  2: S01`s tasks.  3: A01.  4: G02.  The coordinator builds on the VM (2 or 3 placements), checks the CPU netlist in the four memory modes, and asks Paul before loading.

Trial images 2026-12-30 (C01 + B01 + N01, no new firmware, not for the board): n1a ExtraNetDelay_high WNS +0.027, 49,359 LUTs, 93.3 % slices; n1b AltSpreadLogic_high +0.085, 49,588, 97.2 %; 122.5 block RAMs.
Build with MAX_BRAM=300 (half block RAMs): synthesis estimates 292 of 270 and puts most of crt_post's 18 decode tables into LUTs (m6a 5, n1b 12).  crt_post alone: 1,416 -> 1,014 LUTs for +1.5 block RAMs
with a limit of 40 and 49.  Not yet tried on the whole design: 160 was a mistake, it made things worse.
