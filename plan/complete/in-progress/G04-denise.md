# G04 Denise and Lisa against real Amigas

Paul, 2026-12-31: "Also check other chips we have test suites for, to root out errors with the real amiga custom chip hardware."
The same way as `done/G01-agnus-suite.md`: vAmigaTS (`~/.cache/vamigats/src`, GPL-3.0, read by path, nothing of it into this repository, stays on this PC), our whole chipset in
simulation (`sim/kick`), UAE as the fast reference, and **the photos of real Amigas decide**.  Nothing in the RTL is changed: the result is a list for Paul, like G01's, each entry with its cause.

- `Denise/`: DIW 15, Misc 4, Modes 66, Registers 87, Sprites 130 programs.
- Compared: the picture (every pixel of a frame) and the collision registers.
- The picture must be right for ECS and AGA; a program with a photo of an A1200 counts most.

## Plan
1. `sim/denise_uae`: UAE (patched) writes its picture, the DMA record and the state of the chipset at the start of a frame; Agnus and Denise alone, without CPU, go on from that state
   and get the CPU's writes from UAE's record. So one program takes seconds, not minutes, and programs that count CPU clocks can be compared too. Checked against `sim/kick`.
2. All 302 programs, on an A1200 and on an A500+; dot by dot against UAE, and against vAmiga's own picture for ECS; then the photos.
3. Faults planted in copies of the Denise files, each must be seen.

## Progress
2026-12-31: finished.  Decided on the way, without asking: the four programs with photos of an OCS machine only ran on the A500+; two disks of the same name as others were run under another
name; the emulator pictures of vAmiga count as a third opinion only.

## For Paul: the list of differences
Our Denise (Lisa) as it is today, against UAE and photos of real Amigas.  Nothing is repaired.  "ECS setting" is the OSD's choice of the older chipset; "AGA" is our normal one.
Registers, tests and photos are in "Part 2".  "Tried" means: in a copy, a few changed lines make the picture right, so the cause is sure; that is not yet a finished repair.

### Sixteen places where our Denise is wrong

