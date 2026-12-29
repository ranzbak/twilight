# M06 The whole unit in simulation

## Goal
`rtl/maggie/maggie.v` joins M02, M03 and M04; `sim/maggie/run.sh` runs register writes in, pictures out.

## Acceptance
M01's vectors through the real registers and the DDR3 model with the display on. A recorded register stream of a textured scene of 2,000 triangles gives
the model's picture. Pixels a second within 30 % of the 30 million of S5. One mutant per block found. Out of context: LUTs and timing of the whole unit.

## Notes
- 2026-12-29: M02 1,343 LUTs (+1.10 ns), M03 137 (+3.0), M04 459 (+1.36), each alone. M04 found that texture, depth and target reads have to run about 32 pixels ahead of the
  pixel being drawn (8, 16, 32: 18.4, 29.4, 35.6 M pixels a second); whether M02 does that is the first thing to measure. Both demo sessions ask for low clocks a job first (I03).

## Plan (2026-12-29)
- `rtl/maggie/maggie.v`: the four blocks joined. Beyond wiring: the status (`busy`) and a job with new texture registers also wait for `maggie_mem`'s
  write queues (`z_idle`, `d_idle`), else a picture just drawn could be read too early by the CPU, or as a texture.
- Bench: `sim/rtg_ddr3/rtg_ddr3_tb.v` as M04 uses it (real controller, DDR3 model, display checked word by word, blitter, CPU). Its `mg_mem.vh` is
  replaced by one with the unit in it. `sim/maggie/unit/gen.c` links `model.c` and writes the work as a text stream: memory, register writes, expected
  memory, check points, measuring marks. So the same stream runs in Verilator and iverilog.
- Streams: random batches (all modes, resets while pixels are under way, addresses outside DDR3, a target used as a texture right after), the scene of 2,000 triangles, the
  speed cases. First measure the unit as the blocks are, then fix what limits it.

## Progress (2026-12-29)
- Joined and right from the first run of random work. Changed in the blocks, each because of a measurement (640x360x16 on):

  | Change | Why | Before -> after |
  |---|---|---|
  | `maggie_span`, `_tex`: the texture cache is emptied only when TEXTPT is written or the size is another, by a number in the tags instead of 256 clocks; a new mode or colour waits only until no pixel is in the pipeline (`px_idle`) | both demos change mode and colour with every shape | 8 jobs between two changes: 61 -> 31 clocks a job |
  | `maggie_mem`: the tag of a queued line is a hash of 14 address bits, 7 wide (was the low 5) | rows of a narrow shape are 80 lines apart: 843 of 844 batches were forced by a false hit | 8 pixels, blend, depth: 65 -> 50 |
  | `maggie_line`: up to 13 reads wait in a queue (was 1) | the pixels stood still while a batch of writes went out | the same: 50 -> 45; 3 pixels 35 -> 29; scene 30 -> 32 M pixels a second |
  | `maggie_tex`, `_pix`: texel and pixel FIFO 128 deep in block RAM (were 32 and 64 in LUTs) | reads ran 24 pixels ahead, M04 asks for 32 | long copy 54 -> 65 M pixels a second |
  | `maggie_pix`: equal depth passes | the program below | - |

- Tried and left out: a larger hash in `maggie_line` (a false hit costs under 4 % of the clocks there).
- **Order of memory**, new in `maggie.v`: the status, and a job with another texture or (after a register change) with the depth test, wait until `maggie_mem` has sent its writes. Without
  it a picture just drawn was read too early, by the CPU and as a texture; both are planted errors now.
- A program from the Apollo side that drives the registers itself (640x360x32, a zooming DXT1 picture) is the leg `direct`. It wants equal depth to pass (rule changed in the
  model, the RTL and `doc/maggie.md`; concluded, not proven on a V4), and writes target address and V while the row before is drawn (rule kept, no longer a guess).
  `ref_test.sh` compares with the library under its old `<` (`-DMAG_LIBRARY_DEPTH`): 200,000 spans, 5,047,475 pixels, 0 different, all planted errors found, the unit's own rule among them.

## Result (2026-12-29)
- `rtl/maggie/maggie.v`; `sim/maggie/run.sh` (work: `unit/gen.c`, bench: `unit/mg_mem.vh` in `sim/rtg_ddr3`'s); `sim/maggie/all.sh` runs every bench of the unit once.
- Full set, 2026-12-29 01:51 to 02:12, on the committed RTL: all correct work passes. Whole unit: 16 random legs against the model, `direct`, the scene (picture equal to the model),
  iverilog leg without an X. Planted errors: all found in the whole unit (14 of 14, at least one a block), the span bench (24 of 24) and the memory bench (9 of 9). The pixel bench's set
  failed first: the pattern of "tag without the level" no longer fitted the new tag, so nothing was planted; pattern mended, 20 of 20 found (02:20).
- Speed and clocks a job: `doc/maggie-memory.md`, "The whole unit". Gate (30 M pixels a second less 30 % = 21): 35 to 37 with depth and 640x360x16, 28 to 34 with 1280x720x16; **not met with
  1280x720x32: 19**, where the display takes the memory.
- The assumptions the reports left open: idle low from the clock after a pixel, and never two answers to a client in two clocks in a row, are checked in every clock of every run; a reset
  while pixels are under way: odd random legs, the next job at once after it; "a request every second clock" is inside `maggie_mem` and nothing depends on it.
- Size, yosys only and rough: about 45 LUTs more in `maggie_draw` and 25 in `maggie_mem`, 24 LUTs of RAM fewer; one RAMB36 and one RAMB18 more. **Vivado: not run**, `tools/vivado/ooc_maggie/unit.tcl`.

### Open
- **Texture address 8 modulo 16.** We drop bits 3-0; a loaded program's section is only 8-byte aligned, and its picture would then be shifted by one DXT1 block. Honouring bit 3: estimate, not built,
  10 to 15 LUTs: each miss reads two lines and keeps the inner halves. Only such textures pay for it, with twice the texture lines.
- That program waits for "not busy" before each length. Which register it reads for that is not known here; ours is `$DFF264`, a guess. To be looked up in the program before M07.
- For M07: an 8-pixel job costs the unit 24 clocks, the CPU 8 at the unit's port. So the path of a register write decides. If the CPU ever writes jobs without other work between, letting it write
  while a job is loaded would save up to 12 clocks a job (estimate 25 LUTs, not built).
- Not checked: Vivado, xsim with the Micron model, the board; the CPU's cache against the unit (M05); textures in the DDR3 fast RAM boards through the whole unit (the translation is M04's, tested there);
  the pictures by eye.

## Size and timing (2026-12-29, Vivado, out of context, placed and routed, clock 8.73 ns)
`tools/vivado/ooc_maggie/unit.tcl`: 1,931 LUTs (491 as memory), 3,448 flip-flops, 5 RAMB36, 2 RAMB18, 35 DSP, WNS +1.489 ns.
