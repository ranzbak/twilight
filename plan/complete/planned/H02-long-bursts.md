# H02 A whole cache line in one request

Into the plan by Paul, 2026-12-30: "Let's add the long bursts to the plan also to make the AMMX instructions more efficient."  The core's side is T045 in AP68080.  Not started.

**When:** after S04 and H01 (all three change the CPU's data cache or its bus unit); before V01, whose wide path from the cache is worth little while the cache is filled slowly.

**Now:** a miss takes four requests of 16 bytes, one after the other: about 35 clocks each, 139 a line, 52 MB/s (board, p8a, 512 KB read with Masagin's STATS, 2026-12-28).  A DDR3 burst of 16 bytes lasts
4 clocks; the rest is the way there and back.  Four bursts behind one request: about 50 clocks, 145 MB/s (calculated, not simulated).  xSysInfo's 386 MB/s is the cache (its buffer is 64 KB) and will not change.

## Rules
- Every line fill from Fast RAM, data and code, in DDR3 and in SDRAM.  Writing back: a burst only for dirty blocks that lie side by side.  Not for noncachable accesses, the graphics card's memory, chip RAM.
- The 16 bytes that the CPU waits for come first, and the CPU goes on with them as now: no single miss gets slower.
- Inside the controller a line stays four bursts, and the screen, Honig and Natty may go between them: their longest wait grows by one burst at most.
- No fetching ahead.
- The old one-request form stays behind a switch; off = the logic of today.

## Steps
1. Measure, no RTL: the miss time again, alone and with an RTG screen, on the board (a small program, also through SDRAM); then the core's simulator with a line answered in 50 clocks instead of 139, on Masagin, Garden, Ink,
   Gravity, Beta, the MP3 decoder and RiVA's picture part, and loops of AMMX over 512 KB.  Report the gain of each to Paul.  T045 asks for 5 % on at least one before anything is built.
2. The port between core and controller (contract first: `doc/MEMORY.md` section 5 of the core), then DDR3, then SDRAM.
3. The benches of both controllers unchanged; the display's worst wait in `sim/rtg_ddr3`; an image; the same programs on the board.

Risks: the CPU's bus unit is in tight paths; a line that is on its way while something else (Honig, Natty, the chipset) writes into it: the rules of H01 and T083 have to hold for all four parts.
