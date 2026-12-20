# RTG blit engine 2 (rtg_blit2.v)

Branch `rtg-blit2`. A faster fill/copy engine for the RTG video memory in
DDR3 (RTG_DDR3 = 1), plus two driver changes (BLT_MIN split, a BlitPattern
hook). Background: `r8-blitter.md` (the engine it replaces), `rtg-ddr3.md` §4.

## Why the old one was slow

`rtg_blit` has a 16-bit line port (from SDRAM days). `rtg_blit_ddr3` gets a
128-bit DDR3 line and hands it over as 8 beats of 16 bits. The engine then
builds each destination line word by word: 9 clocks, plus about 3 clocks to
hand it over. So a copy costs ~8 clocks a line to read and ~12 to write.
That is ~90 MB/s whatever the memory does. The sim agrees: copy was
87-89 MB/s at 720p16, 720p32 and without scan-out alike. Fill was already
DDR3-bound: 432 MB/s without scan-out, against 453 MB/s peak.

## Design

`rtl/rtg/rtg_blit2.v` is one module with the same registers ($B801C0-DF,
STATUS $B1xx) and the same rules as rtg_blit. It talks straight to
ddr3_sched p2 (ddr3_top `rtg_*`); there is no line port and no adapter.

- **Row buffer**: 512 x 64 bits, one RAMB36 (rtg_blit also used one, as two
  2048 x 8 RAMs).
- **Read phase**: the row's source lines are requested back to back, as long
  as the scheduler's read queue has room. Each line that comes back takes two
  buffer writes: the low half in its ack clock, the high half in the next
  (an ack comes at most every 4 clocks). There is no read FIFO, and no limit
  of 4 lines in flight. Invert is applied on the way in.
- **Write phase**: the buffer is read in order. Word k and word k+1 side by
  side give a 16-byte window. A 64-bit half of the destination line is bytes
  sh..sh+7 of that window (sh = (src - dst) mod 8). That 8:1 byte mux is the
  only shifter (64 x 8:1). The coarse offset is the buffer start word
  ((src mod 16 - dst mod 16) >> 3, mod 512). Two halves make the 128-bit
  line (`asm`), which is the request's write data: 2 clocks to build a line,
  ~2 to hand it over. That is the DDR3's own 4 clocks a line.
- **Fill**: the pattern goes into buffer words 0 and 1 while the fence waits.
  The same pipe builds `asm` once, and it stays valid for the whole blit, so
  writes go out at the scheduler's rate (one every 2 clocks at most).
