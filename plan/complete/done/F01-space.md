# F01 Free space without losing a function

Task of 2027-01-01: room for X01 (1,150 to 2,300 LUTs) and V01 (800 to 3,000).  Branch `cc-f01`, from e88883d4.
Not touched: Agnus, the CPU core, `ddr3_fastram.v`, `ap68080_minimig.sv`, `cpu_cache_new` and the SDRAM controller's order.

Conditions of the coordinator (2027-01-01) for what is in every picture, Denise's words and the OSD palettes:
1. a formal proof against the old unit for every output in every clock, the first clocks after power-up and reset too, with a planted fault that it finds;
   what differs because LUT RAM has no reset, and that nobody sees it
2. the picture tests of G04, on this PC only, on 30 programs with sprites and wide fetch: the same pictures

The scaler's sequencer: the same outputs clock for clock, in all modes.

## Where the space is (i11a, its reports; i12t differs by less than 15 LUTs in every unit compared outside the core)

50,588 LUTs, 42,386 flip-flops, 15,596 slices, 1,264 control sets (1,253 after placement), 128 of 135 block RAM tiles.
The CPU core has 28,743 LUTs (57 %) and 16,150 flip-flops; everything else together 21,845.

**Flip-flops cost slices here**: 21,401 of them get their value from outside their slice, and for 9,283 the LUT in front is unused.
What holds most flip-flops for its work (control-set report of i11a; a slice may be counted for two units):

| Unit | Control sets | Slices with its flip-flops | Flip-flops |
|---|---:|---:|---:|
| FPU interface and FPU (`g_fpu.fpif`) | 105 | 906 | 2,361 |
| Denise sprites | 64 | 503 | 2,112 |
| Agnus beam counter | 52 | 222 | 725 |
| Honig, pixel unit | 47 | 343 | 1,772 |
| Denise bitplanes | 28 | 243 | 1,068 |
| Clock chip buffer | 20 | 77 | 360 |
| Old OSD's SPI side (`userio_osd`) | 18 | 49 | 180 |
| OSD text layer, live palette | 1 | 94 | 451 |


## The list of 2026-12-30, judged again