| # | What a program sees | How sure | A repair touches (rtl/minimig) | Risk of the repair for games and demos | Advice |
|---|---|---|---|---|---|
| L1 | Two playfields, and a sprite between them: a piece of the sprite is missing where the playfield it is behind is itself hidden by the other one. A real machine only asks the playfield that you see at that dot | certain: photo of an A500, UAE. Tried | denise.v, one line (`nplayfield_masked`) | low: only dual playfield pictures with sprites, where games look wrong today | repair, first |
| L2 | The picture is up to 12 dots too far to one side on AGA when FMODE fetches wide and DDFSTRT is not a multiple of the wide fetch. And a scroll value that the Copper changes inside a line (zoom and wobble effects) never makes the short black gaps or repeated pieces of a real machine; bitplane data written by hand can be 2 dots late | certain: photos of an A1200, UAE. Tried, all three with one change | denise_bitplanes.v and denise_bitplane_shifter.v: a word waits until the counter meets the scroll value, as in the real chip, in place of a calculated delay | middle: every picture goes through it. The sketch leaves all normal pictures the same, and it needs no 64-bit scroll register for each plane, so it should also save logic | repair, as a task of its own with the whole suite |
| L3 | A sprite whose data the Copper writes just before the sprite is shown (many small sprites in a line) gets the new data one word too early | certain: the photo of an A1200 (a Copper list from Brian the Lion) has every dot as UAE. Tried | denise_sprites_shifter.v, `load_del` | low: this is MiSTer's repair for the Hybris scoreboard (fix 1.5), which we do not have; look at Hybris and Lemmings | repair |
| L4 | ECS setting only: two sprites are joined to one of 15 colours when only the even one has the "attach" bit. A real machine looks only at the odd one | certain: photos of an A500, UAE. Tried | denise_sprites.v, four times `!aga &&` | low: old MiST code called it "an ECS feature", without the name of a program | repair |
| L5 | A program that has used DIWHIGH (ECS, AGA) and then only writes DIWSTRT or DIWSTOP keeps one old high bit: the window is at the wrong place | certain: photo of an A1200, UAE. Tried | denise.v, two lines; the same for the lines in agnus_bitplanedma.v | low: a real machine clears both, and older programs depend on just that after a Workbench with DIWHIGH | repair |
| L6 | AGA: while a program reads the palette back (RDRAM, a bit of BPLCON2) the whole picture is garbage | certain: photo of an A1200. Tried (the picture; not the reading back). **Our own doing**, commit a4c6fe5a | denise_colortable.v: read back from a copy; denise_hamgenerator.v has one, and it must not be written in that time | low: only programs that read colours back, today with a flash | repair |
| L7 | The window opens 2 dots too early when the picture data comes after the left edge: sprites peep out 2 dots at the left, and with a black border there is a thin strip | certain: close-up photo of an A1200, vAmiga. Tried | denise.v, `display_ena`, one colour clock later | low to middle: it also is the gate for sprites | repair, with L8 |
| L8 | AGA: BPLAM (a colour number that is mixed in) also colours the border left of the picture and lines without a picture, and is missing in the last dot | certain: photos of an A1200. Tried | denise.v, `clut_data` and `bplxor` | low: MiSTer's fix for Nexus 7 is in the same place; look at Nexus 7 | repair, with L7 |
| L9 | A collision is also counted in the border | certain: two photos of an A1200. Tried | denise_collision.v | low to middle: collisions decide in games; a real machine does not count them. Look at Rotor and Archon, which the comments there name | repair |
| L10 | HAM in wrong company. AGA: with 5 planes or with two playfields a real A1200 shows no HAM, ours does. ECS setting: HAM with two playfields works on the mixed picture, ours on the bare planes | certain: photos of an A1200 and an A500. AGA tried | denise.v, `ham_sel`; ECS: denise_hamgenerator.v too | low: such modes make no sense, a program gets there by mistake or while it changes the mode | AGA: repair (one line); ECS: leave |
| L11 | ECS setting only: colours in super hires. The real ECS chip mixes two dots to one colour number, ours looks each dot up by itself. Workbench in super hires has wrong colours there | certain: photos of an A500 plus | denise.v and denise_colortable.v, about 30 lines | low, only that mode | leave: super hires is used with AGA, where it is right |
| L12 | AGA: the window's edges and sprites can be placed in quarters of a dot; ours only in whole dots | window: certain, close-up photos of an A1200. Sprites: from the manual, no test ran | denise.v (DIWHIGH), denise_sprites_shifter.v (SPRxCTL) | low | sprites: worth it for smooth movement; window: leave |
| L13 | ECS setting: the half-bright colours are rounded a little differently | UAE only | denise_colortable.v | none | leave |
| L14 | AGA: a colour that the Copper changes comes a quarter to half a dot too early | certain: photo of an A1200 | denise_colortable.v | middle: every Copper picture, for something nobody sees | leave |
| L15 | ECS setting only: a program gives a playfield an "impossible" priority (5 to 7). With 5 or more planes a set bit in plane 5 then hides planes 1 to 4; with two playfields the one with that priority turns to the background colour. Ours shows the normal colours. WinUAE's source calls it the "SWIV feature", after the game | certain: photos of an A500 (13 programs); UAE knows only a part of it. Tried | denise.v, about six lines before `clut_data` | low: only the ECS setting and only these values; look at SWIV | repair |
| L16 | ECS setting only: a program switches the half-bright mode off (KILLEHB) and shows 6 planes. A real machine then repeats the 32 normal colours; ours takes colours 33 to 64, which an ECS machine does not have: black | certain: photo of an A500 plus. Tried | denise.v, one line (`clut_data`) | very low: hardly any program uses the bit on ECS | repair, with L15 |

### New ones of Agnus, found on the way (they go with D1 to D8 of G01)

