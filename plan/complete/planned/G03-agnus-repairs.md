# G03 Repairs in Agnus: D1, D4, D5 with D6

Paul, 2026-12-31, after seeing the list in `done/G01-agnus-suite.md`: "I'm okay with that 8mb first, after that repairs".  So **after G02's task 6 is merged**.  D2 and D3 stay as they are; D7 is
optional and needs another word from Paul; D8 stays (corrected on 2026-12-31: our timing is right there, the first reading of its photo was wrong).

- One commit for each: D1; D4; D5 with D6.  Each compared with the Agnus just before it in `sim/agnus_ab`: differences only where its row in the list says so.
- The vAmigaTS program named in the row runs again in `sim/agnus_uae` and against the photo.
- D4 came in with MiSTer's fix for Contraz Domination (a9d39cd7), D5 with the one for Roots 2.0 (d26e476a): find out what each demo needed, keep that, and have both looked at on the board.

## The photos, read a second time (2026-12-31, by someone who did not write the list)

All rows hold (D7 too), measured with the photo's own rulers.  Crops and scripts: `~/.cache/g03photo`.  What the repair has to do is not always what the row suggests:

- **D1**: no plane at all from 5 planes in hires, 3 in super hires (black, not the picture with 4 planes), on A1200, ECS and OCS.  Super hires with FMODE 1 has the same limit at 4 (`agaddf11` to `14`, A1200); ours was never run there.
  Trap: without AGA `bpu` turns 7 into 4 for low resolution, but hires with 7 must still give nothing, so the check takes the raw value.  That the memory slots are free too is known from UAE only.
- **D4**: BLTBDAT is shifted when it is written: the A1200 shows $00F0 (stripes at pixels 8 to 12), ECS $A0F0 (a rest of the old word).  One program shows it (`undocumented1`).
  **Contraz Domination** (a9d39cd7) does CLR.W BLTCON1; a 68000 reads first, `gary.v:117` puts $FFFF on the bus, LINE is 1 for a moment and the line branch overwrites `bltbhold`.  The old line alone brings that fault back.
  Proposal: the line texture gets a register of its own, chosen when `line` is set; `bltbhold` is loaded only through `bltbdat_wrtn`, also while LINE is set.
- **D5 and D6 are one rule**: a latch, set by the start, stays over the line end; "running" begins with the start, or at $18 with the latch set, and ends with stop or hard stop.  A start 0 to 8 colour clocks after a stop, while the
  fetch still runs, sets only the latch.  So with start = stop = S: first line from S to the right end, every later line from the left edge to S; the lines do **not** alternate.
  The experimental line `softena <= ~ddfrun` in cc-g01's build folder is wrong.  Checks: `single1`, `hwstop1` (S = 0, $18, $80, $FF), `reenable1` line $48 (five edges), `single2` (stops $78 to $88, start $80), `single4`, `single5`.
  With FMODE 1 to 3 no photo exists: there the 8 may be 16 or 32.
  **Roots 2.0** (d26e476a) needs that the fetch does not run to the hard stop in every line.  Its message says "ECS and AGA stop after one unit"; the photos say otherwise.  With the rule above it gets another picture than now.
- Both demos must be looked at on the board; neither is on this PC.

## Progress

## Result
