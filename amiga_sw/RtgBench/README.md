# RtgBench -- RTG fill, scroll and blit rates

P96Speed shows RectFill at 0.02 and ScrollRaster at 0.02 of its PicassoIV
reference with the R8 blitter (0.01 without), BltBitMap at 0.11. Its
rectangles have random sizes and places, so its numbers cannot tell a slow
engine from a slow call. RtgBench draws fixed sizes, times them, and reads
minimig.card's own counters: how many calls reached the engine, why the
others went to Picasso96's software routine, how often the CPU waited, and
what the cache pushes cost.

## Usage

    RtgBench [MODEID=<hex>] [DEPTH=8|15|16|24|32] [SECS=1..60] [ACCEL] [SOFT] [OLDPUSH]

| option | meaning |
|---|---|
| (none) | a 640x480 screen in Picasso96's best 640x480 mode of 8 bits, 1 s a test, both passes |
| `MODEID=` | this display mode instead (hex: `$50021000`, `0x50021000`; Picasso96Mode shows the ID) |
| `DEPTH=` | the depth of the mode RtgBench picks (default 8); give the same depth with `MODEID` |
| `SECS=` | seconds a test (default 1) |
| `ACCEL` | only the engine pass |
| `SOFT` | only the software pass |
| `OLDPUSH` | the first engine pass with the cache-push rule of minimig.card 0.2 (an A/B of that change) |

CTRL-C stops between two tests. The screen shows coloured rectangles and
scrolling while it runs, and closes at the end.

## What it measures

Each test runs for `SECS` seconds, timed with timer.device's `ReadEClock`
(709379 Hz PAL, 1.4 us). The ops go through graphics.library, as any program
draws, so Picasso96's own cost per call is included. After the last op a
`ReadPixel` waits for the engine (Picasso96 calls `WaitBlitter` before the
CPU reads the board), so a blit still running is counted.

| test | what one op is | bytes an op |
|---|---|---|
| RectFill 16x16, 32x32, 64x64, 256x256 | `SetAPen` (a new pen) + `RectFill` at (1,1) | w x h x bytes a pixel |
| RectFill 640x480 | the whole screen | 307200 x bytes a pixel |
| ScrollRaster 640x480 dy=1 | the whole screen up one line (a copy, then the line cleared) | 307200 x |
| ScrollRaster 640x480 dx=8 | the whole screen left 8 pixels | 307200 x |
| BltBitMap 16x16, 32x32, 64x64, 256x256 | (0,0) to (321,201) in the screen's bitmap, minterm $C0 | w x h x |
| Text 80 chars | `SetAPen` + `Move` + `Text` of 80 characters in the screen's font (Picasso96: `BlitTemplate`) | 80 x 8 x 8 x (an estimate) |
| Draw 400 pixels | `SetAPen` + `Move` + `Draw` (10,20) to (410,220) (`DrawLine`) | 401 x |
| RectFill 256x256 pattern | RectFill 256x256 with a 16-row area pattern (`SetAfPt`; `BlitPattern`) | 65536 x |
| BltBitMap planar 256x128 | a planar bitmap of the screen's depth (at most 8) to the screen (8 bit: `BlitPlanar2Chunky`; deeper: `BlitPlanar2Direct`, software) | 32768 x |
| CPU write 640x480 | `MOVE.L` to the whole screen, inside `p96LockBitMap` | 307200 x |
| CPU read 640x480 | `ADD.L` from the whole screen | 307200 x |

The CPU tests are the memory's own rate without any driver: compare them
with RectFill 640x480 (engine fill) and with the software pass.

**Passes.** With minimig.card 0.3 or later the graphics tests run twice:

- `-- engine`: the card as it is;
- `-- software`: the card's switch (`BltCtl` bit 0) sends every hook to
  Picasso96's own routine, as a card without the engine would;

