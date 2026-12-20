# minimig.card 0.5: driver-only optimisations

Branch `rtg-card` (from rtg-blit2 395624e2, card 0.4). No RTL change: the
register map, the engine and the core are untouched. Commits:

- `01f9f70d` the card (amiga_sw/rtg), with a hook test under vamos;
- `d539a926` RtgBench: A/B passes, raw costs, a summary table.

Before any change the committed 0.4 binary was rebuilt from its source with
the Makefile defaults: identical (`git status` clean).

## 1. Review of 0.4 (the boot crash, error #80000009)

`git diff 0129df45 395624e2 -- amiga_sw/rtg/minimig.card.asm` against the
Picasso96 hook rules: hooks keep every register except d0/d1/a0/a1, the
Default routines get exactly the registers Picasso96 passed (a6 included),
and no hook runs at interrupt time.

| change | finding |
|---|---|
| BLT_MIN split, `bne.s` -> `bne` | fine |
| CTRL_TOPDOWN (bit 8 of CTRL) | `rtg_blit2.v` and `rtg_blit.v` decode only CTRL bits 0-2: fine |
| BlitPattern: register use | all saved (`movem d0-d7/a0-a3`), every exit restores them; the stack offsets in `.rest` (a0 32, a1 36, a2 40, d7 28) are right; the Default call gets the hook's own d0-d4/d7/a0-a2/a6 with d3 = one period |
| BlitPattern: struct Pattern | Size +16, DrawMode +17 (WinUAE uaegfx's layout); `DrawMode & 3 == 1` is JAM2 without COMPLEMENT; INVERSVID only swaps the pens, still right |
| BlitPattern: result | the pattern row is `(row + YOffset) & (2^Size - 1)` relative to the rectangle, so row r + period = row r: the top-down copy is pixel-identical |
| BlitPattern: `move.w d5,-(sp)` around BltCopy | **left the stack 2 mod 4** through BltCopy, BltStart (`movem.l`) and PushDC's `Supervisor()`. Legal on a 68040, so not a proven bug, but the one place where 0.4 exercises something the core had not seen from this driver (misaligned `movem.l` across lines). **Fixed** (a long) |

No hook in the 0.4 diff can set the T bit: the only RTE is in PushDC's
Supervisor routine, whose stack is balanced on every path. A crash reported
for `DEVS:Monitors/Minimig` happens while rtg.library initialises the board
in that process (FindCard, InitCard, AddIntServer of VBL_ISR/CRTC_ISR); an
interrupt crash in that window is billed to that process too. None of that
code changed in 0.4, and BlitPattern is not called then (no screen is
drawn). My reading: not the 0.4 changes; most likely the first boot after a
new image. If it comes back, the alert's PC (in the Guru log / `Lab`)
decides it.

## 2. What 0.5 changes (all in the `ifd HasBlitter` section)

Each new path can be switched back at run time: BltCtl bits (off = 0.5's
default) or the tunables (longs after the counters, BltStats layout 2).

| change | before (0.4) | 0.5 default | back to 0.4 |
|---|---|---|---|
| register writes | 11 words a blit | only the words that differ from the last blit's (BltShadow); a fill writes no SRC/SRCSTRIDE, a copy no PAT | BltCtl bit 2 `CTL_ALLREGS` |
| status reads | one before each start, one in each WaitBlitter, one in each software fallback | only if a blit was started since the engine was last seen idle (flag SH_RUN) | BltCtl bit 3 `CTL_ALWAYSPOLL` |
| push rule | `rows x (bytes+31)/16` (an upper bound) <= 128 -> CPUSHL, else CPUSHA | `rows x lines of the first row (+1 a row if the stride is not a multiple of 16)` <= PushMax (192) | PushMax = 128 (not bit-exact: the count is now exact) |
| thresholds | BLT_MINFILL 512, BLT_MINCOPY 256 (EQUs) | MinFill 768, MinCopy 256 (tunables, defaults from the EQUs) | MinFill = 512 |
| limits | none | WIDTH > 16383 bytes or HEIGHT > 4095 rows -> software (counter `wide`); an empty rectangle -> software | - |

Why the shadow is safe: both engines (`rtg_blit.v`, `rtg_blit2.v`) latch a
register only in S_IDLE and never change one during a blit, and every
start waits for idle first. Only the driver writes them (RtgBench's write
test goes to $B801D6, which neither engine decodes). The shadow is invalid
until the first blit (SH_OK), which then writes all 11. Same serialisation
assumption as 0.4's write sequence: Picasso96 does not run two hooks of one
board at once.

Why no source push: the window is write-through in the core (`dc_wt`,
`ap68040_minimig.sv`: "a copyback page there is cached write-through"), so
memory holds every byte the CPU wrote; the store buffer and the engine's
fence order those writes before the blit. Only the destination's stale lines
must go.

Data cache geometry used (lib/AP68040-faster `ap68040_pkg.sv`, CSB 7): 4
ways x 128 sets x 16-byte lines = 8 KB, 512 lines. CPUSHL = one set
scanned (~9 DMU cycles + serialisation); CPUSHA = 128 sets x 6 cycles ~
770 cycles (13.6 us) + a push per dirty line, and everything the next code
needs is refetched afterwards.

## 3. Expected per-call savings (estimates; the board run measures them)

A Picasso96 call costs ~105 us before the hook (0.3 board log); the 0.4
engine path added ~39 us on the old image.

- **Register writes.** An Akiko word write is an uncached, serialised store:
  ~30 clk, ~0.55 us (cpu-path.md: uncore 13 + TA 2 + core 16). Repeated fills
  of one size: 11 -> 2-4 writes (DST lo, DST hi when it crosses 64 KB, PAT
  when the pen changes, CTRL); copies 11 -> 3-5. **~3-4.5 us a call.**
  RtgBench's fills change the pen every op (+2 writes): real programs save a
  little more.
- **Status reads.** Picasso96 calls WaitBlitter after nearly every op (board
  log: WaitBlitter = ops), which sees the engine idle; the next start then
  skips its read: **~0.5 us a call**, and one read in each software
  fallback.
- **Push.** Exact count vs the bound: moves rectangles of 128-192 lines
  from CPUSHA to CPUSHL (e.g. 32x32 at 16 bit, 160 lines). Measured on the
  old image: CPUSHA costs ~46 us more than 32 CPUSHL (0.3's 16x16 fill, with
  and without OLDPUSH), so with CPUSHL ~0.3 us the crossover is ~170-190
  lines. Uncertain by +-50 %: the CPUSHA and CPUSHL passes decide PushMax.
- **Thresholds.** Break-even n = E x r_cpu. P96's fill ran at 84 % of the
  CPU's write rate on the old image (11.3 of 13.5 MB/s); the CPU now writes
  ~40 MB/s (-> ~35 MB/s), copies ~10 MB/s (read 23, write 40). With E ~20 us
  for 0.5: fill ~700 bytes, copy ~200. Hence MinFill 768, MinCopy 256
  unchanged. The `nomin` and `software` columns decide.

So ~4-5 us of ~140 us an engine call (~3 %): the driver's own share is
small. The larger lever left is the push on medium rectangles (CPUSHA's
~50 us), which the PushMax sweep settles.

## 4. RtgBench: one run (`RtgBench >RAM:rtgbench.log`)

At 1280x720x16 (`MODEID=` of that mode, `DEPTH=16`) for Paul's case, and at
the default 640x480x8. Order of the output:

1. `-- engine`: the 0.5 defaults. Per test three counter lines; the third
   (new): `BlitPattern calls/engine; blitter register writes N, status
   reads skipped M`. Writes / engine calls = writes a blit (0.4: 11).
2. `-- software`: every hook to Picasso96's routine.
3. `-- engine, 0.4's register path ...`: CTL_ALLREGS + CTL_ALWAYSPOLL.
4. `-- engine, CPUSHA for every blit (PUSHMAX 0)`.
5. `-- engine, CPUSHL for every blit (PUSHMAX unlimited)`.
6. `-- engine, no size limit (MINFILL 0, MINCOPY 0)`.
7. `-- CPU alone`: as before.
8. `-- one access, timed over many under Forbid`: ns for a register write,
   a status read, CPUSHL, CPUSHA (clean cache: the scan only), Supervisor().
9. `-- summary: us an op in each pass above`: rows = tests, columns =
   passes.

Tests: RectFill 16x16, 32x32 (new), 64x64, 256x256, 640x480, ScrollRaster
dy=1, dx=8, BltBitMap 16x16, 32x32, 64x64 (new), 256x256.

**How to read the summary into defaults:**

- `engine` < `0.4regs` on every row: keep the shadow and the skipped reads.
  The difference should be ~writes saved x the raw write ns.
- `CPUSHA` vs `CPUSHL`, row by row: where CPUSHL stops winning. Lines a call
  at that row = the CPUSHL pass's `CPUSHL lines` / engine calls. PushMax =
  that line count. (64x64 at 8 bit is ~320 lines, 32x32 at 16 bit ~160.)
- `nomin` vs `software` on 16x16 / 32x32 / 64x64 fills and blits: the
  smallest size where `nomin` is faster is MinFill (RectFill rows) or MinCopy
  (BltBitMap rows), in bytes = w x h x bytes a pixel.
- The raw lines give the unit costs behind those differences.

Setting new defaults: change `BLT_MINFILL`, `BLT_MINCOPY`, `PUSH_MAXLINES`
in minimig.card.asm and rebuild (the tunables start from them).

## 5. P96CTS

I do not have the P96CTS test list here, so by function; run each in 8, 16
and 32 bit, with the engine and with `NOBLITTER` for a reference:

- rectangle fills (RectFill, SetRast, EraseRect): FillRect, MinFill, the
  shadow's PAT/DST/WIDTH/HEIGHT skipping (several sizes and pens in a row);
- BltBitMap / BltBitMapRastPort / ClipBlit, overlapping in all four
  directions, and ScrollRaster both ways: BlitRect, BlitRectNoMaskComplete,
  SRC/SRCSTRIDE skipping, bottom-up;
- COMPLEMENT-mode fills (InvertRect);
- pattern fills (SetAfPt), JAM1, JAM2, JAM2 | INVERSVID, COMPLEMENT, pattern
  heights 1-256 rows: BlitPattern (unchanged in 0.5 except the stack).
- anything wider than 4080 bytes or taller than 4095 rows (big friend
  bitmaps), if P96CTS has it: the new limits.

## 6. Tests run here

- `amiga_sw/rtg`: `make` (binary committed), `make test`:
  test/test_card.sh assembles the card's source into a vamos harness
  (-DCARDTEST: PushDC without CPUSH/RTE, counters still count), runs 406
  hook calls (edge cases + random fills, copies, inverts, NoMask, patterns,
  30 % repeated at another x) with CTL_ALLREGS and with the defaults, and
  checks: started or not against a Python model of the rules, the engine's
  registers equal between the two runs, CPUSHL lines / CPUSHA against the
  model, the Default calls, the write counts. PASS: 192 starts, 1002 of
  2112 writes skipped. Mutants (skip SRCSTRIDE, no +1 for odd strides,
  MinCopy for fills) all FAIL.
- `amiga_sw/RtgBench`: `make test`, 11 vamos runs (0.5 and 0.4 fake
  blocks, ACCEL, SOFT, OLDPUSH, bad options), 1034 lines modelled: PASS.
- Nothing ran on the board.

## 7. Skipped, and why

- **Task 4, write-through mapping via mmu.library:** nothing to gain. The
  core already caches the window write-through whatever the MMU says
  (`dc_wt`), and for a clean line CPUSHL and CINVL take the same DMU path
  (`E_M_SCAN2`: a push only if the line is dirty). Replacing CPUSHL by CINVL
  would save nothing and lose safety if the window were ever copyback. It
  would also add a dependency on mmu.library.
- **Task 5, driver CPU routines below the threshold:** P96's own fill ran at
  84 % of the CPU's raw write rate (old image: (467-127) us for 3840 bytes
  = 11.3 MB/s vs 13.5 MB/s), so it is memory-bound already; the ~105 us
  before the hook is Picasso96's and a driver routine cannot reach it. At
  most a few us a call, with the risk of not matching P96's mask and format
  handling bit for bit.
