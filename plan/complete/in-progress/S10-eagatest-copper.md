# S10 EagaTest: the Copper's new registers

The board test that S09 (`../done/S09-copper-to-4ff.md`) left open. Branch cc-s10, from core-complete 3ea4b67c. `EagaTest` 0.3 gets a fifth part, `EagaTest COPPER`, also in the full run.

- `amiga_sw/EagaTest/cop.c`: the lists, without AmigaOS; `amiga.c`, `coppers()`: the part itself; `sim/kick/eagatest.c`: the same lists in the simulated machine.
- **Is bit 4 there?** A list writes one colour by `$DFF380` and the program reads it back. Without bit 4 the two words are COLOR00 black and COLOR01 white. No version is looked at, and no other list runs before that.
- **AmigaOS goes on.** Only COP1LC is taken; its own list comes back from `GfxBase->copinit`, which writes FMODE itself (seen in the emulator). Each of our lists sets bit 4 at its top and clears it at its end. DMACON and INTENA are not touched.
- **Checked by the program:** 16 colours of the chipset's table; the channel's bits in DMACON2 and INTREQ2; the picture of a job by the list against the CPU's; the engine's done flag; the pointer's place.
- **By eye or ear:** two rainbows, the tone, the pointers. Each has a line on the screen that says what is right.

Gate: `sim/kick/eagatest.sh 64` (four pictures compared) and `192` (no bit 4: refused, nothing changed); the program in the emulator, with Esc and Ctrl-C.
On the board: B8 of `../eaga-board-test.md`, with image i10a or later.
