# Building

How to build the bitstream and the OSD firmware, and get them onto the board.
How to look into the running machine with the logic analyser: [build-program-test.md](build-program-test.md).

Everything here is for Linux (the commands were written on Ubuntu) and the
QMTech XC7A100T build only.

## 1. Tools

| Tool                                                     | Version                                                          | For                                               |
| -------------------------------------------------------- | ---------------------------------------------------------------- | ------------------------------------------------- |
| Vivado                                                   | **2023.2** (the project file is 2023.2)                          | synthesis, implementation, JTAG, flash, xsim      |
| git                                                      | any recent                                                       | the repository and its submodules                 |
| xPack `riscv-none-elf-gcc`                               | **15.2.0-1** (pinned, installed by `tools/riscv/fetch-xpack.sh`) | the OSD firmware and its boot loader              |
| gcc, gcc-multilib, make, curl, mtools, dosfstools, fdisk |                                                                  | the firmware's host tests and test card images    |
| `vasmm68k_mot`                                           | vasm, Motorola syntax                                            | 68k snippets in the firmware and the benches      |
| `xxd`                                                    |                                                                  | firmware build                                    |
| Icarus Verilog                                           | 12                                                               | most simulations ([simulation.md](simulation.md)) |
| python3                                                  | 3.x                                                              | decoders and bench helpers                        |

### Vivado 2023.2 on current Ubuntu

Vivado 2023.2 wants `libtinfo.so.5`, which Ubuntu no longer ships. Make a
directory that holds only a `.so.5` link, once:

```bash
mkdir -p ~/lib/tinfo5
ln -s /lib/x86_64-linux-gnu/libtinfo.so.6 ~/lib/tinfo5/libtinfo.so.5
```

Then run Vivado with that directory on `LD_LIBRARY_PATH`, per command, and
check it starts:

```bash
env LD_LIBRARY_PATH=$HOME/lib/tinfo5 LC_ALL=C LANG=C \
    /opt/Xilinx/Vivado/2023.2/bin/vivado -version
```

- Never put a whole library directory from a snap on `LD_LIBRARY_PATH`: it
  carries an old libc and breaks every other program in that shell.
- Don't pass `-stack` to Vivado 2023.2 (the router crashes). Some shell
  aliases add it; call the binary by its full path.
- `LC_ALL=C` avoids a locale error when synthesis runs next to a simulation.
- In zsh, `V="vivado -mode batch"; $V ...` runs nothing (zsh doesn't split
  words). Use `tools/vivado/viv` (Vivado with the shim, as above) or bash.

For the JTAG cable, install Vivado's cable drivers (udev rules) once:

```bash
sudo /opt/Xilinx/Vivado/2023.2/data/xicom/cable_drivers/lin64/install_script/install_drivers/install_drivers
```

## 2. Getting the source

```bash
git clone --recurse-submodules https://github.com/ranzbak/twilight.git
cd twilight
```

In an existing clone, `git submodule update --init` does the same. There is one submodule, `lib/AP68080`: the CPU
core. Its address is HTTPS, so no SSH key is needed. (The repository is prepared but not published yet; the clone
has not been tried.)

## 3. Building the bitstream

The build is always `tools/vivado/build_ap040.tcl`, from the command line or
from the Vivado GUI. The Vivado project `project_1/` holds only the base
design: the script adds the CPU core, the DDR3 fast RAM, the IP cores, the
CPU, DDR3 and board constraints and the generics for its run, and takes them
out again at the end. So **Generate Bitstream on `project_1` alone does not
build this design**; run the script (the GUI way is below). The runs use the
constraint fileset `XC7A100T`, not `constrs_1`.

### Once: create the project

`project_1/` is not in git. Create it from `rebuild.tcl`, from the repository
root (`rebuild.sh` finds Vivado and adds the `libtinfo.so.5` shim of section 1
by itself):

```bash
./rebuild.sh
```

It stops if `project_1/` already exists; move the old one aside
(`mv project_1 project_1.old`) to recreate it. `tools/vivado/image_080.sh` (below) does this by itself when there is no
`project_1`; `tools/vivado/image_080.sh prep` does only this.

