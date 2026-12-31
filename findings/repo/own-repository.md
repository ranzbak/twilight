# R01 part 1: what may go into the new repository

2026-12-31, branch `cc-r01`, read only: nothing has been removed yet.
Looked at: all 2,233 tracked files and all 10,947 file versions in the history of `core-complete` (2,647 commits), and the 3,323 versions in
the history of AP68080 `main` (805 commits). Every version was read by a script: file type, known kinds of Amiga file, keys, e-mail addresses, home paths,
and hex text decoded back to bytes and searched for ROM texts. The disk images were opened. Judgements on licences are a reader's, not a lawyer's.

"Public" below means: in `origin/main` of MinimigAGA_TC64, as the local copy of that branch has it. "Upstream" means `robinsonb5/MinimigAGA_TC64` `master`.

## In short

- **No Kickstart or other Amiga ROM, no key, password or token of ours, no demo data or demo music of the ported demos**, in the files or the history of either repository.
- Everything doubtful in the main repository is **already public**; most of it is upstream too, since 2012 to 2020. The new repository would add
  nothing that is not out already. The 1,261 file versions that are on no branch of `origin` contain only our own programs and text.
- One thing must be settled before a bitstream or a combined source is published: **the licences of the AP68080 and of the system do not fit together** (a1).
- The 080 image and benches need **two small files** from the 68040 submodules, nothing else (section c).
- About 560 files, 62 of 84 MB, can go.

## a) What must not be in a public repository

### a1. To settle before publishing

| What | Finding | Advice |
|---|---|---|
| Licence of the AP68080 | 241 files say `GPL-2.0-only`, and so does the text at the top of `rtl/soc/ap68080_minimig.sv` here. The system is GPL **3** or later (README, many files in `rtl/`), with LGPL 3 parts and the Apache 2.0 DDR3 controller. GPL-2.0-only cannot be combined with either in one bitstream. Adam Polkosnik's AP68040, on which it builds, is "GPL v2 **or later**" and is no obstacle. All 805 commits in AP68080 are Paul's | Paul changes his own files to `GPL-2.0-or-later` (or 3.0-or-later). Only he can. Not checked: whether files in `ref/` and `tools/oracle/` contain WinUAE code; they are not in the bitstream |
| AP68080 is private | A public repository with a private submodule cannot be built by others | Open both together, or neither |

### a2. Take out of the tree, high

All are public already, and all are upstream too.

