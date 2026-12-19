# R11: combining CPU writes into 16-byte SDRAM writes (design note)

Branch `rtg-wcomb` (base rtg-int 091f9342). Point R11 of `report.md`; R8 (a fill/copy
engine) comes after it and reuses the SDRAM side.

## The constraint: what one slot can write

The controller runs one 16-phase round per 7.09 MHz cycle, two slots per round on
different banks. The mode register is burst 8 for reads and **single-location
writes** (A9 = 1), so every word written is its own WRITE command, and the column
can differ per command. A write is therefore limited by free command cycles and
free DQ cycles, not by a burst. Cycle names below are the cycle a command is on
the pins (`sd_cmd` assigned one state earlier).

| pins | command bus                                   | DQ bus                                           |
| ---- | --------------------------------------------- | ------------------------------------------------ |
| ph2  | slot 1 ACT or REFRESH                         | slot 2 (previous round) read data ph0..ph7       |
| ph5  | slot 1 READ (read slots only)                 |                                                  |
| ph8..ph15 |                                          | slot 1 read data                                 |
| ph10 | slot 2 ACT                                    |                                                  |
| ph13 | slot 2 READ (read slots only)                 |                                                  |
| ph0..ph7 (next round) |                               | slot 2 read data                                 |

Rules kept from the existing schedule: one idle DQ cycle between read data and our
write data (the existing writes keep exactly this gap: ph8 and ph0); a WRITE never
lands inside another bank's read burst (it would end it); DQM low two cycles
before any read data.

AS4C16M16SA-7 at 113.44 MHz (8.82 ns): tRCD 21 ns = 3 clk, tRP 21 ns = 3 clk,
tWR 14 ns = 2 clk, tRAS 42 ns, tRC 63 ns. A write with auto-precharge (WRA) needs
tWR + tRP before the next ACT of that bank: 35 ns, 38.6 ns if tWR counts as 2 clk.
So the last WRA must be on the pins at least 5 cycles before the next ACT of the
same bank.

### Slot 1 line write

ACT on ph2. Words on the pins at:

| pins | allowed when                                             | why                                                     |
| ---- | -------------------------------------------------------- | ------------------------------------------------------- |
| ph5  | previous slot 2 not a read, and not the last word        | ph5 data would hit slot 2's read data; a WRA at ph5 would start the precharge 0.2 ns before tRAS |
| ph6, ph7, ph8 | previous slot 2 not a read                      | same DQ reason                                          |
| ph9, ph11, ph12 | always                                         | ph9 and ph11 are today's two write cycles; ph12 is free on both buses |
| ph13 | this round's slot 2 not a read                           | slot 2's READ is on ph13; its data starts ph16 (gap ph15 kept) |

ph10 is slot 2's ACT and is never used (slot 2 is decided in the same state).
The last word is a WRA. Latest WRA ph13, next same-bank ACT (slot 1 next round)
ph18: 5 cycles, 44 ns. Refresh on ph18 needs all banks precharged: also 44 ns.

So: **8 words** (a whole line) when slot 2 is not reading in this round and the
round before (RTG off, no CPU read in slot 2); **7** when only this round's slot 2
reads; **4** (ph9, 11, 12, 13) when only the previous one read; **3** (ph9, 11, 12)
during an active RTG line, when slot 2 reads every round. Today a slot writes 2.

### Slot 2 line write

ACT on ph10. Words on the pins at ph16 (next round ph0, only when this round's
slot 1 is not a read: its data runs to ph15), ph17, ph19, ph20 (today's write
cycles are ph17 and ph19). ph18 is slot 1's ACT or REFRESH, ph21 slot 1's READ.
Latest WRA ph20, next same-bank ACT (slot 2 next round) ph26: 6 cycles. **3-4
words.** Slot 1 of the next round may write from ph21 (=ph5) on: our last data is
ph20, both are the FPGA driving, no turnaround.