### Choose the board

The `BOARD` environment variable picks the core board and the IO board. Two
QMTech XC7A100T core boards (`xc7a100tfgg676-2`) fit both OpenAARS IO boards.
Their header pins reach different FPGA balls, so an image for one core board
does not run on the other. Tell the core boards apart by the silkscreen (photos
from QMTech's hardware manuals):

| The older core board                                                                       | The V01 core board (schematic V01, 2021-01-09)                                                                            |
| ------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------- |
| ![The older QMTech core board](images/qmtech-core-older.jpg)                               | ![The QMTech V01 core board](images/qmtech-core-v01.jpg)                                                                  |
| "Artix-7 XC7A100T Core Board"; header U4 at the top, U2 at the bottom; buttons at top left | "Artix-7 XC7A100T_200T Core Board"; header U2 at the top, U4 at the bottom; buttons at bottom right; four LEDs at the top |

| `BOARD`              | Core board | IO board    | Configuration flash (Vivado part)                  | Status                      |
| -------------------- | ---------- | ----------- | -------------------------------------------------- | --------------------------- |
| unset (or `qmtech`)  | older      | OpenAARS v5 | Micron MT25QL128, 16 MB (`mt25ql128-spi-x1_x2_x4`) | the image on the board      |
| `qmtech-aars-v4`     | older      | OpenAARS v4 | MT25QL128, 16 MB                                   | not yet tried on a board    |
| `qmtech-v01`         | V01        | OpenAARS v5 | Micron N25Q064A, 8 MB (`n25q64-3.3v-spi-x1_x2_x4`) | not yet tried on a board    |
| `qmtech-v01-aars-v4` | V01        | OpenAARS v4 | N25Q064A, 8 MB                                     | ran with the 68040, 12-13   |

The v4 builds are for the IO board with silkscreen "V4.0" (the 2022 V4.1 moved
the buttons and the card detect): no RTC, the floppy port is unused, and there
is one UART, the control console on the CP2102N (no Amiga `SER:`). The SDRAM
clock runs at -144 degrees on v4 (the v4 board's own value), -121.5 on v5.

The status is that of the 68040 images: with the AP68080 only the first pair has been built and run.

Both flash parts are confirmed on the boards. If your board differs, read the marking on the 8-pin flash
chip next to the FPGA and pick that part in Vivado.

The pins of the boards not yet tried come from the proven ones: each core-board
header pin moved to the other core's ball on the same IO-board pad (the older
core's map from the v5 KiCad core symbol, the V01 map from its schematic's
header table as printed). Mapped back, the proven V01 + v4 pins give the older
core's v5 SDRAM pins exactly.

A board other than the default takes the constraint files of its directory
(`fpga/openaars/aars_v4.0/xc7a100t/`,
`fpga/openaars/aars_v5.0/xc7a100t_v01/` or
`fpga/openaars/aars_v4.0/xc7a100t_v01/`) in place of the same-named files in
`fpga/openaars/aars_v5.0/xc7a100t/`, for that run only. Any other value stops
the build before the project is touched. The build log names the files it
used:

```bash
grep "^build_ap040.tcl: board" build/$N.log     # no line: the default board
```

### From the command line

`tools/vivado/image_080.sh` makes the whole image: it creates `project_1` when there is none, runs `build_ap040.tcl` with
`DDR3_L2=0 AREA_BLOCKS=1`, collects the reports and checks that the CPU's units were synthesised as planned.
`XENV` gives it more switches, `IMG` the name of the output directory under `build/`. With `KEEP_BIT=1` it keeps the
bitstream; without, it deletes it, so that a trial build cannot end up on the board by accident.

The image on the board since 2026-12-31 (`i4a`), with every part of our own built in:

```bash
IMG=all KEEP_BIT=1 XENV="SDRAM_L2=0 SDRAM_WCOMB=0 HONIG=1 HONIG_COH=1 EAGA=1 EAGA_COH=1 NATTY=1 CHIP8M=1 \
    NET_A2065=1 FPU_BANK=2 MAX_BRAM=300 CTRL_SET=8 IMPL_EFFORT=high \
    PLACE_DIRECTIVE=ExtraNetDelay_high OPT_DIRECTIVE=ExploreArea" tools/vivado/image_080.sh
```

It took about 35 minutes: 12 for the synthesis, 20 for placement and routing. Result: WNS +0.120 ns, 50,141 LUTs
(79 %), 15,170 slices (95.7 %), 127.5 of 135 block RAM tiles. An image for another board has `BOARD=...` in `XENV`.

The project that `rebuild.sh` makes has Vivado's default directives for placement and routing; with
`IMPL_EFFORT=high` the script sets its own. Without `IMPL_EFFORT=high`, expect a result that is worse than that of the
older, hand-made project.

`build_ap040.tcl` can also be run directly (its name is from the 68040; it builds the AP68080):

```bash
N=my_build                       # output directory under build/
mkdir -p build
BOARD= AREA_BLOCKS=1 DDR3_L2=0 IMPL_EFFORT=high nice -n 19 tools/vivado/viv -mode batch -nolog -nojournal \
    -source tools/vivado/build_ap040.tcl \
    -tclargs $PWD/build/$N 0 $PWD 1 10 1024 > build/$N.log 2>&1
grep -q "=== ALL DONE ===" build/$N.log && echo BUILD OK || grep "^ERROR" build/$N.log
```

**Arguments** of `build_ap040.tcl`, in order:

| # | Value above | Meaning |
|---|---|---|
| 1 | `$PWD/build/$N` | where the bitstream and reports go |
| 2 | `0` | `1` adds the debug ILAs |
| 3 | `$PWD` | the source tree to build |
| 4 | `1` | a switch of the 68040; leave it |
| 5 | `10` | CPU clock divider: the AP68080 runs on the system clock, 113.4375 MHz. Nothing else is accepted |
| 6 | `1024` | CPU ILA depth (default 4096); use 1024 whenever argument 2 is `1` |

**Environment switches** (in `XENV` for `image_080.sh`). A switch that is not set is off, unless the table says otherwise:

| Variable | Effect |
|---|---|
| `HONIG=1`, `HONIG_COH=1`, `CORE_MAP=1` | the 3D span engine ([honig.md](honig.md)); its writes go to the CPU's data cache as well; only the 64 KB blocks that it uses are written through |
| `EAGA=1`, `EAGA_COH=1` | the SAGA-compatible screen registers; the CPU's cache knows of the screen's reads |
| `NATTY=1`, `NATTY_COH=1` | the 16-channel sound unit ([natty.md](natty.md)), needs `HONIG`; it plays from Fast RAM without a cache flush by the program |
| `CHIP8M=1` | 8 MB of chip RAM as a choice in the OSD |
| `NET_A2065=1` | the network card |
| `FPU_BANK=2` | FP8 to FP31 and three operands (`maggie.library` 5.0 needs it); 0 is the default |
| `SDRAM_L2=0`, `SDRAM_WCOMB=0` | no second-level cache and no write combining in the SDRAM controller: saves room; the CPU's own caches do the work |
| `DDR3_L2=0` | no second-level cache in front of the DDR3 fast RAM |
| `DDR3_POST=1` | with `DDR3_L2=0`: the CPU's stores to the DDR3 (fast RAM and the RTG card) are answered at once and written in blocks of 16 bytes; about 15 LUTs more |
| `DDR3_LINE64=1` | with `DDR3_L2=0` and a core that has `LONG_LINE`: the CPU reads a cache line of 64 bytes from the DDR3 with one request, not four |
| `DDR3_LINEW=1` | with `DDR3_L2=0` and a core that has `LINE_WB`: the dirty 16-byte blocks of a cache line that leaves go to the DDR3 in one job, not as four stores each |
| `STORE_B2B=1` | with a core that has `STORE_B2B`: its bus unit takes the next store while it ends one; a store to the DDR3 takes 6 clocks instead of 8 (with `DDR3_POST=1`) |
| `AREA_BLOCKS=1` | the units of `fpga/openaars/aars_v5.0/xc7a100t/area_blocks.xdc` synthesised for area |
| `MAX_BRAM=<n>`, `CTRL_SET=<n>` | limits for the synthesis: block RAMs, and the fan-out below which a control signal becomes logic |
| `SYNTH_DIRECTIVE`, `OPT_DIRECTIVE`, `PLACE_DIRECTIVE` | Vivado's directives for these steps |
| `IMPL_EFFORT=high` | stronger placement and routing for this run |
| `STOP_AFTER_ROUTE=1` | stop before writing a bitstream (timing experiments) |
| `RV_DEBUG=1` | the LAB bitstream: the OSD's CPU with its RISC-V debug module. Never hand it out |
| `SDC_ILA=1`, `SDC_ILA_DEPTH=<n>` | the SD card path's ILA and its depth (2048) |
| `FASTRAM_ILA=0` | with ILAs on, keep only the CPU's (both don't fit in block RAM) |
| `BOARD=...` | the board, see above |

