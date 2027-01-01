# S10 EagaTest: the Copper's new registers

The board test that S09 (`../done/S09-copper-to-4ff.md`) left open. Branch cc-s10, from core-complete 3ea4b67c. `EagaTest` 0.3 gets a fifth part, `EagaTest COPPER`, also in the full run.

- `amiga_sw/EagaTest/cop.c`: the lists, without AmigaOS; `amiga.c`, `coppers()`: the part itself; `sim/kick/eagatest.c`: the same lists in the simulated machine.
- **Is bit 4 there?** A list writes one colour by `$DFF380` and the program reads it back. Without bit 4 the two words are COLOR00 black and COLOR01 white. No version is looked at, and no other list runs before that.
- **AmigaOS goes on.** Only COP1LC is taken; its own list comes back from `GfxBase->copinit`, which writes FMODE itself (seen in the emulator). Each of our lists sets bit 4 at its top and clears it at its end. DMACON and INTENA are not touched.
- **Checked by the program:** 16 colours of the chipset's table; the channel's bits in DMACON2 and INTREQ2; the picture of a job by the list against the CPU's; the engine's done flag; the pointer's place.
- **By eye or ear:** two rainbows, the tone, the pointers. Each has a line on the screen that says what is right.

Gate: `sim/kick/eagatest.sh 64` (four pictures compared) and `192` (no bit 4: refused, nothing changed); the program in the emulator, with Esc and Ctrl-C.
On the board: B8 of `../eaga-board-test.md`, with image i10a or later.

## Result (2027-01-01)

| Check | Result |
|---|---|
| Leg 192, no bit 4 | passes: DMACON, INTENA, DMACON2 and the colour as before |
| Leg 64, colours, tone (channels 15 and 4), rainbow, 3D engine | passes |
| Leg 64, both pointers | passes, in a run of its own that leaves the colours, the tone and the rainbow out |
| Leg 64 in one go | **not seen to the end**: the rented machine stopped behind the 3D engine's stage. Run `sim/kick/eagatest.sh 64` once more |
| Planted fault: the low half of green lost on the way to `$DFF388` | found, 124,848 wrong pixels in the rainbow |
| Emulator (no EAGA, no bit 4) | refuses; with the words above `$DFF1FE` left out the whole part runs, Esc and Ctrl-C give all back, no memory lost |

Found on the way: the texture was three quarters black and `square_same()` takes black for "not drawn", so the program would have said `WRONG` on a good core.
Not run again: legs 1 to 16, whose machine now has Natty in it too.  Not tried anywhere: the tone with AHI open, Apollo's own card.

**Merged 2027-01-01**: all seven legs pass in one run with i11a's core and switches (64 and 192 as well); program in `~/.cache/eagatest3/eagatest3.zip`; the run on the board is open.
