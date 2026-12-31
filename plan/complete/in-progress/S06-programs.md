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

## Result