The head of `tools/vivado/build_ap040.tcl` and the comments in it say more.

### From the Vivado GUI

The GUI runs the same script, so the result is the same bitstream. Two ways:

**Start the GUI with the build.** From the repository root, in bash:

```bash
N=my_build
BOARD=                           # or qmtech-aars-v4, qmtech-v01, qmtech-v01-aars-v4
mkdir -p build
env LD_LIBRARY_PATH=$HOME/lib/tinfo5 LC_ALL=C LANG=C BOARD=$BOARD \
    /opt/Xilinx/Vivado/2023.2/bin/vivado -mode gui -log build/$N.log -nojournal \
    -source tools/vivado/build_ap040.tcl \
    -tclargs $PWD/build/$N 0 $PWD 1 10 1024
```

The GUI opens `project_1`, synthesises and implements (the Design Runs tab
shows the progress; the Tcl Console is busy until the end) and finishes with
`=== ALL DONE ===` in the Tcl Console and the implemented design open.

**From the Tcl Console of a running Vivado.** Start Vivado with the same
environment (`env LD_LIBRARY_PATH=$HOME/lib/tinfo5 LC_ALL=C LANG=C /opt/Xilinx/Vivado/2023.2/bin/vivado`). The script opens `project_1` itself,
so no project may be open: on the Welcome page, or after **File → Project →
Close**. Then, in the Tcl Console (`/path/to/twilight` is your clone):

