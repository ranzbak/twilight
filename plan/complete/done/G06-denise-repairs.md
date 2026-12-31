# G06 Repairs in Denise

**Paul's yes, 2026-12-31 ("go 1,2,3"): groups 1 and 2; group 3 (L2) and the Agnus points D7, D9, D10, D12 not.** Before that: **waited for Paul's yes** (his word, 2026-12-31: first the list, then repairs).  The list, with photos, causes and trial repairs: `../done/G04-denise.md`; bench `sim/denise_uae`.

Advice, one commit each, in this order:
1. L1 (pieces of sprites missing between two playfields), L3 (sprite data one word early, MiSTer's Hybris fix), L4, L15, L16 (ECS setting), L5 (old DIWHIGH bit), L6 (garbage while the palette is read back, our own doing).
2. L7 with L8 (window 2 dots early, BPLAM in the border), L9 (collisions in the border), L10 for AGA.
3. L2 (AGA scroll with wide fetch, scroll changed inside a line) as a task of its own: every picture goes through it.
Left: L11, L13, L14, the window half of L12, L10 for ECS.  In Agnus: D9, D10, and D12 with D7 if Paul says so (G03's bench).  D12 (found 2026-12-31, `../done/G01-agnus-suite.md`): the Copper opens the picture in the middle of its first line and we fetch 4 colour clocks too early, the picture then stands 16 pixels too far left; the cause is known, the first trial repair breaks diwv12, which is the check for it.

Gate for each: the programs of its row become as the photo, no other picture of the 302 gets worse, a planted fault is seen, size and timing in an image.
On the board: Hybris, Lemmings, Nexus 7, Rotor, Archon, Shadow of the Beast (two playfields), Workbench.

## Result

Branch cc-g06.  Numbers: dots (super hires, 35 ns) in which our picture differs from UAE's, one-dot edges left out, before > after.  Where UAE itself is not like the photo, "photo" stands there.
Before = core-complete a7f83091.

| # | Commit | Programs, before > after | Yosys, denise alone |
|---|---|---|---|
| L1 | 73490597 | `reenable1` A500+ 982 > 802, A1200 309 > 129; `sprites1`, `sprites4`, `sprdma1` to `3` the same way: what is left is L7 | 1308 > 1296 |
| L3 | 2e3789ef | `manual6` 22 > 0 and 24 > 0; `oldsprtimdat` 83 > 0 and 82 > 0; `sprtimdat1`, `2` A500+ 34 and 127 > 0, A1200 251 > 223 and 345 > 221 (the rest is L2) | 1294, 8 flip-flops more |
| L4 | 85b64474 | `attached1`, `2`, `3`, `5`, `6` A500+ 3344, 3108, 2328, 3288, 4032 > 0; `vblen1` 676 > 0 | 1308 |
| L15 | d6cea7ff | `sprites5`, `6`, `7`, `dualpf9` to `12`, `invprio0`, `1` A500+: photo (UAE shows normal colours) | 1324 |
| L16 | 620156f8 | `killehb`, `killehb2` A500+: photo (UAE is not like it) | 1375, see below |
| L5 | 3baeb1bf | `diwswitch1` 16368 > 0 on both machines | 1337 |
| L6 | 91ef8ad5 | `rdram` A1200 71968 > 0; `unit.sv`: the 32 colours of two halves read back while the border stays whole | 1294 |
| L7 | 36ea2ea2, 75081701 | `clip1` to `3h`, `newclip1` to `8` A500+ 12 to 932 > 0; `diwclip*`, `spredge`, `sprgate`, `spralign`, `sprbpu1`, `2`, `brdcop`, `rulevern`: nearer.  Six of them on the A1200 are dot for dot the trial that G04 held against the close-up photo | 1297 |
| L8 | b5d2a908 | `bplam1` to `9` A1200: photo (`bplam2` 256 > 0, the others 4000 to 16000 dots nearer to UAE) | 1288 |
| L9 | cc50b1d9, 7377a10a | CLXDAT of `sprcollbrd1`, `2`: 8020 and 8000 as on the real machines (8023 twice before; with the first commit alone 8021 and 8001, this table had it wrong) | 1296 |
| L10 | 0526969a | A1200 `dualpf1` to `8`, `modes2*`, `modes3*`, `modes4`, `invprio2`, `3`, `block2`, `3`, `3m`: photo (UAE shows HAM there, the A1200 does not) | 1301 |

- **All 302 programs** (598 runs on the two machines).  Group 1: 558 pictures unchanged, 30 nearer to UAE, 1 as far, 9 further: `dualpf9` to `12`, `sprites5` to `7`, `killehb`, `killehb2`.
  Group 2: 472 unchanged, 78 nearer, 28 only in CLXDAT, 20 further, all of them L10.  Each of the 29 that went away from UAE is like its photo (seen here, or dot for dot the picture that G04 held against it); those of `dualpf9` are called `dual9_*`.
- **The photo of `sprites5` corrected L15**: priority 5 works like 6 and 7 with one playfield too; the old line for SWIV said "more than 5".
- **30 of 30 planted faults found**, 14 of them take a repair (or a part of one) out again.
- **L3 is not G04's trial**: there the last dot of a sprite came from the next sprite's word when the two touch.  No program shows it, `unit.sv` does (131 checks, 66 of them wrong before).
- **Size**: yosys is too rough for one repair.  The same denise.v gives 1282 or 1294 and 1301 or 1316 LUTs; a repair taken out of the end of group 1 and out of the end of group 2 alone gives for L5 -30 and +39, for L16 +11 and +36,
  for the others -33 to +28.  By their lines none is large (L16 is one gate, L5 two conditions), so the limit of 30 is not seen as passed; the figure that counts is the sum.
  In all 1308 > about 1300 LUTs, 3471 > 3476 flip-flops, the longest path 56 > 54 cells.  agnus_bitplanedma (L5) 308 to 319 before, 317 to 321 now.
- **For S09**: while RDRAM is set the CPU reads the colours from the HAM table, so that table must not be written then either.  This is done outside it, at the instance in denise.v (`.clk7_en(clk7_en && !rdram)`).
  A port that writes in spite of RDRAM has to put `!rdram` into the write enable of the register writes in its place.
- A HAM picture that is read back misses one access time, and then holds the wrong colour until its next one from the table: up to 13 (HAM6) or 20 (HAM8) lores pixels for each read (`sim/denise_ab`).  Nobody reads colours under a HAM picture.
- L3: a program that changes SPRES or SHRES inside a sprite sees it one lores pixel later in the sprite than before, as the output waits and not the input.

**Not checked**: a build (timing), the board; the vertical part of L5 (from WinUAE's source, no photo); L6 on a real machine beyond the picture (the values read are as the manual says);
collisions of border sprites (BRDSPRT), on which no program decides.

On the board: Hybris (the score at the top) and Lemmings, the pointer in Workbench (L3); a game with two playfields and sprites between them, Shadow of the Beast (L1); SWIV with the ECS setting, the score (L15, L16);
Nexus 7, the "Shade Cluster" part, no white lines, also not in the left border (L7, L8); Rotor and Archon, whether hits count as before (L9); one HAM picture and Hamazing (L7, L10); a program that opens its own screen after Workbench (L5).

## After the critic (2026-12-31)

- **L7** (75081701): the end of the line closed the picture, but not a BPL1DAT that was still on its way; one that came one or two pixels before it opened the next line.  Ordinary DMA does that: AGA hires, FMODE 3,
  DDFSTRT $34, DDFSTOP $D8.  `sim/denise_ab`, class 3: 1880 such line starts before, none now; the fault `leak` takes the repair out.
- **L9** (7377a10a): the horizontal window alone still counted the lines without a picture.  Now `window_ena & display_ena`: 16 of the 18 collision programs read what their photos show (each bar read again), on both settings.
  The other two, `sprcoll8` and `8d`, have bit 0 (playfield 1 against 2) in the photos and not here, nor in UAE.  They had it before only because lines without a picture counted, and those do not on the real machine:
  - Both programs and `sprcollbrd1` ask for planes that are 0, and all have such lines inside the vertical window, `sprcollbrd1` more of them; its photos have bit 0 clear.  So a vertical window does not help.
  - `sprcoll8` does not set the window.  Booted from its disk under Kickstart 1.3 and 2.04 in the emulator it gets $2C81 and $F4C1, across exactly as wide as the data; so there is no strip without data beside the picture either.
  - What is left is a dot at the window's edge, or the BPLCON0 write 5 dots before it in line 72 (visible in the photo of `sprcoll8d`: the colours change there, plane 2 stays).  `sprcollbrd1` has neither inside its window.
    No other program decides between the two, so nothing is built for it.  A program would have to look at the playfield bit alone, with a match on 0.
- `unit.sv`: 131 checks right; `agnus_ab`: PASS, the 4 faults for L5 found, with the critic's rule; `denise_ab`: classes 0, 1 and 3 with 900 scenes each, no dot without a repair that explains it, 10 of 10 faults found.
  The 116 runs of the window, BPLAM and collision programs: every picture as before this round.

**Merged 2026-12-31 (0c98a271).**  Whole machine with it (18:10, `~/.cache/i01/g06chk.log`): Kickstart 3.1 to its first disk access, `honig.sh` plain, coh, eaga, map, earegs, and `natty.sh`: all pass.  Next: an image together with S09 and G07; board programs: Rotor, Archon, Hybris, Lemmings, Shadow of the Beast, Nexus 7, SWIV.
