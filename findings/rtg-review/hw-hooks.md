# RTG blitter hardware hooks (rtg_blit2) and minimig.card 0.6

Branch `rtg-hooks` (from rtg-blit2 395624e2, rtg-card merged at b082251d).
Paul: "Build them all and see if they fit" and "It still needs to be
compatible with the API, I do want to run standard software". Each hook is
behind its own RTL parameter (default 1) and its own driver switch, and
anything the engine does not do goes to Picasso96's `...Default` routine.

| commit | what |
|---|---|
| `2d43be9c` | RTL: rtg_blit2 hooks, TG68K long-word window, bridge posting; bench legs + mutants; OOC script |
| `c9a978b0` | minimig.card 0.6 (hooks, counters 22-29, tunables MinHook/MinLine) + `test/test_hooks.sh` |
| `0236a1e5` | RtgBench: Text, Draw, pattern fill, planar blit tests; 0.6 counter line; "0.6 hooks off" pass |
| this note | findings/rtg-review/hw-hooks.md |

No FPGA image was built (Paul builds at the end); nothing was run on the board.

## 1. Results per hook

OOC: `tools/vivado/ooc_blit/hooks.sh` (rtg_blit2 alone, xc7a100t-2, 8.73 ns
clock, 2 ns I/O delays, Vivado 2023.2 on the cloud VM). "alone" = only that
hook on top of the old engine; "marginal" = what dropping it from the
all-hooks build saves (the generator they share is ~300 LUT and is counted
once in "all").

| build | LUT | FF | RAMB36 | RAMB18 | WNS ns |
|---|---|---|---|---|---|
| old engine (rtg_blit2 at rtg-blit2, reference) | 456 | - | 1 | 0 | - |
| base: all parameters 0 | 464 | 578 | 1 | 0 | 2.435 |
| FASTREG only | 505 | 578 | 1 | 0 | 1.455 |
| TMPL only (+FASTREG) | 839 | 829 | 1 | 1 | 0.884 |
| PATT only (+FASTREG) | 850 | 834 | 1 | 1 | 0.732 |
| P2C only (+FASTREG) | 913 | 928 | 1 | 1 | 1.050 |
| LINE only (+FASTREG) | 801 | 827 | 1 | 0 | 1.593 |
| **all** | **1148** | **1201** | **1** | **1** | **0.927** |
| all but TMPL | 1146 | 1199 | 1 | 1 | 0.855 |
| all but PATT | 1093 | 1167 | 1 | 1 | 1.005 |
| all but P2C | 1063 | 1071 | 1 | 1 | 1.343 |
| all but LINE | 963 | 992 | 1 | 1 | 0.879 |

