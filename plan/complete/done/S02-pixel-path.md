# S02 EAGA: pixel path

What, test and gate: `plan/complete/eaga.md` section 7, row S02.

## Plan

`rtl/eaga/`, used by `minimig_virtual_top.v` with `EAGA = 1` in place of `rtg_linegen` + `rtg_fetch_ddr3` + `rtg_fifo`; with 0 those stay, unchanged.

| File | Does |
|---|---|
| `eaga_regs.v` | the driver's registers, as in `rtg_linegen`; S05 adds Apollo's |
| `eaga_rows.v` | address of each row, 28 bits; the driver's stride or a signed modulo; the split |
| `eaga_fetch.v` | reads 16-byte lines ahead, writes them whole into the FIFO, marks in the parity bits: where a row starts, where it ends. The second reader (Natty) with one tag bit |
| `eaga_unpack.v` | FIFO 512 x 36 (the same half block RAM), byte shifter, colour |
| `eaga_yuv.v` | YUV to RGB, its five constants |
| `eaga_pixel.v` | all of it, with the Amiga address to DDR3 address translation |

Why it is small although it does more: a DDR3 line comes at most every fourth clock and four 32-bit words take four clocks, so the old response FIFO (24 LUT RAM cells, 96 LUTs) is one register;
the FIFO's room is counted in lines; the row marks travel with the data, so the reader has no row counter.
The colour pipe moves only with the pixels and is filled in the blank, so YUV may take five steps without the raster knowing.

