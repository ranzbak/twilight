# sim/kick: Kickstart from reset to the first disk access

The real chipset, the real CPU wrapper with its core and a memory model run an unmodified Kickstart 3.1 (40.68, A1200).
The run prints milestones in simulated time and ends in `KICK PASS` or `KICK FAIL`, never silently.

- `AP080=0`: AP68040-faster at clk_114/2, as in the shipping image
- `AP080=1`: AP68080 at clk_114; the same milestones, the same order

## Build and run on a fresh Ubuntu 24.04

```
sudo apt update
sudo apt install -y git ghdl verilator g++ make python3
git clone https://github.com/ranzbak/MinimigAGA_TC64.git
cd MinimigAGA_TC64
git checkout kicksim
git submodule update --init lib/AP68040 lib/AP68040-faster      # and lib/AP68080 for AP080=1
bash sim/kick/run.sh AP080=0 ROM=/path/to/your/A1200-40.68.rom
```

The ROM is a 512 KB image that you must own; the reference is sha1 `e21545723fe8374e91342617604f1b3d703094f1`. It is never part of the repository.
Used here: Verilator 5.032 and GHDL 5.0.1 (Ubuntu 25.10 and the like). Ubuntu 24.04 brings Verilator 5.020 and GHDL 4.1; not tried.

On the simulation VM (`tools/cloud/hzsim.sh run`, which leaves out `lib/AP68040*` and `build/`): put copies of the cores in `vm_lib/` and the ROM in
`vm_rom/` (both in `.git/info/exclude`); `run.sh` looks there when `lib/` or the default ROM path is empty.

## Options

| Argument | Meaning |
|---|---|
| `AP080=0\|1`, `DDR3=0\|1` | the core; the DDR3 port with its boards (use with `+fast=3`) |
| `HONIG=0\|1` | the Honig 3D span unit, the RTG blitter and the real DDR3 scheduler with a memory behind it (with `AP080=1 DDR3=1`) |
| `NATTY=0\|1` | the audio unit Natty and EAGA (with `HONIG=1`) |
| `NCOH=0\|1` | Natty asks the data cache, `NATTY_COH` (with `NATTY=1`, a core with `EXT_SOUND`) |
| `COH=0\|1` | the unit's writes go to the core's data cache (`HONIG_COH`); needs a core with the parameter `EXT_WRITER`, `CORE080=<folder>` |
| `EAGA=0\|1` | Apollo's screen is built in, with its registers; with `HONIG=1`. `ECOH=1` has it too |
| `ECHIP=0\|1` | ... and shows pictures in chip RAM too (`EAGA_CHIP`); with `NATTY=1` |
| `ECOH=0\|1` | the same cache knows of the screen unit too (`EAGA_COH`); with `COH=1` and a core with the parameter `EXT_SCREEN` |
| `CMAP=0\|1` | ... and only the blocks that these units use are write-through (`CORE_MAP`); a core with the parameter `EXT_MAP`. `eaga.c` then has step 19 as well: what neither unit uses stays in the cache |
| `ROM=<path>\|memtest\|blitf\|chip8m\|honig\|honig_coh\|natty\|nattyco\|nattyfill\|eaga\|eagatest\|earegs\|copper\|cophonig\|copnatty\|cophcrit\|slots\|pip`, `TAG=<name>` | the ROM, or one of the tests below; the name of the log, `build/kick/<TAG>.log` |
| `FAULT=<name>` | a fault planted in a copy of the RTL (below) |
| `BUILD=0`, `RUN=0`, `THREADS=n` | skip the build or the run; Verilator threads (1 is the fastest) |
| `+stop=<n>` | pass at milestone n (8); 9 goes on to the boot screen, with `+w_ms=6000` |
| `+cycles=<n>` | stop after n clk_114 cycles without a verdict |
| `+trace=<file> +from=<cycle> +to=<cycle>` | write the commits of a window, one line each |
| `+trace=<file> +fromms=<n> +len=<cycles>` | the same from milestone n |
| `+w_commit=<ms>`, `+w_ms=<ms>`, `+w_total=<ms>` | watchdogs: no commit (60), no milestone (1500), total (12000), Amiga time |
| `+fast=0..3`, `+turbo=0..3`, `+ide=0\|1` | the OSD's Fast RAM, turbo and IDE settings (0, 0, 1) |
| `+slow=0..3` | the OSD's slow RAM setting (0) |
| `POST=0\|1` | the CPU's stores to the DDR3 are answered at once and combined (`DDR3_POST`, `plan/complete/H02-contract.md`), also from the environment. In every run with `AP080=1 DDR3=1`, `../ap080_port/store_rules.sv` watches that no store is lost or overlooked; `FAULT=postidle` |
| `LINE64=0\|1` | the CPU reads a line of 64 bytes from the DDR3 with one request (`DDR3_LINE64`), also from the environment; the core must have `LONG_LINE` |
| `LINEW=0\|1` | the dirty blocks of a line go to the DDR3 in one job (`DDR3_LINEW`), also from the environment; the core must have `LINE_WB` |
| `B2B=0\|1` | the core takes the next store while it ends one (`STORE_B2B`), also from the environment; the core must have it |
| `L2=0\|1`, `WC=0\|1` | the SDRAM controller's `WAYS` and `WCOMB` (1, 1; the image has 0, 0) |
| `CHIP8M=0\|1`, `+chip8m=0..2` | the core can have 8 MB of chip RAM; the OSD's setting: 0 off, 1 on, 2 on from the memory test's OSD reset (12) on |
| `+chipmem=0..3` | the OSD's chip RAM: 0.5, 1, 1.5 or 2 MB (3) |
| `+chip=<n>` | the OSD's chipset byte ($18): $10 AGA, $08 ECS, $04 A1000, $02 NTSC |
| `+bus=1` | a sum over the chipset's bus, its picture and the SDRAM's pins every 2^20 clocks: two builds that print other lines differ. The same lines do not prove that no access of the CPU moved: compare the clocks of the core's `tb/asm` for that |
| `+fault=rom\|vec\|vbl\|dtack +fault_at=<n>` | planted fault, from the n-th milestone on |