**Which slot.** Slot 1 is preferred. Once slot 2 has a line's bank, the next
slot 1 cannot take it (bank check), so a line that started in slot 2 would keep
draining 4 words a round (the first bench run did exactly that: 56 MB/s instead
of 76). So slot 2 takes a line only when this round's slot 1 is busy (chipset,
refresh, host) or when 4 or fewer words are left (`dr_few`, registered).

Not done: an 8-word slot during active RTG lines. The RTG's ACT (ph10) and READ
(ph13) and its data (ph0..ph7) leave slot 1 four DQ cycles at most, and the fourth
(ph14) puts the WRA 35.3 ns before the next ACT, inside the 38.6 ns reading of
the datasheet. Burst-write mode (A9 = 0) does not help: slot 2's READ would end
the write burst, and it would change every other write in the controller.

## Where the buffers live

Two 16-byte buffers, so the CPU fills the next line while the last one drains:

1. **Combining buffer in `cpu_cache_new`** (the CPU side): one open line,
   `{line address, 8 words, 16 byte enables}`. The CPU write path is unchanged up
   to the point where today's one-entry write buffer is loaded: the same state
   machine updates the line buffer and the two ways and acknowledges the CPU.
   For a combinable write, instead of loading `sdr_adr/sdr_dat_w`, it merges the
   unit's bytes into the open line.
