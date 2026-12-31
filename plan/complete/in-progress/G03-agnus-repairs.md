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

2026-12-31, branch `cc-g03`. One commit a repair; each can be reverted alone.

| Repair | Commit | What it is now | LUTs, FFs (yosys, module alone) |
|---|---|---|---|
| D1 | 24e69945 | `bpu_over`: the raw plane number of BPLCON0 against 2 (super hires, FMODE 0) or 4 (hires FMODE 0, super hires FMODE 1 and 2); over it, no bitplane DMA | bitplanedma 264 to 274, FFs the same |
| D4 | 4cddb2c6 | `bltbhold` is loaded when BLTBDAT is written; the line texture goes in only while a line is drawn (`blt_state[4]`), not while LINE is set | blitter 508 to 518, FFs 263 to 257 |
| D5, D6 | a5ef6349 | `softena` is a latch that stays over the end of the line, `softrun` is the fetch; ECS and AGA only | bitplanedma 274 to 278, FFs the same |

Decisions:
- D4 is simpler than the proposal above: no register of its own for the texture. After a line the hold keeps the texture, as in UAE.
- D6's lost start counts with FMODE 0 only. With FMODE 1 to 3 a unit is 16 or 32 colour clocks long and may still run at the end of the line, so the same rule could take the start of
  a normal overscan picture away; there is no photo. Those modes stay as they were (`shortcut:` in the source).
- `harddis` (programmable beam) with start = stop: no photo either, not looked into.

## Result

**Against the photos** (state and writes of one frame from UAE, played on our Agnus and Denise with the replay of `sim/denise_uae`, before and after; 300 programs of vAmigaTS' DDF,
DIW, Registers and Blitter folders). 249 have the same slots and the same picture as before. The other 51, all in the rows of D1, D5 and D6:

| | Before | Now |
|---|---|---|
| D1: `agaddf1` to `14` and `16` to `18`, `drop51` to `55`, `61` to `66`, `dropcpu61` to `66`, `fmode00` | other slots than UAE, the Copper too late | the Copper in every slot as in UAE, and the bitplanes too, except `drop52` to `54`, `63`, `64`, where D7 is what is left |
| D5, D6: `single1`, `2`, `4`, `hwstop1`, `2`, `4` to `8`, `reenable1`, `arosddf4`, `oldhwstop3`, `4` | not the A1200's photo | the A1200's photo, seen next to each other. `oldhwstop3` and `4` get the right colour blocks below, which count the words fetched |
| `doublematch1` | | the edges are those of the photo; the pattern inside is not (the photo's program had other data in memory) |
| `hwstop3` (ECS) | other slots than UAE | as UAE |

D4 on the whole chipset (`sim/agnus_uae`, `undocumented1`): $0F0F before, $00F0 now, as the A1200's photo; all 1000 slots as in UAE. `single1` and `single2` on the whole chipset: the same bitplane slots as in the replay.
G01's own two-state model gives the same slots in 6 of 7 programs; in `single4` it starts at $18 instead of $20 in four lines, left of the picture.

**G04's Denise programs** (all 602 records of `sim/denise_uae`): 534 the same picture and slots as before; 68 differ, the D1 list of G04 (`block*`, `invplanes1`, `invprio*`, `modes*`, `shres*`, and on
ECS `killehb*`, `ham8hires*`, `bplam4` to `9`). Each of the 68 is nearer to UAE's picture than before, none further away. The photos were not laid beside these again; G04 did that for D1.

**`sim/agnus_ab`**: PASS on seeds 1 and 2 with the option for 8 MB on and off, and six seeds with 600 random tests. Every output on every clock is that of the Agnus before, plus the three rules. Without the rules
the first difference comes in a test in which a repair counts. Planted faults: 19 of 19 (repairs), 133 of 133, 28 of 28. `sim/agnus_uae/repairs.sv`: 165 of 392 checks wrong before, 115 with D1, 111 with D4 too, none now (393).

**Contraz "Domination"** (not on this PC): the pattern in BLTBDAT has to live through a read of BLTCON1, before a blit and inside one. `repairs.sv` does both: right now, wrong with MiSTer's older line, and
the line we had was still wrong for a moment when the read comes inside a blit.
Our 68040 and 68080 do not read for CLR.W, so on the board the fault can come only from a program that reads on purpose.
To look at: the filled and patterned areas must be whole, no solid blocks or stripes in them. To switch off: revert 4cddb2c6.

**Sanity "Roots 2.0"**: it is on this PC, and one frame of the part was taken from FS-UAE (A1200) and played on our Agnus and Denise. The picture before and after the repair is the same in every dot.
The demo builds the picture from sprites whose colours the Copper changes, and sets DDFSTRT = DDFSTOP = $28 in every line, one plane, only so that Denise shows sprites. We fetched the units $28 and $30, now
$18, $20 and $28 in each line, all left of the picture. With the fault of before MiSTer's fix (on to $D8) the test does see it: the picture is full of fine black dots.
To look at: the part with the turning, zooming coarse picture of red apples, about two to three minutes after the start: smooth coloured blocks, no fine black dots or stripes in them, nothing to the left or right. To switch off: revert a5ef6349.

**D9** (sprites, `agnus.v`, `dma_spr`; not built): it touches none of these lines and costs one register and a handful of LUTs. But it reads `dma_bpl`, and D5 fetches from $18 on in the lines after a start = stop,
which would take sprites 1 to 7 away there. Roots 2.0 has its sprite DMA on only in lines 0 to 28, its window opens in line 41, so it is not hit.

**Not checked**: the board; a build (timing); the photos of an A500 for D5 and D6 one by one; FMODE 1 to 3 and `harddis` with D6.
