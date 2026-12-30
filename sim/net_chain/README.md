# The network card's whole chain

One simulation (Verilator) of everything between an Amiga program and a PC program: the A2065's registers and RAM on the Zorro bus, the
OSD CPU with its boot ROM and the firmware BIN of `fw/ctrl`, the serial line, and `tools/net/openaars-net` itself. What it answers and
the results: `plan/complete/*/N05-chain-in-simulation.md`.

## What is real and what is not

| Part | Here |
|---|---|
| `minimig_virtual_top` with all of Minimig, `a2065.v`, `cfide.vhd`, the RISC-V, `hostcache`, `sdram_ctrl` | real, the shipping parameters (without RTG scan-out, sound and the CD mixer) |
| firmware | real, `fw/ctrl/Makefile`; it boots from an SD card image (`sdcard_spi.v` real, the card is `sim/common/sd_spi_model.v`) |
| SDRAM | a chip model, CL 3 |
| 68k | a bus model (`net_cpu` in `tb_chain.sv`): TG68K's chipset cycles, driven by tasks: a driver like `a2065.device` (4 send, 16 receive descriptors, interrupt), a `scsi.device` (READ MULTIPLE, blocks of 16), and beside them a hires screen of 4 bitplanes |
| PC | the real `openaars-net` on a pty. `pcend.py` loads it and gives it the simulation's clock, and a socket with a frame generator and checker as its network interface |
| USB | 1 ms each way between program and line. The line's speed is what the program has set on the pty, so a wrong speed gives garbage |

Two things are shortened, both by a register of the RISC-V that the bench changes, the BIN stays as it is: only `CUT` sectors of each half of the
Kickstart are copied, and `WaitTimer` waits 10 steps at most (the splash screen waits 6.7 s).
A frame carries its number and time; every byte is checked at the other end, and a lost, damaged, doubled or late one is a FAIL.

The machine boots once (about 6 minutes) and stays in memory. Every leg is a `fork()` of that process, so legs start from the same state and
cannot disturb each other.

## Tools

    sudo apt install ghdl verilator g++ make python3 mtools dosfstools fdisk util-linux
    # the firmware's compiler, xPack riscv-none-elf-gcc 15.2.0-1, unpacked in ~/opt (or RV_GCC_DIR=<directory>):
    mkdir -p ~/opt && cd ~/opt && wget https://github.com/xpack-dev-tools/riscv-none-elf-gcc-xpack/releases/download/v15.2.0-1/xpack-riscv-none-elf-gcc-15.2.0-1-linux-x64.tar.gz
    tar xf xpack-riscv-none-elf-gcc-15.2.0-1-linux-x64.tar.gz

Used with Verilator 5 (`--timing` is needed) and GHDL 5. No Kickstart: the image holds a synthetic one.

## Run

    cd sim/net_chain
    ./run.sh build                       # both simulators, about 5 minutes
    ./run.sh boot 1                      # 6 minutes; leaves the booted machine in the background
    ./run.sh leg 1 both,disk             # any legs, 1 to 2 minutes each
    MS=80 ./run.sh leg 1 both            # a longer measurement
    ./run.sh teeth                       # the planted faults, needs "boot 1"
    ./run.sh prof 1 both                 # after a leg: which functions of the network code took the time
    ./run.sh stop 1
    ./run.sh boot 0; ./run.sh leg 0 boot,disk; ./run.sh stop 0      # NET_A2065 = 0
    ./run.sh power                       # the PC program is there from power-up
    ./run.sh all                         # everything above, more than an hour

On a PC without the RISC-V compiler and mtools: copy `build/fw/RV32OSDB.{BIN,elf}` and `build/card/net.img` to `prebuilt/fw`, `prebuilt/card` here (not into git); `build` then takes them.

Each leg ends with `NET CHAIN PASS <leg>` or `NET CHAIN FAIL <leg>`. In `build/m1/`: `boot.txt` (the boot log as a terminal reads it),
`<leg>.log`, `pc_<leg>.txt` (what the PC program shows).

| Leg | |
|---|---|
| `boot` | the checks of the boot: MAC address before every start of the 68k, first access to the card, 40 line feeds, the log's text |
| `idle`, `load` | the OSD CPU's time without a PC; with chip RAM and SDRAM as busy as they get |
| `nopc` | the Amiga sends, nobody is there |
| `rx`, `tx`, `both` | 1,514-byte frames to the Amiga, from it, both, the line full (200 KB/s) |
| `rx64`, `tx64`, `both64`, `esc` | the shortest frames; every byte escaped |
| `busy`, `busy64`, `flood64` | `both`, `both64` with `load`; and TDMD without end |
| `tdmd`, `stop`, `init` | nothing but writes to CSR0, then a check that traffic still runs |
| `reinit` | a driver's STOP, INIT, IDON, STRT 100 times, at any moment of the firmware |
| `disk`, `diskrx`, `disktx`, `diskboth`, `disk64` | the hard disk, alone and with traffic. The driver's copies go by the back door, so what is slower is the OSD CPU |
| `diskreal` | `diskboth` with the 68k copying the frames over its bus as well |
| `serrx`, `sertx`, `serboth` | the serial port of `amiga_sw/OaSerial` (its real `proto.c`, a program that reads and writes without a pause) to the Amiga, from it, both |
| `sernet`, `serdisk` | `serboth` beside 1,514-byte frames both ways; beside the hard disk |
| `ping` | the parts of an echo's round trip |
| `areset`, `gone`, `restart`, `reboot` | the Amiga's reset in traffic; the PC goes and comes back; FPGA and firmware start again within a frame, and with the line idle |

A planted fault is `<leg>@<number>`; the numbers are in `run.sh` (`hook`).

shortcut: the 68k's driver, the disk driver and the screen share one bus model that runs one cycle at a time and no program, so what a real
68k needs for its TCP/IP is not in any figure; that needs the board.