```tcl
cd /path/to/twilight
set N my_build
set ::env(BOARD) qmtech-v01        ;# the default board: unset -nocomplain ::env(BOARD)
set argv [list [pwd]/build/$N 0 [pwd] 1 10 1024]
source -notrace tools/vivado/build_ap040.tcl
```

`::env(...)` stays set for the rest of the Vivado session: unset `BOARD` (and
any other switch you set) before the next build, and close the project
before sourcing the script again.

**Afterwards, in either case:**

- The bitstream and the reports are in `build/$N/`, as from the command line.
  While the implemented design is open, **Reports → Timing → Report Timing
  Summary** and the other reports can be run on it interactively.
- **Don't use Run Synthesis, Run Implementation or Generate Bitstream** in the
  Flow Navigator. The script has put the project back to its base state
  (generics cleared, the CPU core's sources disabled, the board's constraint
  files removed), so those build a different, wrong design. Build again with
  the script.
- To look at the routed design later, open its checkpoint without the
  project: **File → Checkpoint → Open**,
  `project_1/project_1.runs/impl_1/minimig_openaars_top_postroute_physopt.dcp`.
  That is the final design, the one the bitstream is written from: the script
  turns on post-route physical optimisation, so `..._routed.dcp` is the step
  before it. The next build overwrites both.
- Loading the bitstream: section 4, or the Hardware Manager.

### When a build dies halfway

A build that stops before `=== ALL DONE ===` (an error, Ctrl-C, a crash)
doesn't restore the project. The next build sets the generics and the CPU
sources itself, but not the board files: after a `BOARD=qmtech-v01...` run
dies, its constraint files stay in the `XC7A100T` fileset and their
`aars_v5.0/xc7a100t` namesakes stay disabled, and a later default build
quietly uses them (a rerun for the same board doesn't help either: it ends
with the namesakes still disabled). So after a board build dies, fix the
project before the next build.