A trace line is `pc opcode sr registers-written @cycle`. The SR is the one before the instruction, or before the pair when two complete together, so it depends on
the core's timing. To compare two cores, trace both from the same milestone and `diff` them without the SR and the cycle:
`sed -E 's/^(\S+ \S+) \S+/\1/; s/ @.*//' a.txt`. An interrupt lands at another instruction in the other core; exceptions have a line of their own.
A failure prints the registers and writes the last 1,000 instructions to `build/kick/<TAG>.ring.txt`. These files hold words of the ROM: do not commit them.

## The memory test

`memtest.s` is a 512 KB ROM of our own, so this part needs no Commodore ROM, only vasm (`VASM=<path to vasmm68k_mot>`). It tests the path from the CPU to every
memory on the real wrapper, chipset and controllers: chip, slow, Zorro II, SDRAM and DDR3 boards. The head of the file lists the tests and the resets.

```
bash sim/kick/memtest.sh [seeds=<n>]     # 16 legs: DDR3=0 and 1, turbo off and on, each without and with interrupts, and resets; 4 with 8 MB of chip RAM
bash sim/kick/memtest.sh teeth                       # the planted faults: each must be found
bash sim/kick/run.sh AP080=1 DDR3=1 ROM=memtest +fast=3 +slow=3 +turbo=0 +param=4      # one leg
```

About 12 minutes on six cores (`JOBS_T=<n>` legs at a time, 4). A leg is 20 to 240 ms of Amiga time. Only for the AP68080: with
`AP080=0` it fails. It sets the cache mode for the whole address space, custom registers and blitter memory too, and leaves the choice of what may be cached to the core.

| Argument | Meaning |
|---|---|
| `+param=<n>` | bit 0 the tests without interrupts, bit 1 with vertical blank interrupts, bit 2 the eight resets (7) |
| `+minhi=<n>` | fail unless n long words went to the chip RAM above 2 MB in one cycle |
| `+boards=<n>` | fail unless n memories are found |
| `+banks_go` | the SDRAM controller opens a bank that is open: say `BANKS:` and go on, where the run stops otherwise |
| `+seed=<n>` | when each reset comes |
| `+noack=1` | no failure when a reset does not wait for the dirty lines, so that the test itself must find the loss |

