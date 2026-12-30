# G01 Test suite for the unchanged Agnus

Paul: "When you touch the agnus, I want to have a verification suite in place to make sure we don't break functionality."  Then the clean-up compared clock by clock, then G02.
Every DMA engine and its slots, beam counter (PAL, NTSC, long and short lines), Copper (WAIT, SKIP, MOVE limits), blitter (all minterms, lines, fill, fmode), bitplanes and sprites in every
FMODE, disk, audio, refresh.  References: UAE, the hardware manual.  Differences between the unchanged Agnus and the references are listed, not repaired.

## Sources (found 2026-12-30)
We write the suite; there is none to take over whole.  What exists outside:
- vAmigaTS (https://github.com/dirkwhoffmann/vAmigaTS, GPL-3.0): small programs on ADFs with pictures of real Amigas, folders Agnus, CIA, Denise, Paula...
  Mostly A500 and A500+; some A1200 pictures; next to them pictures made by the vAmiga emulator, which are not always right.  About 4.3 GB in all (from a third
  party's note): fetch only what is needed.  To be downloaded after Paul's yes; not to be copied into this repository.
- https://github.com/darius600/nanomig-vamigats-regression runs it against NanoMig, a relative of Minimig, in Verilator, every frame compared.
  Read how it does that before writing ours; its licence is not known yet.

Two parts, and the first one is the guard for G02:
1. Old against new Agnus side by side, the same register writes and DMA requests, every output compared on every clock.  Needs no outside reference.
2. The unchanged Agnus against vAmigaTS, UAE and the hardware manual: a list of differences, nothing repaired.  FMODE (AGA) has hardly any outside test: ours.
Programs that time themselves by a 7 MHz 68000 cannot be right with our CPU; use the ones that work from the Copper, or a 68000 model in the bench.

UAE as the reference (Paul's question, 2026-12-30): yes, for part 2.  FS-UAE's core (UAE 3.3.0 in ~/work/fsuae-openaars) already records what every DMA slot of a line does
(`record_dma` in src/custom.cpp: owner, register, address, data, events; src/include/debug.h).  Write that out per frame, run the same program on `sim/kick`'s real
chipset, and compare slot by slot; pictures second.  The newer source in ~/work/amiga/WinUAE decides where the two disagree, a real Amiga's picture (vAmigaTS) above both.
UAE's cycle-exact mode is best for OCS/ECS; its AGA slots are a second opinion, not a proof.

vAmigaTS is here since 2026-12-30: ~/.cache/vamigats/src (commit 119af0ad, 3.7 GB, 2,204 disks; read only, never into this repository).  82 tests set FMODE
(Agnus/Registers/FMODE 29, Agnus/DDF/AGADDF 18, Denise 35), 78 of them with a photo of a real A1200: AGA is covered better than thought above.  151 Agnus folders have
A1200 photos.  `*_ocs.raw/.tiff`, `*_ecs.raw/.tiff` are vAmiga's own output, the JPG/JPEG files are photos of real machines.

## Part 1 is there: `sim/agnus_ab` (2026-12-30)
Old against new, clock by clock; 2407 coverage points, 135 of 135 planted faults found. See its README.

## For Paul: the list of differences
Our Agnus as it is today, against photos of real Amigas and against UAE. Nothing is repaired. The details, with registers and tests, are in "Part 2" below.

### Seven places where our Agnus is wrong

| # | What a program sees | How sure | A repair touches (rtl/minimig) | Risk of the repair for games and demos | Advice |
|---|---|---|---|---|---|
| D1 | AGA only. It asks for more bitplanes than the mode can fetch (more than 4 in hires, more than 2 in super hires, FMODE 0). We show 4 (or 2) and the Copper is slowed down; an A1200 shows none | certain: photo and UAE | agnus_bitplanedma.v, one line (`bpu`) and a small table | low: only such wrong modes change, from a wrong picture to an empty one | repair |
| D2 | AGA only. "Blitter ready" comes 2 colour clocks (0.56 microseconds) earlier than on an A1200 when the blit writes to memory | certain that an A1200 is later (photos of an A500 plus and an A1200 side by side); UAE does as we do | agnus_blitter.v, the end of `busy` | middle: every game that waits for the blitter goes through it, and earlier hurts nobody | leave |
| D3 | A picture that is open down to the very last line is also fetched in line 312, which no monitor shows. 80 memory turns a frame are lost, and the bitplane pointers end one line further | likely: UAE and WinUAE say so, no photo can show it | agnus_bitplanedma.v (`vdiwena`), with `last_line` from agnus_beamcounter.v | low to middle: it touches the end of every full-height picture | leave, or last |
| D4 | It fills with a pattern written straight into the blitter (BLTBDAT) and changes the shift afterwards: the pattern is shifted wrongly | certain: photo and UAE. **Our own doing**, with MiSTer's fix for Contraz Domination | agnus_blitter.v (`bltbhold`): the old line back, and the cause of the Contraz fault kept out in another way | middle: Contraz Domination must be looked at again on the board | repair |
| D5 | ECS and AGA. Start and stop of the bitplane fetch have the same value: we fetch a little piece, a real machine fetches on to the end of the line, and from the next line on from the far left | certain: five photos. UAE is wrong too, in another way. **Our own doing**, with MiSTer's fix for Roots 2.0 | agnus_bitplanedma.v, the `softena` block | middle: Roots 2.0 must be looked at again on the board | repair, with D6 |
| D6 | ECS and AGA. The fetch is stopped and started again 8 colour clocks later in the same line: we start again, a real machine does not | certain for 8 clocks (photo); with 16 or more both start again. UAE is wrong in another way | the same block as D5 | low: such a line makes sense only in a test | with D5 |
| D7 | The Copper changes a bitplane pointer one colour clock before that plane is fetched: we take the new value, a real machine loses it | certain: photo and UAE (drop22); seen in 2 of 21 such programs, the others not run | agnus_bitplanedma.v, the write of the pointers | low: programs made on a real machine avoid that place, because it did not work there | repair is optional |

"Certain" means that a photo of a real machine shows it. No game or demo is known that goes wrong because of D1 to D7.

### Seven places where UAE is wrong and we are right (nothing to do)
U1 a blit that writes nothing to memory ends too early in UAE. U2 the shift of a pattern written twice. U3 the Copper's SKIP at the very place where the beam is (against vAmiga's
picture only, no photo: likely). U4 UAE writes down blitter turns in line drawing in which nothing is moved. U5 the order of the turns inside a filling blit: the end is right in both or in
ours. U6 fetch stop before fetch start: UAE draws the two halves on alternate lines. U7 an OCS Copper that should stop at a forbidden register goes on.

### Not decided
- irqtim15l3: a line drawn with an impossible width (3): ours takes more turns. The test's author says that no real program does it.
- irq4: a Copper list without an end runs into zeros: ours stops after the first word, UAE reads one more. Nothing can be seen.
- A blit in which filling is switched off half way (Absolute Inebriation, MiSTer's fix 1.12, which we do not have): no test program does it.

### What is needed from Paul, and G02
1. Which of D1 to D7 may be repaired? Advice: D1, D4, D5 with D6; D7 if wanted; leave D2 and D3.
2. G02 (8 MB chip RAM) does not depend on the answer: none of the seven touches the width of the addresses. The order that keeps `sim/agnus_ab` useful: **G02 first**, compared with the
   Agnus of today (`G02=1 ./run.sh`: not one difference is allowed below 2 MB); then each repair as its own commit, compared with the Agnus just before it, where the only differences may
   be the ones in its row, and the test program named there run again with `sim/agnus_uae`.

## Part 2: differences between the unchanged Agnus and the references
How: `sim/agnus_uae`, the same program on UAE and on our chipset, slot by slot. Nothing below is repaired. Line and colour clock as UAE counts them. A photo of a real
Amiga decides; the positions in a photo are measured against the test's own ruler (about 11 pixels a colour clock, so 2 colour clocks are easy to tell).

### Ours: the reference is most likely right

| # | What | Registers | Test, photo | Ours | A real Amiga | Software it could touch |
|---|---|---|---|---|---|---|
| D1 | AGA, more planes than the mode has slots for with FMODE 0 | BPLCON0 (BPU 5 to 8 with HIRES, 3 to 8 with SHRES), FMODE 0 | DDF/AGADDF agaddf1 to 8, `agaddf3_A1200.jpeg` | fetches 4 planes (super hires 2), in the Copper's slots too, so the Copper is late | A1200: no bitplane DMA at all, the area stays black; UAE the same | programs that set too many planes by mistake or while they change the mode, on AGA. No title known |
| D2 | the blitter is ready one Copper cycle (2 colour clocks) later on AGA when channel D is used | BLTSIZE, a Copper WAIT with BFD 0; most likely also BBUSY in DMACONR | Blitter/bbusy copbbusy1f, 3, 5, 9f, 13f, `*_A1200.jpeg` against `*_A500_plus.jpeg` | as an A500 plus, on AGA too; FS-UAE the same as ours | A1200: 2 later (line 66 of copbbusy5: $60, ours $5E); A500 plus: exactly ours | Copper lists that chain blits: a hair more free time here than on an A1200, so harmless |
| D3 | bitplane DMA in the last line of a frame when the window is still open | DIWSTOP past line 311 | Blitter/bbusy and bususage, all (DIWSTOP $572C); not visible in the photos | fetches in line 312 | UAE and WinUAE: the vertical blank starts with the last line and shuts the window (A1000: with line 0) | 80 slots a frame more taken from the blitter and the CPU; pointers one line further at the end of the frame, for programs that do not set them again |
| D4 | the value for channel B is shifted at every blitter cycle with the shift of that moment, not once when BLTBDAT is written | BLTBDAT written by the CPU, then BLTCON1 with another shift (channel B off) | Blitter/undocumented/undocumented1, `undocumented1_A1200.JPG`, `undocumented1_A500_ECS.JPG` | $0F0F, not shifted | $00F0 on the A1200, as UAE (the A500 adds bits of the old value, but shifts too). **Our own doing:** commit a9d39cd7 (MiSTer's fix 1.6 for Contraz Domination) brought it in; with the line before it (`bltbdat_wrtn`) the test is the same as UAE in every slot. Both cannot be had with one line: the read of BLTCON1 that 1.6 is about must not reach the register at all | programs that fill with a pattern from BLTBDAT and set the shift for it before, then change BLTCON1. MiSTer has the same fault |
| D5 | DDFSTRT and DDFSTOP with the same value, on ECS and AGA | DDFSTRT = DDFSTOP, any value, 0 too | DDF/DDF doublematch1, reenable1, single1, hwstop1, hwstop2, arosddf4, `*_A1200.JPG` | fetches two units and stops (value 0: nothing) | A1200: such a match starts the fetch when none runs, and it goes on to the hard stop $D8; it ends the fetch when one runs. The start stays set, so the next line begins at $18 by itself. vAmiga's pictures are the same; UAE fetches one unit, also wrong. **Our own doing:** MiSTer's fix 1.8 (Roots 2.0) made the one after another stop; without it the line in which the fetch starts is right | screens that set both to one value, on purpose or before the real values are there (AROS does, the tests are made for it) |
| D6 | DDFSTRT directly after DDFSTOP: a new start while the last unit is still fetched | DDFSTRT, DDFSTOP (start = stop + 8, stop first) | DDF/DDF single4, `single4_A1200.JPG` | the new start is taken, so the line is fetched from $18 to $D8 without a gap | A1200: the new start is lost; every line after the first has only the part from $18 to DDFSTOP. With a gap of 16 or more (single5) the start is taken, on the A1200 and in ours. UAE is wrong too (the two halves in turns, U6) | very little: needs a stop before the start |
| D7 | a bitplane pointer written one colour clock before that plane is fetched | BPLxPTH, BPLxPTL, by the Copper in the middle of a line | Registers/BPLPTR drop22, drop44, `drop22_A1200.jpeg` | the write is taken | A1200 and UAE: the write is lost, the plane goes on with the old pointer (first pair of blocks in drop22: no change at $31, a change at $3D, one Copper cycle later) | Copper lists that change a pointer inside the picture without leaving a gap. Most change it in the border, where nothing differs |

### UAE's error, or only its way to write it down: ours agrees with the photo

| # | What | Test, photo | UAE (3.3.0 in FS-UAE) | Ours |
|---|---|---|---|---|
| U1 | end of a blit without channel D, seen by the Copper | copbbusy0, 2, 4, 6, cputim/invisible10, sblit/sblit0 (no channel at all: UAE ends it five lines early), `*_A1200.jpeg`, `*_A500_plus.jpeg` | 2 to 14 colour clocks too early | as the photo in every line measured |
| U2 | BLTBDAT written twice: the old value for the shift | misc/barrel1, `barrel1_A500_ECS.JPG` | the old value is lost ($00FF) with a fast CPU | $33FF, as the photo |
| U3 | SKIP for the very place where the Copper is | Copper/Skip/copskip1 (no photo; vAmiga's picture) | does not skip | skips, as vAmiga |
| U4 | line drawing without channel C | copbbusy9l, 13l | writes down slots in which nothing is moved | keeps them free; the end of the blit is at the same place |
| U5 | place of the D cycles in fill mode | copbbusy1f, 5f, 9f, 13f, irqtim1f | the D cycle directly after the source | one or two colour clocks later; the end is the same or 2 earlier, and on an A500 plus the photo has ours |
| U6 | DDFSTOP before DDFSTRT, so that the fetch goes on over the end of the line | DDF/DDF hwstop2, single5, `*_A1200.JPG` | the two halves in turns, one a line | both halves in every line, as the photo |
| U7 | Copper writing register $000 with the danger bit set, OCS | Copper/halt/halt4, `halt4_A500_OCS.JPG` | goes on (the second bar) | stops, one bar, as the photo |

### Counts (2026-12-30, 21:20)
All 655 test programs under `Agnus/` that have a disk ran on UAE (one, diwvmras, has another kind of boot block). 476 of them give the same record with
another CPU and can be compared; 178 count CPU clocks and are left out. **57 are compared so far**
(and bususage1, which counts CPU clocks and should not have been): 19 are the same in every slot, 8 differ only in line 312 (D3), 30 in something else:

| Program | Cause |
|---|---|
| agaddf1 to 8 | D1 |
| undocumented1 | D4 |
| doublematch1, reenable1, hwstop1, arosddf4 | D5 |
| hwstop2 | D5 and U6 |
| copbbusy0, 2, 4, 6 (D3 too), invisible10 | U1 |
| barrel1 | U2 |
| copskip1 | U3 |
| copbbusy9l, 13l (D3 too) | U4 |
| copbbusy1f, 5f, 9f, 13f (D3 too), irqtim1f | U5 |
| diwv13 | none: the program never sets the bitplane pointers, so the addresses depend on the number of frames since the start; the slots are the same |
| irqtim15l3 | open: a line drawn with width 3 in BLTSIZE; ours takes more slots. The test's own README says that no real program does this |

### MiSTer's fixes for Agnus (findings/aga-chipset/mister-fixes.md), checked against UAE and the photos

| Fix | In our tree | Result |
|---|---|---|
| 1.6 BLTBDAT (Contraz Domination) | yes | brings D4 |
| 1.8 DDFSTRT = DDFSTOP (Roots 2.0) | yes | not what a real A1200 does, D5 |
| 1.9 modulo written in the line | yes | bplmod1, 5 and 6: every slot and address as UAE |
| 1.12 blitter stops when fill is switched off during a blit (Absolute Inebriation) | no | **not covered**: no vAmigaTS program does it; UAE's source has the case |
| 1.13, 1.14 VHPOSR, VPOSR | yes | sim/agnus_uae/vhposr.sv: 157,766 colour clocks as UAE's rule; without either fix it fails |
| 2.2 other slot grid (#232) | no | not needed: one fixed distance of 5 colour clocks between our counter and UAE's fits every program compared |
