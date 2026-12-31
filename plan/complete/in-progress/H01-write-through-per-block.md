# H01 Write-through only for the memory the engine uses

Into the plan by Paul, 2026-12-30 ("the performance was pretty bad in some demos because of this"). Not started. The work itself is T086 in AP68080, `plan/planned/`.

**When:** after C01, B01 and N01 to N03 are merged, by an agent of its own; it touches only the CPU core, so it can run beside S02 and A01. It goes into the second image, so that a fault there cannot be
mistaken for one of the network card.

From Paul's question whether the slow-down can be solved. Design on paper: nothing built, simulated or measured. Replaces I04 and I06 if it works. Programs see nothing of it.

Now (T083, `HONIG_COH`): the first store to `$DFF2xx` pushes the data cache and makes EVERY store of the CPU write-through until 1.2 ms after the last job. Measured (I06): CPU drawing in
fast RAM 7.4 instead of 0.8 clocks a pixel while a job runs. The stack and buffers that the engine never touches pay as well.

Idea: a map of marked blocks of fast RAM (64 KB or 1 MB each). Only stores into marked blocks are write-through.
- The core sees the stores to `$DFF2xx` with their data. An address register (`tex`, `dst`, `zdst`) that names an unmarked block marks it, pushes the dirty lines once, and only then goes on:
  the replay of T083 as it is. So marking is early enough, which was the fault of design E in T083 (it marked at the engine's first access).
- What a job reaches from its address: a run is at most 2,047 pixels x 4 bytes = 8 KB, so mark the next block too if the end can lie there; a texture with its levels is up to about 700 KB:
  mark by the largest size, or when `size` is written.
- The marks go when write-through ends today (1.2 ms after the last job).
- Dropping lines by address modulo 4 MB: a line in a marked block is never dirty. So a DIRTY line that matches is another address and must stay; a clean one is dropped as now.

To settle first:
- The look-up lies in the path of a store. It has to be free in time (tag stage) or a clock early.
- Both clear cases and wrong ones: a program that writes `size` after `tex`; `continue` jobs; a depth pointer that is never used but points into the stack's block.
- The number of pushes: each new block costs one (0.1 to 1.5 ms). 1 MB blocks mean fewer pushes but more innocent neighbours. Take a trace of Masagin, Gravity and Garden to choose.
- A program that draws with the CPU into a texture or target of the engine gains nothing there.

Cost, estimate: 100 to 250 LUTs, no more than half a block RAM. Work: in AP68080 (dcache, backend) with `tb_extw` extended first; mutants: a block not marked, a dirty line dropped, a push left out.

## What EAGA needs from T086 (S01, 2026-12-30)

EAGA's S04 and this are **one mechanism, in this order**: S04 first (a shown picture outside the card makes every store write-through), then the map here, with the picture's blocks as marks beside the engine's. It replaces the cache part S09 had.
- **`$DFF1EC`, `$DFF1E6` and `$DFF1F4` become naming registers**, like `tex` and `dst`: a CPU store that names an unmarked block marks, pushes once, then goes on. Mode or modulo may come after the address: mark again from the kept registers.
- **EAGA gives first address and length**; the core does not know sizes and formats. Length = (rows - 1) x (row + modulo) + row, added up row by row (at most 1,080 clocks, 10 us, no DSP). Over a P96 screen rows and step are the driver's.
- **How many blocks of 64 KB**: the largest picture (1280x1024x32, 5,242,880 bytes) is 80, 81 if not aligned; three such buffers up to 243; RiVA has 16 buffers of 640x360x2 or so, 8 blocks each.
- **A picture's marks live as long as a picture outside the card is shown**, not the engine's 1.2 ms, and those of ALL buffers named since then stay, or every flip would push again. They go with the mode.
- Naming a picture whose blocks are all marked costs nothing: no push, no walk.
- A length the map cannot hold (a wild modulo), or a negative step: write-through for everything, as S04. Never a wrong picture.
- A Copper write names nothing in the core. A buffer that only the Copper names is unmarked, and S04's "one CPU write is enough" no longer holds. So: when the Copper writes a naming register, EAGA asks for write-through for everything until the mode goes.
- Clears and values that are no listed mode mark nothing and push nothing (old software, `eaga.md` section 6).
- Tests to add: two and three buffers with the CPU drawing (no push after the first round), mode after address, modulo after address, negative modulo, flips by the Copper, a RiVA-like player with 16 buffers, engine and picture sharing a block when the engine's marks go.

**Second user (2026-12-30): Natty.** Samples that a program writes to Fast RAM and plays without a flush (usual on a V4, whose data cache writes through) must reach the memory. Natty will have an output
"I read this 64-byte block"; stores to those blocks then have to write through as well, and a block that is already changed in the cache has to be written out before Natty's first read of it.
Music plays all the time, so this must not slow down any other store. See `doc/natty.md`, "Fast RAM and the copyback cache" (branch cc-a01).

**To decide here (from RiVA, 2026-12-30):** a flip to a picture in the graphics card's memory needs no push at all, since that memory is cached write-through and never has a changed line (`ap68080.sv:117`).  S04 pushes anyway, because it looks at the address
only for "not 0".  With the map of blocks the named block is looked up in any case; leave the card out if S04 has not done so.

## Design (writer, 2026-12-31)

Switch `EXT_MAP` in AP68080 (0; needs `EXT_WRITER`), `EXT_MAP=1` in the superproject's build with `HONIG_COH`. Off = S04. Everything in `ap68080_dcache.sv`.

**What a store asks.** "Is my block marked?" A map of 16,384 bits, one for each 64 KB of the address bits 29-16 (1 GB), in half a block RAM. It is read beside the tags (DC1 to DC2), so the answer comes with the tag compare
and no path in front of it is longer; a marked block makes this one store write-through. The second port of the RAM marks: write 1, get the old bit. LUT RAM would cost 40 to 130 LUTs.

**When marks are made.** The names go through freely; only the store that *starts* a job (`$DFF25E`) is a gate, for nothing happens before it. The core keeps the upper halves of `tex`, `dst`, `zdst` (and `$DFF1EC`), the class of `size` and
whether `dstep` is 0 to 4. A small walker marks the blocks of a name as soon as it is written, 1 clock a block, and notes if one was new. A start waits (is issued again) until no name is on its way, no walk runs and nothing new is left to push.
So: `size` before or after `tex` is the same; a texture whose blocks are all marked costs a walk of 2 to 12 clocks beside the program and no push; a kept register is walked again when the marks have gone.

| Name | Blocks from its own on |
|---|---|
| `tex` | size 5 to 8: 2; 9: 4; 10: 12 (699,040 bytes with all levels, wherever it begins in a block). 0 to 2 are taken as 8 to 10, as `honig_tex` does; 3, 4, 11 to 15: everything |
| `dst`, `zdst` | 2: enough for 16,384 pixels x 4 bytes behind any address. `dstep` over 4 or negative: everything |
| a picture | as many as EAGA says, + 1 |

- `continue` jobs go on from where the last one stopped, and the address registers are not looked at. The core adds up the lengths since the last job without bit 15 (in units of 32 pixels). From 8,192 pixels on, or after the marks have gone, a continued job makes
  everything write-through. (A row of 1,920 pixels in runs of 16 is 120 units of the 256.)
- A depth pointer that is never used is marked all the same: speed, not correctness. Not marked: addresses in the card and below `$10000000` (a `zdst` of 0).
- A byte written into a name: everything, from then on (no program does it).

**The push** begins at the start store, once for all names since the last job, and writes only the dirty lines of marked blocks: their tags pass DC1 to DC3 for the push, so the map is read for them without anything new. Lines elsewhere stay dirty. An interrupt cuts it, as before.
**Marks go** when write-through ended until now (2**17 clocks after the last job): the walker clears the map, 145 us in the background; a job stops it. While EAGA holds a picture nothing is cleared.

**A dirty line that matches an engine's write modulo 4 MB.** To let it stay the dirty bits would need a second reader, and a copyback store under way to that line would still be lost. Instead no such line can be dirty:
- the wrapper says whether the engine's write went to the card (`ext_card`, DDR3 address `$Fxxxxxx`). The copy of the tags keeps "in the card" too, in the same 9 bits (a card's line with 7 bits of the tag). Lines of the card are never dirty. That is every demo we have;
- targets in fast RAM mark, in a second map of 64 bits, their blocks modulo 4 MB: a store there is write-through at any address with the same bits 21-16. Costs speed for 1/64 of fast RAM a block, only for programs that draw into fast RAM.

