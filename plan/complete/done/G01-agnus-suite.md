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

### Nine places where our Agnus is wrong
(D9 to D11 are in G04's list, `G04-denise.md`. D1, D4, D5 and D6 are repaired on cc-g03, not merged yet.)

| # | What a program sees | How sure | A repair touches (rtl/minimig) | Risk of the repair for games and demos | Advice |
|---|---|---|---|---|---|
| D1 | It asks for more bitplanes than the mode can fetch (more than 4 in hires, more than 2 in super hires; more than 4 in super hires with FMODE 1). We show 4 (or 2) and the Copper is slowed down; an A1200 shows none | certain: photos of an A1200, and of an ECS A500 for hires (`modes0`) | agnus_bitplanedma.v, one line (`bpu`) and a small table | low: only such wrong modes change, from a wrong picture to an empty one | repair |
| D2 | AGA only. "Blitter ready" comes 2 colour clocks (0.56 microseconds) earlier than on an A1200 when the blit writes to memory | certain that an A1200 is later (photos of an A500 plus and an A1200 side by side); UAE does as we do | agnus_blitter.v, the end of `busy` | middle: every game that waits for the blitter goes through it, and earlier hurts nobody | leave |
| D3 | A picture that is open down to the very last line is also fetched in line 312, which no monitor shows. 80 memory turns a frame are lost, and the bitplane pointers end one line further | likely: UAE and WinUAE say so, no photo can show it | agnus_bitplanedma.v (`vdiwena`), with `last_line` from agnus_beamcounter.v | low to middle: it touches the end of every full-height picture | leave, or last |
| D4 | It fills with a pattern written straight into the blitter (BLTBDAT) and changes the shift afterwards: the pattern is shifted wrongly | certain: photo and UAE. **Our own doing**, with MiSTer's fix for Contraz Domination | agnus_blitter.v (`bltbhold`): the old line back, and the cause of the Contraz fault kept out in another way | middle: Contraz Domination must be looked at again on the board | repair |
| D5 | ECS and AGA. Start and stop of the bitplane fetch have the same value: we fetch a little piece, a real machine fetches on to the end of the line, and from the next line on from the far left | certain: five photos. UAE is wrong too, in another way. **Our own doing**, with MiSTer's fix for Roots 2.0 | agnus_bitplanedma.v, the `softena` block | middle: Roots 2.0 must be looked at again on the board | repair, with D6 |
| D6 | ECS and AGA. The fetch is stopped and started again 8 colour clocks later in the same line: we start again, a real machine does not | certain for 8 clocks (photo); with 16 or more both start again. UAE is wrong in another way | the same block as D5 | low: such a line makes sense only in a test | with D5 |
| D7 | The Copper changes a bitplane pointer one colour clock before that plane is fetched: we take the new value, a real machine loses it | certain: photos of an A1200 (drop22) and of an ECS A500 (bplptr4), and UAE. All 13 programs of the Copper that do it follow this one rule, without exception | agnus_bitplanedma.v, the write of the pointers | low: programs made on a real machine avoid that place, because it did not work there | repair is optional |
| D8 | ECS. Bitplane DMA is switched off and on again within one line (DMACON): a real A500 with ECS fetches only one or two words more after that and then stops for the rest of the line; we go on to the end | certain for ECS: every line of the photo read out word by word; UAE and vAmiga do as we do. Shutting and opening the vertical window in one line does the same (`diwvert1`). What an A1200 does is not known | agnus_bitplanedma.v | middle, for nothing known to gain | leave |
| D12 | ECS and AGA. The Copper opens the picture (DIWSTRT) in the middle of the very line in which it is to begin: we start to fetch 4 colour clocks too early, often one word too many, and then the whole picture below stands 16 pixels too far left | certain: photos of an A1200 (diwv9, diwv15) and of an ECS A500 (diwv15), and UAE. An OCS machine is one word further left than those: look at it on its own | agnus_bitplanedma.v, where `vdiwena` starts `ddfrun`: a delay as DMACON's bit has it already; tried in a copy: the cause is right, the sketch is not finished (see Part 2) | low: only lines in which the window opens after DDFSTRT | repair, with D7 |

"Certain" means that a photo of a real machine shows it. No game or demo is known that goes wrong because of D1 to D8 or D12.

### Nine places where UAE is wrong and we are right (nothing to do)
U1 a blit that writes nothing to memory ends too early in UAE. U2 the shift of a pattern written twice. U3 the Copper's SKIP at the very place where the beam is (against vAmiga's
picture only, no photo: likely). U4 UAE writes down blitter turns in line drawing in which nothing is moved. U5 the order of the turns inside a filling blit: the end is right in both or in
ours. U6 fetch stop before fetch start: UAE draws the two halves on alternate lines. U7 an OCS Copper that should stop at a forbidden register goes on.
U8 bitplane DMA switched in the middle of a line: UAE is 1 to 2 colour clocks early, ours is exactly as the photos. (The first version of this list had that the wrong way round, as our fault.)  U9 DDFSTOP written just before the place where it stops: UAE still obeys a write that comes one Copper step (2 colour clocks) too late; ours is as the photos.

