# H02 A whole cache line in one request

Into the plan by Paul, 2026-12-30: "Let's add the long bursts to the plan also to make the AMMX instructions more efficient."  The core's side is T045 in AP68080.  Step 1 (measuring) runs.

**When:** after S04 and H01 (all three change the CPU's data cache or its bus unit); before V01, whose wide path from the cache is worth little while the cache is filled slowly.

**Now:** a miss takes four requests of 16 bytes, one after the other: about 35 clocks each, 139 a line, 52 MB/s (board, p8a, 512 KB read with Masagin's STATS, 2026-12-28).  A DDR3 burst of 16 bytes lasts
4 clocks; the rest is the way there and back.  Four bursts behind one request: about 50 clocks, 145 MB/s (calculated, not simulated).  xSysInfo's 386 MB/s is the cache (its buffer is 64 KB) and will not change.

**Writes are worse** (Paul's question, 2026-12-30).  A dirty block goes out as four long words (`doc/MEMORY.md`: "Lines are written as four long-word requests"), and `ddr3_fastram.v` makes a DDR3 burst of
16 bytes for each, 4 bytes used.  A line that is dirty as a whole takes 16 requests.  Board, 2026-12-28: a write miss with one dirty block out takes 58 clocks more than a read miss, so about 15 a long word;
a whole dirty line then about 230 clocks (calculated), more than reading one.  A copy of a large block pays 139 + 139 + about 230.  So the write side comes first: one request of 16 bytes with its data and byte
enables, then up to four of them behind one request.
Neighbouring dirty lines are not written together, and will not be: only the victim of a miss leaves the cache, its neighbours are in other sets, and what a shared open row saves is a few clocks a line.

## Rules
- Every line fill from Fast RAM, data and code, in DDR3 and in SDRAM.  Writing back: each dirty block of 16 bytes is one DDR3 burst; the dirty blocks of a line go out behind each other in one request.  Not for noncachable accesses and chip RAM.  The graphics card's memory is cached write-through (`z3ram_rtg`, core `ap68080.sv:117`): its line fills gain too, it has no dirty blocks.
- The 16 bytes that the CPU waits for come first, and the CPU goes on with them as now: no single miss gets slower.
- Inside the controller a line stays four bursts, and the screen, Honig and Natty may go between them: their longest wait grows by one burst at most.
- No fetching ahead.
- The old one-request form stays behind a switch; off = the logic of today.

## Steps
1. Measure, no RTL: the miss time again, alone and with an RTG screen, on the board (a small program, also through SDRAM); then the core's simulator with a line answered in 50 clocks instead of 139, and a dirty block taken in one request instead of four (each alone and both), on Masagin, Garden, Ink,
   Gravity, Beta, the MP3 decoder and RiVA's picture part, and loops of AMMX over 512 KB.  Report the gain of each to Paul.  T045 asks for 5 % on at least one before anything is built.
   **Measured beside it, and only measured:** the CPU's writes to the graphics card gathered into requests of 16 bytes (they are write-through stores, a long word at a time).  A TrueColor picture of
   640x360 is 25 ms of card writes at 12.4 clocks a long word (board figure), about 8 ms at 15 clocks per 16 bytes (calculated, the 15 is an assumption).  Whether it is built is Paul's decision.
   What would have to send gathered bytes on their way: a store outside those 16 bytes, any read that goes to the bus, any noncachable or device access (so every register of Honig, the blitter, the screen), CPUSH, an interrupt entry, and a short time limit.
2. The port between core and controller (contract first: `doc/MEMORY.md` section 5 of the core), then DDR3, then SDRAM.
3. The benches of both controllers unchanged; the display's worst wait in `sim/rtg_ddr3`; an image; the same programs on the board.

Risks: the CPU's bus unit is in tight paths; a line that is on its way while something else (Honig, Natty, the chipset) writes into it: the rules of H01 and T083 have to hold for all four parts.
