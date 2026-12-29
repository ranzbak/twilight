# Maggie 3D on the OpenAARS: feasibility and plan

Written before our unit got its own name (Honig 3D engine, 2026-12-29): "Maggie" here is Apollo's unit and ours.

Study of 2026-12-28. Nothing was built, simulated or synthesised for it. Every figure is marked
**M** (measured here, on the board or in a build report), **S** (taken from a source, named),
**C** (calculated from M and S figures) or **E** (my estimate).

Scope as the owner fixed it: the Maggie unit itself, register compatible with Apollo's, drawing into
memory on the DDR3 (the RTG card's memory and the DDR3 fast RAM), shown by our existing RTG scan-out.
The SAGA screen registers are a later, separate step.

**Corrected 2026-12-29:** "no anti-aliased edges and no alpha" (Verdict 5, section 5) is wrong for shapes drawn as textures. Two jobs do it: multiply by the
inverse of a mask, then add the mask times the light colour; added shapes take one. Masagin's session counted what that gives per scene (its `plan/waiting/M28`,
estimates): 19.0 to 21.5 pictures a second in the mean, evolution 13.3 to 20.4, alienvisit 19.8 to 26.2, turbulences nothing (inverted shapes).

**Corrected 2026-12-29, measured:** Verdict 5's "Gain from Maggie: 0 %" is wrong for Intrinsic Gravity too: its torus, drawn as texture by the unit, is 74 % quicker
on the board (image m2c, reported by Paul).

## Verdict

**The unit fits. Expected 3,800 LUTs for all of it, 2,800 for a first version; with the FPU work the
library needs, the image goes from 46,633 to about 51,200 LUTs, 95 % of the slices. It will not make
the demos we have faster; it makes Apollo's textured 3D programs possible.**

1. **Real estate** (E; low / expected / high, section 3). Maggie complete: 2,900 / 3,800 / 4,800
   LUTs, 2,500 / 3,100 / 3,600 flip-flops, 1 to 2 block RAMs, 18 DSP blocks. A first version (point
   sampled, depth, 16 and 32 bit target; no filter, no blend, no mip choice): 2,100 / 2,800 / 3,500.
   The FPU work is a condition, not part of Maggie: 500 / 800 / 1,200 LUTs, sized by nobody yet.
   Against p9s1 (46,633 LUTs, 88.25 % slices, M): 50.0 / 51.2 / 52.6k LUTs and 93 / 95 / 98 % slices
   (C). We have placed 52.8k at 97.8 % before (M). Block RAM (17 free) and DSP (150 free) are no
   limit. The limit is timing: p9s1 has 0.005 ns of slack (M). Confidence: medium for LUTs, low for
   timing. The older note (4,000 to 8,000 LUTs, 10 to 20 block RAMs, "does not fit") was too high on
   block RAM: textures stay in DDR3 behind a small cache, and the multipliers go into DSP blocks.
   p9s2 has no report yet.
2. **Compatibility.** Reachable at register level: the owner's binary ("maggie 5.0 (Dec 28 2026)")
   writes exactly the sagadoc's `$DFF250`-`$DFF28F`, never waits for the unit and reads no status. It
   chooses its code by the board number at `$DFF3FC` and the core number at `$DFF3EA`; every variant
   uses FPU registers 8 to 31, which our CPU traps today. So without the FPU work no copy of the
   library runs here, with or without a unit.
3. **With RTG.** Maggie writes to any address, and our card's formats match (R5G6B5 and A8R8G8B8, big
   endian). But of the library's 11 samples only `Windowed` shows its picture through RTG alone
   (`WritePixelArray`); the other ten draw into `AllocMem` buffers and show them by writing the SAGA
   picture pointer `$DFF1EC`. So "draw to RTG memory for now" gives one existing sample, our own
   programs, and anything that draws into a window. The next step, `$DFF1EC` and `$DFF1F4` on our
   scan-out, is the approved chunky screen (400 to 800 LUTs, E); with it: 50.4 / 51.8 / 53.4k LUTs.
4. **Speed.** The unit alone: about 30 million textured, depth-tested pixels a second on our DDR3 with
   the display on (C). Through the library the processor is the limit: 15 to 25 clocks a pixel for
   small triangles (E), 8 to 12 pictures a second at 640x360 and 25 to 35 at 320x180 for 2,000
   triangles (E); 1.6 to 2.2 times software spans, up to 5 times for large polygons (E). It hangs
   most on the Maggie registers being taken at full CPU speed (10 clocks a write or less), not through
   a chip bus slot (64 clocks, M).
5. **The demos.** Maggie fills spans; it does no vertex maths, clipping or edge setup. Masagin,
   Intrinsic Gravity and Mesh spend their time on that maths and on soft edges, and their pixels cost
   1.2 clocks already (S). Gain from Maggie: 0 %. It has no anti-aliased edges and no alpha, subtract
   or invert blend. What these demos lose is the copy of the finished picture to the card: a third
   of Masagin's picture (15.8 of 50 ms, M, tonight), at 37 MB/s (M) into a memory that takes 285 to
   438 (S). The one step that makes them faster for the least space is that write path: 16-byte
   write requests, 300 to 500 LUTs (E), +8 to +24 % pictures a second (C, if the copy gets 2.5 times
   faster; not proven). The library's clears need the same path.
6. **First gate.** Before any Maggie logic: the FPU registers in the CPU (BANK prefix, two operands),
   a V2 board number, and Apollo's binary unmodified on the board. It then draws with its own software
   spans. This sizes the FPU work, proves the CPU side, gives the reference pictures, and its profile
   shows how much of a picture the spans are.

## 1. What Maggie does, and how sure we are

### Sources

| Source | What it gives | Standing |
|---|---|---|
| sagadoc, `http://www.apollo-core.com/sagadoc/` (https is refused; read 2026-12-28) | The official register list: names, addresses, one line each. The TEX registers have no page of their own (`texstrt.htm` gives 404) | Official, thin |
| ApolloKnowledgeBase `origin/main` (bdcfc2d; the working tree is 31 commits behind) | The same list (generated from the sagadoc HTML), the registers as the library uses them, pitfalls, the rule "library only" | Maintainers' text, based on library source 64c78ef (August 2026) |
| 68080 programmer's reference `AC68080PRM.pdf` | Names Maggie once, under TEX: 24-bit textures "must be nvidia dxt1 compressed. This is also the case for Maggie rendering." No register, no API (checked: one hit for "Maggie", none for the addresses) | Official |
| Coding guidelines `coding.txt` (in the knowledge base) | "Never code Maggie 3D directly - Always use library"; features: compressed truecolor textures, 16 and 32 bit screens, bilinear filtering, Zbuffer check, alpha blending | Official |
| Library source: the owner's `MaggieLibrary-0.5.3` (MIT, "Copyright (c) 2024 Full Panic") = `github.com/RMortenB/MaggieLibrary` at 77448c5, "Version 5.0", 2026-12-28. The GitHub head 22a61b3 is one commit further (a clear with 128-bit stores) | The only description of behaviour: what is written, in which order, and a software model of a span (`maggie_softspan.c`) | The author's source |
| The owner's binary `maggie.library`, "maggie 5.0 (Dec 28 2026)", 199,528 bytes | The target. Read as words only, never run | Agrees with the 0.5.3 source where checked |