### Not decided
- irqtim15l3: a line drawn with an impossible width (3): ours takes more turns. The test's author says that no real program does it.
- irq4: a Copper list without an end runs into zeros: ours stops after the first word, UAE reads one more. Nothing can be seen.
- bltspr1, bltspr2: sprite DMA switched off (DMACON) in a line in which the blitter wants every free turn. The first sprite in the photos (ECS and OCS) is neither ours nor UAE's; the end of the blit is ours.
  Without a blitter (sprdiscop1 to 3) ours and UAE are the same in every slot.
- A blit in which filling is switched off half way (Absolute Inebriation, MiSTer's fix 1.12, which we do not have): no test program does it.

### What is needed from Paul, and G02
1. Which of D1 to D8 may be repaired? Advice: D1, D4, D5 with D6 (done on cc-g03); D12 and D7 if wanted; leave D2, D3 and D8.
2. G02 (8 MB chip RAM) does not depend on the answer: none of the nine touches the width of the addresses. The order that keeps `sim/agnus_ab` useful: **G02 first**, compared with the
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
| D8 | bitplane DMA switched off and on again inside a line, ECS | DMACON bit 8 (BPLEN), by the Copper | Registers/DMACON reenable2, `reenable2_A500_ECS.JPG` | fetches to DDFSTOP after the second write | ECS: one or two units after the second write, then nothing more in this line; the pointers in all lines below agree with that. The test's README describes it ("early termination"); on OCS the line goes on. UAE and vAmiga do not have it | programs that switch the bitplanes off and on again inside a line, on ECS |
| D12 | the vertical window opened by the Copper in the line itself, after the fetch window has begun; ECS and AGA | DIWSTRT with this line as its start, written behind DDFSTRT | DIW/DIWV diwv9, 13, 14, 15, onoff1, DIW/OLDDIW diwvert1; `diwv9_A1200.JPG`, `diwv15_A1200.JPG`, `diwv15_A500_ECS.JPG` | first fetch 5 colour clocks after the write (write $8A, fetch $8F), so in diwv9 and 15 one word more in that line, and all pointers are one word further for the rest of the picture | 9 after the write ($93), as UAE; in diwv15 the bars stand 16 pixels further right than ours. Written at $14, just before the start at $18, the fetch begins as always at $1B (diwv12, both machines); at $16 at $1F, at $18 at $21 (diwv13, 14; ours $1B and $1D). A sketch in a copy (`vdiwena` two steps of 2 colour clocks late before it starts `ddfrun`, as `dmaena_delayed`) makes diwv9 and 15 the same as UAE in every slot and starts 13 and 14 right, but spoils diwv12 (first fetch $1D). So a repair has to let a window that is open by $14 through at once; diwv12 is its counter-check. Of the 300 programs the sketch changes diwv9, 12 to 15, onoff1 and diwvert1 only | Copper lists that open the window in the line where the picture starts, or split the screen that way |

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
| U8 | bitplane DMA switched off, or on for the first time, inside a line: which fetch is the first and the last | Registers/DMACON reenable2, oldDMACON bplen0b, bplon2h, `*_A500_ECS.JPG` | off: a fetch 3 colour clocks after the write is gone already; on: a fetch 4 after the write is there | off: the fetch 3 after the write still comes, the one 5 after it does not; on: 5 after it is the first. Both as the photos, word by word in reenable2 and bplon2h |
| U9 | DDFSTOP written just before the place where the fetch would stop | DDF/DDFTIM ddftimcop5, 6, 8, `*_A500_ECS.JPG` | obeys a write one Copper step (2 colour clocks) later than a real machine does: 2, 3 and 5 short lines | 1, 2 and 4 short lines, as the photos |

### Counts (2026-12-31)
655 test programs under `Agnus/` have a disk, and all of them went to UAE. 178 count CPU clocks (another CPU gives another record) and are left out; 19 of Registers/VPOS do not start with
our loader (they want a font; `vhposr.sv` checks those registers instead); one has another kind of boot block (diwvmras). That leaves 457.

**90 of the 457 were compared on the whole chipset by the evening of 2026-12-30**, at least one from every folder except Blitter/bltint. 33 are the same in every slot, 12 differ only in line 312 (D3), 45 in something else:

| Program | Whose | Cause |
|---|---|---|
| agaddf1 to 8, agaddf16, drop51 | Agnus | D1 |
| undocumented1 | Agnus | D4 |
| doublematch1, reenable1, single1, hwstop1, arosddf4 | Agnus | D5 |
| hwstop2 | both | D5 and U6 |
| single4 | Agnus | D6 |
| drop22, drop44 | Agnus | D7 |
| reenable2 | both | D8 and U8 |
| bplen0b, bplon2h | UAE | U8 |
| copbbusy0, 2, 4, 6 (D3 too), invisible10, sblit0 | UAE | U1 |
| barrel1 | UAE | U2 |
| copskip1 | UAE | U3 |
| copbbusy9l, 13l (D3 too) | UAE | U4 |
| copbbusy1f, 5f, 9f, 13f (D3 too), irqtim1f | UAE | U5 |
| single5 | UAE | U6 |
| halt4 | UAE | U7 |
| diwv13 | Agnus | D12 (the first list called it the bench's; the upper half of the addresses is) |
| bltspr1 | not decided | see the list for Paul (the first list called it the bench's; with UAE's own pointers it still differs) |
| lc3 | the bench | the CPU switches the Copper on after waiting for a line: it depends on the CPU after all |
| irqtim15l3, irq4 | not decided | see the list for Paul |

D2 is not in this table: UAE does as we do there, only the photos show it.
**Not run: 367.** 7 of them are bltint1 to 7: the first one crashed, because its interrupt uses register A3 while the main loop has something else in it when the
CPU is fast; the others were not tried. The other 360 can be run at any time, about 4 minutes
each: `cd sim/agnus_uae; ./list.sh ~/.cache/vamigats/src/Agnus > build/list.txt; ./all.sh build/list.txt; ./all.sh sum build/list.txt` (what is there already is not run again).

### The night of 2026-12-31: 300 programs, and four questions of the second reader

**How.** G03 had UAE's state and writes of one frame of 300 programs (`sim/denise_uae`: DDF, DIW, Registers and Blitter). They were played on the Agnus of core-complete *before* G03's
repairs (56db71de), and every slot compared with UAE. That takes a second a program instead of five minutes, and it covers the whole night list: 31 of FMODE, 36 of DMACON, 18 of `drop`.
`sim/agnus_uae` (the whole chipset with our CPU) gave the same numbers in the 13 programs run both ways tonight: bscan2a to d, fmode00, fmode01a, agaddf11 to 14, single2, diwv9, diwv15.

| Programs | Same as UAE | Different |
|---|---|---|
| FMODE: fmode00 to 11o, bscan2a to d (33) | 32, every slot and address, all wide fetches among them | fmode00: D1 (hires with 5 to 8 planes; the photo is black there) |
| DMACON and oldDMACON, by the Copper | sprdiscop, sprenacop, resmod, bpumod, bplon1 to 4 | bploncop1 to 4, bplon1h, 3h, 4h, bplen0 to 5, oldbplen1 to 5, reenable3: U8, the photos of bploncop1 to 4 agree with ours line by line. bpoffbug1: D8, a second program that shows it. bltspr1, 2: not decided, see the list for Paul |
| BPLPTR: drop and bplptr | | drop11 to 44, 52 to 54, 63, 64, bplptr4 to 6: D7 (always the pointer written one colour clock before its fetch); drop51 to 66 D1 too |
| DDF | arosddf, ddf, shift and the like | hwstop, single, reenable1, doublematch1, arosddf4, oldhwstop3, 4: D5, D6 and U6; oldhwstop2: U6; agaddf: D1 |
| DDFTIM | ddftimcop1 to 4, 9 | ddftimcop5, 6, 8: U9. The photos have 1, 2 and 4 short lines, as ours; UAE 2, 3 and 5 |
| DIW | | diwv9, 13 to 15, onoff1, diwvert1: **D12, new**. diwv7, 8, diw4, 7: D3 |
| Programs in which the CPU writes (bploncpu, ddftimcpu, bplmod2 to 4, sprdiscpu, sprenacpu) | | not decided: UAE's record gives the CPU's write to one colour clock only, and the photos have a 68000's timing |
| Blitter (bsh, channels, fill, line, mask, start, combined, undocumented1) | | says nothing: their blits begin before the frame that is played. They need `sim/agnus_uae` |

**1. D1.** agaddf11 to 14 (super hires, FMODE 1): ours shows 4 planes in the lines with 5 to 8 (256 to 295), a real A1200 and UAE nothing. modes0 without AGA: with BPU 5, 6 **and 7** in hires ours fetches
4 planes (lines 240 to 299), the ECS photo and UAE have nothing; 7 in lores is 4 planes in all three.

**2. single2** (start $80, stop $78 to $88). Ours has every line after the first from $18 to the end for the stops $78 to $7E; the photo has them from the left to the stop only. For $80 ours fetches two units (D5), the
photo is as with $7E. For $82, $84 and more ours is right. The reader's rule (a start 0 to 8 after a stop, while the fetch runs, sets only the latch) gives the photo in all of them.

**3. The two-state model**, as a prediction for G03 (in `build/model`, whole chipset, FMODE 0). single1, single2, single4, single5, hwstop1, reenable1 and doublematch1 all get the edges of the photos (compared by eye, next to each other); start = stop = S is, from the first line
on, S to the end, and then the left edge to S in *every* line, nothing alternates. S = 0: the first line stays empty, then $18 to the end in every line. S = $18: the whole line, from the first one on. S = $80 and
$B0 (hwstop1): as the rule. S = $FF: nothing. reenable1 line $48: $18 to $38, $60 to $80, $A0 to $C0, the photo's five edges.
With S = $5C, $5E, $64 or $66 the last unit runs over the end of the line, its fetch falls into colour clock 0 or 2 of the next one; that is nothing new, both sides do it with any start that is
no multiple of 8 (UAE writes the first one down as $E3, diwv13). In single4 with stop = $18, start = $20 the model begins the later lines at $18, left of the picture, and the photo cannot tell. G03 has compared its own
version with this model: the same slots in 6 of the 7 programs, the seventh is that one.

**4. CLR.W on our AP68080 does not read first.** A program of our own (MOVE.W, TST.W, CLR.W d16(A0), CLR.W absolute on $DFF040/$DFF042) with a tap on the chip bus: TST.W gives its read, so the tap sees
reads; both CLR.W give one write and no read. So Contraz Domination's fault cannot come from CLR.W with this CPU, only from an instruction that reads on purpose (BSET, OR to memory).

**Counts now:** 102 of the 457 on the whole chipset (and modes0 and single2, which are not among them), 300 played (136 the same in every slot before the repairs). Nothing in `rtl/` was changed.

### MiSTer's fixes for Agnus (findings/aga-chipset/mister-fixes.md), checked against UAE and the photos

| Fix | In our tree | Result |
|---|---|---|
| 1.6 BLTBDAT (Contraz Domination) | yes | brings D4 |
| 1.8 DDFSTRT = DDFSTOP (Roots 2.0) | yes | not what a real A1200 does, D5 |
| 1.9 modulo written in the line | yes | bplmod1, 5 and 6: every slot and address as UAE |
| 1.12 blitter stops when fill is switched off during a blit (Absolute Inebriation) | no | **not covered**: no vAmigaTS program does it; UAE's source has the case |
| 1.13, 1.14 VHPOSR, VPOSR | yes | sim/agnus_uae/vhposr.sv: 157,766 colour clocks as UAE's rule; without either fix it fails |
| 2.2 other slot grid (#232) | no | not needed: one fixed distance of 5 colour clocks between our counter and UAE's fits every program compared |

Coordinator, 2026-12-31: merged.  Part 1 was run a second time by the main session on the VM (critic lists 74 of 84 found, the survivors as forecast; seeds 201-206 without a difference).  Going on in the background: the FMODE folder and other programs not yet compared.  The repairs wait for Paul.