**Everything write-through, as S04** ("all"), stays the way out for what does not fit: it ends 1.2 ms after the last job, or for a picture when the CPU flips to one whose blocks are marked (no push needed then: nothing is dirty).

**EAGA.** S05 gives, beside `eaga_scr` and `eaga_hold`: `eaga_n`, the picture's length in blocks of 64 KB rounded up (`ceil(length / 65536)`, 7 bits), and `eaga_all`: high whenever `eaga_n` does not count, **with `eaga_hold` high or low** (a program writes the mode first, over an address in the card or 0, and the address behind it): length being added up, over 127 blocks, a negative step, a name
that did not come from the CPU (Copper, driver). `eaga_all` rises at the latest 16 clocks after the write of a new mode or modulo is acknowledged, and not for a write of the address or of the same mode.
- A store of the address asks once (as S04), is walked with `eaga_n` and goes when its blocks are marked and pushed: all marked = no push. In the card: free, with a mode as well (the core has the address): RiVA's flips cost nothing.
- Mode or modulo that is new: the length is not known before the store has gone, so "all" with a push as S04. It ends when the CPU **flips** (a store of the address, mode on, length known), not when the length is known: the first version did that, and `sim/kick` `ROM=eaga`
  step 16 showed a wrong picture at the Copper's first flip after a CPU store (dirty lines, and EAGA fetches at once). The same mode again is free, so RiVA's address and mode with every picture push nothing.
