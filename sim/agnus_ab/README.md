# sim/agnus_ab: the changed Agnus against the one before the change

Two copies of the whole Agnus (`agnus.v` and its twelve sub-modules) run side by side in Verilator: the one of commit 1e3d2684, taken from git, and the one of the
working tree. Both get the same inputs, and every output is compared on every clock of clk_28. Memory answers their DMA, so Copper lists and blits really run.
It says that nothing changed, not that Agnus is right: for that, see `sim/agnus_uae`.

## Build and run on a fresh Ubuntu 24.04

```
sudo apt update
sudo apt install -y git verilator g++ make python3
git clone https://github.com/ranzbak/MinimigAGA_TC64.git
cd MinimigAGA_TC64
sim/agnus_ab/run.sh                      # the usual run
sim/agnus_ab/run.sh long                 # ten seeds with 600 random tests each; SEEDS=<n>, SEED0=<first>
sim/agnus_ab/run.sh chip8m=1             # the same with the option for 8 MB of chip RAM on
sim/agnus_ab/mutants.sh                  # the planted faults: each must be found
LIST=mutants_g02.txt sim/agnus_ab/mutants.sh    # those in the address bits 22 and 21
LIST=mutants_g03.txt sim/agnus_ab/mutants.sh    # those in the repairs
LIST=mutants_s09.txt sim/agnus_ab/mutants.sh    # those in the Copper above $1FF
RULES="d1 d4 d5" sim/agnus_ab/run.sh s09=0       # FMODE bit 4 off: the new Copper beside the old one
EAGA=0 RULES="d1 d4 d5" sim/agnus_ab/run.sh       # the switch off, with programs that set the bit
sim/agnus_ab/run.sh toggle random=20     # Verilator's line and toggle coverage: what was never touched
```

Used here: Verilator 5.032 (Ubuntu 25.10); 24.04 brings 5.020, not tried. The clone needs its history (no `--depth`), for the reference.
**A fresh clone does not work yet**: commit 1e3d2684 is not on GitHub (2026-12-30). Until it is pushed, work in a clone that has it. `run.sh` prints where the reference
came from and its checksum, and stops when it is not the Agnus of 1e3d2684. Without git (on the simulation VM) it takes the thirteen files from `vm_lib/agnus_1e3d2684`.

The last line is `AGNUS_AB PASS` or `AGNUS_AB FAIL`. A difference ends the run with the test, the seed, the beam position and the outputs that differ:

```
DIFFERENCE in test 7 (bitplanes), seed 1, clock 12700511, vpos 63 hpos $073 (colour clock $39)
  address_out      reference 00fff8, new 00fff9
```

`run.sh only=7` runs that test alone: every test starts with new machines and its own random numbers, so it fails at the same place. Addresses are word addresses.

| Argument | Meaning |
|---|---|
| `seed=<n>`, `random=<n>` | the seed (1) and the number of random tests (45) |
| `only=<n>` | one test: 0 to 11 the directed ones, from 12 on the random ones |
| `s09=0` | bit 4 of FMODE never comes without one of bits 13 to 5 |
| `cover=1` | how often each coverage point was hit |

In the environment: `REF=<commit>` another reference, `SRC=<folder>` another new copy, `TAG=<name>` another build folder.

## What drives it

- The settings of the real image: no parameters, no defines, `turbo` 0 (`minimig.v` ties `cpu_speed` to 0). PAL and NTSC; OCS, ECS and AGA; A1000 on and off; floppy speed on and off.
- The CPU's side is that of `minimig_m68k_bridge.v` with turbo 0: accesses only in the even 7 MHz cycles, after an odd one without DMA; `bls` while it waits. Words and
  bytes, reads and writes of every register address, also of the registers of Denise and Paula. `aen` is high as long as the CPU's address is a register's, access or not
  (`gary.v`). A read puts $FFFF on the bus, and Agnus takes it as a write: `tst.w $DFF088` starts the Copper.
- Paula's audio requests change once a line, at `strhor_paula`; the disk's follow its FIFO and change at any time. The memory's answer is there only at the end of the
  cycle; before that the bus holds rubbish.
- Twelve directed tests: whole frames; programmable beam modes; the beam read around the end of a line; every register address by the CPU; resets in the middle of work,
  followed by programs that count on the values after a reset; the Copper; the blitter; bitplanes; sprites; disk, audio and refresh; pointers and configurations; the Copper with bit 4 of FMODE.
- Random tests, each a new machine: random Copper lists, register writes at random beam positions, DMA requests and CPU traffic, from the printed seed.

A fixed list of coverage points must be reached, else the run fails: every register by CPU and Copper, every slot, FMODE with every resolution and plane, every
minterm, shift, channel set, fill mode and octant, large blits, sizes given as 0, Copper WAIT, SKIP and stops, beam modes, each pointer bit, its carry and its wrap at 2 MB in each
of the 26 pointers, the pairs of engines that can want the same slot, a Copper slot in every line, and a reset while each register that it clears is set.

Results of 2026-12-30: the usual run is 45.4 million clocks (80 frames) in 40 to 70 seconds, 2407 of 2407 coverage points; all faults of `mutants.txt` are found
(11 minutes with `J=11` on 16 cores). 41 of them come from a review that broke the first version of this bench.
With the first version twelve seeds with 600 random tests each (4.1 thousand million clocks) showed no difference between the two copies; Verilator counted every line and
branch reached except two default cases that cannot come, and every signal bit toggled except constant ones.

