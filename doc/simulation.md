# Simulation

The test benches, what each one checks, and how to run it:

1. the CPU core's own benches, in the `lib/AP68080` submodule;
2. the CPU in this machine: `sim/ap080_port`, `sim/ap080_bridge`;
3. the whole machine: `sim/kick`;
4. benches in `sim/` for single modules.

Tools: Verilator 5, GHDL 5, Icarus Verilog 12 and `vasmm68k_mot`; a few older benches need Vivado's xsim. How to get
them: steps 1 and 3 of the [README](../README.md).

**Rules that save hours:**

- Icarus (`vvp`) and Verilator benches are independent of each other, so they can run in parallel. xsim benches one at a time.
- Don't edit a script or bench while a run that uses it is going.
- Several older benches overwrite **tracked reference logs** when run without `RUNTAG` (listed below). Use
  `RUNTAG=<word>` for your own runs, and check `git status` afterwards.
- Many benches have a **mutant** mode: a deliberately broken copy of the RTL that must fail. A mutant that passes
  means the bench can't see the bug. `Aborted (core dumped)` next to `FAIL (must FAIL)` is such a find.

## 1. The CPU core: `lib/AP68080`

The core is tested in its own repository; "Build and test" in [its README](https://github.com/ranzbak/AP68080#build-and-test)
has the commands.

## 2. The CPU in this machine

```bash
(cd sim/ap080_port && ./run.sh)                      # all legs and mutants, about 20 minutes on two cores
(cd sim/ap080_port && LEGS=honig MUT=0 ./run.sh)     # five legs, about a minute
(cd sim/ap080_bridge && ./run.sh)
```

- `sim/ap080_port`: the core behind `rtl/soc/ap68080_minimig.sv` in the real `rtl/soc/TG68K.vhd`, on models of the
  SDRAM, the DDR3 and the chipset's bus. Ends in `=== AP080 PORT BENCH OK`.
- `sim/ap080_bridge`: what the core caches here, and the chipset's writes into cached code.

The head of each `run.sh` lists its legs and switches.

## 3. The whole machine: `sim/kick`

The real chipset, CPU and memory controllers boot a Kickstart that you supply, or run test ROMs of our own that need
none. [sim/kick/README.md](../sim/kick/README.md) has everything. The shortest useful run, without a Commodore ROM:

```bash
bash sim/kick/run.sh AP080=1 ROM=memtest +fast=3 +slow=3 +turbo=0 +param=1 +beat=100000 +w_total=300
```

It ends in `KICK PASS`.

## 4. Module benches in `sim/`

Run from the repository root unless noted. Checked on 2026-09-25 where a
result is given.

| Bench | Tool | Command | Checks | Result |
|---|---|---|---|---|
| `sim/kbd_gate` | iverilog | `sim/kbd_gate/run.sh` | a key held when the OSD opens still sends its release to the Amiga; runs the normal and the mutant leg | normal PASS, mutant FAIL (as wanted) |
| `sim/osd_keyq` | iverilog | `sim/osd_keyq/run.sh` (add `mutant` for the teeth check) | the OSD key-event queue and the version reply's capability byte | PASS; mutant FAIL (as wanted) |
| `sim/cia_timer` | iverilog | `RUNTAG=x sim/cia_timer/run.sh` (add `inmode reload` for the mutants) | CIA timer count-source selection and the E-clock-aligned reload; its `run_<mode>/` logs are tracked, hence `RUNTAG` | PASS; both mutants FAIL (as wanted) |
| `sim/autoconfig` | iverilog | `sim/autoconfig/run.sh` (`-v` for register dumps) | which boards the autoconfig chain offers for every OSD memory setting, and where the OS puts the third Zorro III board | prints a table; the 8 rows marked FAIL are 64 MB platforms (`ram_64meg=1`), not this board |
| `sim/toccata` | Verilator | `sim/toccata/run.sh` (add `old` for the teeth check) | the Toccata sound card against UAE's behaviour and the AD1848 data sheet: registers, interrupts, sample order and rates, volume, dummy recording | PASS, 30 cases; the card of a4961d8b fails 22 of them (as wanted) |
| `sim/i2c_sender` | ghdl + iverilog | `sim/i2c_sender/run.sh` | the start-up table of the HDMI chip and the audio DAC on the I2C bus, byte by byte as the sender of v0.1 sent it, with clock stretching, another master on the bus, before and in the sender's pause, and a reset in the middle; bus timing | PASS, 5 legs |
| `sim/i2c_recovery` | Verilator | `sim/i2c_recovery/run.sh` | the I2C master of the OSD CPU (`i2c_master_mmio`): the firmware's sequences, random transfers with clock stretching, another master, a stuck SDA, the recovery of the bus; the volume of the audio DAC | PASS, 3 benches |
| `sim/ddr3` | iverilog | `cd sim/ddr3 && ./run.sh [seed]` | the DDR3 fast RAM's cache backend and clock crossing, against a behavioural memory | `DDR3 FASTRAM TB: 9 passed, 0 failed` |
| `sim/sdram_coherency` | iverilog | `cd sim/sdram_coherency && ./run.sh fast sg7 +nobg +rounds=50` | CPU and chipset sharing chip RAM through the real `sdram_ctrl` | PASS; known defects are counted apart, see below |
| `sim/sdram_timing` | iverilog | `cd sim/sdram_timing && ./run.sh fast sg7` | on which clock edge SDRAM read data arrives, per process corner | `CPU READ OK`, 0 wrong (2026-12-31) |
| `sim/ram_seq` | xsim | `sim/ram_seq/run.sh` | `ap040_ram_seq`, the unit splitter between the CPU and the RAM ports; open, gated and mutant legs | not run for this document |
| `sim/ram_seq` | ghdl + yosys | `sim/ram_seq/proof.sh [mutants]` | proof by induction that `ap040_ram_seq` does the same as the version that walked the operand byte by byte, in the builds of the SDRAM and the DDR3 | proven, 3 builds; 6 planted faults found |
| `sim/ddr3_full` | xsim | `cd sim/ddr3_full && ./run.sh [seed]` | the Zorro III fast RAM with the DDR3 controller and the Micron DDR3 model | not run; overwrites the tracked `xsim_run.log` |
| `sim/ddr3_island` | xsim | `cd sim/ddr3_island && ./run.sh [skew_ps ...]` | the DDR3 controller island at several clock skews (runs them in parallel) | not run; overwrites tracked logs |

**`sim/sdram_coherency`:** always pass `+rounds=50`; without it a leg runs well
over 15 minutes. Two defects that only Turbo chip RAM can show (writes that
reach the chipset late; with `+nobg` the line buffer that is not told of the
chipset's writes) are counted as "expected failures": no image has Turbo chip
RAM. `slowcells.v` shows that the chipset cannot read slow RAM, the other memory
that AGA gives the CPU through that port. All else fails the leg.

**Without a runner script:** `sim/rtc_spi_clock`, the older waveform
benches in `sim/toccata` (`toccata_*top_tb.sv`),
`sim/i2c_sender`, `sim/hostcpu-i2c-bridge` (Vivado simulator projects with
`.wcfg` waveform setups), `sim/autoconfig_add_snd`. (`sim/tg68vswf68ksim`,
an empty bench, and `sim/rom-hostcpu-test`, which compared the retired
EightThirtyTwo's boot ROM with an older copy, were deleted 2026-10-25; tag
`osd-832-final` has them.) The benches of
the RISC-V OSD host CPU, its boot ROM and firmware are `sim/rv_l1`,
`sim/rv_dbg`, `sim/host_bridge` and `sim/l3`; their READMEs say how to run
them.

**With a README of their own:** `sim/agnus_ab`, `sim/agnus_uae`, `sim/denise_uae` and `sim/paula_uae` (the chipset against
UAE and pictures of real Amigas), `sim/net_chain` and `sim/net_uae` (the network card), `sim/l3`, `sim/host_bridge`,
`sim/rv_l1`, `sim/rv_dbg` (the OSD's CPU and firmware), `sim/sdram_timing`, `sim/spi_cdc`. Benches with a `run.sh` that are
in neither list say in its head what they do: `sim/honig`, `sim/eaga`, `sim/natty`, `sim/chip8m`, `sim/rtg_ddr3` and others.

**Does not run here:** `sim/ddr3_cpu`, the bench of the 68040 ([why](../sim/ddr3_cpu/README.md)).
