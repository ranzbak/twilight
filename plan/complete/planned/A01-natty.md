# A01 Natty: audio compatible with Apollo's Arne

**Name** (Paul, 2026-12-30): **Natty**, after Commodore's habit of giving its chips women's names, and because a reimplementation does not take the original's name (as Honig for Maggie 3D). `rtl/natty/`, `sim/natty/`,
`doc/natty.md`, switch `NATTY`, default off. "Arne" stands only where we say what it is compatible with, and in the names of Apollo's own files (`arne.audio`, which must run unchanged).
No registers or bits of our own. `doc/natty.md` says: a reimplementation from public documents, not Apollo's hardware and not a project of theirs; what we had to guess is marked.


16 channels at `$DFF400 + n x $10`, DMACON2/INTENA2/INTREQ2 (`ApolloKnowledgeBase/core/saga-registers/arne-*.md`).  One unit that does the channels one after another, state in block RAM,
its own memory port (shared with S01`s) so that Agnus stays as it is.  Channels 0-3 are Paula's voices with a second register set.  Open: the interrupt level of channels 4-15 ("IRQ $50").
A first answer to that: Apollo's ApolloLib does not use these interrupts in its main source file, it polls DMACONR2. How `arne.audio` does it can be watched in the emulator, once Paul lets it be downloaded.
Without a better source: level 4, as Paula's sound, marked as our guess.
