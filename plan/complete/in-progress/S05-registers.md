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

## Result