| # | What a program sees | How sure | A repair touches | Risk | Advice |
|---|---|---|---|---|---|
| D9 | A picture that starts far to the left takes the time of some sprites. A real machine then fetches nothing at all for a sprite once the bitplanes have begun in that line, and the old line of the sprite is shown again; ours fetches the half that still fits, and the sprite breaks into stripes | certain: photos of an A1200 (three programs), UAE. Tried: two of three right; in `blocked4` the bitplanes begin between the two words of one sprite, there the real machine fetches neither of the two | agnus.v, `dma_spr` | low: programs avoid it because it looks bad on a real machine too | repair |
| D10 | The Copper or the CPU changes a sprite's pointer one colour clock before that sprite is fetched: we take the new value, a real machine loses it (D7 for sprites) | certain: photos of an A500; UAE only knows it for the Copper | agnus_spritedma.v, the write of the pointers | low | with D7 |
| D11 | The Copper changes a sprite's stop line 1 to 3 colour clocks before that sprite is fetched: we still act on it, a real machine has already decided. The next picture of the same sprite is missing there | certain: photos of an A500 and an A1200; **UAE does as we do** | agnus_spritedma.v, `sprvstop` and `sprdmastate` decided earlier | middle: the whole sprite DMA goes through it; no program is known that needs it | leave |

D1 of G01 (too many bitplanes) was seen again in many programs, and it is now **certain on ECS too**, from photos of an A500.

### Places where UAE is wrong and we are right (nothing to do)

- The window's edge changed by the Copper just before it is reached (`diwtim0` to `diwtim4b`): UAE acts one colour clock too early.  The A1200 and A500 photos are as ours.
- A window edge at the far left, reached only through DIWHIGH (`minmax3`): the A1200 photo has 2 and 8 lines there as ours has, UAE 4 and 10; `minmax2` is the same case.
- CLXDAT bit 0 (playfield against playfield) is never set by this UAE when only one of the two is there (`sprcoll2` to `8d`); the numbers on the A500 photos are ours.
- HAM together with 5 planes or two playfields on AGA, and priorities of 5 to 7 on ECS (`invprio0` to `3`, `modes3`, `dualpf2` to `12`, `sprites5` to `7`): UAE is not like the photos.  Ours is not either; the
  sketches of L10 and L15 are.
- UAE opens the window 1.5 dots too late after the first BPL1DAT (L7: ours 2 dots too early); the close-up of `brdcop` is in between, exactly where the sketch puts it.
- UAE ends the picture at the last fetched word, also when the window is open longer (`bplam1`, `bplam4`, right side); the photo goes on, as ours does.
- Two playfields switched on or off inside a line: UAE is one colour clock late (`dualpf4` lower half).
- **UAE and we are both wrong**: L10 on AGA in part, L12, D11 (`sprdma18`, `sprdma20`), and a sprite pointer written by the CPU just before the fetch (`sprdropcpu3` to `6`, a part of D10).

### Not decided

- `hilo` (the Copper switches between hires and lores inside a line): a few dots around each switch; vAmiga is as ours, there is only a photo of an OCS machine.
- `minmax`: a strip of 2 to 7 dots at the far right, outside the glass of the photographed screen, where ours shows picture and UAE does not.
- `multiplex1` on the A1200: 86 dots.  Our loader's own Copper list writes BPLCON0 after the program has; not a fault of the chip, not run again.
- `sprbpu1`: the rest is L7, but in one line (289) ours is black for 8 dots where UAE shows the picture; the photo was made under another Kickstart and cannot be compared there.
- `rulevern2` on AGA: 3 dots at the left edge in 24 lines; no photo of it exists.
- `agascroll0` to `14`: 126 dots in 8 lines (232 to 239) stay different also with the repair of L2; one line's moment of BPLCON1.
- `ham8hires_b`: the photo is garbled in its upper part, ours and UAE are clean; most likely what the Kickstart left in the registers.

### What is needed from Paul

1. A yes or no for the repairs.  My order: **L1, L3, L4, L15, L16, L5, L6** (a few lines each, each proven in a copy), then **L7 with L8, L9, L10 (AGA)**, then **L2** as a task of its own, because every picture goes through it; D9 with the Agnus repairs of G02.
2. After that, a look at the board at what the risks name: Hybris, Lemmings, Nexus 7, Rotor, Archon, a game with two playfields and sprites (Shadow of the Beast), and Workbench.
3. Nothing else.  No photo from him is needed: the undecided ones are a few dots.

## Part 2: registers, tests, photos

"Sketch" is the line in `sim/denise_uae/repairs.txt` that makes the picture right in a copy.