- **CPUSHP** (one page): it scans all 128 sets like CPUSHA (~13.6 us) but
  keeps the rest of the cache; only better than CPUSHA for rectangles inside
  1-3 pages, where CPUSHL is cheaper anyway. Not done.
- **Skipping the push when no CPU read of video memory happened since the
  last CPUSHA**: would need to see every CPU read (LockBitMap users, P96's
  software routines). Not safe without hardware help.
- **Fewer Supervisor() calls:** one a blit is needed for CPUSH; RtgBench's
  raw line shows what it costs.

## 8. Risks

- **Shadow vs a foreign writer.** Anything else writing $B801C0-$B801D3
  (a debugger, a future tool) desynchronises the shadow: wrong blits until
  the next change of that word. CTL_ALLREGS is the escape.
- **Serialisation.** As in 0.4, the hooks assume Picasso96 never runs two
  of them for one board at the same time (BoardLock). The shadow makes a
  violation stick longer (a wrong word stays until it changes).
- **Thresholds and PushMax** are estimates until the board run.
- **CTL_ALWAYSPOLL off:** if a blit ever started without SH_RUN being set
  (only the driver starts blits, and it always sets it), a CPU access could
  overlap a blit. The test cannot see status reads.
- **The 0.4 crash** is not explained by the review; the stack alignment fix
  is a guess at the only new risk 0.4 brought.