then the CPU tests once. RtgBench puts the switch back to 0 at the end,
also after CTRL-C. With an older card (or no counters) there is one pass,
`-- as installed`: for an A/B, run it once with each card (see below).

With minimig.card 0.5 or later (block layout 2: the tunables `MinFill`,
`MinCopy`, `PushMax` after the counters) four more engine passes follow the
software pass, each an A/B of one 0.5 change against the card's defaults:

| pass | BltCtl / tunables | what it answers |
|---|---|---|
| `-- engine, 0.4's register path ...` | `CTL_ALLREGS` + `CTL_ALWAYSPOLL` | what writing only the changed registers and skipping the idle status reads saves |
| `-- engine, CPUSHA for every blit (PUSHMAX 0)` | PushMax 0 | the push cost with CPUSHA, at every size |
| `-- engine, CPUSHL for every blit (PUSHMAX unlimited)` | PushMax $7FFFFFFF | the push cost with CPUSHL, at every size |
| `-- engine, no size limit (MINFILL 0, MINCOPY 0)` | MinFill 0, MinCopy 0 | the engine's cost on the small rectangles the defaults send to software |
| `-- engine, 0.6's hooks off ...` (0.6 card: 30 counters) | BltCtl bits 4-7 | the engine's template, pattern, planar-to-chunky and line modes against 0.5's paths |
| `-- engine, cache push before each start (PUSHFIRST, as 0.7)` (0.8 card: 32 counters) | BltCtl bit 8 `CTL_PUSHFIRST` | 0.7's push: CPUSHL/CPUSHA in a `Supervisor()` call before every engine start, serially |
| `-- engine, cache push right after each start (PUSHAFTER, not batched)` (0.8 card) | BltCtl bit 9 `CTL_PUSHAFTER` | the same push, but after the start: it overlaps the engine, one `Supervisor()` a blit |

The default engine pass of a 0.8 card is the third push mode: the push is
deferred. A blit records its destination and starts the engine at once;
`WaitBlitter` (and any software fallback) pushes everything recorded since
the last wait in one `Supervisor()` call, then reads the status. Up to 8
rectangles and `PushMax` lines a batch, else one CPUSHA. `engine` vs
`pushafter` is what the batching gains, `pushafter` vs `pushfirst` what the
overlap gains (findings/rtg-review/card-08.md).

Then, after the CPU tests, two more sections (0.5 card only):

- `-- one access, timed over many under Forbid`: the raw cost, in ns, of one
  blitter register write (to $B801D6, where no register is: the same bus
  cycle, nothing changes), one status read, one CPUSHL of a screen line, one
  CPUSHA (the cache clean after the first, so this is the scan alone, not
  what it costs the code that runs next), and one `Supervisor()` call (the
  card makes one per blit for its push up to 0.7, one per batch in 0.8).
  Inside `p96LockBitMap`, so no blit runs meanwhile.
- `-- summary: us an op in each pass above`: one row a graphics test, one
  column a pass, the time an op took (1 / ops/s).

The card's tunables are put back at the end, also after CTRL-C.

## Output

    RtgBench: mode $50021000 640x480, 1 byte(s) a pixel, bitmap on the board: yes, E clock 709379 Hz, 1 s a test
    card: minimig.card 0.3 (20.12.2026)
    card counters: yes, engine hooks installed
    -- engine
    RectFill 16x16               1234.56 ops/s    0.31 MB/s  (1240 ops in 1.00 s)
       calls/engine: FillRect 1240/1240 InvertRect 0/0 BlitRect 0/0 NoMask 0/0; WaitBlitter 1, busy polls 52
       push: CPUSHA 0, CPUSHL lines 19840; software because of: switch 0 mask 0 format 0 small 0 wide 0 vram 0
    ...

(numbers illustrative, not measured)

