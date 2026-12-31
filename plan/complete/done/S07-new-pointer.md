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

### After the critic (2026-12-31), on the merge with `core-complete` `975f23a4`

No fault in the data path. The rule which pointer is shown and where was wrong or incomplete, and the model had the same rule, so the legs could not see it. The rule now, reasons in `eaga.md` 2a:

- A program in an Apollo size that writes a place and no image moves P96's image (`ApolloDemo`). P96's new image does not take a program's pointer away. When Apollo's size goes, so do the program's image and place: P96's pointer is back at once. That last one is a decision, a guess against Apollo's card.
- **Added to the critic's patch:** the driver's other writes, the system's mouse above all, change nothing in Apollo's sizes. With his patch alone the pointer of `ApolloDemo` would have gone with each move of the mouse until the program's next place, and Apollo's old one until its next image, as in S05. And the end of a program clears `pa` too, or a program that hid its pointer would leave P96's hidden until the mouse moves.
- One hide bit for the column and one for the row; hidden by the column alone left a strip of pixels.
- `$DFF3AC`: only a word or a byte written; reads and a long there are the chipset's again.

## Paths touched

- **Pixel path, longer by one adder of 8 bits (2 CARRY4) and a LUT:** palette output of Akiko, or the FIFO's word, or the sprite's colour, to `red_reg`, `green_reg`, `blue_reg`. It is the one place where the picture's colour is known. Everything of the pointer in front of it is registered (`non`, `nhalf`, `nrgb`).
- In the sprite: the column counter's next value (`rx_d`) is also the address of the row buffer, one LUT RAM deep, then a register.
- `honig_port`: one address compare wider, one more strobe. Nothing on the CPU's or the chipset's side.
- Control sets: about 6 more (three single flip-flops with an enable or a reset, the colour's number, the row buffer's write, the colour's reset).

## Tests

| Command | Shows |
|---|---|
| `sim/eaga/run.sh new` | from the CPU's bus through `honig_port`, `eaga_prog`, `rtg_sprite` and the scan-out of `minimig_virtual_top.v` to the colour register, each pixel and clock against `newptr.py`, a model of its own |
| `sim/eaga/run.sh mutants n_x16 ..` | 37 planted faults |
| `sim/eaga/regs.sh rows random`, `never`, `mutants` | the registers against the model; `never`: over the driver's screen, with no word for the new pointer and no place that hides, the sprite is S05's, proven |
| `[EAGA=1] BASE=<commit> sim/eaga/whole.sh` | `TG68K.vhd`, `minimig.v`, `minimig_virtual_top.v` are what they were, whole: without EAGA, and with it while the new inputs are 0 |
| `sim/kick/honig.sh earegs earegsteeth` | the whole machine: written as `ApolloLib` does |

## Result

Built on branch `cc-s07`, 2026-12-31. Not on the board. The state before the critic's repairs (6f3ad584) went through Vivado in the coordinator's image: timing met, WNS +0.138 ns, the half transparent colour's path not among the worst, 77 LUTs and half a block RAM more than without S07 and A02. The repairs have not been through it.

**Size** (yosys, EAGA = 1, before and after): **+142 LUTs with Natty, as the image has it (+152 without, yosys maps the port worse then), +66 flip-flops, half a block RAM.**

| | LUTs before | after | more |
|---|---|---|---|
| `rtg_sprite` (5 RAM32M of it new) | 229 | 325 | 96 |
| `honig_port`, natty = 1 (0) | 190 (165) | 192 (177) | 2 (12) |
| `eaga_prog` | 131 | 135 | 4 |
| the three colour registers and what is before them | 49 | 89 | 40 |

The last one should come out smaller in Vivado, which puts the adder's two functions of one bit into one LUT.

**Shown**

- `run.sh new`: 24 legs, 1,896 pictures, 105.2 million pixels, 466,000 of them the pointer's: all 21 sizes, all six formats at 640x360 with every edge, corner and last place outside, eight kinds of P96 screen and a program's format over one, image and palette written while they are shown, moves and hiding in mid-picture, who is shown, and 6 x 260 pictures of everything in any order.
- 37 of 37 planted faults found there (two only after `doors` got two more places to look: a program's size with the driver's place the later one, and one straight after a reset), the 16 of `regs.sh`'s that touch the pointer. In the whole machine 15 of 15 before the repairs; after them only `enpend` was run again there.
- Without EAGA nothing changed (whole designs, 12,586 points compared; Natty and 8 MB of chip RAM on and off). With EAGA and no word for the new pointer nothing changed but words written to `$DFF3AC`, the old pointer's repaired limits and who is shown in Apollo's sizes (above).
- The whole machine writes it as `ApolloLib` does: `$DFF394` over a P96 screen, `$DFD000` half transparent, P96's own again, Apollo's size 1, hidden.

**What the tests found**

- The CPU's long at `$DFF3AA` comes as two words, so the second one, at `$DFF3AC`, needs the port too. A bench that hands the port a whole long does not see it; `sim/ap080_port` and `sim/kick` do.
- `sim/eaga/run.sh storm` left its small raster behind, so that `raster` after it failed in one call. Repaired.
- When a program ends, P96's pointer is back even if the program had hidden its own: `earegs.c` expects it after the RESET instruction (test 61).
- `earegs.c`: its read loop for `$DFF204` kept in step with the raster's lines, and whether the fault `etear` was found was luck; its last step did not wait for the chipset's blank.

**Not checked:** the repaired state in Vivado; the board; a real program (Apollo's `ApolloLib` samples, S06); interlace.

## Merged (2026-12-31)
cc-s07 d5903870.  The critic's faults (which pointer is shown, and where) are repaired; trial image i4t with the state before the repairs: timing met, 77 LUTs with A02.