2. **Drain buffer in `sdram_ctrl`** (the SDRAM side): takes a closed line from
   any producer (`wc_req/wc_ack`, one clock to copy) and writes it in slot 1 or
   slot 2 with the windows above, as many words as the slot allows, skipping
   words with no byte enabled, DQM per word. A line that does not fit stays
   pending and takes another slot. Each slot has two flags: `slotN_line` (a
   line slot, so the old two-word write cycles stay off until the next
   allocation) and `slotN_dr` (still writing; cleared on the line's last word
   and after the slot's last free cycle). The first bench run had one flag, and
   clearing it on completion let the old write cycle fire a stale write into a
   precharged bank: the SDRAM model's "Bank is not Activated" caught it. This is the part R8 reuses: a fill/copy engine
   only has to hand it lines.

Why not all in `sdram_ctrl`: the merge needs the CPU unit's fields, which only
`cpu_cache_new` sees, and the drain needs the slot phases, which only
`sdram_ctrl` sees. Why not in the bridge (TG68K.vhd / the wrapper): that is the
CPU address decode, the timing-critical path; and the DDR3 board has its own
`cpu_cache_new` that must not change.

## What it covers

SDRAM banks 1-3 only: Zorro II RAM (bank 1) and the SDRAM Zorro III board (banks
2 and 3, the RTG video memory since R3). The test is the bank bits of the mapped
SDRAM address (`cpu_wadr[24:23] != 0`), one compare on a registered input.

**Bank 0 is excluded**: chip RAM, slow RAM, Kickstart, the audio buffer, and the
host (OSD CPU) window. Chip RAM is read by DMA on its own schedule and snooped;
a CPU chip write held back by a combining buffer is the posted-write race of
`sdram-turbo-chip-coherency` made worse, and chip-RAM write timing against the
round has corrupted on the board before (the D3 phase story). Bank-0 writes keep
the old one-entry write buffer and the old ph9/ph11 (slot 1) cycles bit for bit:
`sim/chip32`'s pin checksum through T7 checks that.

The DDR3 board is not touched (its `cpu_cache_new` instance has WCOMB = 0).

## When the combining buffer flushes

Flush = close the line and raise `wc_req`; the line is taken when the drain buffer
is free. A closed line takes no more merges.

| trigger                                  | why                                                       |
| ---------------------------------------- | --------------------------------------------------------- |
| all 16 bytes written                     | nothing left to combine (MOVE16, a copyback push, a fill) |
| a combinable write to another line       | the buffer holds one line                                 |
| a read miss to the same line             | the read must see the write (below)                       |
| 32 clocks without a merge                | the scan-out sees every pixel within about 0.3 us + one drain |
| CPU or cache reset (`cache_rst`, the keyboard reset) | a reset flushes, it never drops the line          |

There is no "slot available" trigger: a line waits for a full line, a conflict, a
read or the timeout. The power-on reset of the SDRAM controller (`reset`) clears
both buffers, as it clears today's write buffer.

## Coherency, case by case

- **CPU reads after its own writes, line buffer and two ways.** The write path
  still updates the line buffer and the ways on every write, before the
  acknowledge, exactly as today; a hit returns the new bytes. A read that goes to
  SDRAM (miss, or cache-inhibited) whose line is in the open combining buffer
  waits in `CPU_SM_SDWAI` and flushes it; it requests the SDRAM only after the line
  is in the drain buffer. From there the arbiter keeps the order: a CPU read is
  not given a slot while a line for its bank waits in the drain buffer or in the
  handshake (`cpu_drbank`, folded into the registered `cpu_slot1ok`/`cpu_slot2ok`).
  The drain's own priority alone is not enough: slot 2 deliberately leaves a long
  line to the next slot 1, and the read then fell through to slot 2 and read the
  row before it was written (sim F2 caught it, every full line; the mutant
  `MUT=nodrbank` shows it). Reads to other banks are not held. The drain's request
  goes up one clock after the line arrives, so its registered bank checks are
  always computed from its own address (the old write buffer raises request and
  address on the same edge, so its checks are one clock stale for a clock; not
  changed here).
- **RTG scan-out.** It reads banks 1-3 from SDRAM; a CPU write reaches SDRAM at the
  latest 32 clocks after the CPU's last write to that line plus the wait for a
  slot. No pixel stays in a buffer. The scan-out keeps slot 2 first and its
  reservation in slot 1 (the drain has the same `reservertg` check as the old
  write buffer).
- **Chip-RAM snoop.** Chipset DMA writes only bank 0; the buffers never hold bank 0.
  Nothing changes.
- **Copyback pushes.** A push arrives as four longword units of one line; it fills
  the buffer and flushes at once. A table-walk or line-fill read of the same line
  afterwards is the read case above.
- **MOVE16.** The same four units; a full line, flushed at once.
- **Reset and the keyboard reset.** `cache_rst` (the CPU reset, also the keyboard
  reset) resets the cache state machines as before but only *closes* the
  combining buffer; the drain buffer is reset only by the controller's own reset.
  So writes made before a CPU reset reach memory (resident modules, KickTags in
  fast RAM). Today's one-entry buffer drops its request on `cache_rst`; this is no
  worse.
- **Two paths, ordering.** Bank-0 writes (old buffer) and bank 1-3 lines (new) can
  reach SDRAM in another order than the CPU wrote them. They never address the
  same cell, and no other master reads fast RAM in step with chip RAM, so no
  program can observe it.

## Parameter

`WCOMB` on `sdram_ctrl` (default 1) and on `cpu_cache_new` (default 0, so the DDR3
instance stays as it is). `minimig_virtual_top.v` sets it from a localparam for
the board A/B. With `WCOMB = 0` every new term is a constant and the controller is
the old one.

## Timing and size

All new slot decisions use registered inputs: the drain's request, its registered
bank checks, the registered slot types. Added logic levels:

- `sdram_ctrl` ph1 and ph9: one more branch in the slot-allocation chains (slot 1:
  after the old write buffer, before the CPU read; slot 2: it replaces the old
  write-buffer branch's place under WCOMB, which can never fire there because the
  old buffer only holds bank 0). Inputs are all registers. Risk: the extra input
  on the `sdaddr`/`ba` IOB flops at ph1.
- The word written is pre-selected into a register one clock ahead (`dr_word`,
  `dr_wm`), so the IOB data flops see one more register input, not an 8:1 mux.
- `cpu_slot1ok`/`cpu_slot2ok` (registers) get one more input, `cpu_drbank` (two
  2-bit compares on registers); the ph1/ph9 chains are unchanged by it.
- `cpu_cache_new`: the line compare is registered; the write-accept condition adds
  one 2-input term on registers.
- Nothing in the clk_114 -> dll_28 crossing, nothing in the CPU address decode.

Estimate: about 350 LUTs and 370 flip-flops (two 16-byte lines with address and
enables, the merge multiplexers, the drain select). The flip-flops are the
concern at 96.9% slice occupancy.

## Expected gain (before measurement)

- Fast RAM with nothing in slot 2: a full line per slot 1, 16 bytes per round
  instead of 4. The CPU side then limits (one unit per about 5-6 clocks).
- RTG window, active 720p16 lines: 3 words per slot instead of 2; blanking: up to
  8.

Measured numbers: see the results section below.

## Results (sim, fast corner, sg7)

Throughput, sim/rtg_vram, built stripe (STRIPE=8), 720p16, short raster
(+vact=60 +vtot=70):

| leg | WCOMB=0 | WCOMB=1 |
|---|---|---|
| RTG window, scan-out on | 17.71 MB/s (active lines 16.12) | 32.54 MB/s (active 25.72) |
| RTG window, no scan-out | 27.80 MB/s | 75.63 MB/s |

Full frame (`LEGS=r11`, STRIPE=8, 720p16, one whole frame; run on the cloud VM,
same tool versions; the WCOMB=0 RTG figure matches the earlier local 16.61):

| leg | WCOMB=0 | WCOMB=1 |
|---|---|---|
| RTG window, scan-out on (fb) | 16.61 MB/s (active 16.09) | 27.96 MB/s (active 25.74) |
| Zorro II fast RAM, scan-out on (z2) | 27.80 MB/s | 43.56 MB/s |
| RTG window, no scan-out | 27.80 MB/s | 75.63 MB/s |

All 8 legs PASS: 0 pixel, CPU, readback or written-word errors, 0 underruns
(FIFO min 400-456 words of 512).

Latency (+lat, write to visible in SDRAM): worst 307 clocks WCOMB=0, 340 WCOMB=1,
bound 400. Mutant `MUT=notmo` (no timeout flush): FAIL, 262/262 probes over
bound (1600 clocks), as required.

Coherency, sim/sdram_coherency rounds=50 (final RTL with the read-ordering fix):

| run | R11 F1-F5 | total errors | timeouts |
|---|---|---|---|
| +nobg | 240 checked, 0 failed | 57 (= HEAD) | 0 |
| background on | 240 checked, 0 failed | 5 (= HEAD) | 0 |
| `MUT=nodrbank` (+nobg) | 240 checked, 38 failed (F2) | 95 | 0 |
| before the fix (+nobg / bg) | 40 / 46 failed (F2) | 97 / 51 | 0 |

The HEAD totals are the documented posted-write/linebuf classes, 0 model errors.
The first version of this section claimed F1-F5 0 failed from a run made before
the last slot-2 rule change; that rule let a CPU read overtake a pending line
(F2 words 0 and 5 read back X), fixed by the `cpu_drbank` guard. The "P2C lw hi ... got xxxx" seen at HEAD (54481 ns bg,
25708 ns nobg) is in HEAD's reference counts: the posted-write late class, not
writebuffer_hold X; no bench fix.

sim/chip32 (WCOMB=1): std PASS with T1-T7 bit-identical to the reference
(slots 1:1079, 2083 checks, checksum c140f8a19ea7e96d); fast PASS; T9 std and
fast traces identical; T10 0 wrong. Mutant legs not rerun (chip path unchanged).
Re-run on the final RTL: std PASS, checksum c140f8a19ea7e96d unchanged.

Latent, not changed: the old write buffer raises `sdr_write_req` and `sdr_adr`
on the same edge, so `wb_slot1ok`/`wb_slot2ok` see a one-clock-stale bank.