**No guide describes how Maggie behaves.** The official documents define register names and bits; all
behaviour comes from the library source. The API that programs use is the library's:
`MaggieLibrary_API.md` and `include/` in its source, `os/libraries/maggie-library-functions.md` in the
knowledge base.

**Binary against source** (word scan of the code hunk, 197,012 bytes; not a disassembly):
- Absolute chipset addresses: `$DFF250` (54, the base every span loop loads), `$DFF260`, `$DFF262`,
  `$DFF266`, `$DFF268`, `$DFF26C`, `$DFF284` (6 each, batch setup), `$DFF240`, `$DFF244` (3 each),
  `$DFF3EA` (2), `$DFF3FC` (1). Everything else is relative to `$DFF250`. This is the sagadoc layout:
  **it has not changed with this library**, in spite of the warning that it can.
- `$DFF3EA` is compared with 12900 and 12856, as 12901 and 12857 in the source.
- No `$DFF300`: the shipped binary never reads the counters (profile off).
- About 5,200 FPU instructions with a BANK prefix and about 2,300 words in the `$FCxx` space: both FPU
  encodings are in the one binary. The 128-bit clear of the GitHub head is not (0 hits).

### Registers

K = two sources agree, L = library source only, U = unknown.

| Address | Name (sagadoc) | Meaning | Defined by | State |
|---|---|---|---|---|
| `$DFF240`, `$DFF244` L, `$DFF248` W | not listed | divide core: 1/w, its step, mip code | library (`maggie_internal.h`) | L; used on cores 12857 to 12900 only, where `$DFF240`/`244` are also written once per batch |
| `$DFF250` L | TEXTPT | texture address (DXT1, largest level first, then the chain) | sagadoc + library | K |
| `$DFF254` L | TEXDPT | address of the first target pixel | sagadoc + library | K |
| `$DFF258` L | TEXZPT | address of the first depth value | sagadoc + library | K |
| `$DFF25E` W | TEXSTRT | bits 10-0 length, bit 15 = continue the last job. Writing it starts the job | sagadoc + library | K; what "continue" keeps: L (U, V, light, depth and both pointers go on; the library rewrites only dU and dV) |
| `$DFF260` W | TEXMIP | bits 3-0 log2 of the size (5 to 10), bit 4 = automatic mip level | sagadoc + library | K; the rule of the choice: L |
| `$DFF262` W | TEXMODE | bit 0 bilinear, 1 depth test, 2 16-bit output, 3 no depth write, 7-6 blend: 00 copy, 01 add, 10 multiply | sagadoc + library | K |
| | | bit 8 clamp U and V, bit 10 divide per pixel | library only | L |
| | | bit 4 24-bit output, bit 5 quadratic | sagadoc only; the library never sets them | U |
| `$DFF266` W | TEXDMOD | "16bit signed Destination Step"; the library writes 2 or 4 = bytes a pixel | sagadoc + library | K for 2 and 4; U otherwise |
| `$DFF268`, `$DFF26C` L | TEXddUUuuuu, TEXddVVvvvv | second-order steps | sagadoc | U; the library zeroes them once a batch because stale values spoil U and V, so they are always added |
| `$DFF270`-`$DFF27C` L | TEXUUuuuu, TEXVVvvvv, TEXdUUuuuu, TEXdVVvvvv | U, V and their steps | sagadoc: "24bit"; library: 8.24 in 32 bits, one repeat = 2^24 | **Contradiction**; the library's reading draws |
| `$DFF280`, `$DFF282` W | TEXLight, TEXdLight | light 8.8 and its step | sagadoc + library | K |
| `$DFF284` L | TEXLightcolor | colour the light is multiplied with (ARGB) | sagadoc + library | K; arithmetic: L |
| `$DFF288`, `$DFF28C` L | TEXZZzz, TEXdZZzz | depth 16.16 and its step | sagadoc + library | K |
| `$DFF300`-`$DFF30C` L, read | not listed | counters: texture, depth, target fetches, pixels started | library, profile build only | L |
| `$DFF3EA` W, read | CORE REVISION | core number in decimal | sagadoc + library | K |
| `$DFF3FC` W, read | VAMPIRE VERSION | high byte board, low byte clock multiplier | sagadoc + knowledge base | K |

