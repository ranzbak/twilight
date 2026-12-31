# sim/paula_uae: our Paula, CIAs and ports inside UAE, against UAE and real Amigas

FS-UAE runs a test disk twice on an A500 (68000, 1 MB, Kickstart 1.3): once by itself, and once with **our own RTL** in the place of its Paula and its two CIAs. `chips.sv`
wires `paula.v`, `ciaa.v`, `ciab.v`, `userio.v` and `agnus_beamcounter.v` as `minimig.v` does; Verilator makes a shared object of it, and `uae.patch` lets UAE send it every
register access in the same colour clock, ask it what the CPU reads, take its audio DMA requests and its interrupt level. The 68000, Agnus, the memory and the disks stay UAE's.
So programs that count 68000 clocks work too, and the picture is the one that an A500 with our chips would show: it can be laid beside the photos of real Amigas in vAmigaTS.
The differences found are in `plan/complete/in-progress/G05-paula-cia.md`. The method for Agnus is in `sim/agnus_uae`.

## Build and run on a fresh Ubuntu 24.04

First everything of `sim/agnus_uae/README.md` (packages, vasm, this repository, FS-UAE with that patch, vAmigaTS); a Kickstart 1.3 image of your own in `$ROM`. Then:

```
sudo apt install -y python3-numpy python3-pil
cd fs-uae && patch -p1 < ../MinimigAGA_TC64/sim/paula_uae/uae.patch && cp ../MinimigAGA_TC64/sim/paula_uae/chips.h src/include/ && make -j4 && export UAE=$PWD/fs-uae && cd ..
cd MinimigAGA_TC64/sim/paula_uae
./chips.sh                                                            # build/chips.so
T=../../../vAmigaTS
./run.sh $T/Paula/Audio/timing/audtim1/audtim1.adf                    # half a minute: build/uae/audtim1.{ppm,log} and build/chips/audtim1.{ppm,log}
./compare.py $T/Paula/Audio/timing uae chips -p build/pictures        # lines that differ, and the pictures beside vAmiga's and a photo
./all.sh $T Paula/Audio CIA/TOD                                       # whole folders
```

- The log (`uae.patch`, `g05_log`) has a line for every change: frame since the program's start, line, colour clock, what, number, value. `I` INTREQ, `L` interrupt level,
  `S` a channel's sample, `R` and `W` the CPU's custom registers, `r` and `w` the CIAs' (number: CIA and register), `H` and `V` the TOD inputs, `T` the serial output.
- `own.sh <name>` makes a disk of a program of our own (`restart.s`, `loops.s`); `volume.sv` checks the mixer in seconds.
- `FAULT='<file> <sed command>' ./chips.sh <name>`, then `SET=<name> ONLY=chips ./run.sh ...`: the same with a fault planted in a copy.
- The simulation starts with the program (the first register access from $7xxxx); what Kickstart had written to the CIAs and Paula is given to it then.

## Limits

- The drives are UAE's: `paula_floppy.v` is a stub that passes the block and sync interrupts on. DSKBYTR is not compared.
- No keyboard, no serial input, no paddles.
- UAE 3.3 is not exact in the CIAs: `uae.patch` also repairs its E clock, which moved with every access. vAmiga's picture is another emulator's. A photo wins.