| hook | marginal LUT / FF | BRAM | in hardware | to Picasso96's routine |
|---|---|---|---|---|
| fast registers | +41 / 0 (+ ~10 LUT, 38 FF in TG68K and the bridge, estimated, not OOC'd) | - | every 0.6 hook's register writes | - |
| BlitTemplate | 2 / 2 (the generator carries it) | template RAM 512 x 32 (RAMB18), shared | JAM1, JAM2, INVERSVID, COMPLEMENT (CLUT, R5G6B5 formats, row <= 4080 bytes); 8, 16, 32 bit | 24 bit; 8 bit with a mask; JAM2+COMPLEMENT; COMPLEMENT on formats whose rgbmask is not all ones (WinUAE XORs only the colour bits); negative BytesPerRow; fewer than MinHook (128) pixels; misaligned pixels |
| BlitPattern | 55 / 34 | shared RAM (the pattern's rows) | as BlitTemplate; patterns of 1..256 rows | Size > 8 (0.5's first-period-and-copy path then); the same format/mask/mode rules |
| BlitPlanar2Chunky | 85 / 130 | shared RAM (a long of each plane per 32 pixels) | minterm $C, mask $FF, 1..8 planes into CLUT; plane pointers 0 / -1 (all zeros / ones) | other minterms, masks, formats, depths |
| DrawLine | 185 / 209 | - | solid lines (LinePtrn all ones, or all zeros: JAM2's BgPen / JAM1 nothing), JAM1/JAM2, INVERSVID; 8, 16, 32 bit | patterns; COMPLEMENT (FRST_DOT); fewer than MinLine (32) pixels; a work variable in another convention (counted, see 4) |

The whole set: **+692 LUT, +623 FF, +1 RAMB18** over the old engine. The
image is at 53,235 LUT (84.0 %) and 97.97 % slices (timing +0.231 ns): LUT
~85.1 % after, **slices are the risk**, BRAM is not (80 RAMB36 + 49 RAMB18
used, ~104 of 135 tiles). Dropping LINE saves the most (185 LUT) without
losing the text path; dropping P2C next (85). WNS 0.73-0.93 ns OOC with the
2 ns I/O budget: the new paths are the generator's barrel shifter and the
template RAM read.

## 2. The register fast path

**Cost of a register write before.** The window $B801C0-$B801DF is decoded
as Akiko space in `rtl/soc/TG68K.vhd`: the Akiko sequencer splits a long into
two 16-bit cycles, each AK_IDLE/AK_SETUP -> AK_CYC (Akiko's ack is registered,
so >= 2 clocks) -> AK_GAP: **~5 clk_114 a word, ~11 a long**, plus the
bridge's TS/TA, the x_req/x_done handshake and the core's bus cycle around
it, none of them posted (the store buffer posts only Zorro III, the bridge's
POSTWR only fast RAM). card-05 measured **~0.55 us a word write** on the
board (RtgBench raw "blitter register write"): ~62 clk_114, so ~80 % of it
is handshake, not Akiko. 0.4 wrote 11 words a blit (~6 us); 0.5's shadow
writes only the changed ones.

**The fast path.** A second window, longs at $B80800-$B808FF (RegisterBase +
$700, same 4K page as $B80000 which ENVARC:MMU-Configuration already maps
cache-inhibited, so no MMU change), decoded in TG68K as `x_bltf` off Akiko:
a long write is strobed to rtg_blit2 in **one sequencer clock** (`rtg_blt_we32`,
`a32 = addr[7:2]`, `d32`) and done; a read returns STATUS. The bridge
(`ap68040_minimig.sv`, `POSTBLT`) posts writes to both blitter windows like
fast RAM writes (TA at once; a posted write's bus error is lost, as for fast
RAM). Expected: a long costs the CPU about a posted fast-RAM store, and
back-to-back writes are paced by one posted write in flight (estimated
~0.1-0.2 us a long against 2 x 0.55 us). **Not measured**: RtgBench's raw
test still writes the word window ($B801D6).

The old word layout is unchanged (0.3/0.4/0.5 cards keep working); the long
window reaches the same registers (longs 0-6) plus the hook registers
(longs 7-13). A word read anywhere is STATUS = $B1 << 8 | features << 1 |
busy, features = {LINE, P2C, PATT, TMPL, FASTREG}; old engines read 0 there,
so the card installs the 0.6 hooks only when the core has them.

| long | register |
|---|---|
| 0 DST, 1 SRC | offsets 23:0 |
| 2 STR | 31:16 destination stride, 15:0 source stride |
| 3 SIZE | 29:16 bytes a row, 11:0 rows |
| 4 PAT (FG), 6 BG | pens, a long of whole pixels |
| 5 CTRL (starts) | 0 copy, 1 up, 2 invert, 3 JAM1 (byte enables from the bits), 6:4 mode (1 template, 2 pattern, 3 p2c, 4 line), 7 INVERSVID, 8 ignored (0.4's TOPDOWN), 10:9 log2 bytes a pixel |
| 7 TDATA | the next long of the template RAM (only while idle; the pointer resets at each start) |
| 8 TCFG | 8:0 RAM longs a row, 14:12 planes - 1, 19:16 pattern XOffset |
| 9 PCFG | 7:0 first pattern row, 15:8 rows - 1 |
| 10 LMAJ, 11 LMIN | line: byte steps (two's complement) |
| 12 LERR | 31:16 work variable, 15:0 pixels |
| 13 LINC | 31:16 2abs(sDelta), 15:0 2abs(lDelta) |

## 3. Design

**Engine (rtl/rtg/rtg_blit2.v).** One generator serves template, pattern and
p2c: per 16-byte destination line it builds 128 bits of data (`texp`) and
16 byte enables (`tbe`) from the template RAM (512 x 32, one RAMB18). A
template row is stored from the row's first 16-byte boundary (the lead
pixels' bits are dropped by the byte enables), so the engine never
realigns. JAM1 = byte enables, JAM2 = FG/BG, COMPLEMENT = the copy path
(source = destination) inverted under the byte enables, INVERSVID flips the
bits. Patterns: the RAM holds the rows; row (p0 + r) & mask, rotated per
row by (XOffset - lead) mod 16. P2C: a long of each plane per 32 pixels,
corner-turned. Lines: Bresenham in the engine, pixels of one 16-byte line
combined into one write. A line with no byte enabled is skipped (a write
request with no enables would be a read on the scheduler). The fast window
and the word window share one write bus (an early version cost ~600 LUT
because each register had its own mux; now FASTREG is +41).

**Driver (amiga_sw/rtg/minimig.card.asm 0.6).** New functions only, plus
three lines in old ones (`bsr HwInit` in BlitterInit, `bsr HwPattern` at the
top of BlitPattern, the version string). Each hook: switch (BltCtl bit 4-7)
-> HwMode (format, mask, draw mode -> CTRL bits) -> HwRect/HwFit (MinHook,
alignment as FillRect, WIDTH/HEIGHT, inside the video memory) -> HwStart
(PushDC over the destination, BltIdle, the shadow invalidated) -> long
writes -> CTRL. Templates and p2c fill the RAM in batches of whole rows
(512 longs), waiting for the engine between batches. DrawLine computes the
segment's exact minor extent (`m = min(L, (e0 + 2s(L-1)) div 2l + 1)`,
brute-force checked) for the box it pushes and checks the box like a
rectangle. Every exit restores all registers; `...Default` gets exactly
Picasso96's registers.

Struct offsets (WinUAE `include/picasso96.h` PSSO_*, and the P96 wiki's
driver page for the register lists): Template Memory 0, BytesPerRow 4 (WORD),
XOffset 6, DrawMode 7, FgPen 8, BgPen 12; Pattern Memory 0, XOffset 4,
YOffset 6, FgPen 8, BgPen 12, Size 16, DrawMode 17; Line X 0, Y 2, Length 4,
dX 6, dY 8, sDelta 10, lDelta 12, twoSDminusLD 14, LinePtrn 16,
PatternShift 18, FgPen 20, BgPen 24, Horizontal 28, DrawMode 30, Xorigin
32, Yorigin 34; BitMap BytesPerRow 0, Depth 5, Planes 8; RenderInfo
RGBFormat 8; BoardInfo BlitPlanar2Chunky 374, BlitTemplate 406, BlitPattern
414, DrawLine 422 (+4: the Default).

## 4. Verification

**RTL bench** (`sim/rtg_ddr3`, iverilog): leg `hooks` = 30 hook blits
against a byte model (template: 3 modes, INVERSVID, 8/16/32 bit, odd starts
and strides, 640x16; pattern: rotations, 1..256 rows; p2c: 1..8 planes; lines:
all octants, 8/16/32 bit, slope 1/2, one pixel, clipped segments). Every
other leg runs the hooks first. Final run on the committed RTL (2d43be9c):

| run | result |
|---|---|
| 720p32, 720p16, wide, noscan, line, boards, hooks | all PASS, 0 blit / CPU / coherency errors (hooks: 30 blits, 0 wrong; e.g. template 640x16 8 bit 28.9 us, lines of 60 pixels 1-2 us) |
| OLD=1 720p32 (old engine) | PASS |
| mutants nol2, nofence, early, norl (720p32), boff (boards), nolflush (line) | all FAIL, as before (coherency 16/64/16/16, early 755 blit errors, boff 144 decode errors, nolflush 4) |
| mutants tinv, prot, p2chalf, lzero (hooks) | all FAIL: 3610 / 2172 / 864 / 342 blit errors |
| 720p32 fill / copy with the hooks built in | 127.1 / 87.8 MB/s (old engine 127.1 / 87.1): unchanged |

**Driver under vamos** (`make test` in amiga_sw/rtg):
- `test_card.sh` (0.5's): unchanged, PASS (406 calls twice).
- `test_hooks.sh` (new): 420 random and edge-case calls (61/45/19/21
  reach the engine for template/pattern/p2c/line, the rest Picasso96, 13
  lines draw nothing). The register writes are replayed on a Python model
  of the engine (the bench's model) and the pixels compared with
  Picasso96's semantics; also every byte the engine writes must lie in the
  rectangle HwStart pushed, and the engine/Picasso96 decision must follow
  the card's rules. **Six driver mutants all fail it** (8-bit pen
  replication, line major sign, template XOffset, p2c SrcX, pattern
  YOffset, line box width).

**RtgBench** `make test` (vamos plumbing): PASS, 13 runs (fake 0.6, 0.5,
0.4 cards).

**Not verified**: anything on the board (drawing, speed, the fast window's
real cost, Picasso96's actual calls).

## 5. What to run on the board (no P96CTS list here)

The P96CTS test names are not in this repository, so here is what reaches
each hook instead. With the 0.6 card the counters (RtgBench fourth line)
show which ones did:

| hook | reached by |
|---|---|
| BlitTemplate | `Text()` on an RTG screen (any font, JAM1/JAM2/COMPLEMENT/INVERSVID), `BltTemplate()`; Workbench text, menus, shells |
| BlitPattern | `RectFill`/`SetRast` with `SetAfPt` (AreaPtSz > 0, one colour), the Workbench backdrop pattern, ghosted gadgets |
| BlitPlanar2Chunky | `BltBitMap` from a planar (chip RAM) bitmap to an 8-bit RTG screen: icons, planar sprites/brushes, games that draw planar and blit |
| DrawLine | `Draw()`/`PolyDraw()` with diagonal lines, solid; patterned lines (LinePtrn) still software |

RtgBench's new tests (Text 80 chars, Draw 400 pixels, RectFill 256x256
pattern, BltBitMap planar 256x128) and its `0.5hooks` pass give the A/B.
Check pixels by eye against a `0.5hooks` run or WinUAE: text in all four
draw modes, an area-patterned fill at odd X, icons, a star of lines.

## 6. Risks and open points

- **Fit**: +692 LUT on a 97.97 %-slice image; may not place. Order to drop:
  LINE (185), P2C (85), PATT (55); TMPL+FASTREG are the text path.
- **DrawLine's direction** (fixed in 0.7, board-checked with P96Speed 2026-12-21): the sign of dX/dY. The P96 docs say
  sDelta/lDelta carry the sign; rtg.library 40.3945 passes them as magnitudes
  (hunk 4 $70F2-$7132) and its own routine steps by dX/dY (hunk 1 $BDCE). 0.6
  used their signs, so every line went right and down (P96Speed's line test);
  the work variable check below does not see it.
- **DrawLine's stepping** follows the P96 wiki: "for each move in the major
  direction 2 sDelta is added; for a move in the minor direction lDelta is
  additionally subtracted" with twoSDminusLD = 2s - l. The card uses
  2abs(s) and 2abs(l) (the Amiga blitter's and the classic Bresenham's) and
  checks Picasso96's work variable against its own from the line's origin
  (Xorigin/Yorigin); a mismatch goes to DrawLineDefault and is counted
  ("lines in another convention"). If that counter grows on the board, the
  convention is different and lines stay software: no wrong pixels, no gain.
- **Line cache push**: the bounding box is pushed (CPUSHA past PushMax), so a
  long diagonal costs a CPUSHA (~50 us measured in 0.5 incl. side effects).
  MinLine 32 and MinHook 128 are estimates; RtgBench `0.5hooks` will say.
- BFEXTU reads up to 2 bytes before a template or plane row (negative bit
  offset for the lead pixels) and up to 4 after: harmless reads of RAM.
- COMPLEMENT only where Picasso96's rgbmask is all ones (CLUT, R5G6B5,
  R5G6B5PC, B5G6R5PC); 15/32-bit COMPLEMENT stays software.
- The shadow: every 0.6 hook clears SH_OK, so the next 0.5 FillRect/BlitRect
  writes all registers (the windows share them).
- The fast window's posted writes lose bus errors (as POSTWR does); a
  write while the engine is busy is the driver's error to avoid (BltIdle
  before every hook's first write; TDATA only while idle).
- `x_bltf` takes $B808xx out of Akiko space. akiko.vhd decodes only
  addr(10:0), so $B808xx used to be an alias of $B800xx (ID, cornerturn);
  software using that alias instead of $B800xx would now hit the blitter.
  Nothing known does.

## 7. How to run

    cd sim/rtg_ddr3
    SIMWRAP="flock /tmp/claude-1000/simslot-b.lock" JOBS=2 nice -n 19 ./run.sh 720p32 720p16 wide noscan line boards hooks
    MUT=tinv ./run.sh hooks      # and prot, p2chalf, lzero: MUST FAIL

    cd amiga_sw/rtg
    make INC_ASM=~/.vscode/extensions/bartmanabyss.amiga-debug-1.7.7/bin/linux/opt/m68k-amiga-elf/sys-include
    make test INC_ASM=~/.vscode/extensions/bartmanabyss.amiga-debug-1.7.7/bin/linux/opt/m68k-amiga-elf/sys-include

    # OOC (Vivado; one machine-wide): build/hooks.txt
    PAR=2 tools/vivado/ooc_blit/hooks.sh