Other contradictions: the coding guidelines list "alpha blending", the register list has copy, add
and multiply, and the library says alpha "is either fully on or fully off" (DXT1's one bit). Comments
in the library give two other codings of the texture size; the code writes log2, as sagadoc says. The
knowledge base says the library never checks for the hardware; version 5.0 does.

### What the library writes, and when

- **Per batch** (`SetupHW()`, `maggie_draw.c`): mode, target step, the second-order steps (zero),
  light colour, texture address, texture size.
- **Per polygon**: dU, dV, light step, depth step.
- **Per span**: target address, U, V, light, length: 3 longs and 2 words; with depth also the depth
  address and value: 5 longs and 2 words.
- **Perspective path** (the default): runs of 16 pixels; every run after the first writes dU, dV and
  the length with bit 15: 2 longs and 1 word.
- **It never waits and reads no status.** No busy loop, no read of a Maggie register in the drawing
  code, and `magEndScene()` returns at once (checked in `maggie_draw.c`, `maggie_drawspans.c`,
  `maggie_funcs.c`, the raster files, and by the address scan of the binary). The hardware must take
  a job while the last one runs, or hold the processor.

### What a job does (`SoftPixels()` in `maggie_softspan.c`, the library's own model)

Per pixel: texel at (U, V) with wrap or clamp; a transparent texel leaves the pixel alone; with the
depth test, draw only if the new depth is smaller than the stored one, and store it unless bit 3 is
set; texel times light times light colour; write 16 or 32 bits; step everything. The model says it
advances "exactly as the chipset advances its registers". No bilinear, no blend there.

### Unknowns

| # | Unknown | How to settle | If we guess wrong |
|---|---|---|---|
| 1 | A job written while one runs (our notes: registers double buffered, forum 2022, not found again) | Ask the Apollo team; a probe on a V4 | Nothing, if our unit holds the CPU's next Maggie write while one job waits, and finishes its jobs before the CPU or the display reads the target |
| 2 | Rounding of light, tint and 565 packing | Probe on a V4: one span over a ramp texture | Colours off by one step; a bit-exact comparison fails |
| 3 | DXT1: rounding of the two middle colours | Same probe, one block | Same |
| 4 | Mip choice | `SoftMipLevel()`: floor(log2(texels a pixel)) of the larger step, per run, "as the chipset does"; probe to confirm | A level too sharp or soft at some slopes |
| 5 | Bilinear: fraction bits, sample centre, texture edge | Probe only | A half-texel shift, visible beside a V4 only |
| 6 | Quadratic mode, 24-bit output, other target steps | Ask; no known program uses them | None for known programs; left out and said so |
| 7 | Counters at `$DFF300` | Only profile builds read them | A wrong number on a debug overlay |
| 8 | Speed of the real unit | The library's `PROFILE=1` on a V4; neither source nor article has a figure | We cannot say how we compare |
| 9 | Faults the library works around (core 12969 drops depth-tested pixels in continued runs with a depth pointer not 8-byte aligned) | Do not copy them | None |
| 10 | The CPU's caches ("Maggie does not snoop the CPU data cache") | Our own design problem, section 3 | Lost pixels |

A probe that writes the registers is a test tool; "library only" is a rule for programs. Someone with
a V4 has to run it.

## 2. Programs, and what the CPU must have

| Program | Uses | Source |
|---|---|---|
| The library's samples (11 folders; StaticCube linked statically) | library | library source |
| "V4 Maggie 3D Demo" (the video behind the owner's article) and "Mesh Viewer" | library | YouTube, Apollo-Team channel |
| Dawson's Monster Smash 0.2 (Aminet, 2026-11-17) | requires `maggie.library`, a V4 with ApolloOS, AHI | Aminet readme |
| Oranges Demo#1 (pouet 103763) | library, with the SAGE framework | pouet |
| gl4vamp (MiniGL-style layer) | on top of the library | forum post, 2023 |

I found no program that writes the Maggie registers itself. So compatible means: **the library's
register traffic and the library's CPU instructions.**

| Level | What runs | Covers |
|---|---|---|
| A, register level (the goal) | Apollo's binary and programs with the library linked in, unmodified | all of the above |
| B, library level | programs that open the shared library, on a library built for us (MIT, usable in a GPL project) | all but statically linked ones; and it replaces Apollo's binary |

Which programs besides StaticCube are statically linked, and whether Dawson's Monster Smash needs
ApolloOS itself, I could not find out.

### The library's code variants

| The machine reports | Spans | FPU code | Unit |
|---|---|---|---|
| no 68080 bit in `AttnFlags`, or board 0 | software | BANK prefix, E0-E23 as FPU registers, three operands | none |
| board 1, 2 or 6 (V2) | software (AMMX) | BANK, E0-E23, two operands ("V2" copy, `fpu2op.awk`) | none |
| another board, core below 12857 | hardware | BANK, E0-E23, three operands | Maggie |
| core 12857 to 12900 | hardware, divide per pixel | the same | Maggie + divide core |
| core 12901 or later | hardware, 16-pixel runs | new encoding `$FCxx`, F0-F31, three operands ("V12" copy, `fpu12.py`) | Maggie, no divide core |

Counted in the source: 311 `fmove`, 156 `fmul`, 107 `fsub`, 97 `fadd`, 31 `fdiv`, 25 `fintrz`, 9
`fmoverz`, 7 `fcmp`, almost all on E registers, in every hot path: transform and clipping, triangle
and polygon setup, edge walk, every span loop. AMMX: only `load`, `vperm`, `pmul88`, `pack3216`, all
of which our core has (`doc/ISA.md` 3.2). No `TEX`. The `$FCxx` copy uses load and store (long,
single, double), FADD, FSUB, FMUL, FDIV, FSQRT, FNEG, FABS, FCMP, FTST, FINT, FINTRZ.

**Our AP68080 traps both** BANK in front of FPU instructions and the `$FCxx` forms (`doc/ISA.md`
lines 154 and 285). It also has nothing at `$DFF3FC` and `$DFF3EA`. This is idea I224.

### The FPU work (a condition, not part of Maggie)

- **Register file:** 24 more FPU registers. The RAM is 32 deep already, but entries 8 to 31 are the
  working registers of the transcendental functions (T072): those move, or the RAM becomes 64.
- **Decode:** BANK in front of an FPU instruction; its fields extend both register numbers and, in
  three-operand form, name the third. The integer side has the prefix already.
- **Issue:** a third operand makes the destination differ from the first source: a change in the
  write-back path, not in the arithmetic. The two-operand V2 form needs only the wider numbers.
- **Task switches:** `FSAVE` and `FMOVEM` have no room for the extra registers. The library tells
  programs to set the Apollo bit and warns about task switches during a draw; our OS does not save
  them either (`Set68080` README). Correct under a takeover or with one drawing task, as on Apollo's
  machines.
- **Cost:** 500 / 800 / 1,200 LUTs, 300 to 600 flip-flops (E; the FPU is 5,118 LUTs, M). The
  two-operand part perhaps half. **Nobody has worked it out; it is the largest unknown**, in the
  block with 0.005 ns of slack.

**Which core number to present.** The registers and datapath are the same for both encodings.
- With the unit: **a V4 board and a core below 12857, for example 12847** (the core the knowledge
  base's Maggie pages name). The library takes BANK with three operands and no divide core; so does
  every older binary and every statically linked program, which contain nothing else.
- The owner's binary is described as "for cores above 12969". On such a number it takes the `$FCxx`
  copy, Apollo's direction (on core 12969 BANK FPU code gives wrong numbers without a trap). But the
  next library version (GitHub head) clears with `SPLATL` and a 128-bit `MOVE16` there, and 128-bit
  AMMX is parked. So `$FCxx` is the second decode, added with those two instructions when a library
  or program needs a new core number.
- Risk of the old number: Apollo may drop the BANK copy one day; the `$FCxx` decode is the answer.
- What a V2 or V4 board number makes other Apollo software assume (SAGA screen, Arne, its RTG
  driver): I found no list. To be checked program by program.

### The V2 software path

On a V2 board number the same binary draws without Maggie, in AMMX, with two-operand FPU code; no
bilinear and no blends. It is not the goal, but it is the stage before the hardware and the test
reference: it needs only the first half of the FPU work, it shows real programs and their speed on
our CPU, and its C twin (`maggie_softspan.c`) is the model our unit is checked against. Speed here:
35 to 55 clocks a pixel (E), a third to a half of the hardware figures. Older statically linked
programs assume the hardware and draw nothing on it.

Not recommended: trapping BANK FPU instructions and emulating them (hundreds of clocks each, per
vertex and span); level B alone (the assembler is scheduled around 24 registers and does not rewrite
to 8 mechanically).

## 3. Architecture and area

One unit on the 113.44 MHz clock beside `rtg_blit2`, vendor-neutral Verilog, multipliers inferred.
All figures E.

### First version: point sampled, depth, copy, 16-bit target

| Block | What it does | LUT low / exp. / high | FF | BRAM36 | DSP |
|---|---|---|---|---|---|
| Registers and bus | `$DFF250`-`$DFF28F` taken in the CPU wrapper at full speed; working set and a latched set for the waiting job; holds the CPU while a job waits; `$DFF3EA`, `$DFF3FC` | 250 / 320 / 400 | 1,000 | 0 | 0 |
| Span stepping | U, V with steps, light, depth, two pointers, length, the continue rule | 250 / 300 / 350 | above | 0 | 0 |
| Texel address | wrap, shift by size, DXT1 block address | 180 / 250 / 320 | 80 | 0 | 0 |
| Texture cache | 16-byte DDR3 lines (two DXT1 blocks), 256 lines direct mapped, tags | 150 / 220 / 300 | 100 | 1 / 1 / 2 | 0 |
| DXT1 decode, one texel | two 565 colours, two derived, 2-bit index, transparency | 200 / 230 / 260 | 80 | 0 | 0 |
| Light | texel x light x light colour | 50 / 65 / 80 | 60 | 0 | 6 |
| Depth | 16-bit compare, write unless inhibited; read and write line buffers | 130 / 170 / 210 | 400 | 0 | 0 |
| Target line buffer | 128 bits with byte enables, 2 bytes a pixel | 150 / 200 / 260 | 200 | 0 | 0 |
| Memory sequencer | three streams on the controller's `rtg` port, shared with `rtg_blit2` (one at a time), batches reads and writes, stops when the display FIFO runs low | 300 / 370 / 450 | 300 | 0 | 0 |
| Address translation | Amiga to DDR3 address for three pointers (`z3_ddr3_decode` again); refuse the rest | 60 / 90 / 120 | 90 | 0 | 0 |
| Control | job state, stalls | 150 / 200 / 250 | 150 | 0 | 0 |
| Cache coherency | fence and invalidation (below) | 150 / 270 / 400 | 100 | 0 | 0 |
| **Sum** | | **2,020 / 2,685 / 3,400** | **about 2,500** | **1-2** | **6** |

### Optional parts

| Part | LUT low / exp. / high | FF | BRAM | DSP | Left out, this happens |
|---|---|---|---|---|---|
| 32-bit target | 50 / 80 / 120 | 0 | 0 | 0 | `Windowed` (an ARGB buffer, the one RTG-only sample) and Mesh Viewer (32 bit) show nothing right. **Needed in the first version** |
| Bilinear filter (four texels decoded at once, 3 blends a channel) | 400 / 550 / 650 | 250 | 0 | 9 | Programs run and look blocky where textures are enlarged. Apollo's library does the same on a V2 |
| Mip choice (leading zeros of the step, level offsets) | 100 / 130 / 160 | 30 | 0 | 0 | Programs run; far textures shimmer and cost more texture reads |
| Blending, add and multiply (needs the target read back) | 160 / 200 / 250 | 180 | 0 | 3 | Glows, shadows and sprites drawn opaque: wrong pictures. As on a V2 |
| Clamp mode | 30 / 40 / 50 | 0 | 0 | 0 | Texture edges wrap where a program asked for clamping |
| Performance counters | 100 / 130 / 160 | 128 | 0 | 0 | Only profile builds of the library notice ("counters not wired?") |
| Divide core (`$DFF240`, per-pixel 1/w with a reciprocal table) | 350 / 500 / 700 | 250 | 1 | 4-8 | Nothing, as long as the core number is outside 12857 to 12900 |
| Quadratic steps, 24-bit output | 60 / 100 / 150 | 64 | 0 | 0 | No known program |

| Build of the unit | LUT low / exp. / high | FF | BRAM36 | DSP |
|---|---|---|---|---|
| First version (table 1 + 32-bit target) | 2,070 / 2,765 / 3,520 | 2,500 | 1-2 | 6 |
| + mip choice + clamp + blending | 2,360 / 3,135 / 3,980 | 2,700 | 1-2 | 9 |
| **Complete** (+ bilinear + counters; no divide core, no quadratic) | **2,860 / 3,815 / 4,790** | **3,100** | **1-2** | **18** |
| Condition: FPU registers and three operands (I224) | 500 / 800 / 1,200 | 300-600 | 0 | 0 |
| Later: SAGA picture pointer and mode on our scan-out (the chunky screen) | 400 / 600 / 800 | | 0 | 0 |

Calibration: `rtg_blit2`, one read and one write stream with a byte shifter, is 456 LUTs out of
context (S) and 1,073 in the image with its hooks (M); `ddr3_sched` is 1,194 (M). Maggie has three to
five streams and a pixel pipeline of about eight stages: three to four times the blitter. The figures
are good to about 30 % either way until the pixel pipeline has been synthesised once.

Where I differ from the older note (4,000-8,000 LUTs, 10-20 block RAMs): no texture store in block
RAM, multipliers in DSP blocks, no divide core.

### The register path

A chipset register access takes a chip bus slot here: about 64 clocks a long with Chip slots on Fast,
97 on Standard (M). Through that a span is 320 to 450 clocks and a 16-pixel run 190: pointless.

The wrapper already takes one register window before the slow path: the blitter's long words at
`$B80800` are decoded in `rtl/soc/TG68K.vhd` (`rtg_blt_fast`), one strobe a long, and
`ap68080_minimig.sv` posts them (`POSTBLT`, `blitwin`): the bridge answers at once and the next
transfer waits for the posted one, so order holds. `$DFF240`-`$DFF28F` can be taken the same way,
before the address falls through to the 16-bit chipset adapter (`x_a16`); order against real chipset
writes holds for the same reason. The blitter window was estimated at 11 to 23 clocks a long
(`hw-hooks.md`, not measured); a direct strobe without Akiko's 16-bit steps should reach 5 to 11 (E).
Which registers are rewritten per span is the library's choice (section 1); the unit latches the
whole set when the length is written.

### Cache coherency

Apollo's unit does not look at the CPU's data cache, and programs are told so. Ours has a harder
case: the AP68080's data cache is **copyback** on the DDR3 boards.
- The library clears colour and depth with CPU stores just before it draws. Those lines can still be
  dirty in the cache when the unit reads the depth buffer, and are written over its pixels later.
- A clean but stale line that the CPU changes in one place goes back as 16 bytes and wipes the unit's
  pixels beside it. On a V4 only the written bytes reach memory.

Needed (to be designed with the core session): while Maggie is in use the DDR3 window is
write-through; a job starts only when the store buffer is empty (the blitter's fence, `cpu_wr_idle`);
the unit's writes invalidate matching lines in the data cache and in the second-level cache
(`ddr3_fastram`). The chipset's DMA already has such a snoop. Widest range in the table, and the part
most likely to cost CPU speed.

## 4. Maggie and RTG

1. **The target.** Maggie writes pixels to an address, so RTG memory is a valid target. Our card
   offers R5G6B5 and A8R8G8B8, big endian (`minimig.card.asm` 614-617), the two formats Maggie
   writes. The library assumes rows packed at `xres` times bytes a pixel, with no separate pitch; our
   card's row pitch is width times bytes a pixel (`r10-r12-stride-format.md`), so it matches when the
   bitmap is as wide as the picture. A program of ours gets the address by locking the screen's
   bitmap through Picasso96 or CyberGraphX and hands it to `magSetScreenMemory()`.
2. **What existing programs do** (checked in the samples): none draws into the card's screen memory.
   `Windowed` draws into a 1920x1080x4 buffer from `AllocMem(MEMF_ANY)` and copies it with
   `WritePixelArray`: pure RTG, works with Maggie alone. `ZBuffer_v2` and `ModelViewer` open a normal
   screen, draw into `AllocMem` buffers and flip by writing the buffer address to `$DFF1EC`. The other
   eight also set the mode at `$DFF1F4`. So the scan-out must be able to show a picture anywhere in
   DDR3, not only in the card's 16 MB.
3. **The smallest piece for those programs:** `$DFF1EC` as the picture pointer of our scan-out (its
   start address reaches 64 MB today, `rtg_addr(25:4)`; it must reach all DDR3 boards), `$DFF1F4` as
   mode (the samples use `$0B02` = 640x360x16 and `$0B05` = 640x360x32) driving the existing CRTC and
   formats, and the read-back at `$DFE1EC`/`$DFE1F4`. That is the approved chunky screen, first step:
   the same work, 400 to 800 LUTs (E). It is outside this plan's totals, shown as its own row.
4. **Memory placement.** Texture, depth (the library allocates 4 MB) and target buffers come from
   `AllocMem(MEMF_ANY)`. The unit sits on the DDR3 port and cannot reach SDRAM fast RAM or chip RAM.
   **The simplest rule that guarantees DDR3: in a Maggie configuration only the DDR3 fast RAM boards
   are enabled** (up to 240 MB beside the card's 16 MB; the SDRAM fast boards switched off in the
   OSD). `MEMF_ANY` then returns DDR3 until it is full, and chip RAM only when a program asks for it.
   Exec already allocates from the DDR3 board first (`rtg-ddr3.md`), so with SDRAM boards present it
   works only as long as DDR3 has room. The unit checks every pointer; outside DDR3 it draws nothing
   and sets a flag in a register of our own, rather than write somewhere wrong. A second path to the
   SDRAM would be another memory client on a controller that serves the chipset in slots: 300 to 500
   LUTs and a few MB/s (E). Not worth it.

## 5. Bandwidth and speed

### The unit on our DDR3

The controller moves 16 bytes in 4 clocks, 453.75 MB/s at the peak; sequential 434 to 438, random
line reads 370, random line writes 285, a mix with the display 322 MB/s (S, island bench). A change
from reading to writing costs 8 clocks, back 14. The 35 clocks per 16 bytes of the brief are the
CPU's path through its bridge, one request at a time; a client on the controller's own port can have
four reads open, as the blitter does (214 MB/s copied, S).

| Mode, 16-bit target | Bytes a pixel: texture / depth / target | Clocks a pixel (C) | Million pixels a second (C) |
|---|---|---|---|
| one-colour texture, no depth | 0 / 0 / 2 | about 1 (the pipeline) | about 100 |
| point sampled, no depth | 1-2 / 0 / 2 | 2.2 | about 50 |
| point sampled, depth | 1-2 / 4 (read + write) / 2 | 3.2 | about 30 to 35 |
| bilinear, depth | 2-4 / 4 / 2 | 4.5-5.5 | about 20 to 25 |
| add or multiply blend | + 2 (target read) | + 0.7 | |

Worked case, point sampled with depth, 32 pixels: 12 line reads (48 clocks), turn (8), 8 line writes
(32), turn back (14) = 102 clocks. A 640x360x16 display takes 28 MB/s, 6 % of the bus; the CPU's own
traffic a few percent more. A 32-bit target doubles the target bytes.

### Through the library on our CPU

The processor prepares every span. Counted from the affine loop: 5 float loads, 9 FPU operations in a
chain, 5 conversions to whole numbers, 5 register writes. On our core a float result is ready after 5
clocks, a conversion costs 10 to 26, a divide 21 (S, the demo sessions' simulator figures). That
gives 100 to 170 clocks a span with fast register writes (E), 20 to 40 more for the two edges, and in
the default perspective mode two divides and three writes for every 16 pixels: 5 to 7 clocks a pixel.
Triangle setup and transform: 500 to 700 clocks a triangle (E).

| Scene | CPU clocks a pixel (E) | Unit (C) | Result |
|---|---|---|---|
| 2,000 triangles at 640x360, 1.5 times overdraw, spans of 13 pixels, perspective, depth | 20-25 | 3.2 | CPU bound: 4.5 to 5.7 M pixels/s |
| the same, affine | 14-17 | 3.2 | 6.7 to 8 M pixels/s |
| large polygons, spans of 200 pixels, affine | 1-2 | 3.2 | unit bound: about 25 M pixels/s |

A picture of the first scene is 345,000 pixels: 61 to 77 ms, plus the clear, which the library does
with CPU stores: 0.92 MB of colour and depth at 37 MB/s is 25 ms (C). So 8 to 12 pictures a second
at 640x360, 25 to 35 at 320x180 (E).

**Against software:** the same setup plus 20 to 30 clocks for a textured, lit, depth-tested pixel
outside the data cache (E, from Masagin's measured 16 to 23 clocks for a frame-buffer pixel and 18
for a textured one). Hardware is about 1.6 to 2.2 times faster for small triangles, up to 5 times for
large polygons. The first gate replaces these estimates by the library's own profile on the board.

**The assumption it hangs on most:** register writes at 10 clocks or less. At 64 the 13-pixel scene
costs about 45 clocks a pixel and hardware is slower than software. Second: what a float conversion
costs on our core (10 or 26 clocks moves the span cost by a third).

### The article the owner sent

`amigablogs.net/feed/2025/04/next-generation-3d-rendering-performance-maggie` (19 April 2025) repeats a
post of the "AMIGA alive" blog and links a 39-second video of the Apollo-Team channel, "V4 Maggie 3D
Demo": an animated creature, "provided by Morten". **It contains no performance figure**: no pictures
a second, no polygon count, no core number, no clock. The only number is the screen, which "appears
to be" 1280x720. A second video (Mesh Viewer) is described as two creatures of more than 1,000
polygons each in 32 bit. Showpieces, not measurements; I have no number of theirs to set against mine.

Why a V4 would differ from our estimate, as far as the sources go: its core issues an FPU instruction
a clock in three-operand form, a cache miss is about 16 clocks for 64 bytes (S, core developer)
against our 139 (M), its memory controller is 128 bits wide, and stores are combined into 16-byte
pieces. Per pixel our unit would be near theirs; our processor's span setup and clears are several
times slower.

### Maggie as a general polygon filler

- **Flat and shaded polygons.** A job always has a texture, and the library draws nothing until one
  is bound. A flat polygon is a 32x32 one-colour texture with the tint in the light colour; a shaded
  one uses the light ramp, one grey value a pixel: Gouraud in one colour only. The library's old
  untextured path (2023) was a faster setup, not another kind of job. Depth can be off. About 1 clock
  a pixel in the unit (C).
- **Break-even span length.** The CPU fills the card at 12.4 clocks a long (M), 6.2 a 16-bit pixel. A
  span costs its 5 writes plus 1 clock a pixel:

  | Register path | Clocks a span, writes only | Break-even |
  |---|---|---|
  | fast decode, 5-11 clocks a write (E) | 25-55 | 5 to 11 pixels |
  | chip slot, Fast (M) | 320 | 62 pixels |
  | chip slot, Standard (M) | 485 | 93 pixels |
  | through the library, FPU span code included (E) | 130-210 | 25 to 40 pixels |

  For textured pixels against software ones the fast path breaks even at 2 to 4 pixels, a chip slot
  at 16 to 22. But the demos do not fill the card directly: they fill a band in the data cache at 1.2
  clocks a pixel (S) and copy it. Against that the unit saves only the copy of what it draws.
- **Span lengths of the demos.** Metamorphosis: 6.5 pixels a run on average at 80 s (S, its plan).
  Masagin: no distribution in its documents; by its cost model a row of a shape is 307 clocks and a
  pixel 1.2, so a row costs as much as 250 pixels. Intrinsic Gravity has no spans: edges add coverage
  and a running sum makes the shape. Mesh draws lines.
- **Anti-aliasing and blending.** Not possible: one bit of alpha, add and multiply only. Masagin
  needs soft ends on every row, and alpha, add, subtract, invert and multiply (S). Only the inside of
  opaque rows could go to the unit, with the picture built in card memory. Every blended or soft
  pixel the CPU then draws there reads the card first: a 64-byte line not in the cache is 139 clocks
  (M), 4 clocks a pixel before the arithmetic and the 6.2-clock write; Masagin measured 16 to 23
  clocks for a pixel in a frame buffer against 1.9 in its band and 8.5 to 11.5 blended (S). The share
  of pixels cannot be derived from its documents; my judgement is that it would be slower than today.

### Where the demos' time goes

| Demo (board run) | Picture | Drawing | Copy to the card | Rest | What the drawing is |
|---|---|---|---|---|---|
| Masagin, 640x360, tonight (M; image presumably p9s1) | 50.3 ms, 19.9 a second | 33.7 ms (67 %) | 15.8 ms (31 %) | 0.8 | modelled (S): a point 202 clocks, an edge 149, a shape 1,500, a row of a shape 307, a flat pixel 1.2, a blended one 8.5 to 11.5 |
| the same on core p8a (M) | 52.6 ms, 19.0 | 35.3 | 16.7 | 0.6 | |
| Intrinsic Gravity, core p9c (M) | 39.3 ms, 25.3 | 28.0 (71 %) | 11.0 (28 %) | 0.3 | coverage sums per edge; slow scenes are points and edges |
| Mesh, 1280x720, core p7a (M) | 47 ms, 21.4 | 34 (72 %) | 9 (19 %) | 4 | line maths and anti-aliased lines |
| Mesh, 640x480, core p6a (M) | 31 ms, 30.1 | 25 | 4 (13 %) | 2 | the same |
| Ink | not measured on the board | | | | a fluid simulation: 268 clocks an ink pixel (S, simulator), 55 of them waiting for memory |
| Metamorphosis | not built; plan (E): edges and runs 11 of 13 M clocks at 80 s | | | | hard-edged runs of 6.5 pixels |

No demo's documents split vertex maths, edge setup, fill and memory waits on the board; the splits
are simulator models. Tonight's Masagin run: a 64-byte line from DDR3 fast RAM 1,290 / 1,241 ns to
read, 1,859 ns to write, plain writes to the card 37.4 MB/s (M).

**The copy is the share to take separately.** In Masagin it is 15.8 ms of 50.3. With no copy at all
the picture would be 34.5 ms, 29 a second (+46 %, C, the upper bound); with a copy 2.5 times faster
40.8 ms, 24.5 a second (+23 %, C). Maggie's gain for this demo is 0 %. Ways to remove the copy:
- *Draw straight into card memory with the CPU:* loses more than it saves, see the blending point above.
- *A copy in hardware from fast RAM to the card:* `rtg_blit2` has 24-bit addresses (`r_dst`, `r_src`),
  the card's 16 MB only; widening them to the DDR3 boards is about 100 to 300 LUTs (E). But the band
  is dirty in the CPU's copyback cache and has to reach memory first, at 1,859 ns a 64-byte line =
  34 MB/s (M), no faster than the copy itself. It only pays together with the next line.
- *Faster CPU writes* (16-byte requests): serves the copy directly and everything else that writes.

**The evidence supports neither kind of vector engine for these demos.** A span filler has nothing to
take: the pixels are cheap already. Maths in hardware (transform, edge setup) is where the time is,
but that is the processor's own work: Maggie does none of it, no Apollo program expects such a unit,
and faster float conversions and memory serve every program.

### If the demos are rewritten for Maggie (added 2026-12-28, after the owner's remark)

The 0 % above holds for the demos as they are. A shape drawn once into a texture can be turned, scaled and distorted by Maggie without
its points and edges being worked out again. Where the demos' own notes show work of that kind (all C, none tried):

- **Masagin, evolution** (7.6 pictures a second, drawing 111 of about 131 ms, model 9.3 M clocks): six turned copies of one gem 3.1 M, six
  additive stars 2.6 M (`masagin/plan/doing/M25`). About 38,000 pixels for the gems, under 2 ms at 20-25 M bilinear pixels a second. If
  both leave the CPU nearly whole: drawing about 48 ms, some 14 pictures a second, the upper bound. M25 aims at 2.4 M of it on the CPU alone.
- **Metamorphosis:** a multiplied pattern over the whole picture almost always, 2.6 M clocks a layer on the CPU (23 ms), about 5 ms for
  Maggie. Its x2 multiply (`DST_COLOR, SRC_COLOR`) and its alpha sprites have no Maggie mode.
- **Gravity:** the ribbons from 2:23, worked out at 320x180 and scaled up. The rest adds edge sums and is no texture work.
- **Mesh:** lines; nothing.

Costs: hard outer edges (1-bit alpha), and the order of drawing: the CPU draws bands in fast RAM and copies them, Maggie draws in card memory,
so what lies over a Maggie shape has to be drawn after it. Masagin's shapes mostly keep their form: the original draws fixed
triangle meshes and only moves, turns, scales and tilts them (`masagin/docs/plan.md` 1.1); our port redraws the outlines with the CPU.
As textures many of them could go to Maggie. Limits: the zoom range (more than 40 decades, so textures per size), growing shapes
(35 entities), hard edges, and blending other than add and multiply (inversion in stallingangle and turbulences, 97-98 % of samples).
How much that gives per scene has not been counted.

### Alternatives, for the demos

| Step | LUTs (E) | Changes | Gain per demo (C, from the measured shares) | Runs |
|---|---|---|---|---|
| **CPU writes to the card as 16-byte requests** (I220, T045) | 300-500 | the copy: 12.4 clocks a long today, each long its own request | Masagin +23 %, Gravity +20 %, Mesh +13 % / +8 %, if the copy gets 2.5 times faster. Also the library's clears | everything, unmodified |
| 64-byte read bursts (T045) | 200-400 | a miss: 139 clocks today | Masagin puts 5 to 17 % of drawing on it; T045's own gate is not worked out | everything |
| Better use of AMMX | 0 | pixels only | small; Mesh found every AMMX copy slower because a 64-bit store is two longs on the bus (line 1 cures that) | AMMX machines |
| Card blitter fills plain blocks (Masagin M08) | 0 | part of the copy | up to 3 of 15.8 ms in Masagin (E, its note) | our card |
| `rtg_blit2` copying from fast RAM | 100-300 | the copy | little alone, see above | our card |
| Maggie + the FPU work | 3,400-6,000 | textured spans | 0 % | Apollo's library programs |
| An own span filler beside `rtg_blit2` (flat, Gouraud, add, alpha) | 800-1,500 | fills in card memory | 0 to small, as Maggie; **runs only software written for it** | nothing existing |

The own filler is a comparison only; the owner has decided for compatibility. Own extra registers in
the card's window, as `rtg_blit2` has, remain possible on top of a compatible unit.

## 6. Fit

Measured, image p9s1: 46,633 LUTs, 13,988 slices (88.25 %), 3.33 LUTs a slice, 37,656 flip-flops, 118
block RAM equivalents (103 RAMB36 + 30 RAMB18), 90 DSP blocks, slack +0.005 ns. Earlier images:
52,835 LUTs at 97.8 % of the slices with timing met, and a test variant of about 55.0k at 99.24 % (S,
`resources-2026-12-20.md`): 3.41 and 3.50 LUTs a slice. So 56,000 LUTs is right as the hard ceiling
(15,850 slices x 3.5); with today's slack I would plan to 53,000. No p9s2 report exists yet; if it
saves its 550 LUTs, every line below moves down by that.

| Build on p9s1 | LUTs low / exp. / high | Slices at 3.4 LUTs (C) | BRAM of 135 | DSP of 240 | Verdict |
|---|---|---|---|---|---|
| today (M) | 46,633 | 88.25 % (M) | 118 | 90 | |
| + FPU work only (the first gate) | 47.1 / 47.4 / 47.8k | 87-89 % | 118 | 90 | fits |
| + first version of Maggie | 49.2 / 50.2 / 51.4k | 91 / 93 / 95 % | 119-120 | 96 | fits |
| **+ complete Maggie** | **50.0 / 51.2 / 52.6k** | **93 / 95 / 98 %** | 119-120 | 108 | **fits**, medium confidence |
| + SAGA picture pointer and mode (chunky screen) | 50.4 / 51.8 / 53.4k | 94 / 96 / 99 % | | | fits at low and expected, at the edge at high |
| + whole SAGA screen set (1,550-3,100) instead | 51.5 / 53.5 / 55.7k | 96 / 99 / 103 % | | | low fits; expected is at the ceiling; high does not fit |
| + 16-byte write path (300-500) | add to any line | | | | |

Flip-flops (about 41,000 of 126,800) are no limit. Timing: the unit's own paths can take as many
pipeline stages as they need, and it sits between the DDR3 controller and the CPU wrapper, where
`rtg_blit2` closes at +2.5 ns out of context. The risk is what a fuller chip does to the CPU's paths,
and the FPU change itself. **With complete Maggie, the FPU work and the whole SAGA screen set
together the device is full; the owner would have to choose** between bilinear filtering (550 LUTs),
parts of the SAGA set, or more savings in the CPU.

## 7. Plan in stages, each with a gate

One switch; one FPGA image at the end of a stage, not before.

**Stage 0. Questions and probe.** Write the questions of section 1 for the Apollo team and the
library's author; write `MaggieProbe` (`amiga_sw/MaggieProbe/`): single spans, saves target, depth
and counters, for someone with a V4. Gate: an answer or an accepted guess for unknowns 1 to 5.

**Stage 1. Software model.** `tools/honig/model.py` (or C): one span, bit by bit, from sagadoc and
the library's `SoftPixels()` and `SoftMipLevel()`. Test: the library's C reference spans, built for
the PC, give the same pixels on the samples' spans. Output: vectors for stage 4. Gate: equal pixels
in the point-sampled modes; a written rule for every mode the unit will have.

**Stage 2. The cheapest test that can kill the idea: Apollo's binary on the board, no Maggie.**
- AP68080, a task from I224: FPU registers 8 to 31 through BANK, two operands (`rtl/` FPU register
  file and decode, T072's working registers moved, `doc/ISA.md` 3.3 and 7, cputest cases generated
  from the library's own V2 assembler).
- Superproject: `$DFF3FC` = board 2 and `$DFF3EA`, in the fast decode of `rtl/soc/TG68K.vhd`, behind
  the 68080 switch.
- The owner's `maggie.library` unmodified, with `Windowed` (pure RTG).

Gates: the FPU change in a CPU-only synthesis, over 1,500 LUTs or no timing = stop, the plan fails
here; the instruction corpus passes; the sample draws the reference picture; a `PROFILE=1` build of
the library (from the MIT source, as a measuring tool) shows Setup against Spans. **Spans under a
third of a picture: the unit cannot give more than 1.5 times; the owner decides whether compatibility
alone is worth 3,800 LUTs.**

**Stage 3. One synthesis of the largest block.** The pixel pipeline alone (DXT1, filter, light,
blend, depth, line buffers) out of context at 8.73 ns, as `tools/vivado/ooc_blit` did for the
blitter: `tools/vivado/ooc_honig/run.tcl`, once with and once without bilinear. Gate: complete 2,500
LUTs or less and +0.5 ns; else the first version without bilinear; else stop.

**Stage 4. The unit in simulation.** New: `rtl/saga/maggie.v`, `honig_regs.v`, `honig_span.v`,
`honig_tex.v`, `honig_pix.v`, `honig_mem.v`; bench `sim/honig/` (Verilator, DDR3 model and
display load of `sim/rtg_ddr3`) against the stage 1 vectors. Tests: every mode; continue runs; two
jobs back to back; pointers outside DDR3; blitter and Maggie in turn; the display FIFO never under
its mark; the coherency cases of section 3 with the CPU model of `sim/ddr3_cpu`; mutants that must
fail (depth compare turned round, a line buffer flush left out, the fence removed). Gate: all pass,
pixels a second within 30 % of section 5.

**Stage 5. Integration, three-operand FPU, one image.**
- AP68080: the third operand for BANK FPU instructions.
- `rtl/soc/TG68K.vhd` (decode of `$DFF240`-`$DFF28F`, `$DFF300`-`$DFF30F`; identity = a V4 board, core
  12847), `rtl/soc/ap68080_minimig.sv` (posting window; write-through and fence while Maggie is
  active), `rtl/soc/minimig_virtual_top.v` (instance; the `rtg` port shared with `myblit2`),
  `rtl/ddr3/ddr3_top.v` only if the port needs a second client input; the build scripts.
- **The switch:** `localparam HONIG = 0` in `minimig_virtual_top.v`, as `BLIT2`; sub-switches
  `HONIG_BILINEAR`, `HONIG_BLEND`, `HONIG_MIP`, `HONIG_PERF`. With 0 the addresses fall through
  to the chipset as today and the identity stays that of stage 2. Default 0 until the board has
  proven it.

Gate: utilisation and timing against section 6; `Windowed` and a program of ours drawing into an RTG
screen, through the owner's binary, equal to the stage 2 pictures; our demos unchanged with HONIG = 1.

**Stage 6, separate.** `$DFF1EC` and `$DFF1F4` on the scan-out (the chunky screen): the other ten
samples and the public demos. **Stage 7, optional.** The `$FCxx` decode and the two 128-bit clear
instructions when a library needs a core number of 12901 or more.

## 8. Risks and recommendation

| Risk | Weight |
|---|---|
| The FPU work is unsized and lands in the block with 0.005 ns of slack | high; stage 2 answers it first |
| Copyback cache against a unit that writes behind it | high for correctness, medium for CPU speed |
| Without the SAGA picture pointer only one existing sample shows a picture | high for usefulness; stage 6 |
| The register layout "can change in any future core". It has not up to library 5.0; the library keeps old cores working by core number, and we report an old one | medium |
| A V2 or V4 board number tells other Apollo software what else is there | medium, unknown per program |
| Programs that need ApolloOS itself | unknown |
| Bit-exactness cannot be shown without a V4 | low for users, real for the word "compatible" |
| Buffers outside DDR3 | low with the rule of section 4 |
| Space: complete Maggie, the FPU work and the whole SAGA set fill the device | medium; a choice for the owner |
| The speed gain is my estimate | stage 2 measures it |

**Recommendation: go, in this order.** Stages 0 to 2 now: they cost no Maggie LUTs, size the FPU
work, and decide the rest. Then the unit as a first version (2,800 LUTs) with the optional parts
behind switches, added as the fit allows; then the picture pointer. For the demos, independent of
Maggie: the 16-byte write path, the cheapest gain on every one of them, and the library's clears
need it too.

What would change it: the FPU work over 1,500 LUTs or not meeting timing (stop); a stage 2 profile
with spans under a third of a picture (the unit is then compatibility only, not speed); Apollo
changing the register layout (wait); a V4 owner's profile showing real programs span-bound (more
reason to go).

## What I could not find out

- Any measured speed of the real Maggie, or of the library on a V4.
- Which existing programs are statically linked; whether Dawson's Monster Smash runs outside ApolloOS.
- The forum post about double-buffered job registers.
- What a V2 or V4 board number makes other Apollo software assume.
- Whether FPU values in E registers share storage with the integer E registers on Apollo's cores.
- Span-length distributions of Masagin and Intrinsic Gravity; a board split of drawing time.
- What exactly limits CPU writes to the card to 12.4 clocks a long beyond "each long is its own
  request" (Masagin's note, from the RTL); the core session has to confirm 2.5 times is reachable.
- LUTs of the FPU work. Image p9s2's figures.

## Sources

Web (read 2026-12-28; vendor and fan pages are claims, not measurements):
- http://www.apollo-core.com/sagadoc/ (register list; plain http only)
- https://github.com/RMortenB/MaggieLibrary (MIT; head 22a61b3; read only, in `~/.cache/maggie-study/`)
- https://amigablogs.net/feed/2025/04/next-generation-3d-rendering-performance-maggie
- https://amigaalive.blogspot.com/2025/04/next-generation-3d-rendering.html
- https://www.youtube.com/watch?v=5rxggxxPzYg (V4 Maggie 3D Demo), https://www.youtube.com/watch?v=DvaaISSXxc8 (Mesh Viewer)
- http://aminet.net/package/game/actio/DawsonsMonsterSmash
- https://www.pouet.net/prod.php?which=103763
- https://github.com/ApolloTeam-dev/ApolloKnowledgeBase/pull/173

Local:
- `~/.cache/maggie-0.5.3/MaggieLibrary-0.5.3` (source, MIT) and `~/Downloads/maggie.library` (binary; read only, not copied)
- ApolloKnowledgeBase `origin/main` bdcfc2d: `core/saga-registers/{maggie-3d,system}.md`, `core/saga-3d-maggie/`, `core/pitfalls/maggie-span-usage.md`, `os/libraries/maggie-library*.md`, `os/pitfalls/maggie-library-side-effects.md`, `lessons/2026-12-fpu-bank-core-12969.md`, `sources/official/coding-guidelines/coding.txt`, `core/cpu-68080/caches-and-memory.md`
- `AC68080PRM.pdf` (programmer's reference)
- This project: `findings/ddr3/step2-scheduler.md`, `findings/rtg-review/{blit-engine2,sched-tuning,hw-hooks,rtg-ddr3,r10-r12-stride-format}.md`, `findings/fit/resources-2026-12-20.md`, `build/p9s1/util_hier.rpt` of the p9alt tree, `rtl/soc/TG68K.vhd`, `rtl/soc/ap68080_minimig.sv`, `rtl/rtg/rtg_blit2.v`, `amiga_sw/rtg/minimig.card.asm` (branch space-080)
- AP68080: `doc/ISA.md`, `doc/MEMORY.md`, `plan/ideas/{I220,I224}`, `plan/planned/T045`
- Demos: `masagin/docs/{bench,board}.md` and `plan/`, `demo-intrinic/docs/design.md`, `motamorphosis-asd-demo/docs/{core-speed,plan}.md`, `amiga-ink/docs/optimise.md`, the sessions' notes on Mesh's board runs, and tonight's Masagin board figures as relayed