The sure fix is a new project: `mv project_1 project_1.old && ./rebuild.sh`.
In place, with no build running (Tcl Console, or `vivado -mode tcl`, from the
repository root):

```tcl
open_project project_1/project_1.xpr
foreach f [get_files -quiet -of_objects [get_filesets XC7A100T] */xc7a100t_v01/*] {
    remove_files -fileset XC7A100T $f
}
foreach f [get_files -quiet -of_objects [get_filesets XC7A100T] */aars_v5.0/xc7a100t/*.xdc] {
    set_property IS_ENABLED true $f
}
close_project
```

Notes:

- Builds use `project_1/` inside the tree, so two builds in one tree collide,
  and a GUI with `project_1` open must not run next to a command-line build.
  For a second build, use a second worktree (`git worktree add`) with its own `project_1`.
- The boot loader's ROM, `fw/ctrl_boot/OSDBoot_rv_ROM.vhd`, goes into the
  bitstream. It is committed together with its sources and
  `make -C fw/ctrl_boot` rebuilds it byte for byte (section 6).

### Checking timing

```bash
grep -A 8 "WNS(ns)" build/$N/timing_summary.rpt | sed -n 1,3p
```

`image_080.sh` prints these lines at its end. **WNS must be 0 or more** (and WHS, the hold slack): an image that misses
timing may boot and then fail in ways that look like bugs. The paths that fail are in `build/$N/failing.rpt`.

## 4. Loading the bitstream over JTAG

Temporary: it lasts until the board is powered off. Connect the JTAG cable,
then:

```bash
env LD_LIBRARY_PATH=$HOME/lib/tinfo5 LC_ALL=C LANG=C \
    /opt/Xilinx/Vivado/2023.2/bin/vivado -mode batch -nolog -nojournal \
    -source tools/vivado/program.tcl \
    -tclargs $PWD/build/$N/minimig_openaars_top.bit 2>&1 | grep -E "^===|ERROR"
```

It prints `=== DONE: ...minimig_openaars_top.bit loaded, DONE pin = 1 ===`.
Only one Vivado session may use the cable at a time: close the GUI's Hardware
Manager first.

In the GUI: Flow Navigator (or the Welcome page) → **Open Hardware Manager** →
**Open Target** → **Auto Connect**, then **Program Device** → `xc7a100t_0`,
Bitstream file `build/$N/minimig_openaars_top.bit`, Debug probes file empty
(or the `.ltx` next to the bitstream for an ILA build) → **Program**.

After a JTAG load: no HDMI picture can just mean the board needs a power cycle,
and RTG should only be judged after a cold start. See
[troubleshooting.md](troubleshooting.md).

## 5. Writing the flash (permanent)

The image goes into the core board's flash for good from the command line or
from the Vivado GUI's Hardware Manager, below. Only flash an image that has
worked when loaded over JTAG.

The constraints set the configuration to 4-bit SPI (`SPI_BUSWIDTH 4`) at
3.3 V (`fpga/openaars/aars_v5.0/xc7a100t/generic.xdc`); they don't name the
flash chip. When in doubt, read its marking on your board. The parts, with their names in
Vivado 2023.2's flash list (`data/xicom/xicom_cfgmem_part_table.csv`):

| Core board                                                    | Flash                | Vivado part                                              | Size  |
| ------------------------------------------------------------- | -------------------- | -------------------------------------------------------- | ----- |
| the older QMTech XC7A100T (default `BOARD`, `qmtech-aars-v4`) | Micron **MT25QL128** | `mt25ql128-spi-x1_x2_x4` (also listed as `n25q128-3.3v`) | 16 MB |
| V01 (`BOARD=qmtech-v01`, `qmtech-v01-aars-v4`)                | Micron **N25Q064A**  | `n25q64-3.3v-spi-x1_x2_x4`                               | 8 MB  |

1. **Tools → Generate Memory Configuration File**: format MCS, memory part the
   board's flash (table above), interface SPIx4, load the `.bit` at address
   `0x00000000`, write for example `build/$N/minimig_openaars_top.mcs`.
