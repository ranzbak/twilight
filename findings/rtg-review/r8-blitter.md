# R8: hardware fill and copy for the RTG card (design note)

Branch `rtg-blit` (on rtg-wcomb, R11, with its F2 fix ba7b4448). Point R8 of `report.md`.

## What it does

A rectangle engine in the RTG block, started by the Picasso96 driver:

- **fill**: a rectangle of bytes gets a 32-bit pattern. The pattern byte at
  address A is byte (A mod 4) of the pattern, so the driver replicates the pen
  (8-bit x4, 16-bit x2, 32-bit as is) and the engine knows nothing of pixels.
- **copy**: a rectangle of bytes from one place to another, any byte
  alignment on either side, overlapping or not, optionally inverted (XOR $FF:
  InvertRect is a copy onto itself).

Widths are in bytes, strides in bytes, any value; the driver converts pixels.
So 8, 16, 24 (copy only) and 32 bits per pixel need nothing in the hardware.

## Split: engine, line port, adapter

```
akiko $B801C0-DF --> rtg_blit (rtl/rtg/rtg_blit.v)        memory-agnostic
                       | line port: offsets in video memory, 16-byte lines
                     rtg_blit_sdram (rtl/rtg/rtg_blit_sdram.v)   thin, SDRAM-specific:
                       | SDRAM line address (board 1 + R4 stripe), dqm   address map only
                     sdram_ctrl bl_* port (rtl/sdram/sdram_ctrl.v, BLIT=1):
                       read slots, the R11 drain buffer, cache snoop, ordering
```

The **line port** (`rtg_blit` side; all addresses are byte offsets in the video
memory, bits 23:4, one 16-byte line each):

| signal | dir | meaning |
|---|---|---|
| `rd_req`, `rd_adr` | out | read one line; `rd_adr` stable while `rd_req` is high, and set the clock before |
| `rd_ack` | in | one-clock pulse: request taken (drop `rd_req`; another may follow) |
| `rd_valid`, `rd_dat` | in | 8 beats per line, word 0 first, in request order |
| `wr_req`, `wr_adr`, `wr_dat[127:0]`, `wr_be[15:0]` | out | write one line: word k at `[16k+15:16k]`, byte enables active high, word k's {hi, lo} at `[2k+1:2k]` |
| `wr_ack` | in | one-clock pulse: the line is taken (the next may be presented) |
| `fence` / `fence_ok` | out / in | before the first access of a blit: every CPU write made before the start is ordered before the blitter's accesses |
| `wr_idle` | in | every taken line is in memory (and caches are updated); the engine reports done only then |

Ordering promise of the port: a read requested after a write's `wr_ack` returns
that write's data. The DDR3 controller of later only has to give this port
(16-byte BL8 bursts with byte masks are exactly a line); the adapter is the
one file to swap. What `sdram_ctrl` does behind the port is below.

## Registers ($B801C0-$B801DF)

Taken in akiko's window ($B80000-$B807FF) by others: $B80100-$B8015F RTG
(base, mode, R10/R12 stride and split at $B80108-$B80110), $B80160-$B8017F R9
(CRTC, status signature $C7), $B80180-$B80193 the sprite (R7), $B80200 audio,
$B80300-$B803FF the sprite image (32 rows x 8 bytes), $B80400-$B807FF CLUT,
$B80000-$B800FF ID, cornerturn and the host. The sprite window
($B80180-$B801FF) decodes `addr(4:1)` only, so $B801A0-$B801FF were aliases of
the sprite registers. R8 takes $B801C0-$B801DF (akiko `addr(10:5) = "001110"`);
`spr_sel` excludes it. Word writes (a long write is two word writes, high word
first). RegisterBase is $B80100, so the driver's offsets are $C0-$D4.

| addr | name | bits |
|---|---|---|
| $B801C0 | DST hi | 7:0 = offset bits 23:16 in the video memory |
| $B801C2 | DST lo | 15:0 |
| $B801C4 | SRC hi | 7:0 |
| $B801C6 | SRC lo | 15:0 |
| $B801C8 | DSTRIDE | bytes per destination row |
| $B801CA | SRCSTRIDE | bytes per source row |
| $B801CC | WIDTH | 13:0 bytes per row (copy: at most 4080) |
| $B801CE | HEIGHT | 11:0 rows (0 = nothing) |
| $B801D0 | PAT hi | fill pattern bits 31:16 (byte at A mod 4 = 0 in 31:24) |
| $B801D2 | PAT lo | 15:0 |
| $B801D4 | CTRL | write starts the blit: bit 0 copy (0 = fill), bit 1 rows bottom-up (the row addresses step back by the strides: DST/SRC are then the LAST rows), bit 2 invert (copy only) |
| read $B801C0-DE | STATUS | $B100 + bit 0 busy ($B1: the engine is built in; without it the window reads 0) |

