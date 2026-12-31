# sim/denise_uae: our Denise/Lisa against UAE and real Amigas, dot by dot

FS-UAE runs a test program and writes down the state of the machine at the start of a frame, everything that is written to the chips in that frame, and its picture.
A small simulation of only our Agnus and Denise (`chips.sv`) starts from that state, gets the same writes at the same colour clocks, and draws the frame.  `picture.py`
compares the two pictures dot by dot, in super hires (1664 dots of 35 ns in a line).  Where they differ, a photo of a real Amiga in vAmigaTS decides.
There is no CPU of ours in it, so programs that count CPU clocks can be compared too.  UAE takes about 4 seconds a program, our side less than 2.
The differences found are in `plan/complete/done/G04-denise.md` (or `done/`).  Agnus has its own suite, `sim/agnus_uae`; this one writes its slot record as well.

## Build and run on a fresh Ubuntu 24.04

```
sudo apt update
sudo apt install -y git verilator g++ make python3 python3-xlib python3-numpy python3-pil xserver-xephyr patch wget \
    autoconf automake libtool gettext zip pkg-config libsdl2-dev libglib2.0-dev libopenal-dev libfreetype-dev libxi-dev libpng-dev zlib1g-dev \
    libmpeg2-4-dev libjpeg-dev libglew-dev libxtst-dev
# the assembler
wget http://sun.hasenbraten.de/vasm/release/vasm.tar.gz && tar xf vasm.tar.gz && make -C vasm CPU=m68k SYNTAX=mot
export VASM=$PWD/vasm/vasmm68k_mot
# this repository, and the emulator with both patches: the DMA record, then the state and the picture
git clone --recursive https://github.com/ranzbak/MinimigAGA_TC64.git
git clone https://github.com/FrodeSolheim/fs-uae.git
cd fs-uae && patch -p1 < ../MinimigAGA_TC64/sim/agnus_uae/uae.patch && patch -p1 < ../MinimigAGA_TC64/sim/denise_uae/uae_pic.patch
./bootstrap && ./configure && make -j4 && export UAE=$PWD/fs-uae && cd ..
# the test programs (4 GB)
git clone https://github.com/dirkwhoffmann/vAmigaTS.git
cd MinimigAGA_TC64/sim/denise_uae
./run.sh build                            # half a minute
T=../../../vAmigaTS/Denise/Modes/ham/ham8/ham8.adf
./run.sh uae A1200 $T
./run.sh sim A1200 $T                     # "ham8: 194 dots differ, edges only, ..."
./picture.py build/A1200/ham8 -v -p ham8.png    # the places, and a picture: UAE, ours, the difference
```

The desktop must run X11 or XWayland; the emulator's window is never shown.  Made here on Ubuntu 25.10 with an FS-UAE that carries local changes (UAE 3.3.0); the patches
on the upstream version are not tried.  vAmigaTS is GPL-3.0: nothing of it is in this repository, and must not be.

## Many programs

```
../agnus_uae/list.sh ../../../vAmigaTS/Denise > build/list.txt     # "<machine> <disk>", the machine that has photos
./all.sh both build/list.txt                                      # what UAE has done already is not done again
./all.sh sum build/list.txt                                       # one line each: the picture | Agnus' engines whose slots differ | reads of CLXDAT that differ
```

## Does it see a fault?

`faults.txt` has a planted fault for each part of Denise, and takes each repair of G06 out again, in a copy: `./faults.sh build` (half a minute each), then `./faults.sh run`, after the programs
named in the file have been run.  All 30 are found.

## What the programs do not show

`unit.sv` drives Denise alone: the colours read back by the CPU while the picture stays whole, and sprites directly side by side.  It must say `PASS`:

```
mkdir -p build
verilator --binary -j 2 --timing --x-initial 0 --x-assign 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-STMTDLY --top-module unit \
    --Mdir build/unit unit.sv ../../rtl/minimig/denise*.v ../../rtl/sdram/dpram_inf_generic.v && build/unit/Vunit
```

## Is it really that cause?

`repairs.txt` (same format as `faults.txt`) and `scroll_sketch.py` change a copy so that a found difference goes away: they prove the cause and are no finished repairs.
Those of L1 and L3 to L16 are gone from the file since the repairs are in (G06); `git log` has them.
`FAULT='<file and sed command>' BIN=build/r_name ./run.sh build`, then `BIN=build/r_name OUT=<another folder with links to the .ram .reg .rom .uae .pix files> ./run.sh sim A1200 <disk>`.

## What to know when reading a difference

- "Edges only": on AGA UAE's whole picture lies one super hires dot (35 ns) beside ours, and its window edges and hires dots again one beside that.  Nobody can see it;
  `picture.py` counts what is more than that apart.
- `-a FILE.raw`, the picture of vAmiga next to the test: a third opinion, in hires dots and only the middle of the line.  vAmiga is no reference for AGA.
- `sprcoll8` and `8d` differ from their photos in bit 0 of CLXDAT (8400 and 840a here and in UAE, 8401 and 840b there), see L9 in `plan/complete/in-progress/G06-denise-repairs.md` (or `done/`).
- The programs start from a loader in a ROM of our own.  The photos were made under a real Kickstart, which leaves other values in registers that a program does not set.
- Chip RAM is what it was at the start of the frame before; the CPU's writes in the frame itself come from UAE's record, the blitter
  and the Copper are ours.  What a disk loads is not there.
- `chips.cpp` prints the reads of CLXDAT; a "<--" marks one that is not UAE's.
