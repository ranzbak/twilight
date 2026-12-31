# S07 EAGA: new pointer

What, test and gate: `plan/complete/eaga.md` section 7, row S07. What Apollo's documents say, what they leave open and what is built: section 2a there.

## Plan

| File | Does |
|---|---|
| `rtl/soc/TG68K.vhd` `honig_port` | the addresses that were swallowed get a strobe, `np_we`, with `np_win` (`$DFD000`) and the address and data lines that Honig and Natty have already |
| `rtl/rtg/rtg_sprite.v` | the third pointer (`g_new`): 512 x 36 bits in half a block RAM hold image and palette; in each blank the next row goes through the palette into a row buffer of 32 x 26 bits in LUT RAM, so that the pixel path sees one memory read with a register behind it, beside the old pointer's. Which pointer is shown, and whose place counts |
| `rtl/eaga/eaga_prog.v` | the place: hidden outside of 12 bits with sign |
| `rtl/soc/minimig_virtual_top.v` | wires; the mean of pointer and picture in front of the colour register |

## Progress

- The three limits S05 found: 640x200 is repaired for one LUT (`rep`: the row stands still on the first of its two lines), the early end at the top edge for the compare in `eaga_prog.v`. The third stays (Apollo's old pointer overwrites P96's image): a second image for it would cost 44 LUTs. The new pointer has its own memory and does no such harm.
- The row buffer: a counter goes round and round, two clocks a pixel, so 67 clocks of blank are enough. The shortest is 128 (1920x1080); P96's modes have 302 or more.
- No register starts the pointer; three flip-flops say which one it is and whose place counts (`np`, `ap`, `pa`), latched in the vertical blank.

## Paths touched

- **Pixel path, longer by one adder of 8 bits (2 CARRY4) and a LUT:** palette output of Akiko, or the FIFO's word, or the sprite's colour, to `red_reg`, `green_reg`, `blue_reg`. It is the one place where the picture's colour is known. Everything of the pointer in front of it is registered (`non`, `nhalf`, `nrgb`).
- In the sprite: the column counter's next value (`rx_d`) is also the address of the row buffer, one LUT RAM deep, then a register.
- `honig_port`: one address compare wider, one more strobe. Nothing on the CPU's or the chipset's side.
- Control sets: about 6 more (three single flip-flops with an enable or a reset, the colour's number, the row buffer's write, the colour's reset).

## Tests

| Command | Shows |
|---|---|
| `sim/eaga/run.sh new` | from the CPU's bus through `honig_port`, `eaga_prog`, `rtg_sprite` and the scan-out of `minimig_virtual_top.v` to the colour register, each pixel and clock against `newptr.py`, a model of its own |
| `sim/eaga/run.sh mutants n_x16 ..` | 24 planted faults |
| `sim/eaga/regs.sh rows random`, `never`, `mutants` | the registers against the model; with no word for the new pointer the sprite is S05's, proven |
| `[EAGA=1] BASE=<commit> sim/eaga/whole.sh` | `TG68K.vhd`, `minimig.v`, `minimig_virtual_top.v` are what they were, whole: without EAGA, and with it while the new inputs are 0 |
| `sim/kick/honig.sh earegs earegsteeth` | the whole machine: written as `ApolloLib` does |

## Result

RESULT