| # | Registers, condition | Programs (Denise/…) | Photos that decide | Lines in rtl/minimig | Sketch |
|---|---|---|---|---|---|
| L1 | BPLCON0 DPF, BPLCON2 PF2PRI; sprite between PF1 and PF2 priority | Registers reenable1; Sprites sprites1 to 7, sprdma2, sprdma3 | `reenable1_A500_OCS5` | denise.v 412 `nplayfield_masked` | sprprio |
| L2 | BPLCON1 against the horizontal counter; FMODE 1 to 3 with DDFSTRT not a multiple; BPLCON1 changed in a line; BPL1DAT by the Copper | agascroll2, 4, 6, 10 to 14; timing1 to 5; overscan1 to 6b; bpl0dat1 to 4 | `agascroll*_A1200`, `timing*_A1200`, `overscan*_A500_ECS`, `bpl0dat*_A1200` | denise_bitplanes.v `extra_delay_*`; denise_bitplane_shifter.v | scroll_sketch.py |
| L3 | SPRxDATA, SPRxDATB written 1 colour clock before SPRxPOS is reached | manual6, oldsprtimdat, sprtimdat1, sprtimdat2 | `manual6_A1200` (UAE dot for dot) | denise_sprites_shifter.v `load_del` | sprload |
| L4 | SPRxCTL bit 7 of sprites 0, 2, 4, 6, not AGA | attached1, 2, 3, 5, 6; vblen1 | `attached1_A500_OCS5`, `vblen1_A500` | denise_sprites.v 273, 282, 291, 300 | attach |
| L5 | DIWHIGH bits 5, 13 and the vertical ones, then DIWSTRT or DIWSTOP alone | diwswitch1 | `diwswitch1_A1200` | denise.v 283, 298; agnus_bitplanedma.v | diwhigh |
| L6 | BPLCON2 bit 8 (RDRAM) while a picture is shown | rdram | `rdram_A1200` | denise_colortable.v 34 `rd_adr`; denise_hamgenerator.v write | rdram |
| L7 | BPL1DAT written after DIWSTRT | brdcop, clip1 to 3h, newclip1 to 8, diwclip*, sprgate, spredge, spralign, sprbpu2, bplam4 | `brdcop_A1200` close-up | denise.v `display_ena` | window |
| L8 | BPLCON4 bits 15 to 8 outside the picture | bplam1 to 9 | `bplam*_A1200` | denise.v 263, `clut_data` | bplam |
| L9 | CLXDAT, sprite and playfield outside the window | sprcollbrd1, sprcollbrd2 | A1200: 8020 and 8000; ours 8023 twice | denise_collision.v | collide |
| L10 | BPLCON0 HAM with BPU < 6 or DPF (AGA); HAM with DPF (ECS) | invprio2, invprio3, dualpf1 to 8, modes3*, modes4 | their `_A1200` and `_A500_ECS` | denise.v `ham_sel` | hamgate |
| L11 | BPLCON0 SHRES, not AGA | sh* (42 of 46 programs differ), ddf1sh, ddf2sh, colorlag, rulevern, diwsub | `sh*_A500_plus` | denise.v, denise_colortable.v | none |
| L12 | DIWHIGH bits 4, 3 and 12, 11 (AGA) | diwsub, diwsub2 | `diwsub_A1200_closeup1`, `2` | denise.v window | none |
| L13 | EHB, not AGA | killehb and others | none | denise_colortable.v | none |
| L14 | COLORxx by the Copper, AGA | rulevern, colorlag | `rulevern_A1200` | denise_colortable.v | none |
| L15 | BPLCON2 bits 5 to 0, a priority of 5 to 7, not AGA; 5 or more planes, or DPF | dualpf4, 6, 7, 8, 10, 11, 12; invprio0, 1, 3; sprites5, 6, 7 | `dualpf11_A500_ECS`, `dualpf12_A500_ECS`, `invprio0_A500_ECS`, `sprites5_A500_OCS5` | denise.v `clut_data` | prio5 |
| L16 | BPLCON2 bit 9 (KILLEHB), 6 planes, not AGA | killehb, killehb2 | `killehb2_A500_plus`, `killhb_A500plus` | denise.v `clut_data` | killehb |
| D9 | DDFSTRT below $38; the earlier, the more sprites | blocked2, 3, 4 | their `_A1200` and `_A500_OCS` | agnus.v `dma_spr` | sprblock |
| D10 | SPRxPTL one colour clock before the slot | sprdrop2, 3; sprdropcpu3 to 6 | `sprdrop2_A500_OCS5`, `sprdrop3_A500_OCS5` | agnus_spritedma.v | none |
| D11 | SPRxCTL 1 or 3 colour clocks before the slot, or between its two words, in the sprite's stop line | interfere1 to 3b, sprdma18, sprdma20 | `interfere1_A1200`, `sprdma18_A500_ECS`, `sprdma20_A500_OCS5` | agnus_spritedma.v `sprvstop`, `sprdmastate` | none |
| D1 | as in G01, also not AGA, and super hires with FMODE 1 and 2 and more than 4 planes | block*, invplanes1, invprio*, modes*, shres00, 01, 10, killehb*, ham8hires on the A500+ | their `_A500_ECS` | agnus_bitplanedma.v `bpu` | d1 |

