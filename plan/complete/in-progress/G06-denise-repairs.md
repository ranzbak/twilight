# G06 Repairs in Denise

**Paul's yes, 2026-12-31 ("go 1,2,3"): groups 1 and 2; group 3 (L2) and the Agnus points D7, D9, D10, D12 not.** Before that: **waited for Paul's yes** (his word, 2026-12-31: first the list, then repairs).  The list, with photos, causes and trial repairs: `../done/G04-denise.md`; bench `sim/denise_uae`.

Advice, one commit each, in this order:
1. L1 (pieces of sprites missing between two playfields), L3 (sprite data one word early, MiSTer's Hybris fix), L4, L15, L16 (ECS setting), L5 (old DIWHIGH bit), L6 (garbage while the palette is read back, our own doing).
2. L7 with L8 (window 2 dots early, BPLAM in the border), L9 (collisions in the border), L10 for AGA.
3. L2 (AGA scroll with wide fetch, scroll changed inside a line) as a task of its own: every picture goes through it.
Left: L11, L13, L14, the window half of L12, L10 for ECS.  In Agnus: D9, D10, and D12 with D7 if Paul says so (G03's bench).  D12 (found 2026-12-31, `../done/G01-agnus-suite.md`): the Copper opens the picture in the middle of its first line and we fetch 4 colour clocks too early, the picture then stands 16 pixels too far left; the cause is known, the first trial repair breaks diwv12, which is the check for it.

Gate for each: the programs of its row become as the photo, no other picture of the 302 gets worse, a planted fault is seen, size and timing in an image.
On the board: Hybris, Lemmings, Nexus 7, Rotor, Archon, Shadow of the Beast (two playfields), Workbench.