1. **Open Hardware Manager → Open Target → Auto Connect.**
1. Right-click the `xc7a100t_0` device → **Add Configuration Memory Device** →
   the same part.
1. **Program Configuration Memory Device** with the `.mcs`, with Erase,
   Program and Verify ticked.
1. When it reports success, power-cycle the board and check it boots the new
   image.

**From the command line**, with `BOARD` set as for the build (the script
takes the part and size from the table above):

```bash
BOARD=$BOARD tools/vivado/viv -mode batch -nolog -nojournal -source tools/vivado/flash.tcl \
    -tclargs $PWD/build/$N/minimig_openaars_top.bit \
    2>&1 | tee build/flash.log | grep -E "^===|ERROR"
```

It prints the part it uses and ends with `=== FLASHED and verified ... ===`.
For a board with another flash chip, pass its Vivado part and size in MB after
the bitstream. `tools/vivado/flash.tcl` runs `write_cfgmem` (`-size` 16 or 8, `-interface SPIx4`, the `.bit` at
`0x00000000`, the `.mcs` next to it), then the Hardware Manager's own sequence
(`create_hw_cfgmem` with the part, `program_hw_cfgmem` with erase, program and
verify, then `boot_hw_device`). Run on both core boards (2026-12-14).

## 6. Building the OSD firmware

The firmware runs on the OSD host CPU, a VexRiscv RV32IMC soft CPU
(`rtl/host/rv_hostcpu.v`), and is built with the pinned xPack
`riscv-none-elf-gcc` 15.2.0-1. Details: [fw/ctrl/README.md](../fw/ctrl/README.md),
[tools/riscv/README.md](../tools/riscv/README.md).

**Packages and the toolchain, once** (Ubuntu 24.04). `fetch-xpack.sh`
downloads the toolchain into `~/opt/xpack-riscv-none-elf-gcc-15.2.0-1` and
checks its sha256; newlib-nano comes with it:

```bash
sudo apt install build-essential gcc-multilib git curl python3 xxd mtools dosfstools fdisk
bash tools/riscv/fetch-xpack.sh
bash tools/riscv/check-toolchain.sh
```

Another install of the toolchain: put `RV_GCC_DIR=... RV_PREFIX=...` in front
of every `make` (`tools/riscv/toolchain.mk`).

**The firmware** (the boot loader first: the firmware's `check` reads its map):

```bash
make -C fw/ctrl_boot
make -C fw/ctrl
make -C fw/ctrl check
```

It writes `fw/ctrl/build/RV32OSDB.BIN` (and `fw/ctrl/build/version.h` with the
build date; `build/` is not in git). Copy it to the root of the SD card as
`RV32OSDB.BIN`. No bitstream rebuild or JTAG load is needed: the boot loader
reads it from the card at every power-on and after a card swap. The host
tests: `make -C fw/ctrl/test`.

Build the firmware and the bitstream from the same commit: the HDMI clock
delay the firmware sets (`fw/ctrl/adv7511.c`, register `0xBA`) has to match
the bitstream's video output timing
([troubleshooting.md](troubleshooting.md#2-firmware-and-bitstream-belong-together)).

**The boot loader** (`fw/ctrl_boot`) is part of the bitstream as
`OSDBoot_rv_ROM.vhd`. It looks for `RV32OSDB.BIN` on the card and runs it only
when the file's lock-step trailer names this bitstream's SD card peripheral
(otherwise it stops with **FIRMWARE MISMATCH**, white on red, on the screen, a
message on the UART and a cyan screen). The firmware is the same for every
`BOARD`. The name
is written once, in `fw/ctrl/fwname.mk`, for both builds; `make -C fw/ctrl check` fails if the committed boot loader looks for another one. Bitstreams
from before the SD card peripheral load `RV32OSDA.BIN` instead, so one card
can hold the firmware of both. Rebuilding it
(`make -C fw/ctrl_boot`) reproduces the committed `OSDBoot_rv.bin` and
`OSDBoot_rv_ROM.vhd`; when its sources change, commit both with them and
rebuild the bitstream.
