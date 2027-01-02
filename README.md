# Twilight: an AGA Amiga with a 68080-compatible CPU

An Amiga in an FPGA: the Minimig AGA chipset with the [AP68080](https://github.com/ranzbak/AP68080), a CPU core
that runs 68040 programs, the 68080's extra instructions and AMMX. It is made for the
[OpenAARS](https://github.com/ranzbak/qmtech_minimig) IO board (KiCad 5, free to use) with a QMTech XC7A100T DDR3
core board, which eBay and AliExpress sell.

**Experimental.** It boots and runs real software on one board. See [Status](#status).

It grew out of [MinimigAGA_TC64](https://github.com/ranzbak/MinimigAGA_TC64), and the whole history came along.
Minimig is made to be a classic Amiga, and the version with a 68040 stays there. Twilight follows the Vampire instead:
a 68080, a new screen, new sound and a 3D engine, which no classic Amiga had. That is why it has a repository of its
own. Original Amiga games and demos should still run: with the new parts unused, the chipset is meant to behave as before.

This project has no relation to the Apollo team and is not endorsed by them. "Apollo",
"Vampire", "SAGA", "Maggie" and "Arne" are used here only to say what a part tries to be compatible with; please
do not ask them about it.

## What you get

- **CPU:** the AP68080 at 113.4 MHz, two instructions per clock, FPU, 64-bit AMMX and, with `AMMX128=1`, 128-bit AMMX, 32 KB instruction and 64 KB data
  cache. **No MMU.** What it has and what it lacks: [the core's README](https://github.com/ranzbak/AP68080).
- **Chipset:** OCS, ECS or AGA, PAL or NTSC. 2 MB of chip RAM, or 8 MB with `CHIP8M=1`.
- **Memory:** 1.5 MB slow RAM, 8 MB Zorro II fast RAM, and Zorro III fast RAM on the SDRAM and on the core board's
  DDR3.
- **Video:** HDMI at 1280x720, 50 or 60 Hz; the Amiga picture scaled with its true pixel shape, or a Picasso96 RTG
  screen.
- **Sound:** Paula, a Toccata-compatible card, floppy drive sounds.
- **Storage:** hard disk images (HDF) and floppy images (ADF) on a FAT32 SD card.
- **Input:** PS/2 keyboard and mouse, two joystick ports.
- **Also:** a battery-backed clock, HRTmon, an on-screen menu (OSD) run by a small RISC-V CPU.

Four parts of our own are built in with a switch. Each imitates a part of a Vampire V4, from public documents and
from programs that run on one; the names are ours, because the hardware is not theirs.

| Switch | Name | Tries to be compatible with | More |
|---|---|---|---|
| `EAGA=1` | EAGA, Extended AGA | the screen and pointer registers of SAGA | [plan/complete/eaga.md](plan/complete/eaga.md) |
| `NATTY=1` | Natty | Arne, 16 channels of 16-bit sound | [doc/natty.md](doc/natty.md) |
| `HONIG=1` | Honig | Maggie, the 3D span engine | [doc/honig.md](doc/honig.md) |
| `NET_A2065=1` | | a Commodore A2065 network card, over a serial line to a PC | [plan/complete/net-contract.md](plan/complete/net-contract.md) |

**Why Twilight?** Apollo is the god of the sun, and vampires come out when it sets. In between is twilight. It is a
friendly nod to the machine that this one learns from.

**Why Honig?** Maggie sounds just like Maggi, the brand of soups. In a Dutch supermarket Maggi shares the shelf with
Honig, another brand of soups. And Honig happens to be the surname of this core's author.

## Status

January 2027, one board (OpenAARS v5 with the older QMTech core board):

- Kickstart 3.1 and Workbench boot from hard disk images; SysInfo, AIBB, RTG, AMMX and 3D demos run.
- The image with all switches on (below) meets timing with 0.01 ns to spare and fills 81 % of the LUTs, 96 % of the
  slices and 95 % of the block RAM. There is hardly any room left: a change can fail to fit.
- **Forced air cooling is required:** a heatsink on the FPGA and a fan that blows on it, before you load this core. It
  works the FPGA much harder than the earlier ones. Without a fan it reached about 68 degrees and programs became unstable.
- Image `i19t` passed its memory test (20 minutes without a wrong word) and the processor check, and ran two long 3D
  demos five times or more each to the end. One program new to this hardware hung once when it closed; cause not known yet.
- **Repaired since `i13a`:** the DDR3's data pins were released too late in some images, which gave wrong pixels and
  stalls. Use an image built from this source or later.
- Programs that need an MMU (Enforcer, MuForce, virtual memory) do not work.
- The other three board pairs of [doc/building.md](doc/building.md#choose-the-board) have never run an image with this
  CPU.

## Quick start: from a clean Linux machine to a booting board

In bash, from the repository root, for Ubuntu and what is made from it. Copy the blocks in order. Every option is
in [doc/building.md](doc/building.md).

> **What was tried.** Steps marked **(run)** were run as printed on 2026-12-31, on Linux Mint 27
> (GHDL 5.0.1, Verilator 5.032). Steps marked **(not run)** were not: they need the network, Vivado or the board.
> Most of them are older commands that worked before; the text says which are new.

### 1. Packages **(not run: they were installed already)**

```bash
sudo apt update
sudo apt install -y git build-essential gcc-multilib curl wget python3 xxd mtools dosfstools fdisk \
    ghdl verilator iverilog tcl
```

GHDL 5 and Verilator 5 are needed for the simulations only. Ubuntu 24.04 brings GHDL 4.1 and Verilator 5.020: not tried.

### 2. The source **(run)**

```bash
git clone --recurse-submodules https://github.com/ranzbak/twilight.git
cd twilight
ls lib/AP68080/rtl/ap68080.sv       # must be there; if not: git submodule update --init
```

There is one submodule, the CPU. The history is large (2,660 commits, about 240 MB); add `--depth 1` if you only want to build.

### 3. The assembler and the RISC-V compiler **(not run: they were installed already)**

vasm (the simulations and the Amiga programs) and the pinned xPack `riscv-none-elf-gcc` 15.2.0-1 (the OSD firmware).
The second goes to `~/opt` and is checked against its sha256.

```bash
mkdir -p ~/src ~/bin
(cd ~/src && wget http://sun.hasenbraten.de/vasm/release/vasm.tar.gz && tar xf vasm.tar.gz \
    && make -C vasm CPU=m68k SYNTAX=mot && cp vasm/vasmm68k_mot ~/bin/)
export PATH=$HOME/bin:$PATH         # also in ~/.profile
bash tools/riscv/fetch-xpack.sh
bash tools/riscv/check-toolchain.sh
```

### 4. Try it without the board **(run)**

The CPU in its wrapper runs small programs on models of the memories. It takes about a minute and needs no Vivado:

```bash
(cd sim/ap080_port && LEGS=honig MUT=0 ./run.sh)     # ends in "=== AP080 PORT BENCH OK"
```

[doc/simulation.md](doc/simulation.md) lists the other benches; `sim/kick` boots a Kickstart.

### 5. Vivado **(not run)**

**Vivado 2023.2** exactly, with Artix-7 support, in `/opt/Xilinx`, from AMD (an account is needed; the free ML Standard
edition covers the XC7A100T). Then its cable drivers and the `libtinfo.so.5` that it wants and Ubuntu no longer has:

```bash
sudo /opt/Xilinx/Vivado/2023.2/data/xicom/cable_drivers/lin64/install_script/install_drivers/install_drivers
sudo apt install -y libtinfo6
mkdir -p ~/lib/tinfo5
ln -sf /lib/x86_64-linux-gnu/libtinfo.so.6 ~/lib/tinfo5/libtinfo.so.5
tools/vivado/viv -version
```

Never give Vivado 2023.2 the option `-stack`: its router crashes. Some `vivado` aliases do.

### 6. The bitstream

Without switches, the plain machine with the AP68080 (this one has not been run from this repository yet):

```bash
IMG=plain KEEP_BIT=1 tools/vivado/image_080.sh
```

Everything on, with the settings of the image that is on the board (`i19t`, built this way):

```bash
IMG=all KEEP_BIT=1 XENV="SDRAM_L2=0 SDRAM_WCOMB=0 HONIG=1 HONIG_COH=1 EAGA=1 EAGA_COH=1 EAGA_CHIP=1 NATTY=1 NATTY_COH=1 CHIP8M=1 \
    CORE_MAP=1 CHIPSET_LUTRAM=1 DDR3_POST=1 DDR3_LINE64=1 DDR3_LINEW=1 STORE_B2B=1 NET_A2065=1 FPU_BANK=2 AMMX128=1 AREA_BLOCKS=2 MAX_BRAM=300 CTRL_SET=8 IMPL_EFFORT=high \
    PLACE_DIRECTIVE=AltSpreadLogic_high OPT_DIRECTIVE=ExploreArea" tools/vivado/image_080.sh
```

About an hour, and one minute more the first time, when it makes `project_1`. The bitstream is
`build/<IMG>/minimig_openaars_top.bit`; without `KEEP_BIT=1` it is deleted. The last lines show the timing: **WNS must not
be negative**, or do not use the image. Another board: put `BOARD=...` of
[doc/building.md](doc/building.md#choose-the-board) into `XENV`.

Vivado's own Generate Bitstream on `project_1` builds something else and incomplete; use the script.

### 7. The OSD firmware and the SD card **(the build: run)**

```bash
make -C fw/ctrl_boot && make -C fw/ctrl
ls -l fw/ctrl/build/RV32OSDB.BIN
```

Copy `RV32OSDB.BIN` to the root of a FAT32 card, with your Kickstart as `KICK.ROM`. Firmware and bitstream belong
together: build both from the same commit, or the boot loader may stop with **FIRMWARE MISMATCH**. What else can be on
the card: [doc/getting-started.md](doc/getting-started.md#preparing-the-sd-card).

HRTmon is not part of this repository: [github.com/wepl/hrtmon](https://github.com/wepl/hrtmon). The image goes on the
card as `HRTMON.ROM`. HRTmon 2.35 takes this CPU for a 68060 once `Set68080` has run, and crashes; the card of the
test board has a 2.39 that was changed for it, which is not published yet.

### 8. Load it over JTAG, until the next power-off **(not run)**

Only programming, not building? The free Vivado Lab Edition or openFPGALoader is enough:
[doc/programming.md](doc/programming.md).

```bash
tools/vivado/viv -mode batch -nolog -nojournal -source tools/vivado/program.tcl \
    -tclargs $PWD/build/all/minimig_openaars_top.bit 2>&1 | grep -E "^===|ERROR"
```

It prints `=== DONE: ... loaded, DONE pin = 1 ===`. **F12** opens the menu. No picture after a JTAG load can just mean
that the board wants a power cycle ([doc/troubleshooting.md](doc/troubleshooting.md)).

### 9. Write it to the flash, for good **(not run)**

Only an image that worked in step 8. `BOARD` picks the flash chip; empty is the older core board:

```bash
BOARD= tools/vivado/viv -mode batch -nolog -nojournal -source tools/vivado/flash.tcl \
    -tclargs $PWD/build/all/minimig_openaars_top.bit 2>&1 | grep -E "^===|ERROR"
```

It ends in `=== FLASHED and verified ... ===`. Power-cycle the board once to check.

### 10. Workbench

[doc/workbench-setup.md](doc/workbench-setup.md): the 68040.library, the RTG screen, sound, and `Set68080`, by which
programs find the 68080.

## Documentation

| Document | For | What's in it |
|---|---|---|
| [doc/getting-started.md](doc/getting-started.md) | users | SD card, first boot, OSD keys and menus |
| [doc/programming.md](doc/programming.md) | users | programming a ready-made package, without the full Vivado |
| [doc/workbench-setup.md](doc/workbench-setup.md) | users | Workbench HDF, libraries, RTG, sound, clock, fast RAM |
| [doc/troubleshooting.md](doc/troubleshooting.md) | users | symptom, cause, fix |
| [doc/hardware.md](doc/hardware.md) | everyone | the emulated machine and its memory map |
| [doc/building.md](doc/building.md) | developers | bitstream and firmware builds, every switch, JTAG, flash |
| [doc/simulation.md](doc/simulation.md) | developers | the benches and how to run them |
| [doc/build-program-test.md](doc/build-program-test.md) | developers | looking into the running machine with the logic analyser |
| [doc/references.md](doc/references.md) | developers | documents by others, and where they came from |

`plan/` and `findings/` are the working notes of the project, the older ones about the 68040.

## No warranty

This is experimental hardware description and firmware, provided as is,
without warranty of any kind. You use it at your own risk, including the risk
to your hardware and your data. See the license below and [LICENSE](LICENSE).

### Foreword

[minimig](http://en.wikipedia.org/wiki/Minimig) (short for Mini Amiga) is an open source re-implementation of an Amiga using a field-programmable gate array (FPGA). Original minimig author is Dennis van Weeren.

[Amiga](http://en.wikipedia.org/wiki/Amiga_500) was an amazing personal computer, announced around 1984, which - at the time - far surpassed any other personal computer on the market, with advanced graphic & sound capabilities, not to mention its great OS with preemptive multitasking capabilities.

This minimig variant has been upgraded with [AGA chipset](http://en.wikipedia.org/wiki/Amiga_Advanced_Graphics_Architecture) capabilites, which allows it to emulate the latest Amiga models ([Amiga 1200](http://en.wikipedia.org/wiki/Amiga_1200), [Amiga 4000](http://en.wikipedia.org/wiki/Amiga_4000) and (partially) [Amiga CD32](http://en.wikipedia.org/wiki/Amiga_CD32)). Ofcourse it also supports previous OCS/ECS Amigas like [Amiga 500](http://en.wikipedia.org/wiki/Amiga_500), [Amiga 600](http://en.wikipedia.org/wiki/Amiga_600) etc.

## Links & more info

Rok Krajnc's page [somuch.guru](http://somuch.guru/).

Further info about minimig can be found on the [Minimig Discussion Forum](http://www.minimig.net/).

The Turbo Chameleon 64 - [Individual Computers](http://wiki.icomp.de/wiki/Chameleon)

MiST board support & other cores on the [MiST Project Page](https://github.com/mist-devel/mist-board/wiki)

## Credits

This project contains code written by:

- Jakub Bednarski
- Sascha Boing
- Tobias Gubener
- Till Harbaum
- Rok Krajnc
- Alastair M. Robinson
- Gyorgy Szombathelyi
- Dennis van Weeren

All code is copyright © 2005 - 2020 and the property of its respective authors.

### The CPU core

The CPU is the [AP68080](https://github.com/ranzbak/AP68080) (submodule `lib/AP68080`) by Paul Honig. Its
arithmetic units, the base of its FPU and AMMX units, its decoder tables and its microcode come from
**Adam Polkosnik**'s GPL-licensed AP68040; [doc/ORIGIN.md](https://github.com/ranzbak/AP68080/blob/main/doc/ORIGIN.md)
in the core's repository has the details.

### The OSD's CPU

[VexRiscv](https://github.com/SpinalHDL/VexRiscv), MIT licence: [rtl/host/vexriscv/LICENSE](rtl/host/vexriscv/LICENSE).

## License

This program is free software: you can redistribute it and/or modify
it under the terms of the GNU General Public License as published by
the Free Software Foundation, either version 3 of the License, or
(at your option) any later version.

This program is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
GNU General Public License for more details.

You should have received a copy of the GNU General Public License
along with this program. If not, see <http://www.gnu.org/licenses/>.

Some parts have a licence of their own, next to them: VexRiscv (MIT, `rtl/host/vexriscv/LICENSE`), the Picasso96 driver
(LGPL 2.1, `amiga_sw/rtg/LICENSE`) and `rtl/soc/gen_reset.vhd` (LGPL 3, `rtl/soc/gen_reset.LICENSE`).

## Sources

This sourcecode is based on Rok's previous project ([minimig-de1](https://github.com/rkrajnc/minimig-de1)), and it continues from there. It was split into a new project to allow changes that would never fit in the FPGA on the DE1 board.

Original minimig sources from Dennis van Weeren with updates by Jakub Bednarski are published on [Google Code](http://code.google.com/p/minimig/).

Some minimig updates are published on the [Minimig Discussion Forum](http://www.minimig.net/), done by Sascha Boing.

ARM firmware updates and minimig-tc64 port changes by Christian Vogelsang ([minimig_tc64](https://github.com/cnvogelg/minimig_tc64)) and A.M. Robinson ([minimig_tc64](https://github.com/robinsonb5/minimig_tc64)).

MiST board & firmware by Till Harbaum ([MiST](https://code.google.com/p/mist-board/)).

TG68K.C core by Tobias Gubener.
