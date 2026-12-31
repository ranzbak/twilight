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

## Tests

| Command | Shows |
|---|---|
| `sim/eaga/regs.sh all` | port, tap, registers, Akiko, pointer: every row of section 2, RiVA, both writers at once, at random against a model |
| `sim/eaga/regs.sh mutants` | 43 planted faults |
| `sim/eaga/run.sh show` (faults: `run.sh mutants use drv ownfmt ownpal ownstb ownsplit moving cutoff nolimit`) | from the registers to the pixels, as wired: over a P96 screen, Apollo's sizes, both ways back, by CPU and Copper; writes in each clock around the end of the take; writes without a pause |
| `BASE=<commit> [NATTY=1] sim/eaga/whole.sh` | without EAGA `TG68K.vhd`, `minimig.v` and `minimig_virtual_top.v` are what they were, whole, the modules below turned inside out; `faults`: one at an input of such a module each |
| `sim/kick/run.sh AP080=1 DDR3=1 HONIG=1 COH=1 EAGA=0\|1 +bus=1` | Kickstart, clock for clock the same with EAGA and without |
| `sim/kick/honig.sh eaga` | S04's cache with the real registers |

## Result

Size, counted as `eaga.md` section 8 says (yosys, not Vivado), on the merge with `ef5f6621`:

| Part | LUTs more |
|---|---:|
| `honig_port` 19, `akiko` 14, `rtg_sprite` 45, `eaga_prog` 90, `eaga_tap` 2 | 170 (gate 360) |
| selectors and the longer take in `minimig_virtual_top.v`: the scan-out 660 to 767 (75 to 117 with other settings of yosys) | 107 (65 foreseen) |
| together | **277** (gate 425) |

Not in it: the pointer's images in LUT RAM (about 73 in Vivado) and S03's +171.

| Check | Result |
|---|---|
| off = as in `ef5f6621`, `whole.sh` | without Natty 8,295 / 1,142 / 2,605 compared points, with it 8,298 / 1,188 / 2,818, all proven; 9 of 9 faults found. `zero`: 376 of 376 |
| `regs.sh all` | pass; the port is the old one with `eaga = 0` |
| `run.sh show` | 34 pictures, 4,254,720 pixels, 0 errors; no mixed picture |
| `run.sh same driver strobe decode pixel raster` | pass; all 14 legs of `raster` with this wiring |
| `sim/rtg_sprite`, `sim/honig/port`, `sim/ap080_port` | pass, their faults found |
| `sim/kick/honig.sh eaga`, `natty.sh` | pass, core `4909797` |
| Kickstart 3.1 to the first disk access, `EAGA=1` against 0 | 88,092,765 clocks each, every bus sum the same (before the merge of `ef5f6621`; after it to milestone 4, 73,035,776 clocks each, 69 of 69 sums the same) |

Not checked: Vivado (fit, timing), the board.

Limits, all in `eaga.md`: an address outside the DDR3 leaves the chipset's or P96's picture until S08; writes without a pause around the end of the take give one black picture; a program's format over a P96 screen may not have more bytes a pixel than that screen.
