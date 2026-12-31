# EagaTest

Shows test pictures through the screen registers of Apollo's cards (`$DFF1E6`, `$DFF1EC`, `$DFF1F4`) and checks what a program can check. On the OpenAARS they belong to the screen unit EAGA
(`plan/complete/eaga.md`), so an FPGA image with EAGA is needed; on any other Amiga the program says that there is no such screen, changes nothing and ends. Only registers that Apollo documents are used.
How to go through it on the board, step by step: `plan/complete/eaga-board-test.md`.

It is one file for the Shell: copy `EagaTest` anywhere. Needs Kickstart 3.0, a 68020, 4.5 MB of fast RAM (`AUTO`; 8 MB for `AUTO ALL`), and Picasso96 with a mode 640 wide and at least 360 high in 16 bit for the parts with an RTG screen.
A picture in the driver's raster has as many rows as that mode: in 640x480 the 120 beneath ours are black. The text at the end says which mode it was.
With less memory, or without such a mode, it does what it can and counts the rest as `NOT TESTED`; below 450 KB `POINTER` and `OVER` do not start.

| Command | What you see |
|---|---|
| `EagaTest` | all five parts below, one after the other, about three and a half minutes |
| `EagaTest AUTO` | 30 pictures, about two seconds each: every size in 16 bit, every format in one size |
| `EagaTest AUTO ALL` | every size in every format, 126 pictures |
| `EagaTest 112` | one picture until a mouse button: size 11, format 2. Every picture shows its number |
| `EagaTest FLIP` | two buffers and a moving bar: in fast RAM and on the card, in the unit's own raster and in the driver's (as RiVA does it) |
| `EagaTest POINTER` | the old 16x16 pointer; it must stand in the five boxes, then move without a trail |
| `EagaTest OVER` | a picture over an AGA screen and over RTG screens, and each of those back again: 9 steps |
| `EagaTest COPPER` | what the Copper does with the registers above `$DFF1FE`, seven steps of about four seconds; see below |
| `EagaTest HELP` | the commands, sizes and formats |

`SECONDS n` holds each picture longer. Left button or Space: go on. Right button, Esc or Ctrl-C: stop. All of them give the screen back. The text comes when the screens are closed; `EagaTest >RAM:e.txt` keeps it.

## A right picture

A white frame one pixel wide along all four edges, white corner marks up to the first and the last pixel, evenly spaced lines one pixel wide, four smooth ramps (red, green, blue, grey), size, format and number in large
letters. In the YUV picture the thin coloured lines have wrong colours: two pixels share one colour there.

## The table

| Column | Meaning |
|---|---|
| `Hz` | pictures a second by the CIA's clock, from 100 pictures: about 50 on the OpenAARS in PAL, for every size. Apollo's cards have a rate for each size; there it may be that one |
| `Pictures` | pictures of the raster / vertical blank interrupts of the chipset in the same time: the same number, or one apart |
| `Lines` | the highest raster line read at `$DFF204` / the lines our raster has for this size |
| last | `right`, or `WRONG`; behind it the registers when they do not read back |

Under `COPPER` a line for each thing; "shown" is for your eye alone.

Under `FLIP`, "late" counts the pictures that stood for longer than one blank (at most 1 in 100 is right), and the two times for writing a whole picture show what a picture on the screen costs the CPU: while one in
fast RAM is shown, its cache writes everything through to memory. For the two in the driver's raster: the lines it has, against the rows of the RTG mode and of the picture;
`WRONG` when the raster cannot be that mode's.
The program cannot see the picture: a table full of `right` with a wrong picture is possible, and the eye decides. The last lines: `All right`, or how many checks were `WRONG`, how many parts `NOT TESTED`, and `Stopped before the end`. A picture clicked away before it was measured is `NOT TESTED`.
Return code: 0 all right, 5 one of the others, 10 no screen unit or no memory.

`WRONG MEMORY` at the top: the memory AmigaOS gave is not on one of the DDR3 boards (manufacturer $1399, product $11, serial numbers 3 and 5 to 7), and EAGA cannot show it. Run `DDR3First` (`amiga_sw/DDR3First`) and start again.
On a machine without such boards, a Vampire, nothing is said.

"Mode ... was on": a program had ended without switching its picture off. EagaTest switches it off, and does not bring it back at the end.

Not restored: the unit's palette, which cannot be read. A 256-colour RTG screen can have wrong colours afterwards until its next change of colours or mode.

## The Copper's part

With bit 4 of FMODE set the Copper writes the registers up to `$DFF7FE`, also 32 bits at a time (Apollo's cards; ours since S09, `plan/complete/S09-design.md`, image i10a). A Copper list of our own does all of these; each step says on the screen what is right.

| Step | By the Copper's list | Who judges |
|---|---|---|
| first | 16 colours of the chipset's table (`$DFF380`), by 16 and by 32 bits | the program reads them back |
| 1 | a rainbow behind the chipset's picture, a colour of 24 bits in every line | your eye: soft from top to bottom |
| 2, 3 | a tone of 440 Hz on a free channel of Natty's (Arne's), started, and ended by the next list | your ear; the program looks at DMACON2 and INTREQ2 |
| 4 | the same rainbow in a picture of 8 bit (`$DFF388`) | your eye |
| 5 | 64 jobs for the 3D engine Honig (Maggie): the right square; the CPU makes the left one | the program compares the pixels in memory and looks at the done flag; your eye |
| 6 | the old pointer's colours and place: yellow frame, cyan cross, magenta middle | the program: the place; your eye: colours, and that it fills the box |
| 7 | the new pointer's image, colours and place: green frame, red inside that lets half of the picture through, a hole | the same |

It is refused, with nothing changed, when the Copper has no such bit: one colour written at `$DFF380` must be readable afterwards. On other chipsets that list makes the screen's background black for a moment and does nothing else.
Without Natty or Honig those steps are `NOT TESTED`, and so is the tone while `ahi.device` or `arne.audio` is open: then somebody else may be using Natty. A program that uses her channels without AHI is seen by its running channel, and another one is taken.
AmigaOS goes on beneath. At the end its own list, the changed colours and the channel are given back, also after Esc or Ctrl-C. Do not switch to another screen during this part (left Amiga + M): AmigaOS then puts its own list back, and the checks say `WRONG`.

## Build

Linux with gcc, make, Python 3 with Pillow, and the compiler of the VSCode extension "Amiga C/C++" by Bartman/Abyss:

    sudo apt install gcc make python3-pil
    code --install-extension BartmanAbyss.amiga-debug
    git clone https://github.com/ranzbak/MinimigAGA_TC64.git
    cd MinimigAGA_TC64/amiga_sw/EagaTest
    make

The result is the file `EagaTest`. Without VSCode: `make TOOLS=<directory>`, the extension's `bin/linux`.

## Test on the PC

    make test

draws every picture and the flip into memory of the exact size and looks for a write beside it, and into memory that is a byte too small: there nothing may be drawn. In a taller raster everything beneath the picture must be black.

The pictures alone, as PNG files:

    mkdir -p build
    gcc -std=gnu11 -O2 host.c pic.c -o build/host
    python3 look.py build/host png 112 pic112.png

On the whole simulated machine (Verilator; `sim/kick/README.md`), with the same `pic.c` and `saga.c` in a ROM of our own, and every pixel at the FPGA's picture output compared with the PC's own decoding (`look.py`):

    bash sim/kick/eagatest.sh

`ANYWAY` goes on without a screen unit. It is for an emulator: screens, keys, memory and the way back can be tried there, and every check of the unit then says `WRONG`.