Faults that change nothing one could see, and are not in the list:
- `agnus.v`: BBUSY that waits for the blitter's `start` (no register read comes that early); the count of missed CPU cycles reset in a sprite slot (it counts in the other cycles).
- `agnus_blitter.v`: `done` before a BLTSIZE that comes in the same cycle (`done` needs the slot in which that write is made); first word and "pipeline full" (set together).
- `agnus_blitter_adrgen.v`: a modulo not taken while a pointer moves (the pointer moves only in the blitter's own slots, and then nobody writes).
- `agnus_beamcounter.v`: end of line and ERSY together (ERSY holds the counter at 0, not at 2); `vbl_reg` reset with clk7_en (cleared a few clocks later, before anything uses it).
- `agnus_copper.v`: IR1 not loaded at a strobe (it is loaded again before its next use).
- `agnus_bitplanedma.v`: `sof && ~a1k` without `~a1k` closes an A1000's window one 7 MHz cycle earlier, where no bitplane slot is.

## The 8 MB of chip RAM (G02)

`address_out` is `[22:1]` now and there is an option input, `chip8m`. The reference has neither; bits 20 to 1 and all other outputs are compared as before, option on or off.
The memory answers the reference's address, so both get the same data. The bits 22 and 21 are checked by a rule instead (`P` in `ab.sv`), for each of the 26 pointers on every clock:

- when the pointer's high register is written (or a sound or the Copper starts again from one), they are bits 6 and 5 of the word written;
- when the pointer steps, it steps by as much as the reference's 20 bits do, seen as a signed number (no step is as large as 1 MB);
- on the bus they are those of the pointer that has the slot, and 0 with the option off.

With the usual run every pointer must have gone up over a 2 MB border, and the blitter's and bitplanes' twelve down over one as well, else it fails.
The rule says nothing about what the memory does with the address; for that see `sim/agnus_uae/chip8m.sh` and `sim/chip32`.

An Agnus from before the change, `[20:1]` without the option: `G02=0 SRC=<folder> ./run.sh`.

## The repairs (G03)

The new copy is meant to differ from the reference in three things (list in `plan/complete/done/G01-agnus-suite.md`: D1, D4, D5 with D6). Each is written a second time in `ab.sv`,
in another way than in `rtl/minimig`, and `run.sh` puts that rule into the reference at one place. So the run still compares every output on every clock, and also says that
nothing else changed. `RULES="d1"` takes only that rule (for an Agnus of that commit), `RULES=none` the reference as it is; then a difference is expected, and the report
says since which clock a repair counted. Six coverage points say that the place of each repair was reached.
A fourth one is L5 of G06 (the rule `l5`): the upper bits of the vertical window come from DIWHIGH only while it was written last, after WinUAE's source. Its faults: `LIST=mutants_g06.txt ./mutants.sh`.
The rule for D5 and D6 counts the slots itself. A first version asked, as the source did, whether the fetch still runs, and so passed a start that was lost two colour clocks after the last slot.
The rules say what the photos show; whether the photos are read right is not checked here. For that see `sim/agnus_uae/repairs.sv` and the programs of vAmigaTS.

One planted fault changes nothing: a start that is also lost outside $18 to $D8 (there the latch alone decides, in the next step). It is not in the list.

## The Copper above $1FF (S09)

With `EAGA=1` and bit 4 of FMODE alone a MOVE reaches `$DFF000` to `$DFF7FE`, and bit 15 of its first word makes it one of 32 bits (`plan/complete/S09-design.md`). The rule is in `ab.sv`
(`s09_*`), made from the text and not from the source: the third word takes the slot and the pointer's step of a word that the old Copper would have taken as the next instruction, so the
reference only has to be told not to use it as one. On every clock the run compares all outputs of Agnus as before, `far_we` and `far_a` with the rule, and at each such word
`$1FE` on the register bus, `dbr` 1 and `dbwe` 0. Outside `$DFF200-$DFF7FE` nothing may come out.

The directed test 11: every address from `$080` to `$7FE` by 16 and by 32 bits on OCS, ECS and AGA, with and without the danger bit; carries at `$1FE`, `$7FE`, `$7FFE`; moves left out by SKIP;
each bit of FMODE; and in each cycle of a move of 32 bits the bit going off, COPJMP, a new frame, a reset, the DMA off; then beside bitplanes, sprites, a blit and the CPU.
Every other random test has the bit on now and then. In all other tests bits 15 to 9 of each MOVE hold rubbish, as in some old programs, and FMODE often bit 4 with others of 13 to 5.

Results of 2026-12-31: 64.3 million clocks, 2446 of 2446 coverage points (33 are S09's), 80 seconds; `s09=0` and `EAGA=0` beside the old Copper without a rule: 2413 of 2413, no difference.
A proof of both, and of the bus at rest, for every program: `sim/eaga/cop_same.sh`. The units behind it: `sim/eaga/regs.sh pal`; the whole machine: `sim/kick`, `copper.c`.

## Not in it

- Whether the reference is right.
- `turbo` 1, which no image uses, and changes of the configuration inputs without a reset.
- What Agnus is not: Gary, the memory controller, Denise, Paula, timing on the FPGA.
- Every register starts at 0, as on the FPGA. The Copper's five registers that are written with `=` in clocked blocks are compiled with `<=`, as synthesis sees them.