Tests: `sim/eaga` (`same`: old and new path side by side, cut out of the top; `pixel`: every format against a model; `decode`: against `TG68K.vhd`'s decode; `mutants`; `size.sh`),
`sim/rtg_ddr3` and `sim/honig/mem` with `EAGA=1` (real controller, blitter, Honig, CPU).

## Progress

- 12-30: RTL written; `same`, `pixel`, `decode` pass; size: see `sim/eaga/size.sh`; `sim/rtg_ddr3` takes `EAGA=1` and `SIM=vl`.
- 12-30: 32 bit at a pixel a clock runs dry beside Honig, CPU and blitter: black (`dense`); whole-picture legs in `sim/honig/mem`; planted faults.
- 12-30: the final sets on the final RTL. The fault `behind` was found by luck only; the `pixel` test now stalls past two row ends on purpose. All 22 found.
- 12-30: a critic's five findings checked and repaired: see "After the review".

## Result

Size (`sim/eaga/size.sh`, yosys xc7, LUTs with LUT RAM counted as 4 a cell):

| | LUTs, small ones packed in pairs (the gate's way) | every LUT cell by itself | flip-flops | DSP | block RAM |
|---|---|---|---|---|---|
| old path | 310 | 373 | 241 | 0 | half |
| new, as S02 connects it | 248 | 320 | 523 | 5 | half |
| new, all that S05 will connect | 331 | 427 | 538 | 5 | half |

**+21 packed LUTs against the gate of +110; +54 raw LUT cells and +297 flip-flops.** Vivado's figure should lie between the two. The first version had +39 packed, +109 raw, +310 flip-flops; only the +39 was reported.
No Vivado run: slices and slack are not known.

Proof:

| Command | Result |
|---|---|
| `BASE=f16ff9fe sim/eaga/run.sh zero` | `EAGA = 0` is the old scan-out: 84 of 84 compared signals proven equal; `rtl/rtg` is unchanged |
| `sim/eaga/run.sh` | `same`: 200 pictures in 8/15/16/32 bit and 360 events in running ones, 4,720,698 pixels as the old path; `pixel`: 309 pictures, 3,258,020 pixels, 29 run dry on purpose; `decode`: 768,000 addresses; 0 errors |
| `sim/eaga/run.sh mutants` | 31 of 31 planted faults found |
| `SIM=vl sim/rtg_ddr3/run.sh 720p32 720p16 wide noscan line boards hooks` | `EAGA=0` 7 of 7, `EAGA=1` 7 of 7 and `sxga32` PASS; no underrun |
| `sim/honig/mem/run.sh` | `EAGA=0` 4 of 4; `EAGA=1` 10 of 10, all with spans, CPU and blitter |

Lowest fill of the FIFO (16-bit words, of 1024), with `EAGA=1`:

| Picture | Traffic | Lowest |
|---|---|---|
| 1280x720x32 | blitter and CPU | 832 (old path 669) |
| 1280x720x32, 1920x1080x16 | Honig, CPU, blitter | 816 |
| 1280x1024x24 | Honig, CPU, blitter | 368 |
| 1440x900x24 | Honig, CPU, blitter | 304 |
| 1280x1024x32 | blitter and CPU | 80 |
| 1280x1024x32, 1440x900x32 | Honig, CPU, blitter | **0: 313 and 2,927 pixels lost of about 1.3 million** |

So 32 bit at one pixel a clock is black. The old driver has no such mode (its fastest 32-bit clock is clk/3); the same sizes in 24 bit work. A whole block RAM as FIFO may cure it; not tried.

Blitter beside 1280x720: 32 bit fill 183.7 and copy 95.2 MB/s (old 174.1, 92.6); 16 bit 256.5 and 135.3 (old 260.9, 141.2, so 2 and 4 % slower).

Differences from the design:

- 5 DSP, not 4: five multipliers and no adders in LUTs.
- About 300 more flip-flops, not 50: the response FIFO in LUT RAM (96 LUTs) became one 128-bit register, which is where the LUTs come from. It has to stay: `ddr3_sched` holds a line for one clock only.
- The board decode is in S02, though the design counts it in S05. It is a third copy of the map (`TG68K.vhd`, `honig_mem.v`); `decode` holds it to the first.
- The scan-out asks for priority under 96 of 124 lines.

For S03 and S05:

- `reset_n` low for five clocks or more once a picture; `base` stands still in the clock after it.
- One board per picture: a picture that runs past its board's end shows the DDR3 behind it. In the card it goes on at the card's start, as before.
- A 32-bit picture at an odd address is taken one byte lower; a YUV pair begins at a long word.
- After a stall over more than seven row ends the picture stays shifted until the next frame (see below).
- `aux_*` (Natty) is tied off, the Z3 boards too: only the driver's own card window shows until S05.

## After the review

1. **A black picture stopped Honig and the blitter.** True: `low` was set in every frame with less than 96 lines asked for, and a black picture asks for none. Now `low` needs a picture to fetch.
   No other case: the rows go on without an end below the picture and through the blank until the FIFO is full; a split has no black part; with RTG off or in the reset `low` is 0; DISP off fetches as before.
   The benches now reset one line a frame, as `rtg_crtc` does, and a span leg fails under 10 MB/s of spans or blits. Before: 0.0 to 0.6 MB/s and no blit done in `sxga32`, `wxga32`.
2. **Faults the tests missed.** All true. `same` now has events in a running picture (start, DISP, ON, stride, split, mode), strides from 32 KB, rows over 1 KB, over 256 rows, registers as a reset leaves them, and starts near the card's end.
   `pixel` checks `low`, YUV's mean error (rounded -0.035, cut off -0.533) and rows up to 8 KB. Nine more planted faults.
3. **A long stall.** True for the new path; the counter of missed row ends costs two flip-flops and no LUT, so it is repaired up to seven. At 1280x720x32 (3,008 clocks a row, the FIFO lasts about 1,000) the picture now stays shifted from a stall of about 22,000 clocks on (0.19 ms), before from about 4,000 (35 us); both calculated.
   The scheduler does not get there: the scan-out comes right after the CPU, which has one request at a time; else it waits for a write batch or a refresh, and the FIFO never fell under 304 of 1,024 words. Only the self-test and calibration before the start shut it out.
   The old path was not better at this size: once a missed row is over 1,024 words (a row here is 2,560) its 11-bit level wraps and it too stays wrong to the end of the frame (from its code; the critic's runs show it at smaller sizes).
4. **Size.** True, corrected above; `size.sh` prints both. Sixteen flip-flops went (`eaga_rows` adds the step and the row's length one after the other). Tried and dropped: no register between byte shifter and colour (-24 flip-flops, +13 raw LUTs), YUV clamped before its last register (-7, +16).
5. **Past the card's end.** True, repaired for a flip-flop: a picture in the card wraps in the card.

Not checked: Vivado; the board; `sim/kick` with `EAGA=1` (needs the CPU core, `lib/` is empty here, and the bench has no switch yet).