"Now" is measured (i11a's hierarchy report, LUTs / flip-flops).  "Saves" is measured with yosys for what is built, else an estimate.

| Item (old number) | Now | Saves | Block RAM | Risk | What proves it equal |
|---|---:|---:|---:|---|---|
| **Denise's data registers and shown words in LUT RAM** (new) | 529 / 2,215 sprites, ~380 / 1,086 bitplanes | **built: 102 LUTs, 2,868 flip-flops** (yosys) | 0 | low | formal, 252 pictures |
| **OSD text palettes in LUT RAM** (15) | 271 / 1,172 | **built: 188 LUTs, 827 flip-flops** (yosys) | 0 | low | formal, `sim/osd_text` |
| **Scaler geometry in small steps, one adder** (12) | part of 1,810 / 2,695 | **built: 500 LUTs, 481 flip-flops** (yosys) | 0 | low to medium | values, pins clock for clock |
| RTG scan-out FIFO (1), audio stream buffer (2), 177 delay cells (9), scaler line buffer (20), control-set setting (18) | - | done in earlier images | - | - | - |
| Cache tags of the OSD's processor (3) | 287 (whole cache) | nothing left: the tags are in block RAM | - | - | - |
| Clock chip buffer (16) | 260 / 549 | 60 LUTs, 130 to 250 flip-flops (estimate) | 0 | low, but **not equal** in the clocks in which the CPU writes the clock | bench, a clock set on the board |
| Table of the keys that are down (new) | 69 / 128 | 45 LUTs, 120 flip-flops (estimate) | 0 | low; the table is cleared in 128 clocks of a reset, not at once | formal, `sim/kbd_gate` |
| One RAM sequencer, not two (5) | 329 + 243 | 200 (estimate) | 0 | medium: in the CPU's request path | `sim/ram_seq`, coherency benches |
| Small read buffer for `cpu_cache_new` (8) | 681 | 400 (estimate) | 0 | high: two real bugs lived here; not before V01 needs it | coherency benches, Kickstart |
| One memory side for the RTG blitter and Honig (7) | 1,074 + 1,791 | 200 (estimate, doubtful) | 0 | medium | both suites |
| Instruction predecoders, one not two (6, CPU) | 446 + 445 | 350 (estimate) | 0 | medium, costs speed after a miss | core suites |
| Bit field unit with a smaller rotator (11, CPU) | 704 | 200 (estimate) | 0 | BF instructions slower | core suites |
| FPU state frame in LUT RAM (10, CPU) | part of 6,845 | below 200 (estimate) | 0 | medium to high | FPU suite |
| Akiko's converter (14), second I2C sender (4) | 187, 154 | all of it | 0 | **costs a function: Paul** | - |

## The CPU core: ideas only

1. **FPU interface**: 105 control sets, 906 slices hold its 2,361 flip-flops.  By far the largest place for what was done in Denise: operand and
   result registers of 64 to 96 bits that are written at once and read later.  Saves slices, few LUTs.  Look at it first if slices run out.
2. Backend: 72 of its 250 control sets have fewer than 8 flip-flops.  Enables that can be a multiplexer (`extract_enable = "no"` on such registers) would
   let them share slices.  Attribute only; try it on the core alone.
3. Predecoders, bit field unit, FPU frame: table above.
4. 64-bit AMMX has 2,324 LUTs.  The 128-bit unit in two passes through it needs 800 to 1,200 more, full width about 3,000.

Agnus (not touched): the beam counter has 52 control sets for 725 flip-flops, 222 slices: its registers are written one by one over the chipset's bus.

`cpu_cache_new` and the SDRAM controller: nothing seen that is wrong; 681 LUTs hold functions that are switched off, but the order of writes and
invalidations depends on its timing.  It is the last place to look for space, not the first.

## Slices, timing, control sets

- **Slices**: 98.4 % used with 80 % of the LUTs: the design is spread out, not full.  Every registers-to-LUT-RAM change gives more slices than LUTs.
- **Control sets**: 1,264 are not many for 15,850 slices; small ones hurt (72 in the CPU backend).  Denise's words had about 40, but each small RAM has a
  write enable of its own (24), so this work does not lower the number much; it lowers the slices that wait for a free flip-flop of the right set.
  To be read from the trial image.
- **Timing**: the worst path of i11a (+0.059 ns) is inside the DDR3 scheduler, not near these changes.  They help it only by room for the placer.

## The four changes, for the critic

**Switch**: changes 1 and 3 are in units that other boards build too, so they are behind the parameter `CHIPSET_LUTRAM` (minimig, denise, amiga_keyboard;
default 0, the text from before F01).  An image sets it with `CHIPSET_LUTRAM=1` in the environment of `tools/vivado/build_ap040.tcl`.
Changes 2 and 4 are in files of this board only (`rtl/openaars`) and have none.  `sim/chipset_lutram/proof.sh` proves both settings with yosys:
0 is commit 8e61af11 (sprites 2,366 points, bitplanes 1,801, keys 172), 1 is commit b3fa3cfe, the version that had no switch (376, 812, 181, with
`denise_word` and `denise_word_bus` compared as text); a planted fault for each unit and setting, all six found.
With 1 the old registers stay in the text and nothing reads them; synthesis drops them (the sizes below are measured that way).
Each change is proven or tested equal to the old unit, and each new memory is a plain Verilog array with the attribute
`ram_style = "distributed"`, no Xilinx primitive.  Quartus ignores that attribute and infers its own RAM or registers.
Quartus 20.1 (analysis and synthesis, Cyclone V): all four units build since the repair below.
All commands start in the repository; the old unit is always the one of commit e88883d4.

### 1. Denise's data registers and shown words (a1901541)
- **Unit**: `denise_word` and `denise_word_bus` in `rtl/minimig/denise_bitplane_shifter.v`, used by `denise_bitplanes.v` and `denise_sprites*.v`.
  The word written and the word shown are two halves of a RAM that change places; 16 bits are written in each of the four clocks after clk7_en.
- **Proof**: `sim/denise_shift/formal.sh`: `denise_word` is a 64-bit register and its copy (base case from power-up, induction), then sprites and bitplanes with
  plain registers in its place against the old files: 2,302 and 1,801 points, all proven.  `sim/denise_shift/run.sh 3`: 2,000,000 random clocks, 0 differences.
- **Pictures**: 252 programs of G04 (136 A1200, 116 A500+: all with sprites or wide fetch), old beside new: picture, slots and CLXDAT the same in all
  (run with b3fa3cfe; with the switch a sample of 26 programs at 0 and at 1: the same in all).
- **Planted faults**: part, load, fmode, datb, plane: all five found.  In the pictures, one (two parts of the word mixed up) changes 17 of 252.
- **Power-up and reset**: the old registers had no reset either, so a reset differs in nothing; both start at 0.
- **Weakest point**: clk7_en must be at least four clocks apart.  `amiga_clk.v` keeps that except for its first two pulses after the PLL locks (three apart),
  which lie in the reset.  A word written then would miss its last 16 bits.  That is read from the source, not proven.

### 2. Palettes of the OSD text layer (0894cc26)
- **Unit**: `rtl/openaars/adv7511/osd_text.v`.  The live palette is copied in the 16 clocks after the frame pulse, not at once.
- **Proof**: `sim/osd_text/formal.sh`: all outputs and registers in every clock, for the parameters of the board (LAT 0, PE_PHASE 1), from power-up, by induction.
  `sim/osd_text/run.sh`: all legs pass, LAT 3.  The bench now also checks what the proof assumes of the raster.
- **Planted faults**: last entry left out, two colours changed over, copied without a commit, wrong mode at power-up: all four found.
- The picture tests of G04 do not contain this layer (they end at Denise); `sim/osd_text` compares its pictures with a model instead.
- **Weakest point**: the firmware must leave the staging palette alone for 108 ns longer than before.  If it writes in that time, one frame shows a mix
  of two palettes, as it already did for a write between the commit and the frame pulse.  The crossing from clk_28 is held by the same constraint as before, by
  clock and not by register name, but only the timing report of the trial shows it for the RAM.

### 3. Table of the keys that are down (494f1517)
- **Unit**: `kbd_release_gate` and `freeze_release` in `rtl/minimig/amiga_keyboard.v`.
- **Proof**: `sim/kbd_gate/formal.sh`: both units, every output in every clock, from power-up, by induction.  `sim/kbd_gate/run.sh` and `sim/hrtmon/run.sh new` pass.
- **Planted faults**: clearing writes ones, reads during the clearing, a release does not clear, entry 0 not cleared: all four found.
- **Weakest point**: a reset must last 130 clocks.  The CPU's RESET holds 2,048 core clocks, the system reset several fields (both read from the source).
  After a shorter one the table still reads as empty, but a key pressed in the next 4.5 us would not be noted.  The two benches had resets of 1 to 5
  clocks and were changed to 130.

### 4. The scaler's geometry sequencer
- **Unit**: `scl_seq` at the end of `rtl/openaars/adv7511/pal_to_hd_upsample.sv`: a program of 127 steps on one 40-bit adder that also divides,
  one DSP and 32 words of LUT RAM, in place of an adder for each formula.
- **Values**: `sim/scl_seq/run.sh`: 300,000 random, real and extreme inputs beside the old text: all nine outputs equal to the bit.
- **The scaler's pins, clock for clock**: the 22 golden legs and 57 legs of `sim/hdmi_upsample/scaler_run.sh` (chipset 50 and 60 Hz, interlace, 31 kHz, RTG in
  every mode and ring width, Video Pos, mode switches), old and new tree: all 79 logs the same in every line, 1,571 signatures of the output pins among them
  (each over a whole frame or field, from the first after power-up).
  The command: both scripts in a tree with the old file and in one with the new, then a diff of `build/golden/*.log` and `build/scaler/*.log`.
  The module was cleaned up for synthesis after that run; its final text was run again on 24 of the legs: the same.
