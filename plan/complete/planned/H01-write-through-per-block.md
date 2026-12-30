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
