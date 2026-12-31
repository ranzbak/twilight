# S05 EAGA: registers

What, test and gate: `plan/complete/eaga.md` section 7, row S05.

## Plan

| File | Does |
|---|---|
| `rtl/soc/TG68K.vhd` `honig_port` | generics `honig`, `eaga`. Listens to CPU writes at `$DFF1C0-1FF` (they go to the chipset as before); answers reads at `$DFE1C0-1FF` and `$DFF204`; swallows `$DFD000-7FF` and the new pointer's addresses; palette (`$DFF388`) and old pointer (`$DFF800-83F`, `$DFF3A2-3A7`) go on to Akiko's sequencer |
| `rtl/eaga/eaga_tap.v` | the Copper's writes at `$DFF1C0-1FE`, off the chipset's register bus, only looked at |
| `rtl/eaga/eaga_prog.v` | the programs' registers, both writers in turn, read-back, who is shown, `$DFF204`, what S04 needs (`scr`, `hold`). `eaga_regs.v` stays the driver's |
| `rtl/akiko/akiko.vhd` | the palette's second address. Same bus, so no second set of data lines |
| `rtl/rtg/rtg_sprite.v` | the old pointer's door, on the same bus; its position from `eaga_prog` |
| `rtl/eaga/eaga_pixel.v` | says whether it can show the address; takes all of it in one clock |

Read-back is a 32 x 16 bit LUT RAM with the last value written; so the rest of `$DFE1C0-1FF` reads back too, as on Apollo's card, and costs less than picking six out.

Who is shown, as registers: the driver takes the screen: the program's mode becomes 0 and its address is forgotten. A mode with format 0 or an unlisted one forgets the address too. The rest follows from mode, address and ON.
A change that comes while the old raster still runs gives a black picture, not a garbled one.

Tests: `sim/eaga` `regs`: the port, tap, registers, Akiko and pointer together; every row of section 2 by hand, then at random against a model written from `eaga.md`; planted faults. `EAGA = 0`: port, Akiko and sprite proven equal to before (yosys).
Then the wiring, after merging `cc-s03` again: whole TG68K, `sim/kick` twice.

## Progress

- The pointer's image memories `m0` to `m3` in `rtg_sprite.v` are now forced into LUT RAM (coordinator, 2026-12-30: Vivado had put them into 4 half block RAMs; about +73 LUTs in Vivado, not part of this gate). S07 does not reuse them: its image has 8 bits a pixel, 8192 bits, and gets the half block RAM of its own that `eaga.md` counts for it.