- **Planted faults**: seven in the sequencer, all found by `run.sh faults`; one of 1/256 line in the vertical start is also seen at the pins (`dbl`, `rtg640`, `nat31`).
- **Not the same inside**: the old one gave all nine results in one clock, about 325 clk_in after the frame's restart; the new one gives them one after another,
  the last after about 375 (3.3 us).  The reader takes them at the starts of HD lines and shows nothing from them before HD line 8 (about 178 us); the writer
  uses the move only for the next restart, at least half a frame later.  So nothing reaches a pin.
- **Weakest point**: this is a simulation, not a proof: a mode with lines or frames far shorter than those tested is not covered.  A change of
  QHD, LAGC or the bands must now be made in the list of constants in `scl_seq`.
- Arrays and DSP are inferred (`use_dsp` was there before).
- **Repair after the critic**: Quartus 20.1 stopped on the first version (internal error in `verivalue_elab.cpp`: a struct variable written in the `case` of
  the program).  The case now writes 14 bits, which are assigned to the struct.  A pure rewrite: yosys proves all 1,865 points equal, and finds a
  changed step (2 points unproven).  Legs p50, n60, dbl, rtg640, rtg720 and nat31 again: every line as before.

## What the critic proved beyond this (branch `cc-f01crit`, `sim/f01crit`; his results, not run again here)
- **Denise behind the real clock** (`denise_clock.sh`): `denise_word` behind the clock enables of `amiga_clk.v` itself, with the PLL's lock at any time, is the
  register and its copy, if nothing is written before the second pulse after the lock.  This proves the assumption of change 1; its weakest point is then only
  a write in the very clock of the lock, inside the reset.