The offset is the CPU address minus $40000000 (the board-1 base; the driver
masks with $FFFFFF). The engine reads and writes only the video memory.

## Engine

One row at a time. Copy: read the source row's lines (`ceil((src mod 16 + W) / 16)`,
at most 256) into a row buffer, then write the destination row's lines, each
assembled word by word from the buffer at the byte offset
`src mod 16 - dst mod 16`. The buffer is two 2048 x 8 RAMs (even and odd
bytes), so a word at an odd buffer offset is two reads at two addresses and a
swap: no barrel shifter. One RAMB36 (or two M9K/M10K), inferred.

Because the whole source row is read before any of the destination row is
written, a row overlapping itself (a horizontal move) is always right. Rows
are walked bottom-up when the destination is below the source (CTRL bit 1),
so an overlapping vertical move is right too. Fill writes only.

Edges: the first and last destination line of a row get byte enables from the
row's start and end; lines between are whole.

## sdram_ctrl side (BLIT=1, needs WCOMB=1)

**Writes** go through the R11 drain buffer, nothing else: the drain's input
gets a 2:1 mux (CPU combining line or blitter line). The CPU line has priority
(the CPU never waits for the blitter). Slot rules are R11's: up to 8 words in
slot 1, 3 during active RTG lines, slot 2 3-4.

**Reads** are a new lowest-priority branch at the end of each slot chain
(slot 1: after the host; slot 2: after the CPU read), with registered bank
checks of the same form as the CPU read's (`bl_slot1ok`, `bl_slot2ok`,
`bl_reservertg`, and R11's F2 guard `bl_drbank`: no read of a bank with a
combined line still to write, for a CPU line combined after the blit started), and the request taken one clock after it rises so those
checks are fresh. The slot type is CPU_WRITECACHE with `slotN_write` low (a
read nobody else consumes; 3-bit types are full) and a `slotN_blt` flag that
routes `cache_fill_N` to `bl_rd_valid`.

**Ordering, CPU before blitter (the fence).** The CPU's writes before CTRL may
still be in the combining line (R11) or in the drain. The engine starts with
`fence`: it completes when the combining line is empty, or in the clock its
line is loaded into the drain (it was open at the start: everything older is
in it). A drain line present during the fence is marked `dr_order`. The
blitter's reads wait while `dr_order` (a line the blitter must see is not yet
written); its writes follow any drain line anyway (one-line drain). The 68040
puts its stores on the bus in program order (its store buffer is FIFO), so the
CTRL write reaches akiko after every earlier store reached `cpu_cache_new`.

**Ordering, blitter before blitter.** Every blitter line sets `dr_order`; a
blitter read waits until it is cleared (the drain is empty). So the next row's
reads see this row's writes (a scroll by less than a row's height).

**Ordering, blitter before CPU.** STATUS stays busy until `wr_idle`: the last
line is out of the drain and the cache snoop is done.

## Coherency with the caches