- **Unchanged from rtg_blit**:
  - one row at a time, the whole source row in the buffer before its writes
    (a row overlapping itself is right);
  - bottom-up via CTRL bit 1;
  - copy width at most 4080;
  - the fence (`cpu_wr_idle`);
  - reads and writes never pending together on p2 (a row's writes start
    after all its data is in; reads start after the last write's ack);
  - `hold` (scan-out FIFO low) stops new requests.

Selection: `localparam BLIT2 = 1` in `minimig_virtual_top.v`. 0 brings back
rtg_blit + rtg_blit_ddr3. The SDRAM path (RTG_DDR3 = 0) keeps rtg_blit +
rtg_blit_sdram, untouched. The RTL is plain Verilog with no vendor
primitives (the RAM is inferred). `tools/vivado/build_ap040.tcl` adds
rtg_blit2.v.

## Numbers (sim/rtg_ddr3, iverilog, MB/s)

The 2560 x 48 legs (the bench's SUMMARY), one frame, scan-out on:

| leg | fill old | fill new | copy old | copy new |
|---|---|---|---|---|
| 720p16 (1280x720x16) | 251.4 | 251.4 | 86.8 | **137.5** (+58 %) |
| 720p32 | 127.1 | 127.1 | 87.1 | 87.8 |
| noscan | 432.4 | 432.4 | 88.8 | **214.5** (x2.4) |

- **Other copy shapes at 720p16** (unaligned, overlapping, inverted, two
  strides, the widest at 4080): new 128-147 MB/s, old 78-87.
- **noscan**: the new copy moves 429 MB/s of read + write. That is the
  DDR3's 453 MB/s peak, less the turnarounds, so the engine is no longer the
  limit.
- **720p32 and fill**: the limit is the scheduler, not the engine. The
  scan-out reads 227 MB/s inside a line. The p1 reads and p2 writes cost a
  read/write turnaround each batch (TWTR 14, TRTW 8 clocks; batches of
  WB_MAX 8). `hold` stops the blitter whenever the scan-out FIFO drops under
  half. The next levers are there (WB_MAX / WQ_HI, a deeper read queue RQ_D,
  shared with the CPU and the scan-out), not in the engine.
- **Small blits, noscan**:

  | blit | old | new |
  |---|---|---|
  | 32 x 16 fill | 1.6 us | 1.6 us |
  | 32 x 16 copy | 7.8 us | 5.2 us |
  | 16-byte fill | 88 ns | 132 ns |

  The 16-byte fill is slower because the pattern goes through the buffer and
  a 4-clock prime first (5 clocks per blit). All of these are tiny next to
  the ~105-145 us a driver call costs.

## Size (out of context, Vivado 2023.2, xc7a100t-2, routed at 8.73 ns)

`tools/vivado/ooc_blit/run.tcl` (`new` / `old`; ran on the VM):

| | LUT | of which LUTRAM | FF | BRAM | WNS (2 ns I/O delays) |
|---|---|---|---|---|---|
| old: rtg_blit + rtg_blit_ddr3 | 503 | 86 | 497 | 2 RAMB18 (1 tile) | +2.373 |
| new: rtg_blit2 | 456 | 0 | 578 | 1 RAMB36 (1 tile) | +2.566 |

Net **-47 LUT, +81 FF, the same BRAM tile**. The old adapter's 4-line
distributed-RAM FIFO and 16-bit beat mux are gone. The 128-bit `asm`
register and the 64-bit high-half register are new. The full image has not
been built here (the main session does that).

## Driver (amiga_sw/rtg/minimig.card 0.4)

**BLT_MIN, split.**

- **Measured per call** (board, RtgBench 640x480x8, rtgd3_v5,
  `findings/rtg-review/rtgbench-board-2026-12-20-rtgd3_v5.log`):
  - software fill: 127 us at 256 B, 467 us at 4096 B. That is ~105 us of
    call cost, plus 11.3 MB/s.
  - engine fill at 256 B: 144 us, so the engine path's extra cost is ~39 us
    (the cache push, about 11 register writes to Akiko, the status polls).
  - software copy: 4.2 MB/s (BltBitMap 256x256).
- **Break-even** n = 39 us / (1/r_cpu - 1/r_engine):
  - fill: 460 bytes;
  - copy: 175 bytes.
- **Faster CPU**: the core's CPU path got about 2x faster since then. That
  halves 1/r_cpu, but it also shortens the CPU-bound part of the 39 us. If
  the whole 39 us halved, n would stay about the same. If none of it did
  (Akiko accesses are bus-bound), the fill threshold would double to ~930
  bytes. The new engine changes nothing here: a 512-byte blit takes it a few
  microseconds either way.
- **Chosen**: `BLT_MINFILL = 512`, `BLT_MINCOPY = 256` (before: one
  `BLT_MIN = 256`). At 8 bit, RtgBench's RectFill 16x16 now goes to software
  (counter `small`).
- **To check on the board**: run RtgBench at 1280x720x16 and compare the
  16x16 and 64x64 lines of both passes.

**BlitPattern (P96Speed "RectFill Pattern" 0.01).** The card did not hook
BlitPattern, so every pattern fill ran Picasso96's software routine. The
engine can fill only a 4-byte-periodic pattern. A Picasso96 pattern is 16
pixels wide and 2^Size rows tall, so a row repeats every 16-64 bytes.

- **Hardware version, not done**: a pattern RAM (up to 256 rows x 64 B), a
  per-row pattern line and an X rotation in the write path. That is more
  than the ~200 LUT budget and another BRAM.
- **What the hook does instead**, driver only (0 LUT). For JAM2 (every pixel
  is one of the two pens, whatever was there, with or without INVERSVID),
  mask $FF, and a rectangle taller than one period:
  - Picasso96's own routine draws the first period;
  - the engine then copies the rest from the rows one period up, **top-down**
    (the new driver flag CTRL_TOPDOWN, bit 8, which the engine ignores):
    every row it reads has already been written, by the CPU or by the blit
    itself. The scheduler's RAW rule makes each read see the blit's own
    posted writes.
  - Everything else, and anything BltCopy refuses (format, size, width,
    outside the video memory), goes to Picasso96's routine (the rest of the
    rows, or all of them).
  - Counters 18/19 (calls / with the engine) follow RtgBench's 18; RtgBench
    does not print them.
- **Test**: sim leg `blit_rep` covers the copy pattern (4 rows repeated, and
  1 row: each row copies the row the blit wrote just before), on both
  engines.
- **Not checked**:
  - the struct Pattern offsets (Size at +16, DrawMode at +17) come from
    Picasso96's boardinfo.h / WinUAE's uaegfx as I remember them. No header
    here has them, so check them before trusting it;
  - whether P96Speed's pattern test uses JAM2;
  - whether a JAM1 pattern fill falls back cleanly (it should: `.all`).

## Tests

- **sim/rtg_ddr3**: all legs (720p32 720p16 wide noscan line boards). New
  legs, every byte checked against the memmove model:
  - left by 7;
  - down-left and up-right diagonal overlaps;
  - the widest copy (4080, 256 source lines, src mod 16 = 15);
  - in-one-line copies both ways;
  - 1 x 1;
  - an inverted shifted copy;
  - two different strides;
  - a 9000-byte fill row (564 lines);
  - the BlitPattern replicate (blit_rep);
  - 32 x 16 fill and copy (the per-blit cost).

  `OLD=1 ./run.sh` runs the old engine, which also passes the new legs.
- **Mutants**: nol2, nofence (now also on rtg_blit2), norl, nolflush (line),
  boff (boards), and the new `early`: rtg_blit2 starts a row's writes once
  its reads are issued instead of returned (the row-order rule). Each must
  fail.
- **Results** (VM, final tree):
  - all six legs PASS: 0 blit, CPU and coherency errors, 0 underruns.
    SUMMARY fill / copy MB/s: 720p32 127.1 / 87.8, 720p16 251.4 / 137.5,
    wide 109.9 / 92.2, noscan 432.4 / 214.5, line 127.8 / 87.4; boards
    252 points, 0 errors.
  - every mutant FAILS:
    - nol2, norl: C1;
    - nofence: C2;
    - nolflush: C3;
    - boff: 144 errors;
    - early: C2 plus wrong bytes in blit 10 (the left-by-7 copy).
- **amiga_sw/RtgBench**: `make test` passes (vamos plumbing).
- **amiga_sw/rtg**: builds with the Makefile defaults; minimig.card is
  committed with the source.

## Skipped / open

- **Scheduler tuning** for the scan-out case (720p32 and fill under
  scan-out): see Numbers.
- **Overlapping a row's reads with the previous row's writes**: p2's single
  acknowledge forbids it. It would need a separate write-ack signal from
  ddr3_sched.
- **Board**: nothing here ran on the board. The full image's timing is
  unknown until it is built (the module itself has 2.5 ns of OOC slack).