- `eaga_all` without a store of the CPU (a Copper write): the core pushes by itself and stays at "all" until the CPU flips. S04 needed one CPU write for that. **Limit:** CPU flips first and the Copper takes over: that first Copper flip may be shown with old lines, once.

**Natty** needs no marks: it asks for the 64-byte block before each read (`snd_req`, `snd_ln`, answer `snd_ok`), and the core writes that one line back if it is dirty; it is the path an instruction fill uses today (2 clocks if the set has no dirty line, about 15 and the writes if it has). Nothing else gets
slower, and a buffer that is refilled behind the play position is right at the next round. A mark would have needed that push as well. Switch `EXT_SOUND` (0). Natty then reads its line from DDR3 when `snd_ok` is there.

**Block size**: 64 KB, from the demos' own buffer sizes (T086, "Notes"); no trace taken. With 1 MB, Garden's lists and Beta's work data would share blocks with textures.

## Result

Built in AP68080 (`EXT_MAP`, `EXT_SOUND`; branch cc-h01) and wired here (`CORE_MAP=1`, needs `HONIG_COH=1`; `NATTY_COH` for the sound unit). Both off: S04, clock for clock. Details, tables and planted faults: `plan/planned/T086-write-through-by-block.md` in the core.

**Gain**, simulated. The whole machine (`sim/kick`, `ROM=eaga`, steps 50 to 58), clk_114 clocks for 8 KB stored and 8 KB read, changed and stored, twice, in fast RAM that no unit uses (31 Dec, with EAGA's real `eaga_n` and `eaga_all`):

| | S04 | H01 |
|---|---|---|
| a picture in fast RAM is on | 98,560 | 45,984 |
| behind a job into fast RAM | 98,560 | 45,536 |
| behind a job into the card | 98,592 | 45,984 |
| `honig_coh` as a whole (CPU and engine on the same data, nothing to gain) | 29,494,292 | 29,497,236 |

The core alone, near the board's memory times: a loop over 4 KB of work data beside a job 205,476 -> 41,593 clocks (41,815 with nothing in use); ten pictures with three targets in turn 3.19 -> 0.65 million.

**Pushes**: three targets in turn: 3 a picture instead of 1 when the marks go between two pictures, none while they stay; each writes only the dirty lines of the marked blocks. RiVA's address and mode with every picture: none.

**Decided by the writer**

- Everything stays write-through after a new mode until the CPU flips (above).
- A name written by bytes: everything until it is written as a whole, and the marks go. No program does it.
- 64 KB without a trace of real programs: the sizes the demos gave are enough to rule out 1 MB.
- The engine's names in the card are not marked, and lines of the card are told from others by `ext_card`: every demo we have.
- Natty asks for each 64 bytes, nothing is marked. **What Natty must do**: hold `snd_req` with the line until `snd_ok`, and only then send the read to DDR3; the read must go behind the posted writes of `ddr3_fastram` (behind its `wr_idle`, as the engine's jobs).

**S05 gives** `eaga_n` and `eaga_all` since `core-complete` 975f23a4 (`eaga.md` section 4); `sim/kick` has no stand-in for them any more.

**`eaga_hold` goes in bit 0 of the core's length while `eaga_all` is high** (`minimig_virtual_top.v`). The core pushes by itself when somebody else than the CPU has named a picture. `eaga_all` is high all day with Workbench's screen too, and `ext_busy` for every job of Honig: together that made everything
write-through from the first job on, no gain at all. The stand-in signals did not show it, the real ones did (`eaga.c` step 19). `eaga.c` now waits for the raster behind a new size, and its pictures lie further apart than the mode is long.

**Limit: a picture named once.** `eaga_all` is still high when the CPU's first address after the Copper, the driver, a reset or a new size leaves, so not that store but the next flip ends write-through. A program that names its picture once and never
flips stays at S04's speed. Not repaired, on purpose: a program that sets up its first picture with the CPU and then flips with the Copper looks the same until the Copper's first flip, and would have dirty lines there (`eaga.c` step 16): slow, not wrong.

**Not checked**: the board; a build (`syn/gate_t086.sh` in the core is for the main session); Natty as a unit that asks (`snd_req` is not wired, the core's bench has a model); a demo's own frame.

## Merged, 2026-12-31 14:05
Core 1c05e8e (cc-h01 a3bb437 with the two last repairs, cc-t088 c3f1084), superproject 3e41a5d8, switch `CORE_MAP=1`. Merge check and image i5a run. T089 (long answers to Natty) follows on cc-t089.

## Check after the merge, 2026-12-31 15:13
Superproject 3e41a5d8 with core 1c05e8e, on the rented machine, all right: `sim/kick/honig.sh` (6 healthy legs, 10 planted faults found), `natty.sh` (440 samples, 0 wrong), the Kickstart boot with every part on, `sim/ap080_port`, the core's lint and 11 programs, `tb_extw` with 4 x 100 seeds and its two faults.
Left: the processor check of image i5a, then the board (Masagin 27.6 fps, Garden 49.3 fps before).
