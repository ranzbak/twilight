# A01 Natty: audio compatible with Apollo's Arne

**Name** (Paul, 2026-12-30): **Natty**, after Commodore's habit of giving its chips women's names, and because a reimplementation does not take the original's name (as Honig for Maggie 3D). `rtl/natty/`, `sim/natty/`,
`doc/natty.md`, switch `NATTY`, default off. "Arne" stands only where we say what it is compatible with, and in the names of Apollo's own files (`arne.audio`, which must run unchanged).
No registers or bits of our own. `doc/natty.md` says: a reimplementation from public documents, not Apollo's hardware and not a project of theirs; what we had to guess is marked.


16 channels at `$DFF400 + n x $10`, DMACON2/INTENA2/INTREQ2 (`ApolloKnowledgeBase/core/saga-registers/arne-*.md`).  One unit that does the channels one after another, state in block RAM,
its own memory port (shared with S01`s) so that Agnus stays as it is.  Channels 0-3 are Paula's voices with a second register set.  Open: the interrupt level of channels 4-15 ("IRQ $50").

**What Apollo's own driver does** (`arne.audio` 4.18 of SAGADriver 3.4, Paul's download, read by path in `~/.cache/saga-driver`, never committed; from the constants in the file, not yet seen running):
- It is Martin Blom's Paula driver for AHI, changed for Arne. It plays on Arne **channel 0**: length `$DFF404`, volume `$DFF408` = `$8080`, control `$DFF40A` = 5 (16 bit, stereo), period `$DFF40C`.
- It starts with DMACON `$8001` and takes the interrupt of Paula's channel 0: INTENA and INTREQ `$8080`, so **level 4**. It never touches DMACON2, INTENA2 or INTREQ2.
- So Natty can play AHI without the answer to "IRQ $50". Version 4.22 played on channel 7 and was withdrawn; 4.23 and 4.50 have not been looked at.
- Apollo's ApolloLib polls DMACONR2 for channels 4-15 and uses no interrupt in its main source file. Their `v4net.device` uses no Ethernet interrupt either, so it says nothing about "IRQ $48".
- Channels 4-15 without a better source: level 4, as Paula's sound, marked as our guess.

First test: this driver, unchanged, in a simulation with a small AHI-like caller, then on the board. A test for a second sound at the same time through channels 4-15 with polling.

Coordinator, 2026-12-30: the author is done (cc-a01; core-complete merged in at 9b0ac5fa).  688 LUTs, 1 block RAM, 2 DSP by yosys.  Open before the merge: the critic, and a trial image (a1a) for the real size and timing.
