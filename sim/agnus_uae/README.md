# sim/agnus_uae: our Agnus against UAE and real Amigas, DMA slot by DMA slot

The same test program runs on FS-UAE and on this core's whole chipset in simulation (`sim/kick`). Both write down what every DMA slot of a frame did: line, colour
clock, owner, register, address, data. `compare.py` says for each engine whether that is the same. Where it is not, the photos of real Amigas in vAmigaTS decide.
The differences found are in `plan/complete/done/G01-agnus-suite.md`. For "did a change alter anything", use `sim/agnus_ab`: it is faster and compares all.

## Build and run on a fresh Ubuntu 24.04

```
sudo apt update
sudo apt install -y git verilator ghdl g++ make python3 python3-xlib xserver-xephyr imagemagick patch \
    autoconf automake libtool gettext zip pkg-config libsdl2-dev libglib2.0-dev libopenal-dev libfreetype-dev libxi-dev libpng-dev zlib1g-dev \
    iverilog libmpeg2-4-dev libjpeg-dev libglew-dev libxtst-dev
# the assembler
wget http://sun.hasenbraten.de/vasm/release/vasm.tar.gz && tar xf vasm.tar.gz && make -C vasm CPU=m68k SYNTAX=mot
export VASM=$PWD/vasm/vasmm68k_mot
# this repository, and the emulator with the patch that writes the DMA record
git clone --recursive https://github.com/ranzbak/MinimigAGA_TC64.git
git clone https://github.com/FrodeSolheim/fs-uae.git
cd fs-uae && patch -p1 < ../MinimigAGA_TC64/sim/agnus_uae/uae.patch && ./bootstrap && ./configure && make -j4 && export UAE=$PWD/fs-uae && cd ..
# the test programs (4 GB)
git clone https://github.com/dirkwhoffmann/vAmigaTS.git
cd MinimigAGA_TC64/sim/agnus_uae
./run.sh build
T=../../../vAmigaTS/Agnus/Copper/Wait/copwait1/copwait1.adf
./run.sh uae A500+ $T                    # "copwait1: ok" and build/A500+/copwait1.uae, in seconds
./run.sh sim A500+ $T                    # build/A500+/copwait1.our and the comparison, one to four minutes
```

The desktop must run X11 or XWayland; the emulator's window is inside one that is never shown. Made here on Ubuntu 25.10 with an FS-UAE that carries local changes
(UAE 3.3.0); the patch on the upstream version is not tried. vAmigaTS is GPL-3.0: nothing of it is in this repository, and must not be.

`./list.sh <folder>` prints `<machine> <disk>` for every test in a folder of vAmigaTS: the machine it has photos of.
`./all.sh <list>` runs such a list, `./all.sh sum <list>` prints one line for each program that is done.
`V=-v ./run.sh sim ...` or `./compare.py -v <a.uae> <a.our>` lists the slots that differ.

## How it works

- `loader.s` is a 512 KB ROM: chip RAM on, the chipset as Kickstart leaves it for an empty screen, a vertical blank interrupt, the few library calls that
  the tests' start-up code makes, then a jump to the program at $70000. `mkrom.py` puts the program of a test disk behind it. Both sides run the same image.
- UAE: `uae.patch` writes its own record of the DMA slots (`record_dma`) for frames 100 to 103, and every blitter slot from the start on.
- Here: `tap.sv`, bound into `agnus.v`, writes the same lines, from the first frame with the program's own Copper list until two pairs of frames are alike.
  Agnus's horizontal counter is 5 colour clocks ahead of UAE's; the tap takes that off.
- The CPU's slots are not compared. `run.sh uae` runs each program with a 68000 and with a 68020; when the other engines' slots change with it, the program counts CPU
  clocks. Our CPU is another one again, so such a program says nothing here: `run.sh` prints `cpu`, leave it out.
- Verdicts: `same` in every slot; `moved`: the same work in the same order, some of it in other slots; `DIFFERS`.
- Not compared: the refresh's addresses, sprite addresses when nobody sets the pointers, a skipped MOVE's register, the slot $E0 that the Copper keeps without using.

## The beam as the CPU reads it

Programs that read VPOSR and VHPOSR with the CPU are not in the comparison above. `vhposr.sv` checks these two registers in every colour clock of 695 lines against
the rule in the source of UAE and WinUAE (seconds; it says `PASS`; without either of the MiSTer fixes 1.13 and 1.14 it says `FAIL`):

```
iverilog -g2012 -o build/vhposr vhposr.sv ../../rtl/minimig/agnus_beamcounter.v && vvp build/vhposr
```

## The repairs of 2026-12-31

`repairs.sv` runs the whole Agnus alone and checks what the photos show for D1, D4, D5 and D6 of the list, and what the two demos need that brought the old lines in
(Contraz "Domination" on a 68000: a read of BLTCON1 between BLTBDAT and the blit, and inside a blit, which our 68040 and 68080 do not do for CLR.W; Sanity's "Roots 2.0": DDFSTRT = DDFSTOP = $28 in every line). It says `PASS`, or `FAIL` with each
wrong value. Two minutes, nearly all of it the build:

```
verilator --binary -j 4 --x-initial 0 --x-assign 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-STMTDLY --top-module repairs --Mdir build/repairs \
    ../agnus_ab/ab.vlt repairs.sv ../../rtl/minimig/agnus*.v && build/repairs/Vrepairs
```

## 8 MB of chip RAM

`./chip8m.sh` needs no vAmigaTS. `chip8m.s` makes 16 blits (copies, windows with masks, descending, negative and the largest modulos, fill, lines) from and to each 2 MB block and over
$200000, $400000, $600000 and the end at $800000, which is 0 again. Then a picture whose Copper lists, five bitplanes, sprites, four sounds and one large blit a frame lie there too. UAE runs it with 8 MB,
the simulation with `CHIP8M=1` and the option on. The same program below 2 MB is the control: a slot that differs there too has nothing to do with the 8 MB. The disk is not in it; its pointer is
checked in `sim/agnus_ab`.

Bitplanes, sprites, Copper and all blits are the same as in UAE. The sound differs, and in the control in the same way: where the Copper stops and starts a channel in every frame, ours is one word
further than UAE. `cmp` therefore also compares our two records with each other, slot by slot: above 2 MB everything, the sound too, has to happen in the same slots at the same distance from the border.
`FAULT` plants a fault as in the next section.

## A fault is seen

`FAULT='<file> <sed command>' KICK=build/kick_fault ./run.sh build`, then `KICK=build/kick_fault ./run.sh sim ...`. Six were planted; four were found by the program tried:

| Fault | Program | Found |
|---|---|---|
| bitplane order, bit 2 of the plane number | fmode01 | bpl DIFFERS |
| the Copper does not see that a bitplane has the slot | copwait7 (5 planes) | cop DIFFERS |
| the same | copwait5 (4 planes) | no: 4 low-resolution planes never want a Copper slot |
| DIWSTOP bit 8 is not made from bit 7 | copwait1 | bpl DIFFERS |
| the same | diwv5 | no: its DIWSTOP has bit 7 set |
| fill carry in | fill3 | blt DIFFERS |

## Limits

- Denise is not compared. Slots, registers, addresses and data say what Agnus did, not what the screen shows.
- One mode of memory: chip RAM as in the image, no fast RAM, turbo off.
- UAE is not always right, and vAmiga's own pictures (`.raw`, `.tiff`) are another emulator's. A photo wins.