MiSTer's fixes for Denise (`findings/aga-chipset/mister-fixes.md`): 1.5 (Hybris) is L3 and we miss it; 1.7 (Nexus 7) we have, and L8 completes it; the rest showed no difference here.

### Counts

302 programs; **299 ran**, each on an A1200 and on an A500 plus (our ECS setting).  Three did not: `sprxpos` and `bplcon_rmb` start by another kind of boot block that our loader does
not know, and so does the `overscan2` of Misc.

| Folder | A1200: same / only edges / different | A500+: same / only edges / different |
|---|---|---|
| DIW (15) | 0 / 2 / 13 | 0 / 0 / 15 |
| Misc (2) | 0 / 2 / 0 | 2 / 0 / 0 |
| Modes (66) | 0 / 55 / 11 | 15 / 0 / 51 |
| Registers (87) | 14 / 1 / 72 | 19 / 2 / 66 |
| Sprites (129) | 0 / 53 / 76 | 70 / 0 / 59 |
| **Sum (299)** | **14 / 113 / 172** | **106 / 2 / 191** |

"Only edges" is one quarter dot (35 ns) at a colour change, not visible.  "Different" starts at one dot (22 of the 172 on the A1200 are also single quarter dots only), and one cause makes many programs different: L7 and L2 on the A1200, L11 on the A500+ alone
42.  "Same as UAE" is no proof either (L10, D11, L12), so ours was also laid next to the photo for all programs that have one, by eye.

**All sketches together** ran on 360 of the 598 pictures: every one that was different (without the super hires programs of the A500+, L11, for which there is no sketch), and every sixth of the others.
60 became the same as UAE and 173 came closer.  36 were the same and stayed the same.  9 are further from UAE than before (`dualpf2`, `6`, `10`, `11`, `12`, `invprio3`, `sprites5`, `6`, `7`), and in each of them the photo
is as the sketch and UAE is wrong.  82 did not change: UAE's own errors (`diwtim*`, `minmax*`), single dots, L11, L12, D10 and D11.  So the list above explains all large differences.
After that run the sketches of L7 (now one whole colour clock) and L15 (half-bright stays) were corrected and L16 was added; each was run alone on its own programs and is as the photo.

The comparison itself was tested with 16 faults planted in copies of the Denise files (`faults.txt`: sprite priority, HAM, order of the playfields, scroll by one dot, edge of the window, collisions
and so on): **all 16 are found**.  Five were first given to a program that cannot
show them and were moved to one that does.

### What is not checked

- Interlace: no program of this suite uses it.
- An OCS Denise: our core has none; the photos of OCS machines were only used where ECS does the same.
- The fine bits of the sprite's place on AGA (L12), `sprxpos` would have been the test.
- The photos of `attached3`, `5`, `6`, `sprites*`, `sprdma1`, `sprdat*`, `invcoord` were made under a real Kickstart, which leaves other values in registers the program does not set; checked with 8 programs:
  a real Kickstart 3.1 on UAE loses most of those sprites too, so it is not Denise; they are not the same sprites as on the photos, so these photos were not counted.
- The CPU reading back registers while the picture runs, and anything after Denise (scandoubler, HDMI).
- The sketches are proofs of a cause: no timing, no area, no board.

