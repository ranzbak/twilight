# Completing the core: plan

Goal (Paul, 2026-12-30): network, EAGA (SAGA compatible screen and RTG as one design), Natty (audio compatible with Apollo's Arne) and 8 MB chip RAM on the XC7A100T, beside the AP68080 and Honig.
Branch `core-complete` (from `honig`).  The folder a file is in is its status: `planned/`, `in-progress/`, `done/`, `ideas/`.
Only the coordinator (the main session) moves files, merges, pushes, starts the VM and builds images.

Start: image m6a, 48,479 LUTs, 121 of 135 block RAMs, 93.3 % of the slices, WNS +0.005 ns.  All figures below are estimates.

| Task | What | Needs | LUTs | Block RAM |
|---|---|---|---:|---:|
| C01 | Shorter address path into the SDRAM | - | 0 | 0 |
| C02 | **Done** (merged 2027-01-01, critic: merge): a write right behind CINV/CPUSH of the instruction cache could open an SDRAM bank twice (since ef7fcf53, 2020; v0.1 to i12b): a word lost, or written into chip RAM. Bench `sim/sdram_bank`, whole machine `sim/kick/wbank.s`; in the next image look at the slack at `sdram/wb_slot1ok`, `wb_slot2ok`, `wb_reservertg` | - | 5 | 0 |
| C03 | **Done** (merged 2027-01-01, critic: merge, with an induction proof; for the image after i13): a write to the SDRAM that the CPU has been told is done, and that still waited for its turn, was dropped by the CPU's reset. Seen in the memory test with `+param=4 +turbo=0 +chip8m=2 +seed=77 +fast=3 +slow=3`, test 16: $57817FFC, a word of the SDRAM's 16 MB Zorro III board (not DDR3), read 0. The line dates from 2020; with `SDRAM_WCOMB=0` (the images since m1c, 2026-12-29) it can hit every CPU write to the SDRAM, before that only chip and slow RAM. At most one write (4 bytes) is lost, and only what lives through a reset can miss it. Repair in `cpu_cache_new.v`, `ddr3_fastram.v`; with it a second, older fault in `sdram_ctrl.v`: after a hard reset in the middle of a write the CPU could not write to the SDRAM any more. Benches `sim/sdram_bank/run.sh reset`, `reset_mutants.sh`, and `sim/kick/memtest.s` | - | 1-3 (estimated) | 0 |
| C04 | **Done** (core cc-c04 7fb0d56, merged 2027-01-01): the core was right, its simulation check too strict; an integer FP store whose access is issued again may go through the unit. Test `t_fpstway`, planted faults `tb/way_faults.sh` | - | 0 | 0 |
| C05 | **Done 2027-01-01**, critic: merge, only with the SDRAM cache on (`SDRAM_L2=1` or `DDR3_L2=1`: the default, not our images; without the cache proven the same as before): accesses did not wait for the clear of the tables that CINV, CPUSH start, because `cpu_cache_new.v` looked for its end a clock before it began. A read that hit could end as a miss, and the next write was answered by it and never stored; a clear was lost beside a write of the chipset; the cache kept old data when the chipset wrote during a clear (256 clocks). Tests `sim/sdram_bank/run.sh clear`, `reset_mutants.sh <jobs> clear`, `sim/ddr3` (f3), `reset_rand.sh` with CINV. Cost with the cache on: an access behind a CINV waits for up to 258 clocks (2.3 us) | C03 | small | 0 |
| C06 | Found by the critic of C05, older, low: the CPU reads a line from the SDRAM while the RTG blitter writes that same line; the SDRAM cache can keep the old data afterwards (2 of 400 trials). Only with `SDRAM_L2=1` and the card in the SDRAM (`RTG_DDR3=0`), no image of ours. Likely: the blitter's snoop (`sdram_ctrl.v:698`, `cpu_cache_new.v:843`) passes before the fill writes its tag. Shown by `sim/sdram_bank/clear_rand.sh`, counted apart | - | small | ? |
| C07 | **Repaired 2027-01-01.** Green screen on i13a, then a crash: LhA 2.2 never looks at the result of Read() and, asked for its window size with input `NIL:` or from a closed Telnet window, writes one byte to rising addresses without end. Behind the last Fast RAM, at $58000000, our decoder let the graphics card answer (only A31, A30 and A26-A24 were compared; also $60, $68, $70, $78000000), so the run painted the screen. Now all of A31-A24 count (`TG68K.vhd`, sel_z3ram and sel_z3ram2). Test: `sim/ap080_port`, `LEGS=board`, the board's own memory map; the old line fails. The fault is old, in every image so far. LhA itself stays as it is: run it over Telnet with its output redirected | - | small | 0 |
| C08 | **Done 2027-01-01** (6771daa7): the bench was wrong, the CRT beam filter is right. Since 1fdf1ea3 (2026-12-19) the filter's picture ran with Edges Full and the reference with Edges CRT, so the side borders differed; with the same setting both are byte-identical. All of `crt_run.sh` passes (91); a picture one pixel or one line off and a wrong sync delay are found. An error of a quarter sample (1 clock) is not seen by this leg | - | small | 0 |
| P01 | Two scenes of Intrinsic Gravity (cubes 25.1 -> 24.0-24.2 fps, eye 21.1 -> 20.4) are slower on i13a than on i11a, while the others gain up to 12 %: cause among the back-to-back stores, the line write-back, or something else; measure first. **Measured 2027-01-01, not explained in simulation:** with both store switches on these scenes are 5 to 7.5 % quicker at each of nine buffer places, the place itself moves them by at most 1.4 %, and no store pattern gets slower; i11a's own core takes exactly the clocks of today's with both switches off (13 pictures). Open: one run on the board of i11a and i13a, each straight after a restart, twice (chance is not excluded: one i11a run exists); then the SDRAM controller (C02) first | H02 | ? | 0 |
| B01 | Scaler line buffers of the exact length | - | 0 | -6 |
| B03 | The DDR3's start: its calibration's result in the boot log, tried again when it fails, a hard reset that cannot leave its users dead (seven units, not two); handed in (cc-b03), critic 2026-12-31: no failing case in 900 random resets, `sim/ddr3_island` passes with a good and a stuck line; merged 2026-12-31 (e33bf6c3), waits for an image and for new firmware on the card (the boot log's line) | - | 20 | 0 |
| N01 | Network card: the FPGA part | contract in `net-contract.md` | 200-300 | 9-10 |
| N02 | Network card: Am7990 in the firmware, the link, the boot log | contract | 0 | 0 |
| N03 | PC program: network interface, serial port for ZModem, log | contract | - | - |
| N04 | Tests against UAE and the Am7990 data sheet, by someone who wrote none of N01-N03 | contract | - | - |
| N05 | The whole chain in simulation; the RISC-V time it takes with the disk running | N01-N04 | - | - |
| N06 | Amiga driver like `serial.device` over the card (ZModem) | N05 | - | - |
| S01 | EAGA: design of the combined SAGA compatible + RTG screen (document, then its own tasks) | - | 100-850 | 0-1 |
| S02 | EAGA: one pixel path (rows, fetch, FIFO with 32-bit words, 24 bit, YUV, any DDR3 address) | S01 | 110 | 0 |
| S03 | EAGA: raster, 21 sizes, in step with the chipset | S02, B01 | 130 | 0 |
| S04 | EAGA: the CPU's cache (AP68080) | S01; before H01 | 20 | 0 |
| S05 | EAGA: registers, who is shown, the old pointer's door | S02, S03, S04 | 360 | 0 |
| S06 | EAGA: programs on the board, old Amiga demos and games too | S05, image | - | - |
| S07 | EAGA: Apollo's new 32x32 pointer | S05 | 80-150 | 0.5 |
| S08 | **Done** (merged 2027-01-01, critic: merge): EAGA pictures in chip RAM (`EAGA_CHIP`, default 0; 0 proven the same as before). `aud_fromram` has to stay above `g_eaga` (136d574a): no simulation shows that fault | S05, C01, G02 | 51 | 0 |
| S09 | The Copper to `$DFF4FF`, 16 and 32 bit (FMODE bit 4), and the colour ports it is for; design done (S09-design.md); all four steps (Copper and colour ports, Natty, Honig, pointers) merged 2026-12-31 after their critics, on the board in i10a; done, final figures in `done/S09-copper-to-4ff.md`; whole description in `S09-design.md` | S05, G03, H01, A03 | 172 built (yosys) | 0 |
| S10 | `EagaTest COPPER`: the board test of S09 (colours, a tone, a job of Honig's, both pointers by a Copper list); branch cc-s10, waits for the board | S09 | 0 | 0 |
| A01 | Natty: audio compatible with Apollo's Arne | S01 (memory port) | 500-1,000 | 1-2 |
| A02 | Interrupt vector 20 for Natty's channels 4-15 (AP68080) | A01, S04 | 5 | 0 |
| A03 | Natty in step with the CPU's cache: samples in Fast RAM without a flush; merged 2026-12-31 (eef92bb4), on the board in i11a since 2027-01-01 (`NATTY_COH=1`): T089 is in the core since 2027-01-01 (27b32bb), its critic found no fault | A01, H01 (its branch), T089 | 50-150 (guess) | 0 |
| G01 | Test suite for the unchanged Agnus | - | - | - |
| G02 | 8 MB chip RAM (design: `chip8m.md`); its tasks 1-5 leave Agnus alone | task 7: A01 | 100-130 | 0 |
| G03 | Repairs in Agnus: D1, D4, D5 with D6 (list in `done/G01-agnus-suite.md`) | G02 task 6 | small | 0 |
| G04 | Denise and Lisa against real Amigas: 302 test programs; a list, no repairs | G01's bench | - | - |
| G05 | Paula, CIAs, ports against real Amigas: 305 test programs; a list, no repairs | G01's bench | - | - |
| G06 | Repairs in Denise after the list of G04; groups 1 and 2 merged 2026-12-31 (0c98a271, both repairs of the critic in); whole machine passes; waits for an image; open: `sprcoll8`/`8d` miss bit 0 of their photos; group 3 (L2) later as its own task | G04 | small | 0 |
| G07 | Repairs in Paula and the CIAs after the list of G05; six repairs merged 2026-12-31 (cccda840), critic: all six right; follow-up merged (70d3f57c: the mixers clip, one rare false alarm less); waits for an image | G05 | small | 0 |
| H01 | CPU writes at full speed beside the 3D engine (core task T086); second image | C01, B01, N01-N03 merged | 100-250 | 0-1 |
| H01b | **Done**: repair in the core of a store of a picture's address that kept an old permission (core 4da67dd, critic: merge), and with it a second repair: a push of one page that went on in another (core fee67d4, critic: merge).  Both on the board in i12b since 2027-01-01 | H01, T089 | 2 lines | 0 |
| H01c | **Done** (core 2f3d3df, merged 2027-01-01, critic: merge): nothing is pushed for a cache way without a valid tag; before, in all images up to i12b, a line that a program had lost by mixing Copper and CPU on Honig could later be written to another address | H01b | 4 LUT inputs | 0 |
| H02 | **Done**: `done/H02-long-bursts.md`. A whole cache line in one request (core task T045): A stores gathered (i6b), B line read (i10a), 8a stores back to back and C dirty blocks in one job (i12b, 2027-01-01).  Line read 474 ns instead of 1294, line write measured on the board with A and B 1014 instead of 1871 ns; C not yet measured there | S04, H01 | 15 + 91 + 113 | 0 |
| F01 | **Done**: `done/F01-space.md`. Four changes, critic: merge; `CHIPSET_LUTRAM=1` for those in the shared units (default 0, Intel boards).  Measured in the trial image i13t against i12b: -523 LUTs, -295 slices (98.5 -> 96.6 %), -4,410 flip-flops, WNS +0.091 instead of +0.075; waits for an image | - | -650 to -1,400 (estimate) | 1.5 |
| F02 | Space for V01 (Paul 2027-01-01: "look elsewhere in the design to optimize code and free up needed resources"): i13a has 50,150 LUTs, 15,240 of 15,850 slices. Aim raised on 2027-01-01 to about 4,400 LUTs (the critic of V01 expects 4,500 to 5,300 for it). Merged 2027-01-01 (critic: merge for each): predecoder (-819 in its block, measured; +1 block RAM), crt_post, Akiko, scaler, SDRAM cache, FPU multiplier (with these six image i14u has 48,155 LUTs, 15,000 slices, 126 block RAMs, timing met: -1,995 against i13a, measured), RAM sequencers -334 (measured alone, both with the area setting), start-up I2C sender -90, firmware's I2C master -182 (measured alone). Bit field unit -85 (594 instead of 679 alone, both with the area setting; critic: merge; merged in the core, not in i14u). FPU trap frame -185 (6,628 instead of 6,813, both with the area setting) without a clock more (critic: merge, merged). All of it comes together in image i14v. Later, only if needed, with their test suites: Denise sprites, Paula, CIA timers. To look into: 570 LUTs booked at Agnus' beam counter that are not its own. LUTs are the limit, not slices: i13a was placed to spread. Only Paul decides: Toccata out (-220). Ruled out: sine and cosine out of the FPU. Akiko's converter stays, in about a quarter of its 190 LUTs (Paul's go, 2027-01-01), same bits proven | F01 | -4,400 (aim) | ? |
| X01 | Other EAGA screen features: **design done 2027-01-01, nothing large is built; fence merged, critic: merge**. Pointer (S07) and identity registers are there already; the rest of the status registers has no user; overlay windows not before V01 (one about 340, two about 590, estimates). Left: a fence of 15-25 LUTs | S01, G01 for the Copper part | 0-25 | ? |
| R01 | A repository of its own for the 68080 system, dependencies as submodules, newest working state on `main`; `twilight` (project name Twilight, Paul 2026-12-31), private at first; created when the image from the cleaned-up tree equals i4a | H01 on the board | 0 | 0 |
| V01 | **Started 2027-01-01** (Paul: go, do not wait for Apollo's release; we follow their changes later): 128-bit AMMX beside the 64-bit AMMX, arithmetic shared between the two (core task T087); full width and 16 bytes a step to the cache (Paul: "the full 128-bit pipeline"); a smaller form only if he chooses it. Design first, then reference model and tests, unit, critic. Measured alone in Vivado, 2027-01-01: cache path +1,816 (3,722 for 1,906, 2 block RAMs more, timing +1.3 ns), 128-bit unit about +1,070 to +1,225, decoding +134; faster writes to the card about +110, in work. **Whole core alone in Vivado, same tree with and without: 29,477 -> 32,727 LUTs (+3,250), +1,216 registers, +2 block RAMs, +4 DSPs, timing margin unchanged (+0.050 and +0.061 ns)**. Integer instructions beside AMMX steps (PAIR_V): +169 LUTs, timing not worse, loops 5 to 15 % quicker: goes in. Writes to the card as blocks: 24.1 -> 9.8 clocks for 16 bytes in simulation, last proofs open. Critics on 2027-01-01: cache path P1 + P2 merge, unit in review. Open: loads and stores that became slower for today's programs (doubles on the stack), at most 200 LUTs; TEX/REX as microcode (up to 100) | F02 for the space | 3,250 measured, + about 550 for the faster card writes, the side-by-side issue, the repairs and TEX/REX | ? |
| D01 | Faster IDE port; the last but one (G08 comes after it, Paul 2027-01-01), only if there is space and Paul calls everything else stable (it can damage disks) | all others, V01 | ? | 0 |
| G08 | AGA scroll repair (group 3 of G06, L2); Paul's go of 2027-01-01, **at the very last**, after D01 | all others | small (guess) | 0 |
| I01 | Images: one after C01+B01+N*, one after S01, one after A01, one after G02 | | | |

## Roles
- **Writer**: one task, own worktree and branch, own small bench.
- **Tester**: writes tests from the contract and the outside reference (UAE, data sheet), never from the writer's code.
- **Critic**: reads a finished branch with the aim of breaking it; reports faults with a failing case; changes nothing.
- **Coordinator**: the main session.  Answers questions about the contract, merges in this order: writer done, tester green, critic's faults settled.
A change of the contract goes through the coordinator, who tells everyone it touches.

## Names (Paul, 2026-12-29 and 30)
A reimplementation gets a name of its own; Apollo's name stands only where we say what it is compatible with, and in the names of their files.

| Ours | Compatible with | Folder, switch |
|---|---|---|
| Honig 3D engine | Maggie 3D | `rtl/honig`, `HONIG` |
| Natty | Arne (audio) | `rtl/natty`, `NATTY` |
| EAGA, Extended AGA | SAGA (screen) | `rtl/eaga`, `EAGA` |

## Rules
- No Agnus RTL change before G01 has been proven on the unchanged unit.  C01 changes `sdram_ctrl` only, no chipset access may come later.
- Vendor neutral RTL (inferred RAM and multipliers), every new part behind a switch, default off; a build without it is unchanged.
- EAGA, Natty and Honig stay register compatible with Apollo's units; no registers or bits of our own in their address ranges.
- A name used before its declaration is an undriven wire in Vivado (Synth 8-3848, 8-311): declare first.
- Load: a simulation or synthesis on this PC only through `~/.cache/simslot.sh <command>` (two slots, nice 19).  Legs of a minute while iterating;
  the full set once before hand-over.  Longer runs: ask the coordinator for the VM.  No local Vivado.
- **A proof "off = as today" is itself tested:** plant a fault at an input of every submodule that stays a black box; it must be found, and the number of compared points is printed.  (S03's first proof said 84 of 84 and compared almost nothing.)
- The same for a comparison in simulation (equal sums over a boot, equal logs): plant a fault of the kind that is claimed not to exist and see it.  S04's 57 equal sums stayed equal with every store to 32 registers issued twice (2026-12-31).
- An answer or flag kept for a "second pass" is cleared by that pass whatever has changed in between, not only while its condition still holds (S04: `xp`).
- A job on a VM runs through `hzsim.sh run`, in /root/wt: the watchdog looks only there, and deletes a VM at the end of a billed hour when nothing runs there (2026-12-31: a test set of an hour was lost that way).
- Big files and copies of trees go to `~/.cache/<task>-...`, never to /tmp (full twice, 30 and 31 December, both times with failed runs or lost output).
- Stop your own jobs by process id only, never by a name pattern (31 December: a pattern stopped another task's batch, which then looked complete).  A script that waits for a batch counts its results, not only its end.
- Commits on the own branch, with the project's trailer; nobody pushes.  Files under someone else's licence are not copied in.
- Nobody touches the board, its serial port, the SD card or flash.
