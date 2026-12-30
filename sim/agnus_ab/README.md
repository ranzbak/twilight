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
sim/agnus_ab/mutants.sh                  # the planted faults: each must be found
sim/agnus_ab/hook.sh                     # the mode for G02 works
sim/agnus_ab/run.sh toggle random=20     # Verilator's line and toggle coverage: what was never touched
```

Used here: Verilator 5.032 (Ubuntu 25.10); 24.04 brings 5.020, not tried. The clone needs its history (no `--depth`), for the reference.

The last line is `AGNUS_AB PASS` or `AGNUS_AB FAIL`. A difference ends the run with the test, the seed, the beam position and the outputs that differ:

```
DIFFERENCE in test 4 (bitplanes), seed 1, clock 12700511, vpos 63 hpos $073 (colour clock $39)
  address_out      reference 00fff8, new 00fff9
```

`run.sh only=4` runs that test alone: every test starts with new machines and its own random numbers, so it fails at the same place. Addresses are word addresses.

| Argument | Meaning |
|---|---|
| `seed=<n>`, `random=<n>` | the seed (1) and the number of random tests (45) |
| `only=<n>` | one test: 0 to 7 the directed ones, from 8 on the random ones |
| `cover=1` | how often each coverage point was hit |

In the environment: `REF=<commit>` another reference, `SRC=<folder>` another new copy, `TAG=<name>` another build folder.

## What drives it

- The settings of the real image: no parameters, no defines, `turbo` 0 (`minimig.v` ties `cpu_speed` to 0). PAL and NTSC; OCS, ECS and AGA; A1000 on and off; floppy speed on and off.
- The CPU's side is that of `minimig_m68k_bridge.v` with turbo 0: accesses only in the even 7 MHz cycles, after an odd one without DMA; `bls` while it waits.
  Paula's audio and disk requests change once a line, at `strhor_paula`. The memory's answer is there only at the end of the cycle; before that the bus holds rubbish.
- Eight directed tests: whole frames; programmable beam modes; the Copper; the blitter; bitplanes; sprites; disk, audio and refresh; pointers and configurations.
- Random tests, each a new machine: random Copper lists, register writes at random beam positions, DMA requests and CPU traffic, from the printed seed.

A fixed list of coverage points must be reached, else the run fails: every register by CPU and Copper, every slot, FMODE with every resolution and plane, every
minterm, shift, channel set, fill mode and octant, large blits, Copper WAIT, SKIP and stops, beam modes, each pointer bit, its carry and its wrap at 2 MB in each
of the 26 pointers, and the pairs of engines that can want the same slot.

Results of 2026-12-30: the usual run is 41.5 million clocks (73 frames) in about a minute, 1309 of 1309 coverage points; all 94 faults of `mutants.txt` are found
(20 minutes with `J=4` on 16 cores). Verilator counts every line and branch reached except two default cases that cannot come, and every signal bit toggled except
those that are constant: `turbo`, bit 0 of the horizontal registers, address bits that a unit never drives, `ddfdiff`, which nothing sets.
One fault was left out because it changes nothing that can be seen: `sof && ~a1k` without `~a1k` in `agnus_bitplanedma.v` closes an A1000's window one 7 MHz
cycle earlier, where no bitplane slot is.

## For G02, the 8 MB chip RAM

`G02=1 ./run.sh` expects `address_out [22:1]` and an option input, `.chip8m(chip8m)`; for another name set `G02_PORT`, for example `G02_PORT=', .chip_8mb(chip8m)'`.

- Option off (the default): bits 22 and 21 must be 0 on every clock, all else as before. The tests write rubbish into the unused bits of the pointer registers, and
  let every pointer run over the end of 2 MB, where it must go back to 0.
- Option on, `chip8m=1`: only bits 22 and 21 may differ. The memory answers the reference's address, so both still get the same data.
- That the new bits are right with the option on is not tested here; it needs a test of its own.

## Not in it

- Whether the reference is right.
- `turbo` 1, which no image uses, and changes of the configuration inputs without a reset.
- What Agnus is not: Gary, the memory controller, Denise, Paula, timing on the FPGA.
- Every register starts at 0, as on the FPGA. The Copper's five registers that are written with `=` in clocked blocks are compiled with `<=`, as synthesis sees them.
