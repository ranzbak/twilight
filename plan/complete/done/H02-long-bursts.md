# H02 A whole cache line in one request

Into the plan by Paul, 2026-12-30: "Let's add the long bursts to the plan also to make the AMMX instructions more efficient."  The core's side is T045 in AP68080.  Step 1 (measuring) is done, its result is at the end; steps 2 and 3 wait for Paul.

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

**Step 2, the contract (design only): [H02-contract.md](../H02-contract.md).**  It replaces the proposal at the end of this file and corrects two points of step 1: with H01's map the write side counts beside Honig as well, and Masagin copies to the card there too (10.5 ms a picture).

## Step 1: result (2026-12-31, branch `cc-h02` in both repositories)

**In short:** build the read side and the write side together, and put the card's gather register on top of the write side.  Both sides give Gravity 5 to 15 %, Masagin 10 to 16, Garden 1 to 16, Ink 20 to 21, the MP3 decoder 4.5, Beta 1.
The gather register gives more than that where the CPU copies its picture to the card: with both, Gravity +18 to +56 %, Ink +28.  Masagin with all three goes from about 6.1 to 4.7 M clocks a picture (+30 %, partly calculated).
The gate (5 % on one program) is met by Gravity, Masagin, Garden and Ink.  **But with Honig in use every store is written through: the write side and the gather register then give nothing, and Masagin and Garden use Honig when it is there.**  Their rows below are the versions without it.  RiVA gains 11 to 12 % in its output loop when that reads memory, 85 % in copies out of memory, nothing in the rest: 12.0 -> 13.2 to 13.6 pictures a second at best, not 20.