- `ops/s`, `MB/s` (10^6 bytes), the op count and the time it took.
- `calls/engine`: for each hooked function, the calls Picasso96 made and how
  many of them started the engine. Calls - engine went to the software
  routine; the `software because of` counts say why:
  - `switch`: the SOFT pass;
  - `mask`: a write mask other than $FF (FillRect, InvertRect, BlitRect), or a
    minterm other than plain copy (BlitRectNoMaskComplete);
  - `format`: 24-bit fill, a format the engine skips, or a 16/32-bit
    rectangle not on its own pixel alignment;
  - `small`: a fill under MinFill bytes (0.5: 768; 0.4: 512), a copy under
    MinCopy (256), or an empty rectangle;
  - `wide`: a copy row over 4080 bytes (`BLT_MAXCOPY`); 0.5 also a row over
    16383 bytes or a rectangle over 4095 rows (the engine's WIDTH/HEIGHT);
  - `vram`: source or destination not in the video memory (a bitmap
    Picasso96 keeps in fast RAM).
- `WaitBlitter`: Picasso96's calls of the card's WaitBlitter. About one per op
  means Picasso96 waits after every operation (the engine and the CPU never
  overlap); near 0 means it waits only before the CPU touches the board.
- `busy polls`: status reads that found the engine still running (in
  WaitBlitter and before each new start). Each is roughly 25 clocks, 0.4 us
  (an estimate: a status read through the Akiko sequencer, the counter and
  the loop), so polls x 0.4 us is about how long the CPU waited for the
  engine.
- `CPUSHA`, `CPUSHL lines`: the data-cache pushes of the blits'
  destinations (the engine is not snooped by the 68040's data cache): before
  each blit up to 0.7, in 0.8 in batches (fifth line). A CPUSHA scans the
  whole 8 KB cache and writes back every dirty copy-back line.
- (0.5 card, third line) `BlitPattern` calls/engine; `blitter register
  writes`: the words written to the engine (CTRL included; 11 a blit in
  0.4); `status reads skipped`: waits that needed no read because no blit
  was started since the engine was last seen idle.
- (0.6 card, fourth line) `Template`, `Planar2Chunky`, `DrawLine`
  calls/engine; `engine patterns`: BlitPattern calls the engine's pattern
  mode drew (also in the third line's engine count); `lines in another
  convention`: DrawLine calls whose Bresenham work variable did not match
  the card's stepping (sent to Picasso96; should stay 0).
- (0.8 card, fifth line) `deferred pushes`: the batches pushed (one
  `Supervisor()` call each, in WaitBlitter, a software fallback, or right
  after the start with PUSHAFTER); `blits in them`: the engine blits
  recorded. Blits / pushes is the batch size; about 1 means Picasso96 waits
  after every blit and the gain is the overlap alone. Both stay 0 in the
  PUSHFIRST pass.

The counters are the card's, for the whole system: anything else drawing on
an RTG screen during a test (a clock, a CPU meter) adds to them. Run it with
nothing else drawing.

## How to read it

- **Engine RectFill 640x480 MB/s** is the engine's fill rate on the board
  (the simulation gave 35.5 MB/s, sim/rtg_vram `LEGS=r8`). **CPU write**
  should be near 25-32 MB/s (simulation 32.5). If both are far lower, the
  video memory path itself is slow on the board, not the driver.
- **RectFill 16x16 ops/s** is the cost of a call: Picasso96 + the card +
  the cache push + the register writes. Compare engine and software: below
  some size the CPU wins, which is why the card sends those to the software
  routine (MinFill, MinCopy; at 8 and 16 bit the 16x16 fill is one of
  them). The 0.5 summary's `nomin` column shows where that size is.
- **Calls = engine** in the engine pass means nothing falls back. Any
  `software because of` count other than `switch` in the engine pass shows
  the case that does.
- **ScrollRaster** shows which hooks Picasso96 uses for it (BlitRect or
  BlitRectNoMaskComplete, plus a FillRect for the cleared strip).
- **OLDPUSH** against the default engine pass shows what the per-row cache
  push (minimig.card 0.3, commit "push only the rectangle's lines") gained
  on small rectangles.
- **The summary** (0.5 card) answers which defaults to keep:
  - `engine` vs `0.4regs`: the register and status savings, per op;
  - `CPUSHA` vs `CPUSHL`: for each size, which push is cheaper. The
    `CPUSHL` pass's counters give the lines a call (CPUSHL lines / calls),
    so the crossover in lines is PushMax;
  - `nomin` vs `software` on the 16x16 and 32x32 rows: where the engine
    starts to beat Picasso96's routine (MinFill for RectFill, MinCopy for
    BltBitMap; bytes = w x h x bytes a pixel);
  - the raw lines turn the counters into time: register writes x write ns,
    CPUSHL lines x CPUSHL ns.

## Install and run on the Amiga

Copy to the SD card (or the Amiga's disk):

- `amiga_sw/RtgBench/RtgBench` to `C:` (or any directory);
- `amiga_sw/rtg/minimig.card` (0.8) to `LIBS:Picasso96/minimig.card`.
  Keep the old one: `Copy LIBS:Picasso96/minimig.card LIBS:Picasso96/minimig.card.old`
  first.

Reboot (the card is loaded at boot), then in a Shell:

    Version LIBS:Picasso96/minimig.card     ; minimig.card 0.8 (21.12.2026)
    RtgBench >RAM:rtgbench.log
    Type RAM:rtgbench.log

and copy `RAM:rtgbench.log` somewhere it survives the reboot (the SD card).
Then the details:

    RtgBench SECS=3 >>RAM:rtgbench.log            ; longer, steadier numbers
    RtgBench ACCEL OLDPUSH >>RAM:rtgbench.log     ; the old push rule, engine only

**A/B against the 0.2 card** (no counters, no switch): copy
`minimig.card.old` back over `minimig.card`, reboot, run `RtgBench` (one
pass, "as installed"). **Without the engine at all:** the Picasso96 tool
type `NOBLITTER=Yes` on the board's monitor icon (`Devs:Monitors/Minimig`)
should set BIF_NOBLITTER (WinUAE's uaegfx reports that flag as "Blitter
disabled in devs:monitors"; the tool type's name is from memory, not from a
document here); Picasso96 should then not call the card's blitter hooks (the
counters stay 0). Reboot after changing it.

## Build and test

Toolchain: `vasmm68k_mot` (vasm, Motorola syntax) on the `PATH` and the
NDK 3.9 assembler includes (`include_i`), here the copy that comes with the
VS Code "Amiga C/C++ Compile, Debug & Profile" extension. To build vasm:

    wget http://sun.hasenbraten.de/vasm/release/vasm.tar.gz
    tar xzf vasm.tar.gz && cd vasm
    make CPU=m68k SYNTAX=mot
    cp vasmm68k_mot ~/bin/

Then:

    cd amiga_sw/RtgBench
    make -B INC_ASM=~/.vscode/extensions/bartmanabyss.amiga-debug-1.7.7/bin/linux/opt/m68k-amiga-elf/sys-include
    make test INC_ASM=~/.vscode/extensions/bartmanabyss.amiga-debug-1.7.7/bin/linux/opt/m68k-amiga-elf/sys-include

and the card:

    cd amiga_sw/rtg
    make -B INC_ASM=~/.vscode/extensions/bartmanabyss.amiga-debug-1.7.7/bin/linux/opt/m68k-amiga-elf/sys-include

`make test` runs `test_rtgbench.sh`: a `-DVAMOS=1` build under vamos
(amitools, python3.10), with no screen and no timer; each test reports
synthetic counts from a fake card block (0.8, 0.6 with `-DFAKEV3`, 0.5 with `-DFAKEV2`, 0.4 with `-DFAKEV1`). It
checks the options (bad ones refused with rc 10), the passes for each card
and option, and every number printed (the raw costs and the summary too)
against a Python model of the 64-bit arithmetic. **Only the board can check** the drawing, the timing and the
counters themselves.