| `FAULT=` | Planted | What the test must say |
|---|---|---|
| `decode` | the 16-bit adapter starts on the registered decode of the address before (no `x_req_q`) | wrong data, or a crash |
| `bytes` | one byte select of the RAM route always on | test 02 |
| `nosnoop` | the core does not see the chipset's writes | test 06 |
| `norstreq` | the reset does not wait for the dirty lines | test 11 |
| `hold` | the boards go away at the start of the reset, not at its end | test 11 |
| `hold8` | `CHIP8M=1`: the Zorro II board goes away as soon as the option for 8 MB of chip RAM is on | test 12 |
| `top8` | `CHIP8M=1`: the megabyte at `$700000` lies over the Kickstart | a crash, or no memory there |
| `tg8` | `CHIP8M=1`: `TG68K.vhd` does not get the option (all goes well, but in 16-bit cycles) | too few accesses above 2 MB in one cycle |
| `snoop8` | `CHIP8M=1`: the core sees the chipset's writes above 2 MB at an address below it (only with a core that has the port `chip8m`) | test 06 |
| `nt8` | `CHIP8M=1`, `natty.sh nt8`: `natty_mem.v` does not get the option, so it reads bank 1 in the slot beside the chipset's | two slots of the SDRAM get one bank |
| `hurry` | a chip bus cycle without an answer is not ended | the reset of phase 13 gets no answer |
| `noack` | the core never answers `rst_req` | PASS: every reset comes after the limit of 4.6 ms |

`wbank.s` (memtest.s with one test of its own, `-DWBANK=1`): stores that change between slow RAM and the SDRAM's Zorro III board, also right behind a CINV, while the chipset shows a
picture; `EXTRA=wbank.sv` counts the writes by bank and by phase. Put any earlier `sdram_ctrl.v` in `rtl/sdram` and the run must stop with `KICK FAIL: the SDRAM's slot` (C02; the case
by itself and the controller beside its earlier self: `sim/sdram_bank/run.sh`, `mutants.sh`):

```
cd sim/kick; mkdir -p build
/opt/vbcc/bin/vasmm68k_mot -quiet -Fbin -m68040 -no-opt -DM080=1 -DWBANK=1 -o build/wbank.rom memtest.s
EXTRA=wbank.sv POST=1 LINE64=1 LINEW=1 B2B=1 ./run.sh AP080=1 DDR3=1 HONIG=1 COH=1 ECOH=1 CMAP=1 NATTY=1 NCOH=1 CHIP8M=1 L2=0 WC=0 \
  ROM=build/wbank.rom TAG=wbank +own=1 +param=1 +boards=9 +fast=3 +slow=3 +turbo=0
```

`chip8m.sh` runs the Amiga program `amiga_sw/Chip8M` itself in such a ROM: it must add the memory with 8 MB of chip RAM, and refuse with 2 MB (alone, and with a Zorro II
board at `$200000`), on ECS and with 1 MB of chip RAM although the option is on, and answer the Workbench's message. `chip8m.sh teeth`: `aga8`, `mem8`, the option without
its condition for AGA or for 2 MB, must be found.

In this mode the chipset's own reset is cut to 256 clocks of clk_28, or as long as the CPU's lasts. The bench drives the reset inputs behind the PS/2
receiver, the SPI commands of the firmware, and `RESET_N`.

## The span unit

`honig.c` is a ROM of our own too: the tests of `amiga_sw/HonigFlag` on the CPU, the unit, `ddr3_fastram` and `ddr3_sched`, against the sums of the model. The head
of the file lists the steps. It needs the m68k compiler of `amiga_sw/HonigFlag/Makefile`; a machine without it takes the image that an earlier run left in `vm_lib/`.

```
bash sim/kick/honig.sh plain teeth                                      # JOBS_T=<n> legs at a time (4)
CORE080=<core with EXT_WRITER> bash sim/kick/honig.sh coh cohteeth      # no cache push around the jobs
```