- **`cpu_cache_new` ways (I and D)**: every blitter line is written into the
  ways that hold it through the existing chip snoop port (`snoop_act`,
  `snoop_adr`, `snoop_dat_w`, `snoop_bs`): four longword beats per line,
  `snoop_act` in ph6, ph8, ph10, ph12 (SNOOP cycles ph7..ph13). The port's
  address, data and byte selects are muxed on a register (`snp_run`, ph5..ph13).
  The mux must be on the cycle BEFORE the first act: the tag RAM read is
  registered, so the compare in cycle T+1 sees the tag for `snoop_adr` of T-1.
  With the act in ph5 (first version) beat 0 compared against the chip
  address of ph4 and was lost (B1/B2 caught it); ph4 itself is the chip
  snoop's SNOOP cycle, so the beats moved one cycle later instead. Write-update, exactly what the chip snoop does; no tag write
  (a tag read-modify-write would race the CPU side's fills on the same set).
  The next drain load waits for the four beats (`snp_pend`).
- **`cpu_cache_new` line buffer**: not snooped (see the comment there).
  Every blitter line pulses `cacheline_clr` (forces a miss).
- **The open combining line**: the fence (above).
- **The 68040's own data cache**: page $40 is write-through (`dc_wt`), but it
  still HOLDS lines, and the core cannot be told: `xinv` (ap68040_minimig.sv)
  invalidates the instruction cache only; the D-cache is snooped only while
  another master owns the bus, and the bridge never gives the bus away. A
  hardware invalidate needs a core change: **not done (rule: no core edits).**
  The driver pushes the destination's lines itself before CTRL
  (Supervisor: CPUSHL per line of each destination row while that is at most
  128 lines, else CPUSHA DC -- minimig.card 0.3; 0.2 took CPUSHL only for a
  contiguous span up to 1 KB, so every rectangle of two rows or more got a
  CPUSHA; on a 68020/030 CacheClearE). Between the push and the blit's end the CPU does
  not read the destination: Picasso96 calls WaitBlitter before any CPU access
  to board memory when BIF_BLITTER is set.

## Driver

`BIF_BLITTER`, FillRect, BlitRect, BlitRectNoMaskComplete (minterm $C only),
InvertRect (mask $FF only), WaitBlitter, in their own section of
`minimig.card.asm` (`ifd HasBlitter`). Each first waits for the engine, then
falls back to the `...Default` routine for anything it does not do: a mask
other than $FF in CLUT modes, other minterms, a bitmap outside the board,
24-bit fill, an unaligned fill pattern, a copy wider than 4080 bytes, and
small rectangles (under 256 bytes: the setup costs more than the CPU's fill).
Only with the SDRAM Zorro III board as video memory (not the fast-RAM
fallback).

## Parameters

`BLIT` localparam in `minimig_virtual_top.v` (default 1; 0 = no engine, the
sdram_ctrl port tied off and every new term constant). `sdram_ctrl` parameter
`BLIT` (default 0, so every other bench and top is unchanged). Vendor-neutral:
inferred RAM, no primitives.

## Results (iverilog, fast corner, sg7, WCOMB=1, RTG_STRIPE=8)

`sim/rtg_vram` (`LEGS=r8 ./run.sh`, +vact=60 +vtot=70, 2560-byte lines,
scan-out on and checked, 0 pixel errors, 0 underruns in every leg):

| leg | what | MB/s | errors |
|---|---|---|---|
| bfill | 2560 x 48 fill (throughput) | 35.5 | 0 bytes of 6 blits |
| bfill | small fills, odd edges, 8/16/32-bit | 80-104 (mostly blanking) | 0 |
| bcopy | 2560 x 48 aligned copy (throughput) | 25.1 | 0 bytes of 9 blits |
| bcopy | odd alignments, overlap up/down/left/right, 4080-wide, invert | 20-53 | 0 |
| fb | CPU longword writes (baseline) | 32.5 (25.7 in active lines) | 0 |
| ccopy | CPU copy, read + write (baseline) | 13.8 | 0 |

So a copy is 1.8x the CPU's, a fill about the CPU's write rate but with the
CPU free. Both are bound by R11's drain, not the engine: with slot 2 reading
for scan-out, slot 1 has 3 free write cycles per round (ph8, ph10, ph11), a
16-byte line takes about 3 rounds, at most ~38 MB/s. Faster needs burst writes
(BL8 write bursts or a DDR3 adapter), not engine changes.

`sim/sdram_coherency` (`./run.sh fast sg7 +nobg +rounds=50`): R8 B1-B5
180 checked, 0 failed; F1-F5 0 failed (with the R11 F2 fix). The other 57
failures (C2P line buffer primed 50, P2C late 6, P2C longword 1) are the base's
own, identical on rtg-wcomb. Mutants, all fail as they must:
`MUT=nosnoop` B 120, `MUT=noclr` B 48, `MUT=nofence` B 24, and R11's
`MUT=nodrbank` F 38.

Found by the benches: (1) the first snoop beat compared against the wrong
tag (see Coherency); (2) a bench drive race (`cpu_copy` raised fields and
request on one edge) and a bench width bug (an integer in a concatenation
zeroed B1's pattern high word); neither was RTL.

Resources (yosys `synth_xilinx`, engine alone): ~440 LUT, 481 FF, 2 RAMB18
(one RAMB36). The sdram_ctrl side adds about 250 LUT (the 166-bit drain input
mux, the snoop mux, the read branches), so ~700 LUT total. Not a Vivado
build: no timing numbers yet.