- **Palettes with a frame pulse that cuts a line** (`osd_cut.sh`): the frame pulse may come at any time, as at a mode change; what DE shows stays the same.
  This takes away the raster assumption of change 2 (ny >= 720 round the pulse); left is that DE is low for 40 clocks after the pulse (the shortest is 740).
- **Devices without LUT RAM** (MAX 10, his Quartus reports): there the small RAMs become registers and the units grow: sprites 3,117 -> 4,123 logic elements,
  bitplanes 2,424 -> 2,969, keys 342 -> 404.  They build; on the Artix-7 they save.  Hence the switch:
  quartus_map with `CHIPSET_LUTRAM` 0 gives 3,117 / 2,424 / 342 again, with 1 4,123 / 2,969 / 417 (the keys' port is wider than in his run).

## Savings, measured with yosys on each unit alone

| Change | LUTs (with LUT RAM and SRL) | Flip-flops |
|---|---|---|
| Denise sprites | 702 -> 643 | 2,215 -> 281 |
| Denise bitplanes | 378 -> 335 | 1,086 -> 152 |
| OSD text layer | 446 -> 258 | 1,084 -> 257 |
| Scaler sequencer | 927 -> 427 | 818 -> 337 |
| Keys that are down | 408 -> 93 (Vivado had 107 for the old) | 157 -> 38 |
| **Together** | about **-850** with -60 for the keys | **-4,295** |

With the switch, the units of changes 1 and 3 alone, 0 -> 1: sprites 686 -> 642 LUTs, 2,215 -> 281 flip-flops; bitplanes 383 -> 335, 1,086 -> 152;
`kbd_release_gate` without `freeze_release` 289 -> 48, 128 -> 9.  So with 1 the unread old registers are gone.

Vivado's own figures, the slices and the timing have to come from the trial image.

## Do V01 and X01 both fit?

By LUTs, yes: 50,600 - 850 + 2,300 + 3,000 = about 55,000 of 63,400 at the most, and an image with 56,300 LUTs has been built on this device
(2026-12-24, before lutsave).  Slices are not a fixed limit: 98.4 % used with 80 % of the LUTs means spread out; this work takes away a tenth of all flip-flops.
Block RAM has 7 tiles left and X01 must not need more; DSPs are no problem (135 of 240).
**Timing is the risk**: i11a has 0.059 ns left, and 5,000 more LUTs take away the placer's freedom.
So: X01 first, then V01 as two passes of the 64-bit unit (800 to 1,200), which I expect to fit.  Full width (3,000) fits by count; whether it
meets timing only a build can tell, and I would not promise it.  If more is needed: the FPU interface's registers, then one RAM sequencer.

## Not done
- Clock chip buffer: 25 slices at most, and not equal in the clocks of a CPU write.
- No Vivado run, no board.  Quartus: analysis and synthesis only, no fit and no timing.
