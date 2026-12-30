# A01 Arne audio

16 channels at `$DFF400 + n x $10`, DMACON2/INTENA2/INTREQ2 (`ApolloKnowledgeBase/core/saga-registers/arne-*.md`).  One unit that does the channels one after another, state in block RAM,
its own memory port (shared with S01`s) so that Agnus stays as it is.  Channels 0-3 are Paula's voices with a second register set.  Open: the interrupt level of channels 4-15 ("IRQ $50").