- The wiring (2026-12-31): `cc-s03` merged, S04's port and bench taken over; the tap in `minimig.v`, `eaga_prog` and the selectors in `minimig_virtual_top.v`, commits of their own.
- **No picture begins with half of a write.** `eaga_prog` says `moving` for four clocks after a write of address, modulo or mode and after the driver took the screen; `eaga_open` in the top lengthens S03's `eaga_take` by it, at most 16 clocks, then that one picture is black. The take ends a whole line (2,048 clocks or more) before the first shown one.
- A program's own format counts in the driver's raster too (`eaga_own`): fetch, palette, strobe; the driver's split does not while the address is the program's.
- `core-complete` with S03 and Natty merged (`ef5f6621`). `honig_port` serves all three units; Natty's part looks only at accesses that are not EAGA's: `$DFD400-7FF`, swallowed for the new pointer, has the address bit of Natty's channels.
- **The hold starts with the high word of an address** (S04's critic): the core pushes for that one and not for a low word of 0. One flip-flop; `eaga.md` section 4.

### After the critic (2026-12-31), on the merge with `core-complete` `6d79ea05`

- **R1.** `eaga_prog` has a second reset, `prog_n`: `tg68_rst_114` and not `chipset_reset`, one flip-flop on CLK_114 (the term is made of flip-flops of CLK_28 and CLK_114, as Natty's). One of the two terms covers each of the five resets (`earegs.c`). ON is not touched by it, since the raster's is not either: a P96 screen stays on over a RESET instruction as in the images before EAGA, with its own address and split line.
- **F1.** An address equal to the driver's start is the driver's picture (one 32-bit compare, registered).
- **F2.** `rtg_ena_mm`, the driver's screen on the chipset's raster, counts as ON, and its rise as ON = 1.
- **F3.** While no RTG picture is on, and for four clocks more, the held modulo, format and use follow; the first picture begins behind that.
- **N5.** A mode without a format ends the hold of half an address. **N3** stays (reason in `eaga.md` section 2): ending the address with the mode would not even help, `StaticCube` writes the old one after it.
- N1, N2, N4, N6 and the three suspicions about the pointer, all three true: `eaga.md`.

### For H01: `eaga_n`, `eaga_all` (branch `cc-h01`, not merged; not built here)

Both can be made in `eaga_prog` beside `hold`, from registers it has:
- **When to add up again** (`sum`): `w_mode && ok` with size or format other than `m_size`, `m_fmt`; `w_we` at `$1E6` with a value other than `modulo`; `take`; and, in the driver's raster (size 0), its stride, lines or pixels written. The compare is what keeps RiVA's same mode every picture silent, and `$1EC/1EE` is not in it.
- **`eaga_n`**: bytes from line to line = pixels x bytes + `modulo` (size 0: the driver's stride), added once for each line, a line a clock: one 23-bit adder and a line counter, at most 1,080 clocks (10 us). `n` = bits 22-16, + 1 if a lower bit is set.
  Pixels and lines must be those of `m_size`, the size **asked for**; `eaga_raster`'s table is read with `cur`, the size shown. So a small second table of 21 rows (width / 16, lines / 8: 7 + 8 bits). A black format (`m_fmt` 7) has lost its bytes a pixel: `eaga_all`.
- **`eaga_all`** = `hold` and (adding, or carry over 127 blocks, or a negative step, or `cop`). `cop` is a flip-flop: set by `t_we` at address, mode or modulo and by `take`, cleared by `p_we` at `$1EC`.
- Both follow the repairs by themselves: they count only under `hold`, which falls with the reset (`prog_n`), with a mode without a format and when the driver takes the screen; and a picture at the driver's address lies in the card, where there is no hold.
- Guess: 60 to 80 LUTs, 45 flip-flops. The selectors for size 0 (stride, lines) are the uncertain part; `eaga_all` = 1 there instead costs RiVA the push, so they are needed.

## Tests

| Command | Shows |
|---|---|
| `sim/eaga/regs.sh all` | port, tap, registers, Akiko, pointer: every row of section 2, RiVA, both writers at once, at random against a model |
| `sim/eaga/regs.sh mutants` | 48 planted faults |
| `sim/eaga/run.sh show` (faults: `run.sh mutants use drv ownfmt ownpal ownstb ownsplit moving cutoff nolimit first3 nocrtc lower opened`) | from the registers to the pixels, as wired: over a P96 screen, Apollo's sizes, both ways back, by CPU and Copper; writes in each clock around the end of the take; writes without a pause |
| `BASE=<commit> [CHIP8M=1] sim/eaga/whole.sh` | without EAGA `TG68K.vhd`, `minimig.v` and `minimig_virtual_top.v` are what they were, whole, the modules below turned inside out; `faults`: one at an input of such a module each |
| `sim/kick/run.sh AP080=1 DDR3=1 HONIG=1 COH=1 EAGA=0\|1 +bus=1` | Kickstart, clock for clock the same with EAGA and without |
| `sim/kick/honig.sh eaga` | S04's cache with the real registers |
| `sim/eaga/run.sh ends ptr storm` | how a program ends, a screen's first picture, NOCRTC, the chipset's reset alone; the pointer; writes by all three without a rule (the critic's benches) |
| `sim/kick/honig.sh earegs earegsteeth` | the wiring in the whole machine, `earegs.c`: board and card addresses, `$DFE1F4`, `$DFF204`, both pointers, reads at `$DFF1xx`, five kinds of reset with a picture on; ten planted faults |

## Result

Size, counted as `eaga.md` section 8 says (yosys, not Vivado):

| Part | LUTs more |
|---|---:|
| `honig_port` 19, `akiko` 14, `rtg_sprite` 45, `eaga_prog` 113, `eaga_tap` 2 | 193 (gate 360) |
| selectors, the longer take and the first picture in `minimig_virtual_top.v`: the scan-out 637 to 758 (59 to 121 with other settings of yosys) | 121 (65 foreseen) |
| together | **314** (gate 425); 37 of it are the repairs after the critic |

Not in it: the pointer's images in LUT RAM (about 73 in Vivado) and S03's +171.

On the merge with `core-complete` `6d79ea05` and the repairs, core `efe262e`:

| Check | Result |
|---|---|
| off = as in `6d79ea05`, `whole.sh`, the image's parameters | 8,299 / 1,367 / 2,914 compared points, with `CHIP8M=1` 1,368 / 2,914, all proven; 9 of 9 faults found. `zero`: 376 of 376 |
| `regs.sh all`, `mutants` | pass; the port is the old one with `eaga = 0`; 48 of 48 found |
| `run.sh show ends ptr storm` | pass; 400 pictures of `storm`, none mixed, without the critic's exception for a screen's first picture |
| `run.sh same driver strobe decode pixel raster` | pass; all 14 legs of `raster` |
| `sim/rtg_sprite`, `sim/honig/port`, `sim/ap080_port` | pass, their faults found |
| `sim/kick/honig.sh plain coh eaga eagateeth earegs earegsteeth`, `natty.sh` | pass, every fault found |
| Kickstart 3.1 to the first disk access, `EAGA=1 ECOH=1` against `EAGA=0` | 107,936,541 clocks each, 102 of 102 bus sums the same |

The critic's fault "boards 2 to 4 rotated" was none: `{cpu_boards[8 +: 16], cpu_boards[0 +: 8]}` is `cpu_boards[0 +: 24]`. The one planted now (`eboards`) is, and is found.

Not checked: Vivado (fit, timing) with these repairs, the board.

Limits, all in `eaga.md`: an address outside the DDR3 leaves the chipset's or P96's picture until S08; writes without a pause around the end of the take give one black picture; a program's format over a P96 screen may not have more bytes a pixel than that screen.