### What is modelled
Everything here is **simulated** with the core's RTL and a model of the memory behind its port (`tb/mem_port_model.sv`), unless it says otherwise.  Nothing was measured on the board tonight; its figures are those of 2026-12-28.
- *today*: 28 clocks before a read's first beat, 7 before a write (`+slowack=28 +wrack=7`).  A line 140 clocks (board 139), one dirty block out 62 more (board 58-69), a long write to the card 12.0 (board 12.4).  So the model fits the board within 4 %.
- *read*: a line is one request: first 16 bytes as today, then 4 clocks for each 16 (50 clocks); *read, slow*: 8 (62).  Code lines too.
- *write*: all dirty blocks of a line are one request, a long word a clock after the 7.  *Both*; *both, slow* with 4 more clocks for each further block, reads and writes.
- *gather*: stores to the card meet in a register of 16 bytes and go out as one request (17 clocks in the model; you asked for 15).  *Post*: the card takes a long word at once (5 clocks for each); optimistic, for behind the port a long word still takes its way.
- It needed a change in the core: an **experiment** in `ap68080_dcache/biu/backend.sv` behind `` `ifdef H02_EXP ``, chosen at run time (`+h02rd`, `+h02wr`, `+h02gw`).  Without the define the logic is that of today.  It is no RTL to ship: buffers of 1024 bits, no thought for timing.
- **Not modelled:** refresh, the display and Honig on the same memory (see the controller's bench below: 1 to 7 clocks a line), the SDRAM boards, turnaround between a write and a read (12 clocks at the controller, once a miss with a dirty victim: so *write* and *both* are too good by up to 12 of about 100 clocks a line
  where every victim is dirty), interrupts, Honig in use (all stores are written through then, no line is dirty: the write side gives nothing there; that is H01).

### Loops over 512 KB, clocks for each 64 bytes
| Loop | today | read | read, slow | write | both | both, slow | memory without delay |
|---|---:|---:|---:|---:|---:|---:|---:|
| read, one long word a line | 140 | 50 | 62 | 140 | 50 | 62 | 22 |
| read, MOVE.L or 64-bit LOAD | 152 | 62 | 78 | 152 | 62 | 78 | 34 |
| write, one long word a line | 202 | 112 | 124 | 174 | 84 | 96 | 50 |
| write, MOVE.L or STORE | 342 | 252 | 264 | 198 | 108 | 131 | 74 |
| copy, MOVE.L | 509 | 329 | 353 | 356 | 176 | 211 | 113 |
| copy, LOAD and STORE | 513 | 334 | 357 | 360 | 181 | 215 | - |
| texture turned 34 degrees, each pixel 1/8 of a line | 207 | 176 | 179 | 179 | 147 | 153 | - |
| the same, not turned | 220 | 175 | 181 | 191 | 146 | 154 | - |

A copy goes from 14.3 to 41 MB/s, a read with LOAD from 48 to 117.  64-bit instructions are no faster than MOVE.L here: the memory is what counts, not the path from the cache (V01).
A line with one dirty block costs 70 clocks to write back today and 39 as one request; with four dirty blocks 217 and 53.  (Calculated from the table; these loops start with a clean cache, so 1/8 of the write-backs is missing.)

### Programs
Speed gained, in percent; the share of clocks lost in misses today is that of data misses with their write-backs.
| Program, picture or piece | clocks today | in misses | read | write | both | both, slow | both + gather |
|---|---:|---:|---:|---:|---:|---:|---:|
| Gravity, 13 s, with its way to the card | 2,850,209 | 17 % | +5.1 | +8.9 | +15.0 | - | +56.2 |
| Gravity, 60 s, the same | 3,336,147 | 6 % | +1.6 | +3.3 | +5.1 | - | +18.0 |
| Masagin, 62.25 s, without its way to the card | 4,472,313 | 11 % | +5.4 | +4.0 | +9.9 | +8.8 | (1) |
| Masagin, 192.75 s, the same | 6,670,573 | 18 % | +7.1 | +7.9 | +16.2 | +14.5 | (1) |
| Garden, picture 600, the same | 359,557 | 4 % | +0.7 | +0.6 | +1.3 | +2.5 | (1) |
| Garden, picture 2915, the same | 3,611,252 | 20 % | +7.3 | +7.5 | +16.0 | +14.5 | (1) |
| Ink (not FINE), its first picture, with its way to the card | 5,952,393 | 24 % | +7.7 | +11.5 | +21.2 | - | +28.4 |
| Ink, the second picture | 5,637,204 | 24 % | +7.9 | +10.4 | +20.1 | - | +27.7 |
| MP3 decoder (`mpega.library` 2.4), a frame of 1152 samples, mean of 3 | 314,221 | 6 % | +1.7 | +2.7 | +4.5 | - | = both |
| Beta, 98 s, warm caches | 3,564,665 | 1 % | (+0.4) | (+0.5) | +0.9 | - | = both |
| Beta, stores written through, as while Honig is in use | 4,181,769 | 0 % | (+0.0) | (+0.0) | +0.1 | - | = both |

- The programs' own benches, with their data, run on this PC and (Gravity, Ink) on the VMs.  Masagin, Garden and the MP3 decoder print a checksum of their result: the same in every column.  Gravity, Ink and Beta print none: they ran to the end, their pictures were not compared.
- Figures in brackets (Beta) are calculated from counters, not run.  "-" did not run.  "= both": the bench writes nothing to the card.  (1): without the way to the card, see below.
- Garden 600 is so short that where its code lies counts for more than the memory: *both, slow* came out faster than *both*.  Differences of a point mean nothing.
- Memory without delay is the end of the road: no request shape gains more than the "in misses" column allows.

### Writes to the card (addition of 2026-12-30)
| Loop, clocks a long word | today | gather | post | both |
|---|---:|---:|---:|---:|
| MOVE.L, MOVEM.L, 64-bit STORE | 12.0 | 4.3 | 5.0 | 2.2 |
| MOVE16 | 12.0 | 4.3 | 5.6 | 3.6 |
| MOVE.W, two of them | 24.0 | 5.1 | 10.0 | 3.6 |
| MOVE.L with 12 clocks of work after each | 12.0 | 12.0 | 12.0 | 12.0 |
| `to_card()` (Gravity, Masagin, Garden), 640x360x16, all blocks written, rows from the cache: M clocks a picture | 1.59 | **0.71** | 0.80 | 0.66 |
| ... rows out of memory | 2.41 | 1.51 | 1.62 | 1.36; with H02 both and gather 0.93 |

- MOVEM, MOVE16 and STORE are no faster than MOVE.L today, and gather serves all alike.
- **Masagin, Garden:** their benches do not contain the way to the card.  With the `to_card()` line above (calculated): a picture of Masagin at 62.25 s is 4.47 + about 1.6 M clocks; gather takes 0.88 M off, +17 %; with both and gather 4.07 + 0.61, **+30 %**.  At 192.75 s 56 % of the blocks are left out:
  about 0.39 M off 7.4, +6 %.  Garden sends only what has changed: at most the same 0.88 M, less in most pictures; how much was not measured.  Both draw on the card with Honig when it is there, and then nothing of this applies.
- **Ink, Gravity** have the card in their bench: gather alone gives Gravity +29.8 % (13 s, the whole picture is written: 115,200 long words) and +11.7 % (60 s, 69,272); with both sides of H02 +56.2 and +18.0; Ink with both +28.4 and +27.7 instead of +21.2 and +20.1.
- **RiVA: nothing.**  Its loops write to the card every 14 (TrueColor) and 22 clocks (16 bit), more than the 12 a write takes; the store buffer is never full.  It writes two rows in turns, so a gather register of one block gets 8 bytes at a time.
- Gather sits on the write side of H02 (one request with data in beats); alone it needs that port first.

### RiVA (the loops of `~/.cache/riva-bench`, copied; its "today" reproduced to the clock)
| One strip 640x16, warm pass | today | read | write | both | gather | both + gather | a picture of 640x360, today -> both |
|---|---:|---:|---:|---:|---:|---:|---|
| **16 bit out, from memory** | 135,878 | 122,278 | 135,878 | 122,278 | 135,122 | 121,978 | 26.9 -> 24.3 ms |
| ... from the cache | 110,628 | 110,628 | 110,628 | 110,628 | 110,600 | 110,600 | 21.9 ms, no change |
| TrueColor out, from memory | 173,379 | 154,499 | 173,379 | 154,499 | 172,313 | 154,801 | 34.4 -> 30.6 ms |
| ... from the cache | 143,314 | 143,283 | 143,314 | 143,283 | 143,286 | 143,255 | 28.4 ms, no change |
| luma copy, 40 macroblocks, MOVE.L, from memory | 55,311 | 29,927 | 55,311 | 29,927 | 55,280 | 29,899 | 11.0 -> 5.9 ms |
| ... 64-bit LOAD/STORE | 53,864 | 29,399 | 53,864 | 29,399 | 53,833 | 29,371 | 10.7 -> 5.8 ms |
| inverse DCT and add, 40 blocks, cached | 22,987 | 22,721 | 22,823 | 22,557 | 22,959 | 22,529 | depends on the film |

Milliseconds at 113.44 MHz, the core's clock (139 clocks = 1.22 us on the board fits only that); at 56.7 MHz, as the request said, all would be double.  22.5 strips a picture.
Against the board (Paul, film 640x360 in a window on a 1280x720 screen of 16 bits: 11.96 pictures a second without sound = 83.6 ms, 9.2 with): 16 bit out gives 2.7 ms, the luma copy 5.0 ms if every block is copied out of memory, the
colour planes about half of that again (calculated).  So 83.6 -> 73 to 76 ms, **12.0 -> 13.2 to 13.6 pictures a second**, without sound, at best.  TrueColor out (Paul's aim) takes 7.5 ms more a picture than 16 bit from memory today and 6.4 ms more with both; it gains 3.7 ms.
**H02 does not bring RiVA to 20; its time is in the instructions of the loops.**  Limits: the pictures are zeros, the output was not compared, the "card" is written-through memory in this bench.

### The controllers (`sim/ddr3_burst/run.sh`, the real `ddr3_sched.v` and `sdram_ctrl.v`)
`ddr3_sched`, clocks at its CPU port from the first request, every read to a random row (so with precharge and activate); mean of 300 to 500 lines.  17 clocks between two single reads stand for the way through wrapper and core (chosen so that a line costs today's 139).
| Beside it | writes of 16 bytes before | four single reads: the line | four in a row: first 16 bytes | the line | longest |
|---|---:|---:|---:|---:|---:|
| nothing | 0 | 140.5 | 25.1 | **37.1** | 66 |
| nothing | 1 / 4 | 153.8 / 158.3 | 35.4 / 36.9 | 47.4 / 48.9 | 68 |
| the display, 1280x720 in 32 bit | 0 | 147.5 | 26.4 | 38.4 | 75 |
| the same | 1 / 4 | 169.7 / 181.9 | 39.1 / 43.8 | 51.1 / 55.8 | 97 |
| display and a blitter that writes without a pause | 0 | 267.3 | 58.6 | 71.3 | 113 |
| the same | 4 | 264.2 | 52.8 | 65.7 | 115 |

- The other 48 bytes come in **12 clocks**, with the display too: the row is open, and the four reads are in the queue together.  With today's way there and back (139 / 4 = 35 for the first) a line would take 47 clocks: the 50 of the model is right, the slow variant is not needed.
- A write of 16 bytes is taken in 3.5 clocks, four in 9.5 (posted); they cost the read after them 10 to 12 (turnaround).  Refresh is the longest case, 30 to 40 clocks more, once in 882.
- The display never ran dry.  Its FIFO's lowest level (of 128 blocks): 119 with single reads, 115 with bursts; with the blitter 112 and **71**.  Enough, but step 3 has to look at 1080-wide modes and Honig.
- `sdram_ctrl`, 64 bytes as 16 long words, 4 clocks between them (that number is a guess): read 155 clocks, write 246; with the chipset in three of four slots 174 and 257; in bank 0 (chip RAM's) 222 and 623.  A slot moves 16 bytes in 16 clocks and a line's four blocks lie in one bank, so
  **at best** 64 clocks and about 20 for the first: 85 instead of 155 (calculated).
- The display's cost on the board and the SDRAM boards' real figures: `MemRate` (`amiga_sw/MemRate`) prints them; it has run in the emulator only.

### Does the experiment compute the right thing?
18 of the core's directed programs (`tb/h02func.sh`; about 40 were planned, the time on the VM ended), three memory speeds each:
- *read*, *write*, *both*: 119 runs pass, 41 reached the clock limit (`t_cas`, `t_cpushcode`, `t_cpushirq`, `t_cpushpatch`; the core without the experiment reached it in the last three too: **no verdict** there), one fails: `t_cpushirq` 105, its limit of 5 us, which the core without the experiment misses as well at the board's memory speed.
- *gather* for the card: `t_cmodes` 9 and `t_cbsplit` 30 count single transfers and must fail.  `t_cpushirq` 102 is a real one: it writes fast RAM under an uncached second address and reads it cached under the first; the line fill overtakes the gathered store.  (Read from the test's source, not traced.)
  So gather may only take the card's RAM, by a region input, never "not cached" alone.
- *gather* for written-through fast RAM (`+h02gw=2`) returns wrong data (`t_cache` 13; `t_irq_fuzz` and `t_m16u` fail with it too) and Beta's two passes gave +11 and -6 %: dropped, no figure above uses it.

### Recommendation
1. **Both sides of H02, DDR3 only, and the gather register with them.**  Measured apart, the two sides are worth about the same in Masagin, Garden and the MP3 decoder; the write side is worth more in Gravity and Ink.  They share the port, the counters and the tests.  If only one: the read side; it needs fewer LUTs, works with Honig in use too, and is all that RiVA's loops need.
2. SDRAM later or never: few programs' data lie there while DDR3 has room, and its slots allow half the gain.
3. Before RTL: run `MemRate` on the board (3 minutes), because *write* rests on `+wrack=7`, one number from one loop.
4. An idea, not modelled: read the victim into the write buffer, fetch the line first and write afterwards.  It hides the write-back behind the fill (up to 20-40 clocks a miss with a dirty victim) and the buffer is there anyway; the write has to stay before any read of the same line.
5. H01 stays worth doing: with Honig in use no line is dirty and every store goes out alone (Beta that way: +17 % clocks, simulated).

## Proposal: the port between core and controllers (paper, nothing built)

One rule for all: what is not said here stays as in `doc/MEMORY.md` section 5 of the core.  Off = `mem_blk` is always 0.

**Core to wrapper** (`mem_*`; three new signals out, none in)
| Signal | Meaning |
|---|---|
| `mem_blk[3:0]` | 0: a request as today.  Otherwise the 16-byte blocks of the line `mem_addr[31:6]` that this request is about, with `mem_line` and `mem_size` = long |
| `mem_wbe[3:0]` | write with `mem_blk`: the bytes of the long word on `mem_wdata`; stands and changes with it |
| `mem_write` with `mem_line` | new: data in beats.  The first long word stands with the request; after each `mem_ack` with `mem_burst` the next one stands in the next clock |

- Read: `mem_blk` = 1111 only.  16 beats; the block of `mem_addr[5:4]` first, then upwards round the line; inside the first block the wanted long word first, as now; the others from their first long word.
  There may be clocks between any two beats, so the screen, Honig and Natty go in between.  The CPU goes on after the wanted long word's block, as now.
- Write: the named blocks from the lowest up, four beats each.  The line's data are read out of the cache one long word a clock while they go out; no beat may be asked for before the third clock of the request.
- One request at a time.  A read sees every write before it.  An address that cannot do it (chip RAM, a 16-bit region) answers without `mem_burst`: the core then asks as today, so a wrapper without H02 still works.
- A write of the chipset, Honig or Natty into a line that is on its way: compared by line number, not by block, from the request to the last beat (T083 does that today for a line of four requests).

**Wrapper to `ddr3_fastram`** (beside `line_req`, `line_ack`, `line_rdat[127:0]`)
- `line_blk[3:0]`: `line_ack` becomes a pulse for each 16 bytes.  A block's data stand for four clocks only (`ddr3_sched` holds `p0_rdata` until its next read); the core takes a long word a clock, so no buffer is needed.
- `line_we`, `line_wdat[127:0]`, `line_wbe[15:0]`: one block.  The combine buffer of the RTG window (`wc_*`, 16 bytes with byte enables) is just that register: the beats go into it, for every address, and a full one leaves at once.
- `ddr3_sched` does not change: it takes four reads into its queue in four clocks and returns them four clocks apart; writes are posted, eight fit.

**Wrapper to `sdram_ctrl`**: the same line port, 16 bytes a slot.  A line lies in one bank, and the two slots of a round need two banks, so a line takes four rounds of 16 clocks at best; keeping the row open for two slots
would mean new bank rules in a controller that the chipset's timing hangs on.  I would leave SDRAM as it is until the DDR3 side is measured on the board; the fallback above covers it.

**LUTs (guessed from I220 and the parts' widths, not synthesised):** core 150-250 (write buffer of 16 long words in LUTRAM, the sequence, the block counter), wrapper and `ddr3_fastram` 100-150.
Tight places: `mem_wdata` gets one more source in the bus unit; `line_ack` to the first beat.

### A gather register for the card (paper)
- **Where:** in the core, between the store buffer (4 long words) and the bus unit.  There all stores pass in order, and the store buffer empties at a long word a clock instead of one in about 12.  Behind the port it would
  not help: `ddr3_fastram` already gathers the RTG window's writes into 16 bytes (`wc_*`); what costs 12 clocks is the request itself, once for each long word.
- **What goes in:** stores to memory that is not cached and that the wrapper marks as the card's RAM (`z3ram_rtg` and the like; the core knows only "not cached", so this needs a region input; without it a cached read of the same memory under another address gets old data, `t_cpushirq` 102), any size, not locked, not across 16 bytes.
- **When it must go out:** full; before any store that does not fit (another 16 bytes, a register of RTG, EAGA, Honig or the chipset, fast RAM that is written through); before a read that is not cached, and one of its own line;
  NOP, CPUSHA/CPUSHL, STOP, RESET, a locked access and an interrupt taken all wait for "store buffer empty" today: that signal gets "and the register too", which also empties it; and after a time without a new store, so that
  the last pixels appear: 32 clocks in the experiment (0.3 us).  Bus errors: none come from the card's RAM; a late one would be reported for the block, not the long word.
- **What can go wrong:** the order between card RAM and registers.  All of a CPU's stores leave in program order, so a Honig or blitter start after the pixels stays after them.  Honig, the blitter and the display read the card themselves: they see
  the pixels when the register is out, as with the store buffer today, only up to 32 clocks later.
- **Cost (guessed):** 16 LUTs of LUTRAM or 128 flip-flops for the data, 16 + 28 flip-flops for bytes and address, about 60-100 LUTs with compare, timer and rules; the write in beats is the port above, so on top of the write side of H02 it is cheap, alone it needs that port first.

Coordinator, 2026-12-31: "with Honig in use the write side gives nothing" holds for the core of today, where every store is written through then.  H01 limits that to the blocks that Honig uses; the write side has to be judged again with it.

**Paul's yes to step 2, the contract between core and controller, 2026-12-31 ("go 1,2,3").** RTL only after image i5a shows the space, and after Paul has seen the design's size.

**Paul, 2026-12-31: "start building long bursts".** Order A, B, C (`../H02-contract.md`), an image with A alone first; the gather register after those have run on the board.

**Paul, 2026-12-31 15:45:** "let's wait for H02", "put that image on the board when it finishes".  So the next image on the board is the first one with H02 (it has H01 too); i5a is kept as the step before it and is not loaded.  Conditions as always: timing met, the processor check through, the boot watched over serial; if it does not boot, i4c again.  Then Ocean Machine (hanging notes in heavy effects), Masagin (27.6 fps) and Garden (49.3).

## Critic of part A (2026-12-31 18:00)

No failing case; Kickstart 3.1 reaches its first disk access with POST=1 in simulation (776.5 ms).  `DDR3_POST` stays 0 by default and in no image but i6b until i6a's black screen is explained.  To repair by the author: the card's blitter waits for a pause in the CPU's stores (`rtg_blit2.v:98`, up to 8,214 clocks measured), the port bench stays inside one board, `store_rules.sv` misses two kinds of fault.  Open: a stricter reset test.  Bench: cc-h02crit 16f74a38, `sim/ap080_port/crit`.

## Step A: built, 2026-12-31 (branch `cc-h02`, the core unchanged)

`DDR3_POST=1` (off by default): what it does, its paths, who reads memory behind the CPU and its limits are in [H02-contract.md](../H02-contract.md), section 6.

**Off is today's netlist**, proven with yosys (sequential equivalence, the image's parameters, base a7f83091): `ddr3_fastram` 828 cells, `TG68K` with the sequencer 8,374, `minimig_virtual_top` 3,272, none unproven.

**Speed**, simulated, clocks (`sim/ap080_port`, real `TG68K`, `ddr3_fastram`, `ddr3_sched`), in brackets with a 1280x720x32 screen:
| | off | on |
|---|---:|---:|
| a store, long word | 12.1 (12.1) | **8.1** (8.0) |
| a line read | 153 (155) | 153 (155) |
| a read with one dirty block out | 221 (242) | 210 (225) |
| a read with four dirty blocks out | 386 (419) | 331 (341) |

**Size**, by hand about 10 LUTs and one flip-flop, no block RAM; yosys' own differences are larger than that and have both signs.

**Tests** (simulated)
- `sim/ap080_port`, `LEGS=post`: random programs with stores of every size, misaligned ones too, beside reads of the same 16 bytes, not cached, written through and copyback; alone, beside a screen and an engine, with resets at any time.  The DDR3 model of this bench is now the real front end and scheduler, for all its legs.
- `store_rules.sv`, in this bench and in every DDR3 run of `sim/kick`: every byte that the CPU was told is written must reach the controller; the fence may be up only when none is left; a reset loses none; none stays for ever.
- Whole machine with `POST=1` and the map (`CORE_MAP`) on: `honig.sh` plain, coh, eaga, map, mapc, earegs; `natty.sh`; `memtest.sh` with the DDR3 (six legs, without Honig and the map): all pass.

| Planted fault | Found |
|---|---|
| `postidle`, `xidle`: the fence without the combine buffer | yes, in the port bench and in the whole machine |
| `xrst`: a reset that does not wait for the sequencer | yes, but only with a memory that takes nothing for up to 4,000 clocks (`+stall`) |
| `xpend`: Natty's wait without the store in the sequencer (a model of `cc-a03`'s wait in the port bench) | yes, with the same memory; in the whole machine (`fill`) not |
| `ntwc`: Natty's wait without the combine buffer (trial merge with `cc-a03`, whole machine) | yes |
| `xread`, `xline`: a read or a line read that does not send the buffer out first; `xsame`: a store to other 16 bytes put into it | yes |

- **The reset and Natty's wait: both are belts.**  The core says "ready" at least seven clocks after its last store's answer, and before a reset it goes through its whole cache; with a memory that answers as ours does the store is gone by then.  900 resets without the held-up memory never needed the wait.
- **The fence without `wpend` cannot be missed by any test** (reason in the contract, section 2); it stays because it costs one input and does not rest on clock counts.
- Trial merge with `cc-a03` (e8131053, and the core of `cc-t089` as it lay there uncommitted at 15:00): `natty.sh fill` reads two of 107,294 lines without an answer from the core, both in steps on the SDRAM, and 4 of 401,074 samples are wrong.  **With `DDR3_POST=0` the same: one line, 4 samples.**  So that is left over from A03 and T089, not from A; the longest answer is 1,049 clocks with A, 1,119 without.
- The core cuts misaligned stores into aligned pieces, so the sequencer never has a second half to write.  `store_rules` stops the run when that changes: then a reset between two halves needs its own planted fault.

**After the critic of A** (`cc-h02crit` 16f74a38: no lost, late or misplaced store, no hang)
- The RTG blitter waited for a pause in the CPU's stores (8,214 clocks beside 1,024 of them): repaired, contract section 6.  `sim/kick/honig.sh blitf blitfteeth`: 59 clocks at the most, with a memory that is held up too; both planted faults found.
- `rnd_store.py` now stores to four areas with the same low 24 address bits, in three boards; `xhiadr` (those bits left out of the combine buffer's compare) is found.
- `store_rules.sv` now also sees an old value behind the last one and a byte that nobody stored; `xoldbe`, `xbeold` are found, and `tb_store_rules.sv` tests the rules themselves.

## Step B: built, 2026-12-31 (branch `cc-h02` here and in the core)

`DDR3_LINE64=1` (off by default, independent of `DDR3_POST`; needs a core with `LONG_LINE`): what it does and its paths are in [H02-contract.md](../H02-contract.md), section 7.

**Speed**, simulated, clocks (`sim/ap080_port`, real `TG68K`, `ddr3_fastram`, `ddr3_sched`), in brackets with a 1280x720x32 screen:
| | none | A | B | A+B |
|---|---:|---:|---:|---:|
| a store, long word | 12.1 | 8.1 | 12.1 | 8.1 |
| a line read | 153 (155) | 153 (155) | **49** (60) | **49** (60) |
| a line read, and written | 177 | 177 | 74 | 74 |
| a read with one dirty block out | 221 | 210 | 115 | 106 |
| a line read and written in full, four dirty blocks out | 386 | 331 | 284 | 229 |

Beside a unit that reads without a pause a line takes 168 clocks (227 today); the screen's FIFO stays at 109 of 128 or more, its longest wait is 91 clocks (91 today).

**Programs**, simulated clocks in all, less than without (the core with a memory model that answers at the board's speed):
| | A | B | A+B |
|---|---:|---:|---:|
| `bench_burst` | -8.1 % | -21.9 % | -30.0 % |
| copies to the RTG card (`tocard`) | -19.6 % | -14.0 % | -33.6 % |
| Gravity's kernels | -8.4 % | -6.9 % | -15.3 % |
| Ink's kernels | -8.3 % | -11.2 % | -19.5 % |

Calculated from step 1's measurements, not simulated with the RTL: B alone Masagin +5.4 to +7.1 %, Garden +0.7 to +7.3 %, RiVA 12.0 to 13.2-13.6 pictures a second.

**Size** (yosys, xc7): the sequencer gets smaller (LUT/FF 584/176, with B 456/177, A+B 468/178), the front end 1668/536, with B 1592/546, A+B 1697/546; the scheduler's rule is inside yosys' noise; the core's bus unit 198 LUTs both ways, 2 flip-flops more.  No block RAM.

**Tests** (simulated; the tree is the merge with core-complete 11759cbe unless said otherwise)
- Both switches off: the netlist is core-complete's, cell by cell (`sim/eaga/whole.sh`, `EAGA=1`): `TG68K` 8,408, `minimig_virtual_top` 3,339, `ddr3_fastram` 830, `ddr3_sched` 2,681, `ddr3_top` 857 cells proven, none open.
  The core with `LONG_LINE=0` is core main (`ap68080_biu`, 292 of 292 cells).
- `sim/ap080_port` (`LEGS=post`; all of it with 3 seeds and the planted faults on c85d3259, before the merge, and once more with one seed after it): the port's own programs, random stores and reads in three boards, resets in the middle of a line, a screen and a unit beside it; the rules of `tg68k_rules.sv` and `store_rules.sv` at every clock.
- `sim/kick`: the whole machine with `POST=1` (blitter's fence, coherence, map, Natty) and with `POST=1 LINE64=1`: Honig, EAGA, their coherence, the picture map, Natty, the RTG blitter's fence, memory test.
- `sim/natty/post.sh`, `fence.sh`, `coh.sh`, `push.sh`; `sim/ddr3_burst`; `sim/rtg_ddr3` `720p32`, with `MUT=nofence` found.
- The core: its tests and the coherence test of H01 with `LONG_LINE=1`.

**Planted faults of B, in the port bench, all found:** 64 bytes for every read of 16 (`lall`), a long word shown a clock too early (`learly`), a single read marked as a burst (`lburst`), the blocks in the wrong order (`lorder`), the answers under way not counted (`lfly`) and an old answer taken for the new line (`lstale`), both with a reset in the middle, no end to the wait beside a unit without a pause (`lage`), the other ports' turn ignored (`lturn`; only just: the screen's longest wait is 96 clocks, the limit 95, right is 91).

**One condition** (written in `TG68K.vhd`): behind a line `x_req` must be low for two clocks, else a sequencer sees a request in its first clock.  The core takes three with `LONG_LINE`; without it 16-byte requests follow each other after one, and `tg68k_rules.sv` stops the simulation.  So `DDR3_LINE64=1` with a core that does not ask for whole lines is refused by the build script and by `sim/kick/run.sh`.

**Not done:** no board run, no timing; Natty's `fill` and `wait` (`sim/kick/natty.sh`, with `POST` and `LINE64` in the environment) need a core with T089 and wait for its last form; Masagin, Garden and RiVA with B are calculated, not simulated.  6235551b (the blitter's fence) was simulated together with B only; alone it has the netlist proof.

**Board** (Paul, 2027-01-01, image i11a: A and B, without 8a and C; in brackets the image before, at 113.44 MHz): a line of 64 bytes that is not in the cache takes 474 and 410 ns to read, 54 and 47 clocks (1294 and 1234 ns, 147 and 140 clocks), and
1014 ns to write, 115 clocks (1871 ns, 212 clocks).  Plain writes to the card 54.2 MB/s (37.6).  Masagin 30.8 pictures a second (27.6), Ink 23.5 (20.0), Garden 49.5 (49.3, the screen's limit).

## Step 8a: stores one behind the other, built, 2026-12-31 (branch `cc-h02` here, `cc-h02d` in the core, from 12e3642)

`STORE_B2B=1` (off by default, no DDR3 switch needed): what it does and its paths are in [H02-contract.md](../H02-contract.md), section 8.

**Speed**, simulated in `sim/ap080_port`, clocks a store of a long word (in brackets with a 1280x720x32 screen): 10.1 without the DDR3 switches (12.1 before), **6.1** (6.0) with `DDR3_POST=1` (8.1 before).
The programs' gain is the table in section 8, measured with a model, not with this RTL: Gravity +11.5 and +4.1 %, Ink +2.3 %, copies to the card +28 and +22 %, all over A+B.

**Size** (yosys, xc7, the bus unit alone, `LONG_LINE=1`): 198 -> 205 LUTs, no flip-flop, no block RAM.

**Tests** (simulated)
- Off: `ap68080_biu` is core 12e3642's, cell by cell: 293 of 293 cells proven with `LONG_LINE=0`, 294 of 294 with 1.  The other files only hand the parameter on; 180 runs of old and new core side by side, every output equal in each of 236 million clocks.
- The core's programs (`tb/run_tests.sh`), `STORE_B2B=1`: all pass in the four memory modes, and again with `LONG_LINE=1`.  Bus errors (on any of 16 stores in a row, and the last one), interrupts, snoops, registers and uncached stores have programs there.
  With the ports for the units (map, screen, sound), `LONG_LINE` and three slower memories all pass but `t_early`, `t_nmi_gone`, `t_icway` and `t_overlap`, and those fail the same way with `STORE_B2B=0`: their limits are not made for such a memory.
- 150 random programs in lock step with the AP68040: no difference.
- Order: every write on the bus, with and without `STORE_B2B`, 167 programs in two memory modes.  285 of 334 runs give the same writes in the same order (3.9 million).
  The rest end at the bench's time limit at another place, or take interrupts or store clock counts (`t_addxloop`, `t_ammx_rand`, `t_cpushirq`, `t_exg`, `t_ftrans`, `t_m16u`, `t_overlap`, `t_pairst`, `t_reset`, `t_s1irq`, `t_vec20` and a few more): an interrupt that comes at the same clock meets another instruction.  I looked at these by hand and saw frames, counters and clocks only, not at each write.
- Bench of the bus unit alone (`tb/unit/tb_biu.sv`, new): every store leaves once, whole and in order, none behind a bus error before that is reported; all four settings.  `tb/b2b_faults.sh`: 8 planted faults, 8 found.
- Map, screen and sound (`tb_extw`, `tb_h01crit`), fills (`tb_fill`, 150 programs): pass.  Two runs of `tb_extw` with 40 programs end with "too little has happened with the map", which is a count of the bench and the same without 8a; 60 programs pass.
  `tb_h01real` case 10 (the picture's address comes behind an interrupt) fails, with `STORE_B2B=0` as well: not 8a's, for the owner of the map.
- `sim/ap080_port` with `B2B=1`, 3 seeds: 53 legs that must pass do, 31 that must fail do.
- Whole machine, `POST=1 LINE64=1 B2B=1`: `memtest.sh` (16 legs), `blitf`, `coh`, `eaga`, `earegs`, `map`, `mapc` pass.
  `honig.sh plain` failed in test 03, "the blitter's busy bit is 1 behind the start of a job", at the job of one pixel.  Not an order that 8a changes: with and without it the start is at the unit 2 clocks after the store's request, busy is high one clock later, and the read leaves at 7 or 8; the job is over at 94.
  The read's 7 MHz cycle ends at 80 clocks without 8a and at 112 with it (measured in the waves by the critic), for the program came a few clocks earlier to a bus of rounds of 16.  The bit is sampled 3 clocks before the end: at 77 it is still 1, at 109 it is 0.  With `LINE64=0` the same program meets another phase and passes with 8a.
  Without 8a such a short job can be missed as well: of 371 reads behind jobs of 1, 2, 3 and 6 pixels, at different phases of the bus, 62 find the bit at 0, without 8a and with it (those that end 4 clocks or more behind the job).  `$DFF264` read straight behind the start always says busy.
  `honig.c` no longer asks that of one pixel (changed, not yet run: the test image needs a compiler that the rented machine does not have).

**With T089 behind it** (core `cc-t089m`, merged on `cc-h02c`): `dw_bus` is high exactly while a store is on the bus, checked in `tb_biu` in every clock; `tb_extw` with sound, map and screen passes 60 programs, and 40 with resets and CINV.
With `+gap=3` the bench's limit "the sound waits behind stores" (4 clocks) was met once in 60 programs: a fill ended in the clock in which a fetch asked.  The wait there ends one clock later; the limit is 6 on `cc-h02c`.

**Not done:** no timing, no board.

## Step C: the dirty blocks of a line in one job, built, 2027-01-01 (branch `cc-h02c` here and in the core, on T089 and 8a)
`DDR3_LINEW=1` (off by default): what it does, its signals and its paths are in [H02-contract.md](../H02-contract.md), section 8, "Step C as built".

**Speed**, simulated in `sim/ap080_port`, clocks, loop included (in brackets with a 1280x720x32 screen)
| | A+B | A+B+C |
|---|---:|---:|
| a store, long word | 8.1 (8.0) | 8.1 (8.0) |
| a line read, nothing dirty | 49 (60) | 49 (60) |
| ... one dirty block out | 106 (135) | **93** (114) |
| ... four dirty blocks out | 229 (240) | **137** (144) |
| a store that throws such a line out | 215 (224) | **126** (140) |

The sketch of section 8 had 84 (108) for one block and 115 (127) for a store that throws out four: the real one is 9 and 11 clocks slower, for the reading starts behind the answer.  That is about the column "4 clocks more a block" there: +6 % on Gravity's heavy scene, +7 on Ink.  The programs have not been run again with the real one.

**Size** (yosys, xc7, each unit alone; the mapper's own noise is some 10 to 50 LUTs)
| | off -> on, LUTs | flip-flops |
|---|---:|---:|
| bus unit | 204 -> 216 | +4 |
| data cache | 2769 -> 2836 | +3 |
| `ddr3_fastram` | 1678 -> 1681 | +9 |
| `ap040_ram_seq` (no switch: before -> after) | 468 -> 417 | +1 |

No block RAM.  The data cache costs more than my 12 LUTs by hand.
**In the image** (trial i12t by the coordinator: i11a's switches, `STORE_B2B=1 DDR3_LINEW=1`, these sources, not for the board): 88 LUTs more for 8a and C together (50,676), 15,632 slices (98.6 %), every clock met: WNS +0.120, WHS +0.036.

**A fault found on the way**, in `ddr3_fastram`, repaired: when a store waited behind the last block of a line, the next line got room all the same, and its first long word overwrote that store.
The random programs did not see it at first, for they had no uncached store between two lines that leave; now they have (`rnd_store.py`), three legs then failed with the old RTL, and the planted fault `wover` puts it back.

**A second one, found by the critic**, repaired: a fence waited for the end of a long push (CPUSHA), for `lw_on` never fell between two lines.  In his whole machine Natty's waited up to 1694 clocks (177 to 182 without step C) and the blitter's up to 1487 (147).
Now no block of a line gets room while `wr_push` is up: with that at most 181 and 172 there.  `t_push.s` with `+fence +maxfence=250` in `sim/ap080_port` guards it (longest there, with a screen and an engine: 179 and 176), and the planted fault `wfair` takes it out: 2570 clocks.  Without a screen and an engine that fault does not show (42 clocks).
Without line writes the same program reaches 286 clocks once in 42,671 fences: three stages that each wait for a busy DDR3.  That was so before; the bound there is 300.
The speeds above have not changed.  With a fence asked again and again, each a few clocks behind the last, four dirty blocks cost 64 clocks a line instead of 48, one block the same 25: the push goes on beside them.
With `DDR3_LINEW=0` `ddr3_fastram` is still proven equal to the one before step C (844 cells).

**Tests** (simulated)
- Off: the bus unit, the data cache and `ddr3_fastram` are proven equal to the ones before, cell by cell (294 and 297, 576,511, 844 cells).  The whole core with the image's switches: 32 runs side by side with the one before, every output equal in each of 117 million clocks.  `ap040_ram_seq` and `TG68K` have no switch of their own there: covered by the legs of the port bench without `LINEW`.
- The core's programs (`tb/run_tests.sh`) with `LINE_WB=1`: all pass in the four memory modes; with the unit ports, one line in two refused; and with `LINE_WB` alone.  `t_berr` and `t_cpushirq` needed a change of the bench: its memory now refuses a line in which it would give a bus error, as section 5 of the core's MEMORY.md asks.
- 100 random programs in lock step with the AP68040; fills (`tb_fill`, 250); map, screen and sound (`tb_extw`: 60 programs; 100 with questions of the sound unit 0 to 3 clocks behind each other, 20 with none between; resets, CINV, refusals); `tb_h01crit` (1080 directed, random and 497 recorded runs), with and without.
  One `tb_extw` program failed at first: the bench looked at memory 29 clocks after the answer and knew only the oldest and the newest value of a byte.  Repaired in the bench.
- `tb/lwb_faults.sh`: 9 planted faults, 9 found.
- `sim/ap080_port`, 3 seeds, C alone and A+B+C: all legs that must pass do (95, with and without `LINEW`), and the planted faults that must fail do (22 older ones, 7 for the line write).  With `B2B=1` the speeds and the legs of A+B+C passed too, 1 seed, before the repair.
  Four older faults had lost their place in the changed lines and were brought back.  Three are out of the list, for nothing shows any more without what they remove (the reasons stand in `run.sh`): one of B's (`lfly`, since the board's reset clears the controller too) and two of mine, whose terms stay in as a margin.
  The bench was run in parts; the whole list in one go, after these last changes of the list, was not.
- Whole machine, `POST=1 LINE64=1 LINEW=1 B2B=1`: `memtest.sh` (16 legs), `blitf`, `coh`, `eaga`, `earegs`, `map` and `natty.sh` pass, with core-complete edb80879 merged in; `mapc` passed before that merge.
- Not run: the sound's `natty.sh wait` and `fill` in the whole machine (their test images need a compiler that the rented machine does not have), a real program, the board.
