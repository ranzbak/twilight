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
