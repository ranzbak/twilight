# Where we can free space (2026-12-30)

Made by two sessions: one looked at the resource use and proposed, the "HDMI display" session judged each idea as the implementer.
Nothing has been built or changed. Paul decides.

Baseline: image m4a (honig a56951b5 + AP68080 e79716e): 49,340 LUTs (77.8 %), 53,492 logic cells, 40,882 flip-flops,
15,275 slices (96.4 %), 120 of 135 block RAMs, 126 of 240 DSPs, WNS +0.032 ns.

Savings are ESTIMATES from the size of the logic named, except where it says measured.

## What is really short: timing, not LUTs

- Of the 15,275 used slices 10,618 use all four LUT sites; 1,550 hold flip-flops only. Vivado reports no congestion above level 5.
  m3a used 14,714 slices with more logic. So 96 % means "spread out", not "full".
- Worst paths: floppy FIFO pointer in Paula -> SDRAM address (32 logic levels, +0.032 ns); DDR3 scheduler `rq_la` -> `b_p` (+0.054);
  CPU `slow` -> `own_q` (+0.062, AP68080 idea I233). One placement of three missed timing (m4c, -0.095).
- 1,653 control sets, 578 of them with fewer than 8 flip-flops.

## Do first (both sessions agree)

| # | What | LUTs | Other | Risk | Proof |
|---|---|---:|---|---|---|
| 1 | RTG scan-out FIFO (`rtg_fifo`) forced into block RAM | -430 (measured alone: 80, in the image 512) | +0.5 block RAM | low; its output is ~1 ns slower | sim/rtg_ddr3, rtg_vram |
| 2 | Audio stream buffer (`VideoStream`) the same | -175 (measured alone: 58, in the image 233) | +0.5 block RAM | low | no bench; listen to the drive sounds |
| 3 | Cache tags of the OSD's RISC-V the same | -60 | +0.5 block RAM | low; VexOsd.v is generated, change the generator | sim/rv_l1 |
| 18 | Tool setting: merge small control sets | unknown | one build, judge over two placements | none for the RTL | timing report |
| 15 | OSD text palettes in LUTRAM instead of flip-flops | -80 | -750 flip-flops | low | sim/osd_text |
| 16 | Clock chip buffer: fewer copies of the same 9 bytes (the clock stays) | -80 | -250 flip-flops, about -30 control sets | low | sim/rtc_spi_clock; read and set the clock on the board |
| 5 | One RAM sequencer for SDRAM and DDR3 instead of two | -200 | the select is in the CPU's request path | medium | sim/ram_seq, ap080_port, sdram_coherency |
| 8 | New small SDRAM read buffer in place of `cpu_cache_new`, which still carries switched-off functions | -400 | largest item in simplification | high care: two real ordering bugs lived here | sim/sdram_coherency, cpu_cache_sdram, sdram_timing, whole-machine Kickstart |

Sum: about -1,400 LUTs (3 % of what is used) and -1,000 flip-flops, for 1.5 block RAMs. One build after each group: 1+2+3, 18, 15+16, 5, 8.

Items 1 and 2: alone both already become block RAM; only in the whole image does Vivado choose LUTs. Why is not known, so check the
`Distributed RAM` table of the build log after the change.

## Paul decides (costs a function)

| # | What | LUTs | What is lost |
|---|---|---:|---|
| 14 | Akiko chunky-to-planar converter | -180 | CD32 programs that use it. Fault found: `minimig_openaars_top.v:654` switches it OFF, but the text "false" arrives in the VHDL as true, so it has always been in. First check that Kickstart then does not detect a converter that is missing |
| 4 | Second I2C sender for the HDMI chip (`i2c_sender`) | -145 | the picture before the OSD firmware runs: a black screen without SD card. Check who then sets up the MAX9850 |

## Possible, with a condition

| # | What | LUTs | Condition |
|---|---|---:|---|
| 9 | 177 delay cells on the DDR3 read data back to clk_114 | -170 | they repair hold time between clk_114 and the DDR3 PLL's clock of the same frequency; find a clean fix of the clock skew, never loosen the constraint |
| 12 | Scaler geometry calculated serially on one DSP | -500 | large job; not in the firmware, the picture must not depend on it |
| 6 | One instruction predecoder instead of two | -350 | needs a queue, later restart after a miss; only after T045 (64-byte bursts), measure speed first |
| 7 | One DDR3 memory side for the RTG blitter and Honig | -200 | gain uncertain |
| 10 | FPU state frame in LUTRAM | below 200 | three 96-bit values arrive in one clock; medium to high risk |
| 11 | Bit field unit with a smaller rotator | -200 | makes BF instructions slower |
| 20 | Scaler line buffer with exact line lengths | 0 | about -6 block RAMs; only when block RAM runs short |

## Not worth it

- 13 RISC-V without compressed instructions or divide: slower menu, little gain.
- 17 Denise sprites in LUTRAM: 1,500 flip-flops, but few LUTs and a high compatibility risk; not before a chipset suite exists.
- 19 Placement "Explore" as standard: missed timing on this RTL.
- 7b RTG driver's fill and copy on Honig: no 8-bit target, no overlapping copy upwards, slows down CPU writes.
- 4b I2C by firmware on two pins: CEC and hot-plug use this bus.

## Outside the list: timing

The path from the floppy FIFO to the SDRAM address may be worth more than any LUT item: it is the worst path of the image.
A register there shifts chipset timing, so it needs a bench first.

### That path, looked at (same day, Paul's question)

- It starts at the floppy FIFO's pointers (moved by the OSD CPU when a track is written), makes "FIFO full" with a 12-bit compare, and goes
  through Paula's disk DMA request, Agnus's DMA priority (disk, copper, blitter), the blitter's address RAM and the address mux to the SDRAM pins:
  32 levels in two clk_114 cycles (17.6 ns).
- The clean fix changes no chipset timing: compute `full` from the pointers' NEXT values and register it. Same value on the same clock; proven
  with yosys (temporal induction, all input sequences; a wrong version fails). So the bench caveat above does not apply to this one.
- Same trick for `lenzero` (`dsklen[13:0] == 0`), the next path behind it. Not proven yet.
- What it brings, read from m4a's placement: now +0.032 ns; `full` alone at most +0.24; with all of `paula_floppy` out of the path +0.73.
  The image itself then hits the DDR3 scheduler (+0.054) and the CPU's `own_q` (+0.062).
- Proof: sim/l3 scenarios fdd_rd and fdd_wr, then an ADF read and write on the board.