| File | What it is | Licence in the tree | History |
|---|---|---|---|
| `minimig-src/minimigtg68/other/ProTr315.adf` (**history only**) | Bootable ProTracker disk: 15 commands and 8 libraries (some with the names of Commodore's Workbench; ARP, PowerPacker, ReqTools), and 6 music modules, some named after games (Giana Sisters, Supercars) | none | the one file worth taking out of the history, if the history is rewritten at all |
| `sw/dice_disk/mm_tc64.adf` | Disk with the DICE C compiler and old Chameleon firmware. 237 blocks belong to no file: leftovers of older contents, with news articles and private e-mail addresses from 1994, the names Commodore-Amiga and Cloanto, and 21 pieces of programs | the firmware is GPL; DICE: none | second candidate |
| `lib/models/IS61LV6416L.v` | ISSI's SRAM model. Its text **forbids** copying and passing on | "not granted rights to ... copy" | leave |
| `sw/68kedit/*.exe` | Windows 68000 editor, 2 programs, freeware by Greg Colley | none that allows passing on | leave |
| `sw/vasm/vasmm68k_mot`, `vasm.pdf` | Linux program of vasm 1.4d (2009) by Volker Barthelmann and Frank Wille; vasm is not GPL, to my knowledge it has its own conditions | none | leave; README says where to get vasm. `fw/amiga_boot/Makefile` calls it: change that line |
| `amiga_sw/MinimigUtils.adf` (6 versions) | Alastair Robinson's tools, and by others: `lha` 2.15 (Boberg and others), `fat95.lha`, EditKeys ("freely distributable") | EditKeys only | leave |
| `lib/altera/` (24 files, 17.7 MB; 54 versions, 87 MB in the history) | Altera's simulation libraries | "solely for programming logic devices manufactured by Altera" | leave |
| `rtl/audio/I2C_AV_Config.v`, `I2C_Controller.v` | Altera / Terasic DE1 example, not in our build | the same text | leave |
| `doc/amiga/aga/A1200FuncSpec.txt` | Commodore's A1200 functional specification 1.6 | "Copyright 1992 Commodore-Amiga" | leave |

### a3. Take out of the tree, medium: other people's documents

All public and upstream; nothing of ours needs them; links can replace them. None has a licence that allows passing on, except where noted.

| Folder | What it is |
|---|---|
| `doc/fpga` (13 MB) | Altera Cyclone II and III handbooks: not our FPGA |
| `doc/avnet-spartan3` (7.2 MB) | Avnet Spartan-3 kit: manuals, schematics, "Terms & Conditions", data sheets of chips not on our board |
| `doc/amiga/aga` | AGA guides from the demo scene (`AGA.guide`, `aga_guide.lha`, `RandyAGA.txt`), "AGA Registers.pdf", two saved web pages |
| `doc/amiga/ahi` | AHI 2005: `ahisrc.tar.gz`, two `.lha` with drivers and programs. LGPL and GPL, texts inside, so allowed; but not needed. One saved Wikibooks page (CC BY-SA) |
| `doc/rtc` | OKI MSM6242B data sheet, Individual Computers' Subway manual, clock port notes, a photo of an A1200 clock, three saved web pages. One of them (`Amiga world ... Clock port expander .htm`, commit 6491d482) has **the API key of that site's share button** in it. Not ours, in public since 2013 |
| `doc/mist` | MiST schematic and board drawing: a board we do not build |
| `pcb/chaos-de1_ext2.zip` | Schematic, board drawing and board file of a DE1 extension; its maker and licence are not stated |

### a4. Keep, but add or decide something

| What | Finding | Advice |
|---|---|---|
| VexRiscv (`rtl/host/vexriscv`) | MIT licence asks for its notice; there is none in the tree | add the notice file |
| `amiga_sw/rtg` | LGPL 2.1; the files say "see LICENSE file", which is not there. Based on the Replay project's driver | add the licence text |
| `lib/core_ddr3_controller/tb/.../ddr3.v`, `2048Mb_ddr3_parameters.vh`, `lib/models/AS4C16M16SA.v` | Micron's and Alliance's memory models: "all rights reserved", no word on passing on. Public, not upstream (we added them). 8 benches need them, 7 without `sim/ddr3_cpu` | keep: they are passed on everywhere. The strict way is that a user fetches them himself; then those benches do not run from a clone alone |
| `sw/mkdrivesounds/*.raw`, `drivesnd.bin` | Drive sounds, put in by Alastair Robinson in 2020. Nothing says who recorded them. A firmware test reads the file | keep |
| `doc/images/qmtech-core-*.jpg` | Two photos **from QMTech's hardware manuals** (commit 4244c781); public on `openaars-040-56mhz`, not on `origin/main` | replace by Paul's own photos |
| `tools/honig/flag.*` and `HonigFlag` | Flag picture, CC BY-SA 4.0, credited as the licence asks | keep |
| `amiga_sw/WheelDriver.adf`, `amiga_sw/WavPlay`, `boingball` | Alastair Robinson's and Rok Krajnc's own work | the sources stay, the disk image can go |
| `amiga_sw/rtg/Picasso96Settings` | our screen modes in the file format of Picasso96, whose authors' names it carries | keep |
| `rtl/chameleon*` | Peter Wendrich, "All Rights Reserved" | goes with the boards. **One file is in our build**: `rtl/chameleonv1/gen_reset.vhd` (section c) |
| `findings/aga-perf/nexus7-static.md` | How the demo Nexus 7 works inside, with some lines of its code. Same kind: `findings/ap68040/plan-v2-with-ddr3.md` has 10 lines of Kickstart code | short quotes: keep |
| Supporters page (`fw/ctrl/ui_supporters.c`) | 24 names and Robinson's PayPal and Patreon, taken over from his firmware, public there | Paul decides: a donation line for someone else in our product |
| Home paths | `/home/paul/...` in 77 files of this history and 10 of AP68080 (`/home/adam` in 3); most in logs, `rebuild.tcl` and benches. Harmless, but 2 scripts use one as default (`sim/kick/run.sh`: the ROM) | clean the scripts, drop the logs, leave the history |
| JTAG cable number | in the logs under `findings/osd-riscv/debug-board-session-logs` | drop the logs |
| How we work | `plan/` and `findings/` name Paul 74 times in `plan/complete` alone and speak of his board, disks and sessions. Nothing secret | Paul decides whether `plan/` is public |
| `tools/cloud/hzsim.sh` | reads its token from a file outside the repository; no token, address or key in it | keep |
| E-mail addresses | in file heads by their authors, one in a flag's credit | keep |

AP68080: its binary files are our own test data; `study/model/__pycache__/pipe.cpython-314.pyc` is rubbish and can go. `tb/tools/aibb.py` has addresses inside AIBB but none of its code. README line 64 names MinimigAGA_TC64 as the system: must point to the new repository.

### a5. The history

The plan is to keep the full history. Then all of a2 and a3 stay in it, also when the files leave the tree. To take a file out, every commit after it gets a new
number: for ProTr315.adf that is everything after 2011-12-03. Then the commit numbers quoted in `plan/`, `findings/` and tags no longer fit, "a second remote on the same local
repository" is not possible, and merges between the two repositories stop working.
**Advice: keep the history.** The files are on two public repositories already. If Paul wants them out, it must be done **before the first push**.
A clone of the full history is about 124 MB whatever we remove now.

## b) Dependencies

| Part | From | How much is ours | Licence | Advice, reason |
|---|---|---|---|---|
| CPU, `lib/AP68080` | own repository | all, on Adam Polkosnik's units | GPL 2 (a1) | **submodule**: already is one, developed by itself |
| OSD CPU, `rtl/host/vexriscv` | SpinalHDL/VexRiscv, commit baf7dc82, pinned in `VERSION` | our configuration, 56 lines of Scala; the three Verilog files are generated from it | MIT | **left in**: a submodule would bring Scala sources that nothing here compiles; the build would still need the generated files |
| DDR3 controller, `lib/core_ddr3_controller` | ultraembedded/core_ddr3_controller, commit a03492a | the controller's two files rewritten in SystemVerilog without a change of logic; the PHY's read path changed; its testbench fixed | Apache 2.0, the models Micron's | **left in**: we do not use upstream's files as they are |
| HRTmon | wepl/hrtmon | nothing of it is in the tree; `rtl/minimig/cart.v` and the firmware load `HRTMON.ROM` from the card | - | **neither**: a line in the README on where to get it |
| Amiga tools, `amiga_sw` | here; WavPlay, WheelDriver by A. Robinson, `rtg` on the Replay driver | nearly all | GPL 3, `rtg` LGPL 2.1 | **left in**: they follow our registers and change together with them |
| `lib/altera` | Altera, Quartus 11.1 | none | Altera only | **out**: only 2 dead benches name it |
| `lib/io`, `lib/vga` | Rok Krajnc | none | as the project | **out**: the same 2 dead benches |
| `lib/models` | makers of the chips, Free Model Foundry, Rok Krajnc | one line in the Alliance model | see a4 | **keep `AS4C16M16SA.v`** (6 benches), the other six out: only dead benches use them |

So the new repository has **one** submodule.

## c) What goes out

### The tie

`tools/vivado/image_080.sh`, `build_ap040.tcl` (AP080=1), `sim/ap080_port`, `sim/kick` and `sim/chip8m` take **one module** from `lib/AP68040`:
`rtl/ap040_bus16_adapter.v` (212 lines), and the file it includes, `ap040_defs.svh` (116 lines). TG68K.vhd uses it for the 16-bit chipset bus.
**Fix: put a copy of both in `rtl/soc/`**, GPL 2 or later, with a line on where they come from, and change the paths. Found by reading; not yet run.
The copy in AP68040-pipelined is the same text.

The scripts also copy `lib/AP68040-faster`, but only because an old `project_1` lists its files. The project that `rebuild.sh` makes from `rebuild.tcl` lists none.
That matters for the proof too: **`image_080.sh prep` copies `project_1` from Paul's `~/build_tree_scaler`**, so today no image can be made from a fresh clone with it.
`rebuild.sh` must take its place, and one image must be compared with the last one (needs the VM: coordinator).

More ties in `rebuild.tcl`: it takes `rtl/chameleonv1/gen_reset.vhd`, which our top uses (move it to `rtl/soc/`), and lists `rtl/tg68/TG68.vhd`, `TG68_fast.vhd`
and `bench/ps2mouse/`, which nothing of ours uses (lines out).

### Scripts, benches and documents that name the 68040 submodules, `ap68040_minimig` or `rtl/cpu040`

| Who | Needed for the 080? | What to do |
|---|---|---|
| `.gitmodules` | - | three entries out |
| `tools/vivado/build_ap040.tcl` | **yes**, the only build script | cut the `faster` and `pipelined` branches (about lines 84-94, 594-790, 1142-1162); rename to `build.tcl` once the old one is gone |
| `tools/vivado/image_080.sh` | **yes** | the adapter's path; `prep` through `rebuild.sh` |
| `tools/vivado/hostcpu.tcl` | **yes** | a comment |
| `tools/vivado/test/hostcpu_mock_test.tcl` | **yes** | its cases `faster` and `pipelined` out, one for the 080 in |
| `sim/ap080_port/run.sh` | **yes** | `LIB040` to `rtl/soc` |
| `sim/chip8m/proof.sh` | **yes** | `LIB040` to `rtl/soc` |
| `sim/kick/run.sh`, `README.md` | **yes** | `AP080=0` and `tap040.sv` out, default `AP080=1`, the adapter's path |
| `sim/kick/eagatest.sh`, `sim/agnus_uae`, `sim/denise_uae`, `sim/paula_uae`, `sim/honig/port`, `sim/ap080_bridge` | **yes** | nothing: they go through `sim/kick` with AP080=1, or name only the 080 (`t_ichip.s`, `tb_bridge.sv`: comments) |
| `sim/eaga/whole.sh`, `sim/natty/same.sh` | **yes** | nothing: they take the adapter as a black box |
| `sim/ram_seq`, `rtl/soc/ap040_ram_seq.vhd` | **yes** (DDR3 and SDRAM port of TG68K.vhd) | only the name is old |
| `tools/cloud/hzsim.sh` | **yes** | `--exclude=/lib/AP68040*/` out |
| `sim/sdram_coherency` | **yes** (SDRAM controller) | a comment |
| `rtl/soc/TG68K.vhd` (204 mentions), `minimig_openaars_top.v`, `minimig_virtual_top.v` | **yes** | the branches `g_pipe` and `g_fast` and their switches out. **RTL: not mine, a task of its own**, with the proof of `sim/chip8m`. The build works with them in |
| `rtl/soc/ap68040_minimig.sv`, `rtl/cpu040/dpram.v` | no | out. The core's comparison `AP68080/tb/ref040` reads the first: it must then point to the old repository |
| `rtl/minimig/cart.v` | **yes** | a comment |
| `fpga/openaars/.../cpu.xdc`, `cpu_r2.xdc` | no (`cpu_r1.xdc` is the 080's) | out, with the lines that switch them off |
| `fpga/openaars/.../area_blocks.xdc` | **yes** | its two 68040 lines out |
| `sim/ap040_bridge` | no | out; `sim/ap080_bridge` has its tests |
| `sim/ddr3_cpu` | no: it knows only the 68040 | out. **Something is lost**: the only bench with the CPU, the real SDRAM part and the real DDR3 PHY model together. `sim/kick` DDR3=1 covers most with a simpler memory behind the scheduler |
| `tools/pairstat.py`, `ila_pairstat.tcl`, `ila_fault_capture.tcl`, `glnet_bridge.tcl`, `glnet_rename.py`, `complexity_report.sh` | no | out |
| `tools/vivado/ila_cpu040_capture.tcl`, `ila_boot_probe.tcl`, `ila_phase_hist.tcl`, `ila_stall_burst.tcl`, `ila_rtg_capture.tcl`, `ila_bus_decode.py`, `phase_hist.py`, `rtg_decode.py`, `test_rtg_decode.py` | the probe `ila_cpu040` is built with the 080 too (PC and halt are connected) | keep |
| `tools/vivado/build.tcl`, `build_bist.tcl`, `build_ila.tcl`, `build_no_ddr3.tcl` | no: older builds, not for the 080 | out; `build_bist.tcl` goes with `ddr3_bist.tcl`, unless the memory test is still wanted |
| `amiga_sw/AuditTest`, `CBTest`, `FPUFixTest` | no: tests for faults of the pipelined 68040 (the first two use the MMU) | out |
| `amiga_sw/ChipCoh`, `Set68080` | **yes** | a comment, a link to `doc/AMMX.md` |
| `README.md` | - | new |
| `doc/building.md`, `simulation.md`, `build-program-test.md`, `hardware.md`, `workbench-setup.md`, `troubleshooting.md`, `getting-started.md` | written for the 68040 build | rewrite the first three, correct the rest |
| `doc/backlog.md`, `release-0.1.md`, `osd-riscv-*.md` | history of the classic line | `backlog.md`: the open points; the others stay behind |
| `findings/ap68040` (83 files), `findings/ap040-pipelined` (100) | no | out, 11.4 MB. About 20 comments in kept files point there: say "MinimigAGA_TC64" once in `findings/README.md`. `AP68080/tb/vm_corpus.sh` reads untracked test data from there: Paul's folder stays where it is |
| 24 more notes in `findings/` (`copyback`, `storebuf`, `loadstore`, `unfreeze`, `fpu-fixes`, `postchip`, `fastslot`, `ap68060`, `chip32`, `aga-perf`, 8 in `rtg-review`, ...) and `plan/complete/chip8m.md` | notes, no dependency | leave |

`tools/kick_dis.py` names only a folder of findings: a general tool, but nothing uses it: out.

### Boards and dead benches

| What | Remark |
|---|---|
| `fpga/chameleonv1`, `chameleonv2`, `de0_nano`, `de10_lite`, `mist`, `virtual`; `Makefile`, `paths.mk`, `tcl`, `misc` | Quartus only. `minimig_virtual_top.v` stays: it is our top |
| `rtl/chameleon*`, `de0_nano`, `de10-lite`, `mist`, `virtual`, `lcd`, their three tops, the `.qip` files but `host.qip` | not in `rebuild.tcl`, not in the build script, but `gen_reset.vhd`. `host.qip` is read by `sim/rv_l1`. The core stays vendor neutral without them; that is no longer shown by a project file |
| `sim/cpu_cache_sdram`, `ctrl`, `lcd`, `minimig`, `minimig_cpu`, `ps2mouse`, `sdm`, `sram`, `tg68`, `uart`; `bench/` | benches of 2012-2015 for Cadence's simulator (`nc`), and older; no script of ours calls them. `rebuild.tcl` lists `bench/ps2mouse` for simulation: those lines out |
| `sim/**/run_*/`, `xsim_run*.log`, `findings/osd-riscv/tinycores/perf/x832_*`, logs | results that were committed by accident or as a reference; 832 is retired. The reference logs of `ddr3_full` and `ddr3_island` stay |
| `rtl/tg68/TG68.vhd`, `TG68_fast.vhd` | listed by `rebuild.tcl`, used by nothing else: out (2 files more than in the table below) |

### Size

| Group | Files | MB |
|---|---:|---:|
| Boards, `fpga/` and top folder | 36 | 1.20 |
| Boards, `rtl/` | 69 | 0.51 |
| Dead benches, `lib/altera`, `io`, `vga`, six models | 139 | 18.20 |
| 68040 benches, scripts, constraints, tests | 51 | 0.39 |
| 68040 RTL (wrapper, `cpu040`) | 2 | 0.03 |
| `findings/ap68040`, `ap040-pipelined` | 183 | 11.44 |
| Documents, old tools, disk images (a2, a3) | 80 | 30.19 |
| **Together** | **560** | **61.96 of 84.3** |

71 of these files are in `rtl/`, where other agents work: in part 2 they come last, or go to the coordinator as a list.

## Questions for Paul

1. **Licence:** may the AP68080 become "GPL 2 or later"? Without that no image may be given to others.
2. **History:** keep it whole (my advice), or take ProTr315.adf and mm_tc64.adf out? The second is only possible before the first push.
3. **Later public:** AP68080 as well, at the same time?
4. **Plan and notes:** may `plan/` and `findings/` be public, or only `doc/`?
5. **Supporters page:** keep Robinson's supporters and donation lines in the menu?
6. **Photos:** two pictures of the QMTech boards, to replace the ones from QMTech's manual?
7. **68040 notes and `sim/ddr3_cpu`:** leave them behind in the old repository?
