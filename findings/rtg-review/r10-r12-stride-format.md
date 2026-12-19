# R10 (stride, start offset, split) and R12 (32-bit true colour)

Branch rtg-stride-fmt, off rtg-wcomb 2ac6bd21. Review points: report.md R10, R12.

## Structure

The scan-out was one VHDL block, `VideoStream`: a 512-word FIFO whose slot
was the word's address (bits 9:1), filled in 16-byte bursts from one base
address, contiguous for the whole frame. It is replaced (switch
`RTG_STRIDE`, default 1; 0 = `VideoStream` as before) by three Verilog
blocks with plain interfaces between them, so the memory side can move to
a DDR3 stream port later without touching the rest:

| Block | Does | Interface |
| --- | --- | --- |
| `rtl/rtg/rtg_linegen.v` | The fetch registers (decoded from the Akiko RTG window) and the line address generator: line 0 at the start address, each next line + stride, from the split line on the split address. | Out: `ln_addr[25:1]` (the next line's first word), `ln_words` (words per line), in: `ln_next` (take it). |
| `rtl/rtg/rtg_fetch_sdram.v` | The memory side for `sdram_ctrl`'s RTG port: 16-byte aligned bursts over each line, drops the words before the line's first word and after its last, writes the rest into the FIFO. Asks for a burst while the FIFO has room for 8 words. | `sdram_ctrl`: `a`, `req`, `fill`, `d` (unchanged contract). FIFO: `we`, `wd`, `level`. |
| `rtl/rtg/rtg_fifo.v` | 1024 x 16 FIFO (one RAMB18, as before; two M9K on Intel), the per-line read restart and the 32-bit unpack. | `rdreq` / `pre` / `q` / `rgb32` to the pixel path; `line_end` from it. |

A DDR3 version replaces only `rtg_fetch_sdram.v`: it takes `(ln_addr,
ln_words)` per line and writes words into the FIFO while `level` allows.
Nothing of the new logic is in `sdram_ctrl.v`.

## Registers (RegisterBase $B80100, word writes)

| Address | Bits | Meaning |
| --- | --- | --- |
| $B80100 | 9:0 | start address bits 25:16 (as before) |
| $B80102 | 15:1 | start address bits 15:1: **word-exact now** (was 15:4) |
| $B80104 | | control (as before) |
| $B80106 | 0, 2 | format: bit 0 R5G6B5 (as before), **bit 2 A8R8G8B8 (R12)** |
| $B80108 | 15:1 | stride, bytes per bitmap row |
| $B8010A | 11:0 | words fetched per line (display width x bytes per pixel / 2); **0 = no restart**: the whole frame is one contiguous stream, as before (an old driver on the new core) |
| $B8010C | 11:0 | split line: the first display line (from 0) shown from the split address; above it from the start address. $FFF = off (reset value) |
| $B8010E | 9:0 | split address bits 25:16 |
| $B80110 | 15:1 | split address bits 15:1 |

`rtg_linegen` decodes these itself from a third write strobe out of akiko
(`rtg_spr_we(2)`: a write anywhere in $B80100-$B8017F, address and data on
`host_addr` / `host_d`, as the sprite's), so no new register ports run
through `TG68K.vhd`. The start address and format registers are read by
both: akiko keeps its copy for the legacy path. The decode needs
`addr(6:5) = 00`; akiko's own decode of $B80100-$B80106 still aliases every
$20 bytes, as before.

The start and split addresses take effect at the frame start (the FIFO's
vertical blank reset); stride, words per line and split line are used as
they are (a change mid-frame shows for at most that frame).

## Fetch restart per line

The line generator has the next line's address ready in a register. The
fetch side holds the current line: block address, words to skip at its
head (start bits 3:1), words left. At the eighth fill word of a burst, if
the line is done, it loads the next line from the generator (and pulses
`ln_next`); otherwise block + 1. That is the same edge `VideoStream`
advanced its address on, so `rtgAddr` is valid at ph9 as `sdram_ctrl`
needs. The burst is still requested 16-byte aligned with the critical word
first = word 0; the skip/keep logic drops up to 7 words at the head and the
tail of each line: at most one extra burst per line (< 0.5% at 720p16).

## FIFO behaviour mid-frame

The FIFO no longer indexes by address. Write and read pointers are 11-bit
counters (mod 2048) on a 1024-word buffer; `level = wptr - rptr`. The fetch
asks for a burst while `level < 1008` (room for 8 more with margin), or
when `level` is negative (an underrun: the reader got ahead; asking is the
way out). The decision is registered (`room`): a clock late it can let one
burst too many in, which the margin takes.

The fetch writes exactly `words` words per line. The reader restarts each
line: at the end of every displayed line (the blank's rising edge, outside
the vertical blank, one clock after the extend clock) the read pointer
jumps to the next line's first word (`rline += words`). The display can read
a word more (the extend bit) or less than the line and the next line still
starts right; before, a mismatch sheared the rest of the frame. A jump
back is at most a couple of words; 16 words of margin under 1024 cover it.

## R12: 32-bit

A8R8G8B8 (big-endian ARGB: word 0 = A:R, word 1 = G:B), Picasso96
RGBFB_A8R8G8B8 (TrueAlpha, depth 32). Two FIFO reads per pixel: the pixel
strobe `rtg_pixel` as before, and a pre-read one clock before it (pixel
counter = width - 1). The high word is the FIFO's output in the strobe
clock (latched there), the low word the output one clock later
(`rtg_pixel_d`, the clock the 16-bit path takes its pixel in, held after
it). So red/green/blue reach `red_reg` in the same clock as in the 16-bit
modes, and `VGA_PIXEL`, the sprite and the scaler see no difference. Needs
at least 2 clk_114 per pixel; the driver offers 32-bit at 37.81 MHz and
below only.

Switch `RTG_32BIT` (default 1).

## Modes added (Picasso96Settings, TrueAlpha, ~50 Hz)

One SDRAM bank gives 8 words per 16-clock round = 113.4 MB/s, and the
scan-out gets one burst per round at most, less refresh (every 51 rounds it
blocks both slots). What decides is the share of rounds a line needs within
its own line period (the 1024-word FIFO holds only about half a line):

| Mode | Pixel clock | Raster | Chipset | Scan-out average | Rounds per line needed | sim/rtg_vram |
| --- | --- | --- | --- | --- | --- | --- |
| 640x480x32 | 28.36 MHz | 1096 x 518 (137 cc x 517) | 50.05 Hz | 61.5 MB/s | 160 of 274 = 58% | not run (below b32_800 in every respect) |
| 800x600x32 | 28.36 MHz | 912 x 623 (114 cc x 622) | 49.99 Hz | 96.0 MB/s | 200 of 228 = 88% | b32_800 PASS, FIFO min 897 |

**960x540x32 does not fit** (dropped). At 37.81 MHz in a 1344 x 563 raster
(126 cc x 562, 50.06 Hz, 103.8 MB/s) a line needs 241 bursts in 252 rounds,
95.6%. The bench gave the scan-out 94.0% of the active lines' rounds (with
the CPU writing the same board), the FIFO ran dry and 538,282 words came
too late. At 50 Hz no raster helps much: the frame has 141,800 rounds and
540 lines need 130,140 bursts (91.8% of all rounds), and the fetch only
runs in the active lines. 1280x720 (184 MB/s) and 1024x768 (157 MB/s) are
further out. A 32-bit mode fits when width x 4 / 16 needs no more than about
90% of line clocks / 16.

The 640x480 and 800x600 rasters are the 16-bit modes' (R2). The driver
keeps 37.81 MHz in the 32-bit clock list: 800x600x32 at 37.81 MHz in
1206 x 629 (88% of the rounds, leg b32_37) works, for anyone who wants it.

## Driver (minimig.card)

- SetPanning: start = bitmap + YOffset x stride + XOffset x bytes per pixel,
  word-exact (CLUT: XOffset rounded down to even, two-pixel steps); writes
  the stride (Width x bpp) and the words per line (ModeInfo Width x bpp / 2).
- SetDAC: 4 for A8R8G8B8.
- InitCard: RGBFF_A8R8G8B8, 5 TrueAlpha pixel clocks; the 32-bit pixel
  clock and control word tables.
- SetSplitPosition + BIF_VGASCREENSPLIT (behind `HasSplit`): split line =
  position - 1, split address = MemoryBase (WinUAE's uaegfx: the lower
  screen comes from the start of the board memory, same stride).

## Bench (sim/rtg_vram, NEWFETCH, real sdram_ctrl + SDRAM model, STRIPE=8, WCOMB=1)

The CPU writes longwords through the same board all the time. Every word the
scan-out reads must be the word at its line base + 2 x its index; in 32-bit
every pixel's rgb32 must be {A:R low byte, G:B} of its two words and held to
the next pixel. One measured frame after a warm-up frame. `LEGS=r10
./run.sh` (legs below), `MUT=norestart|noresync LEGS=r10 ./run.sh strofs`.

| Leg | What | Scan-out, % of rounds (active lines) | FIFO min | Underruns | CPU writes | Result |
| --- | --- | --- | --- | --- | --- | --- |
| base | 1280x720x16, stride = width | 81.4 (85.1) | 913 | 0 | 27.93 MB/s | PASS |
| strofs | 1600-pixel bitmap (stride 3200), start x 7 y 5 (skip 7 words), one word over-read a line | 81.9 (85.6) | 897 | 0 | 26.40 MB/s | PASS |
| split | start +1 MB, lines 300.. from board +0, over-read | 81.4 (85.1) | 912 | 0 | 27.93 MB/s | PASS |
| b32_800 | 800x600x32 at 28.36 MHz | 84.7 (87.7) | 897 | 0 | 25.64 MB/s | PASS |
| b32_37 | 800x600x32 at 37.81 MHz, 1206 x 629, start +$300c, over-read | 84.9 (88.9) | 506 | 0 | 23.99 MB/s | PASS |
| legacy | words per line 0 (an old driver) | 81.4 (85.1) | 913 | 0 | 27.93 MB/s | PASS |
| (960x540x32) | 37.81 MHz, 1344 x 563 | 90.4 (94.0) | 0 | 538,282 | 23.61 MB/s | FAIL: does not fit, mode dropped |
| MUT=norestart strofs | the fetch never goes to the next line | | 0 | 460,993 | | FAIL (920,320 wrong words), as required |
| MUT=noresync strofs | the reader never restarts a line | | 890 | 0 | | FAIL (920,306 wrong words), as required |

The old VideoStream in the same base leg (`NF=0 ./run.sh 8`): scan-out
81.3% (85.1), FIFO min 408 of 512, CPU 27.96 MB/s, PASS. The new fetch
costs the CPU nothing measurable (27.93 MB/s) and keeps the FIFO fuller.

The 32-bit rgb32 check failed in the first run because of an operator
precedence slip in the bench (`===` before `&`); the words were right, and
after the fix both 32-bit legs pass with 0 rgb32 errors.

## Settlers 2: only the top-left quarter shows (analysis, not reproduced)

Symptom (Paul): an RTG "high-res" screen, graphics in the top-left quarter,
the rest black. No shear, so the fetch and the bitmap agree on the row
length; the picture is about half the display in each direction, and what
lies around it is cleared memory.

1. **The screen is the mode's size, the game draws a smaller picture.**
   Most likely. A game that asks BestModeID for its size and opens the
   screen with only SA_DisplayID gets a screen of the mode's nominal size.
   The active resolutions here are 640x480, 720x480, 800x600, 832x480,
   960x540 and 1280x720 (1024x768 and the larger ones are off). A request
   P96 cannot match exactly lands on a larger mode, for example 1280x720 for
   640x480 at a depth the 640x480 entry lacks (it has 8 and 16 bits only).
   640x480 in 1280x720 is half by two thirds: "the top-left quarter". R10
   does not change this; it is mode selection.
2. **A double-scan mode** (GMF_DOUBLESCAN, flags 0x4): the driver ignores
   the flag and shows every line once. But the Picasso96Settings here has
   no double-scan modes, so P96 would not offer one. Unlikely.
3. **Bitmap wider or narrower than the mode**: before R10 that sheared
   the picture (no stride); it would not leave a clean black area. R10 shows
   such screens right (stride = BytesPerRow, words per line from the mode).

Board check that decides it: with the game's screen open, read its size and
mode (Scout or ARTM "Screens": width, height, depth, mode ID), and the
scaler's measured RTG W x H (`VPOS_RTG_DATA`, cfide 0x0fffff54). If the
screen is larger than the game's picture it is (1): give the game a mode of
its size and depth (another 640x480 entry in Picasso96Settings costs
nothing) or set its screen mode by hand.

## Cost and timing (estimates; Vivado numbers come with Paul's build)

Yosys `synth_xilinx` per block (LUTs before Vivado's packing; INV cells
left out):

| Block | LUT | FF | BRAM |
| --- | --- | --- | --- |
| rtg_linegen (registers 87 FF, line adder, split compare) | ~57 | 124 | - |
| rtg_fetch_sdram | ~57 | 42 | - |
| rtg_fifo (pointers, restart, 32-bit unpack) | ~88 | 58 | 1 RAMB18 |
| VideoStream (replaced) | ~-30 | ~-35 | -1 RAMB18 |
| top: pre strobe, line end, 32-bit colour muxes | ~25 | 0 | - |

About +170 LUT / +190 FF in all; of that about 40 LUT / 24 FF are R12 (the
unpack and the colour muxes). No block RAM change on Xilinx.

Paths to watch (all clk_114, 8.8 ns):
- `rtg_fifo.q` (block RAM out, no output register) -> 32-bit bypass mux ->
  rtg_r/g/b mux -> sprite mux -> `red_reg`: one LUT level more than the
  16-bit path had. The riskiest new path.
- `rtg_fetch_sdram`: fill -> keep/done (12-bit compares) -> line load mux
  -> `blk`. `blk` is a register like VideoStream's address, so what
  `sdram_ctrl` sees (rtgAddr -> stripe mangling -> ph9 bank check) is as
  before.
- `rtg_linegen`: 24-bit `cur + stride` and the 12-bit split compare into
  `cur`: used once a line, timed every clock.
- The FIFO level (11-bit subtract) -> `room` is registered, so `rtgce` into
  `sdram_ctrl` comes from flip-flops as before.
