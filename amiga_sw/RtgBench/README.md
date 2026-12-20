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
| `OLDPUSH` | the engine pass with the cache-push rule of minimig.card 0.2 (an A/B of that change) |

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
| RectFill 16x16, 64x64, 256x256 | `SetAPen` (a new pen) + `RectFill` at (1,1) | w x h x bytes a pixel |
| RectFill 640x480 | the whole screen | 307200 x bytes a pixel |
| ScrollRaster 640x480 dy=1 | the whole screen up one line (a copy, then the line cleared) | 307200 x |
| ScrollRaster 640x480 dx=8 | the whole screen left 8 pixels | 307200 x |
| BltBitMap 256x256 | (0,0) to (321,201) in the screen's bitmap, minterm $C0 | 65536 x |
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
  - `small`: a fill under 512 bytes (`BLT_MINFILL`), a copy under 256
    (`BLT_MINCOPY`);
  - `wide`: a copy row over 4080 bytes (`BLT_MAXCOPY`);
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
- `CPUSHA`, `CPUSHL lines`: the data-cache pushes before each blit (the
  engine is not snooped by the 68040's data cache). A CPUSHA scans the whole
  8 KB cache and writes back every dirty copy-back line.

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
  ~500 bytes of fill (~250 of copy) the CPU should win, which is why the
  card (0.4) sends those to the software routine (BLT_MINFILL, BLT_MINCOPY;
  at 8 bit the 16x16 fill is now one of them).
- **Calls = engine** in the engine pass means nothing falls back. Any
  `software because of` count other than `switch` in the engine pass shows
  the case that does.
- **ScrollRaster** shows which hooks Picasso96 uses for it (BlitRect or
  BlitRectNoMaskComplete, plus a FillRect for the cleared strip).
- **OLDPUSH** against the default engine pass shows what the per-row cache
  push (minimig.card 0.3, commit "push only the rectangle's lines") gained
  on small rectangles.

## Install and run on the Amiga

Copy to the SD card (or the Amiga's disk):

- `amiga_sw/RtgBench/RtgBench` to `C:` (or any directory);
- `amiga_sw/rtg/minimig.card` (0.3) to `LIBS:Picasso96/minimig.card`.
  Keep the old one: `Copy LIBS:Picasso96/minimig.card LIBS:Picasso96/minimig.card.old`
  first.

Reboot (the card is loaded at boot), then in a Shell:

    Version LIBS:Picasso96/minimig.card     ; minimig.card 0.3 (20.12.2026)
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
synthetic counts. It checks the options (bad ones refused with rc 10), the
passes, and every number printed against a Python model of the 64-bit
arithmetic. **Only the board can check** the drawing, the timing and the
counters themselves.
