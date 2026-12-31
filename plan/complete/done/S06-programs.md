# S06 EAGA: programs

What, test and gate: `plan/complete/eaga.md` section 7, row S06.

**RiVA, what to expect (2026-12-30):**
- Unmodified RiVA keeps its 16 YUYV buffers in Fast RAM.  Before H01 is in, all stores of the CPU are write-through while it plays, the decoder's too: a low frame rate then is no fault of S03 to S05.
- With the buffers in the card's memory `ext_busy` stays low (`eaga_prog.v:121`), but the core does not know that an address is the card's: each write of `$DFF1EC` while a mode is on still starts a push
  of the changed lines (up to 1.5 ms) and write-through for 2**17 clocks (1.2 ms) after it.  Up to 2.7 ms of a picture's 50.  Test it as a case of its own.

- Question for Paul with the EAGA image: should `$DFF3FC` (Apollo's board ID and clock multiplier) answer, and with what?  Real programs know a Vampire by it; today our core does not answer there. **Not so (read 2026-12-31): with `HONIG=1` it answers board 5, multiplier 16, and core number 12847 at `$DFF3EA`** (`honig_port`); m6a does so too, without a screen unit, so it says nothing about EAGA.

## Plan

`amiga_sw/EagaTest`, one Shell program in two layers:

| File | Does |
|---|---|
| `pic.c` | the test picture in all formats, the flip's bar; no OS, so the PC, a ROM in `sim/kick` and the Amiga run the same source |
| `saga.c` | Apollo's registers: is there a screen unit (written, read back at `$DFE1E6`, twice), show a mode, take back what was there, the raster's line and rate |
| `amiga.c` | screens, windows, memory, Ctrl-C, CIA time, the table |

It takes the display as Apollo's samples do: AmigaOS goes on, a screen of its own beneath catches mouse and keys and says "not shown" if it can be seen in a test; `$DFE1E6/1EC/1F4` are saved and put back.
Picture number = size x 10 + format digit; digits 7 and 8 are 16 bit with a positive and a negative modulo.

Proof: `sim/kick` `ROM=eagatest` (the two lower layers, pixels caught at the top's output and compared with a picture that the PC makes from `pic.c`'s memory with its own decoder); the emulator for `amiga.c`, with `ANYWAY`
(go on without a screen unit). Then `plan/complete/eaga-board-test.md` for Paul.

## Progress

**Whole machine** (`sim/kick/eagatest.sh`, core 4909797, 2026-12-31): PASS, 53 of 53 pictures right in every pixel at the picture output before the scaler.
- all 21 sizes in 16 bit; all six formats, a positive and a negative modulo; 16 pictures of the flip one after the other, half in Fast RAM through the cache without a flush, half in the card
- a P96 screen, a size of Apollo's over it, the P96 screen back; a picture from Fast RAM in the driver's raster (RiVA's way), and back; the old pointer at two places and hidden
- `$DFE1E6/1EC/1F4/1D0` read back; for each size the raster's last line and one picture a blank
- `look.py` finds an error of one pixel: the first run was caught one pixel late by the bench itself, and it said so
- Seen: the raster jumps into step with the chipset after its first eight good pictures; the picture in which that happens is cut short, once

Found on the way: 1R5G5B5's green is widened from its own five bits; 640x200 comes out as 400 rows. Both as designed.

**Emulator** (Kickstart 3.1, Picasso96, no screen unit; pictures of the screen looked at): the message without a unit and rc 10, `HELP`, a wrong number, all four parts with `ANYWAY`, the way over an RTG screen and back,
Esc, `Break` (Ctrl-C) twice. `Avail FLUSH` is the same before and after each second run: no memory lost.
Fault found there and mended: without a unit `$DFF800-83F` is the chipset's `$DFF000-03F` again, and the pointer's image started the disk DMA (memory list destroyed). With EAGA those addresses do not reach the chipset (`TG68K.vhd`).
**So a program that writes the old pointer (`vampiregfx.card`) must not run on our images without EAGA.**

## Result

- `amiga_sw/EagaTest` with README, `sim/kick/eagatest.sh`, and Paul's page `plan/complete/eaga-board-test.md`.
- How a program knows an Apollo card: `$DFF3FC`, high byte = board; ours says 5 with `HONIG=1`, with or without EAGA. Proof of the screen unit is only the read-back at `$DFE1E6`. 
- Not proven: anything on the board or on a real Vampire; `EagaTest`'s table and flips against a real unit under AmigaOS (the ROM runs the same `pic.c` and `saga.c`, not `amiga.c`); RiVA, Apollo's samples and `vampiregfx.card` on EAGA.

## After the critic (2026-12-31)

- Every picture is made by `pic_make` with the size of its memory; too small a memory gives a picture without pixels, and `box` draws nothing outside a picture. `make test` draws all of them between guard bytes. The bytes of all 166 pictures and of the flip are as before.
- `POINTER` and `OVER` ask for 450 KB at least. The card's memory is written only under `p96LockBitMap`, and only if the screen has not moved; its rows are counted.
- Parts not tested are counted and never end in "All right"; a mode left on by a program is switched off at the start and at the end.
- `WRONG MEMORY` looks in expansion.library's list for $1399 / $11 with serial 3 **and 5 to 7**: the image has four DDR3 boards (128, 64, 32, 16 MB), 4 is SDRAM.
- Emulator: `OVER` with 1 MB, `11 OVER`, `101 OVER` with 1 MB (900 KB needed, out), `POINTER FLIP` with 1 MB (two parts not tested), Esc in `AUTO`, `FLIP` and `POINTER` from a Shell of priority 3 (it is 3 again), all four parts twice;
  the board lookup against a board that has the memory and one that has not; and the program against registers pretended in memory with a mode left on. No memory lost in any of them.
- Two pages: `eaga-board-test.md` for the first morning, `eaga-board-test-long.md` for later.

## Merged (2026-12-31)
cc-s06 2e3f1caf, merge 89c0d2ed.  Legs 1 and 2 of `eagatest.sh` with the final picture code: 32 of 32 pictures right; on the merged tree leg 4 (10 sizes), `honig.sh eaga earegs plain`: pass.  The board test is Paul's: `eaga-board-test.md`, with image i3a.

## A second picture beneath the first (0.2, 2026-12-31)

Board, image i4a: in `FLIP` the two parts of RiVA's way showed the picture again beneath itself, greenish. **EagaTest's fault, not the core's.** Picasso96 gave 640x480 for 640x360 (Paul's photo: 480 rows; his settings are probably older than that mode), and
mode `$0006` is the driver's raster: 480 rows. EagaTest 0.1 laid its two buffers out for 360, so every other picture had the other buffer's first 120 rows beneath it, and the rest the memory behind the buffers, green in YUV.
- `sim/kick/eagatest.sh 48` lays them out that way: the same picture, 76,800 pixels (120 rows) wrong in each one of 480 rows, and every one of 360 rows right. `eagatest.sh 16` is 0.2's way and right in both.
- 0.2 asks Picasso96 for the size of the mode, says it (`RTG mode 640x480`), keeps the buffers that many rows apart, black beneath the picture in its own format; a mode that is not 640 wide is not tested, as before.
  It counts the raster's lines at `$DFF204` against the mode's rows. `OVER`'s steps 4, 6, 7 and 8 the same.
- RiVA does not have this fault: it asks for the mode's size too, makes each buffer that high, clears it to black and centres the film. In 640x480 a film of 360 rows has 60 black ones above and beneath.