`honig.sh` names the planted faults with the step that must find them. `mgfence` (a job does not wait for the CPU's last write) is one for `sim/honig/port`:
in the whole machine the write is in memory long before the unit's first read. The steps 40 to 65 are for the clock: the log has the cycle at which each begins.
Not in it: an RTG screen, whose scan-out takes DDR3 time from the unit.
In every leg with `HONIG=1`, EAGA's too, the bench stops at `mg_ext_stb` in two clocks running: the CPU's data cache could miss one of the two lines (`doc/MEMORY.md` section 4 of the core). The machine gives 3 clocks.

## The screen unit and the CPU's cache

`eaga.c`: pictures are drawn through the copyback cache and shown by a store to the screen unit's registers, `$DFF1EC` and `$DFF1F4`, or by the Copper. `kick.cpp` compares DDR3 with the drawing 256
clocks after each such store: all of it must be there, or, behind a store that shows nothing, nothing of it. The head of the file lists the steps.

```
CORE080=<core with EXT_SCREEN> bash sim/kick/honig.sh eaga eagateeth
CORE080=<core with EXT_MAP> bash sim/kick/honig.sh map mapteeth
```

`eaga.c` turns copyback on (DTT0). `honig.c` does not: its Fast RAM is write-through, as the core comes out of reset.

## The screen unit's registers

`blitf.s` (memtest.s with one test of its own; `honig.sh blitf`, `KICK="POST=1" honig.sh blitf blitfteeth`): the RTG blitter beside stores of the CPU to the DDR3. It must wait for every store before its start (`tb_kick.sv` looks into `store_rules.sv`) and not for those behind it (1,000 clocks at the most).

`earegs.c`: what the wiring in `minimig_virtual_top.v` can get wrong. Each picture is one long word over and over; `kick.cpp` looks at every line of 16 bytes that the scan-out reads (each must hold that word) and at the pointer's colour and place.
Pictures in the card and in all four DDR3 boards, `$DFE1F4`, `$DFF204`, the three pointers, reads at `$DFF1xx`, and five kinds of reset with a picture on: the CPU's RESET, Ctrl-Amiga-Amiga, the OSD's two, the board's. The head of the file lists the steps.

```
CORE080=<core with EXT_SCREEN> bash sim/kick/honig.sh earegs earegsteeth
```

It does not look at the pixels: `sim/eaga/run.sh show` does.

## The Copper above $1FF and the chipset's buses

`copall.c` (the critic's, `./run.sh AP080=1 DDR3=1 HONIG=1 COH=1 ECOH=1 CMAP=1 NATTY=1 ROM=copall +fast=3 +slow=3 +turbo=3 +w_total=3000`): Natty, Honig, the pointers and both colour tables in one list, back to back in any order;
`+param=35`: rubbish by CPU and Copper at all their doors, and the RESET instruction in it. `tb_kick.sv` counts each word at the unit that has to take it (`CRITIC`) in every leg with the three units.
A word for Honig may wait for a job, also over a RESET instruction, which does not reset Honig. Faults: `hxdrop` (a word does not wait), `hxtwice` (it is taken again).

`copper.c`: Copper lists with bit 4 of FMODE on (`plan/complete/S09-design.md`): the RTG palette by the Copper, alone and with the CPU writing it at the same time (every pixel of a picture must have the
colour), moves of 32 bits to registers of the chipset, every other address up to `$7FC` beside the blitter and the CPU, Apollo's new and old pointer (image, colours, place), and the bit off; the chipset's own colours at `$380` by the Copper and by the CPU,
read back one by one, and the mirrors around that address. Without AGA (`+chip=8`, `+chip=0`) only that nothing of it is there. The head of the file lists the steps.

```
CORE080=<core with EXT_SCREEN> bash sim/kick/honig.sh copper copperteeth
```

`pip.c`: the registers of Apollo's overlay windows, which we do not have (X01). Over a P96 screen or in a mode they must not reach the chipset registers that they mirror: lines of a field, colours, words and longs across the edges, the registers we do answer beside them, the Copper.
`NOWATCH=1`: the planted faults once more, without the bench's own watch below. The proof that nothing changes without such a screen: `sim/eaga/fence_same.sh`.

```
CORE080=<core with EXT_SCREEN> bash sim/kick/honig.sh pip pipteeth
```

In every run each word that the CPU has for the chipset must be at its own register, or at none if it is one of those (`+nowatch`: not looked at).

In every run, whatever the ROM, the bench looks at the chipset's buses in each cycle: with the register bus at rest (`$1FE`) no unit may drive the data bus; beside a word that the blitter or the disk writes
no other unit may; at a word of the Copper's above `$1FF` the register bus must be at rest, and the word be the one in chip RAM; at a word of the CPU's to `$DFF380` it must be at rest too. A unit that answers in somebody else's cycle stops the run (`FAULT=cbus`).

`cophcrit.c`: the critic's mixes of Copper and CPU on Honig: WaitBlit() against a list that keeps the engine busy, the time of the CPU's
stores after a word of the Copper's, rubbish by both with interrupts, targets and steps named by the one and started by the other, resets
with the list running. In the log an even stage in 40-47 means that nothing went wrong, an odd one that it did;
`+unsafe` (run.sh gives it to this ROM) lets the core count the changed lines that it loses there, where it stops in any other program:

```sh
CORE080=<core with EXT_MAP> bash sim/kick/honig.sh cophcrit
```

`cophonig.c`: the Honig 3D engine by the Copper: its jobs give the CPU's picture; the CPU's changed lines and textures in the copyback cache, which hears of no address that the Copper writes; reads and
writes by the CPU at the same time; rubbish by both. Two legs, the second with `CMAP=1`; the faults need that one. The unit alone beside a Copper without a rule is `sim/honig/run.sh w1`.

```
CORE080=<core with EXT_MAP> bash sim/kick/honig.sh cophonig cophonigteeth
```

## The test pictures, pixel by pixel

`eagatest.c`: the pictures, registers, flips, pointer and Copper lists of `amiga_sw/EagaTest`, in a ROM of our own. `+shots=<folder>` writes what the FPGA's picture output shows, before the scaler, as PPM files;
`amiga_sw/EagaTest/look.py` compares every pixel with its own decoding of the same picture.

```
CORE080=<core with EXT_SCREEN> bash sim/kick/eagatest.sh        # seven legs at a time, over an hour; one leg: eagatest.sh 2; the Copper's part: eagatest.sh 64 192
bash sim/kick/eagatest.sh look                                  # only compare the pictures that are there
ECHIP=1 CORE080=<the same> bash sim/kick/eagatest.sh 256 768 1024 1536 2048     # S08: pictures in chip RAM
```

The legs 256, 1024 and 2048, and 768 and 1536 with 8 MB (`chips()`): 8, 16 and 24 bit and a negative step, one also beside the chipset's display, a Copper list and the blitter; each picture is written in the middle of the one before and the very next one must be right, from chip RAM to
chip RAM and to Fast RAM and back; a reset of the keyboard's and one of the board's in the middle; 1280x1024, for which the SDRAM is too slow: that one must be wrong and the next one right; over the end of chip RAM: the rows before it must be
right, behind them stands what the SDRAM has there; a program's own address over a P96 screen. With 8 MB pictures go over the joins of the SDRAM's banks.

## Milestones, in order, with the times of AP080=0

| # | Milestone | How the bench sees it | AP080=0 |
|---|---|---|---|
| 1 | reset vectors read | first instruction completed at the ROM's reset PC | 20.05 ms, PC 00f800d2 |
| 2 | ROM overlay off | the chipset's overlay signal | 711.83 ms |
| 3 | ExecBase valid | $4, its complement and the checksum in chip RAM | 1227.68 ms, 000020b0, 40.68 |
| 4 | AttnFlags | 68010 to 68040 and the 68040's FPU | 804f |
| 5 | memory list | exec's MemList | 00001020-00200000, attributes 0703 |
| 6 | first vertical blank served | level 3 handler entered, request cleared in Paula | 1243.67 ms, handler 00f811f8 |
| 7 | resident modules | the init code of each RomTag, by name; the milestone is trackdisk.device | 1546.14 ms |
| 8 | first disk access | a read of Gayle's IDE task file ($DA0000-$DA3FFF), or a head step of DF0 | 1551.71 ms, IDE, $DA2010 |
| 9 | boot screen (only with `+stop=9`) | copper and bitplane DMA two frames in a row | 2571.98 ms with `+ide=0`, BPLCON0 b200 |

Milestones 3 to 5 are looked at every 1024 cycles, so they can share a time. A milestone out of order is a FAIL.
With `+ide=1` scsi.device's scan comes before strap, so the boot screen can only come after the first disk access.
With `+ide=0` strap runs and milestone 8 is DF0's head step at 1653.91 ms, with the motor off: no disk is inserted. The motor's state is printed.
With `+ide=1` scsi.device waits for the drive after milestone 8; no firmware answers, and the wait was not over after 4.6 s of Amiga time.

With `DDR3=1 +fast=3 +turbo=3` (256 MB of DDR3 and 8 MB of Zorro II Fast RAM, Turbo): exec at $48000810, first disk access at 1357.36 ms.

Other ends of a run, each KICK FAIL: no commit, no milestone, total time, halt (double bus fault), exec's Alert (the call through ExecBase), the ROM started again, a write to the SDRAM dropped while it waits (C03).

## Speed

One Verilator thread is the fastest: 400 kHz (16-core VM: 1 thread 443, 4 threads 269, 8 threads 111 kHz on the same 5 million cycles).
The run to milestone 8 is 176 million cycles: 7 to 8 minutes alone, 11 to 13 with others beside it (200 to 270 kHz). To the boot screen: 292 million.
AP080=1 does 150 to 190 kHz with two runs at a time, as the core is clocked twice as often. The build takes half a minute.

## Shortcuts

The ROM is not patched, no delay loop is skipped (the 700 ms before milestone 2 are the ROM's own), and the clock ratios are the real ones.

- The ROM is put into the SDRAM model by a back door, at $780000 with the mirror at $700000, where the firmware loads it. The OSD CPU does not run.
- `cfide` is a small sequencer: the firmware's configuration bytes over SPI to the real `userio_osd` (AGA, 68040, 2 MB chip RAM, no Fast RAM), then the release
  of the CPU. Nothing answers an IDE command and no disk is in DF0.
- One frame of chipset reset instead of four.
- SDRAM: CL3, burst 8, no refresh or timing checks. DDR3 (`DDR3=1`): only the request port, reads answer after 24 clocks; with `HONIG=1` the real scheduler, no timing checks.
- The clocks are ideal, their edges aligned; every register starts at 0 or a fixed value, so nothing here shows a missing reset.
- Left out: RTG (in with `HONIG=1`, without a screen), HDMI and scaler, CD and mixed audio, Toccata, audio filter, C2P, temperature sensor, RTC, SD engine.

Three files are compiled from an edited copy in the build folder; `run.sh` stops when an edit does not match. The RTL itself is not changed.

- `minimig_virtual_top.v`: no generics on TG68K (GHDL has fixed them), and the two hooks of the planted faults.
- `agnus_copper.v` and `paula_floppy_fifo.v`: ten assignments `=` in clocked blocks to registers that other clocked blocks read, now `<=`. Synthesis makes
  flip-flops of them either way. In a simulation the result depends on the order of the blocks: Verilator lost the copper's restart at the start of the frame,
  so the copper did one instruction a frame and the boot screen never came up. (The disk milestones were reached with and without this.)

## Planted faults

`bash sim/kick/teeth.sh [AP080=0|1]`; `JOBS_T=n` runs at a time (4).

| Fault | Planted | End of the run, AP080=0 |
|---|---|---|
| `rom` | one bit of one ROM word | FAIL at 3: the ROM's own checksum stops with a red screen |
| `vec` | the level 3 vector at $6C reads with one bit wrong, from milestone 5 | FAIL at 6: the wrong handler runs away, no blank is ever acknowledged |
| `vbl` | the CPU never sees a level 3 interrupt | FAIL at 6: trackdisk.device starts before a vertical blank was served |
| `dtack` | the chipset's DTACK stuck, from milestone 5 | FAIL at 6: no instruction completed for 60 ms |

`vec` from reset on is found earlier, by the ROM's chip RAM test (green screen, FAIL at 3).

## AP080=1

Core 5e2e655: all milestones, Kickstart 3.1 goes on to the insert-disk screen. First disk access at 1052.88 ms with `+ide=0`, at 819.61 ms with `DDR3=1 +fast=3`.
`+attn=<mask>` is for a core that shall set other AttnFlags than 68040 and FPU ($4F).

## Not covered

- What comes after the first disk access: reading a disk, IDE commands, DOS.
- Everything under Shortcuts, above all SDRAM and DDR3 timing, clock domain crossings and the firmware.
- A Kickstart other than 40.68 for the A1200.

## The audio unit

`natty.c`, built like `honig.c`: the CPU writes a short sample into every memory that the machine has, and Natty (`doc/natty.md`) plays it from there, on channels 15 down
and on channel 0 with Paula's DMACON and INTREQ. `./natty.sh` compares what goes to the mixer, sample by sample; `./natty.sh chip8m` does it with 8 MB of chip RAM and a sample over `$400000`.
`./natty.sh teeth` plants faults that must be found (`FAULT=ntaddr`: the address of the SDRAM's `rtg` port not connected; `ntv20`: the core never hears of vector 20;
`ntfirst`: Natty's request hides Paula's; `nthide6`: it hides level 6 only; `nt8`: `natty_mem.v` does not know of the 8 MB).

**With `NCOH=1`** (`NATTY_COH`: Natty asks the CPU's data cache before it reads Fast RAM; `wait` and `fill` pass with a core that has T089, `CORE080=<folder>`):

- `./natty.sh cop [<fault>]` (`copnatty.c`): Copper lists write the registers and start the channels, from chip RAM and both boards in the DDR3; the CPU meanwhile starts another channel and writes the same registers; a next block
  behind a start. `COH=1 ./natty.sh cop`: with `NATTY_COH`, and samples that the CPU has written a moment before (a core with `EXT_SOUND`). Faults: `ntxhit`, `ntxhi`, `ntxa`, and with `COH=1` `ntask`.
- `./natty.sh wait` (`nattyco.c`): 16 channels at 60 kHz from Fast RAM, and in each step the CPU does something else (the list is in the file's head). At the end of a step the bench prints a line
  `ASK`: the number of questions, clocks from question to answer (average, longest, how many over 750), the wait for the stores under way behind it (`FENCE`), the whole lines; `LIMIT`, lines read without an answer because a sample was due;
  `LATE`, samples that were a pass (2.2 us) late. Fails when an answer took more than 750 clocks (`MAX`; `MORE="16=1000"` allows a step more), when the stores
  took more than 150, or when more than 10 samples were late behind the first step. Its faults: `nthurry`, it waits for the core however long that takes (found only with a core that lacks T089); `ntpush`, nobody closes the SDRAM's open line (step 1d).
- `./natty.sh fill` (`nattyfill.c`): the CPU fills buffers while they play and never flushes them; the bench compares every sample that a channel takes. Fails on one wrong sample, and on one line read without an answer.
  `./natty.sh fill <fault>`: `noask`, the machine without `NATTY_COH`; `ntask`, asked but not waited for; `ntfence`, not waiting for the stores that are on their way to memory.
  A fault counts as found only in a step with more wrong samples than its lines without an answer explain (4 each), which no healthy run has. `./natty.sh judge fill <log> [<fault>]` gives the verdict on a log.

Both ROMs need the m68k compiler, so on a machine without it: first `./run.sh AP080=1 DDR3=1 NATTY=1 ROM=nattyco BUILD=0 RUN=0` here, then take `vm_lib/nattyco.rom` along.
Then the interrupts of channels 4 to 15 (vector 20, level 4) beside Paula's level 4: this part needs a core with the input `ipl_v20`.

## What is free in slot 1 of the SDRAM controller

`slots.c` shows six kinds of screen, each with work for the blitter, the Copper, Paula and the CPU; `slots.sv` records what slot 1 does in every round; `slots_fit.c` says how much was free and which of
Apollo's picture sizes could be fetched in it. Results: `plan/complete/done/S08-chip-ram-pictures.md`. About 20 minutes a run. Needs verilator 5, ghdl and the m68k compiler of `amiga_sw/HonigFlag/Makefile`.

```sh
cd sim/kick
A="AP080=1 DDR3=1 CHIP8M=1 L2=0 ROM=slots +w_total=4000"
EXTRA=slots.sv ./run.sh $A TAG=m2 +fast=3 +slots=build/m2.slots                                # 2 MB of chip RAM; +turbo=2: Turbo Kickstart
EXTRA=slots.sv ./run.sh $A TAG=m8 BUILD=0 +chip8m=1 +param=9 +slots=build/m8.slots             # 8 MB, the planes above 2 MB
gcc -O2 -o build/slots_fit slots_fit.c
build/slots_fit build/m2.slots 0             # every step
build/slots_fit build/m2.slots 135 h         # the 21 sizes in step 135 (hires, 8 planes, blitter, Copper, Paula, CPU)
```
