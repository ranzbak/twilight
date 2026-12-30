# DDR3 only: can the SDRAM be dropped entirely?

Status: feasibility study and plan, 2026-12-12. Nothing built, nothing simulated, nothing
measured for this document: it is a reading of the RTL, the constraints, the firmware and the
earlier findings on branch `5.0-040-56mhz`. Claims about the RTL carry a file:line reference
(a `~` marks an approximate line). Anything that was worked out rather than read is marked
**(inferred)**.

Goal as clarified by the owner: no SDRAM chip on the IO board at all. Chip RAM with all chipset
DMA, slow RAM, Kickstart, Zorro II and III fast RAM, the RTG frame buffer, HRTmon, the audio
buffers and the OSD host CPU's memory all live on the core board's 256 MB DDR3. Partial moves
are treated only as stages on the way there.

## 1. Verdict

**Not possible with the DDR3 path as it is today. Possible in principle with a new DDR3
controller that runs inside the 16-phase chipset round, but with about one clock of margin on
the chip-RAM read, so it has to be proven on the board before any integration work starts.**

- **Hard blocker today: latency.** The chipset needs chip-RAM read data inside the same
  141 ns round in which Agnus presents the address, about 123 ns from address to data
  (section 3.1). The DDR3 island answers in about 250 ns unloaded and about 0.55-0.7 µs in the
  worst case (refresh, row change, write recovery), on an asynchronous 100 MHz clock behind a
  one-request toggle handshake (section 3.2). That is 2x to 5x too slow, and it is not
  bounded by anything the chipset can see.
- **No cache can bridge it.** 2 MB of chip RAM does not fit in block RAM, and blitter, copper
  and CPU chip cycles have addresses that are not known a round ahead (section 3.4).
- **The only route:** a round-synchronous DDR3 controller in the `clk_114` domain, DDR3 clock
  = 113.4375 MHz (legal in DLL-off mode, tCK 8.815 ns against the 8 ns minimum), commands at
  fixed phases as `sdram_ctrl` does today. On paper a 64-bit chip read completes at about
  phase 14 against a deadline of about phase 15 (section 3.3). Refresh (tRFC is longer than
  one round) and chip writes (they run 3 phases into the next round) fit only if the chip bus
  never uses two consecutive rounds, which the earlier findings say but no assertion checks.
- **Conditions before committing:**
  1. the two open DDR3 faults are closed (the intermittent boot Guru of 2026-09 and the Guru
     #80000006 on the 256 MB image). Today they cost a fast-RAM board; with DDR3 only they
     hit Kickstart, chip RAM and the OSD firmware itself;
  1. gate A: the existing PHY runs clean at 113.4375 MHz on clocks derived from `clk_114`
     (BIST over 256 MB, cold and warm);
  1. gate B: a shadow run on the board, DDR3 fed the real chip-bus traffic next to the SDRAM,
     zero mismatches and zero deadline misses over demos, blitter load and AGA FMODE 3.
- **Recommended route:** do stages S0 to S4 of section 5 with the SDRAM still fitted. They are
  cheap relative to the whole, each is useful or at least harmless on its own, and S2 and S4
  are the two go/no-go gates. Only after gate B move the regions over (S5) and delete the
  SDRAM (S6). If gate A or B fails, the answer is "no, keep the SDRAM", and nothing shipped has
  been made worse.
- **Rough size:** 6 to 8 weeks of focused work to S6, with both gates inside the first two to
  three weeks.

What is gained: an IO board without the SDRAM (39 FPGA pins and the 16-bit bus free), the
marginal SDRAM read path and its failing timing path gone, one memory with 256 MB instead of
32 MB + 256 MB. What is lost: two independent memories. Today the CPU's DDR3 fast RAM runs in
parallel with chip DMA and RTG scan-out on the SDRAM; afterwards everything shares one data
bus (section 3.5), and a DDR3 that fails to initialise leaves no working machine and no OSD.

## 2. Today's memory map and who uses which memory

### 2.1 SDRAM (32 MB, 16-bit, on the IO board)

One controller, `rtl/sdram/sdram_ctrl.v`, instantiated at `rtl/soc/minimig_virtual_top.v:844`.
One 16-phase round at 113.4375 MHz is one 7.09 MHz chipset period (141 ns); the phase counter
restarts on the falling edge of `clk7_en` (`sdram_ctrl.v:412`). Two access slots per round on
different banks, 8 words each: 113 MB/s per slot, 227 MB/s in all
(`findings/ap68040/memory-masters.md`).

| Client           | Port (`sdram_ctrl.v`)                                                                              | What is stored                                                                                                                                                                                                                                             | Slot and priority                                                    | Timing requirement                                                                                                                |
| ---------------- | -------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------- |
| Chip bus         | `chipAddr/chipRW/chip_dma/chipWR/chipWR2/chipRD/chip48`, wired at `minimig_virtual_top.v:~886-897` | chip RAM, slow RAM, Kickstart, HRTmon, everything the chipset's bank mapper addresses (`rtl/minimig/minimig_sram_bridge.v:~138-141`); used by all DMA (bitplanes, sprites, copper, blitter, audio, disk) and by CPU cycles on the 7 MHz bus                | slot 1, always wins (`:558`), bank 0 only                            | **hard**: address sampled at ph1, word 1 in `chipRD` at ph9, words 2-4 in `chip48` at ph10-12 (`:~330-338`), every round if asked |
| Refresh          | internal                                                                                           | -                                                                                                                                                                                                                                                          | slot 1, after chip (`:571`), one per 51 rounds (`:113`)              | may be held off "two more rounds"                                                                                                 |
| CPU              | unit port `cpu_req/cpu_wadr/...` through `cpu_cache_new` (`:~293-321`)                             | Zorro II fast RAM, Zorro III board 1 (and 2 on 64 MB platforms), Turbo chip RAM, Turbo Kickstart, Turbo slow RAM, the `$EC0000` audio buffer (`rtl/soc/TG68K.vhd:921`)                                                                                     | slot 1 after refresh, slot 2 after RTG; slot 2 never bank 0 (`:451`) | none; the CPU waits for `cpu_ack`                                                                                                 |
| RTG scan-out     | `rtgAddr/rtgce/rtgfill/rtgRd`, fed by `VideoStream myvs` (`minimig_virtual_top.v:539`)             | the frame buffer, which lives in Zorro II fast RAM                                                                                                                                                                                                         | slot 2, first priority (`:696`)                                      | sustained bandwidth; the FIFO must not underrun                                                                                   |
| Audio stream     | `audAddr/audce/audfill/audRd`, `VideoStream myaudiostream` (`minimig_virtual_top.v:~624`)          | the `$EC0000` buffer (SDRAM `0x6f0000`, `minimig_virtual_top.v:598`): drive sounds, WavPlay, CD audio                                                                                                                                                      | slot 1 after the CPU (`:604`)                                        | 0.2 MB/s                                                                                                                          |
| Host CPU         | `hostAddr/hostWR/hostRD/hostce`, through `hostcache` in `rtl/host/host_bridge.vhd:~266`            | the OSD firmware itself (loaded to `0x2000`, must end below `0x70000`, `fw/ctrl/arch/firmware.ld`), its data, bss and buffers; and every upload into Amiga memory (Kickstart, HRTmon, boot diagnostics) through the address mangling at `sdram_ctrl.v:287` | slot 1, last (`:614`)                                                | none, but it is the machine's only way to get a Kickstart                                                                         |
| Chip write snoop | `snoop_act`, `snoop_stb_out` (`:~185-200`)                                                         | -                                                                                                                                                                                                                                                          | -                                                                    | every chip-bus write is shown to the CPU caches                                                                                   |

Two things the SDRAM controller provides that are not memory:

- the **CPU and chipset clock enables** `enaWRreg`, `ena7RDreg`, `ena7WRreg`, generated from
  its phase counter (`sdram_ctrl.v:~350-375`, phase list in
  `rtl/sdram/cpu_enable_cadence.v`);
- the **system reset release** `reset_out = init_done` (`sdram_ctrl.v:268`), which is the
  reset of the host CPU and cfide (`minimig_virtual_top.v:~1432, ~1458`).

Amiga-side map as built (`doc/hardware.md`, decode in `rtl/soc/TG68K.vhd:889-921`, SDRAM
address mangling at `TG68K.vhd:1220-1225`): chip RAM `$000000-$1FFFFF`, Zorro II
`$200000-$9FFFFF`, HRTmon `$A10000`, slow RAM `$C00000-$D7FFFF`, extended ROM `$E00000`, audio
buffer `$EC0000`, Kickstart `$F80000`, Zorro III board 1 `$40000000` (16 MB, SDRAM).

### 2.2 DDR3 (256 MB, MT41K128M16, on the core board)

| Piece       | Where                                                                       | What it does                                                                                                                                                                                                                                                                                                                                                                                                                     |
| ----------- | --------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Island      | `rtl/ddr3/ddr3_top.v`, instantiated at `rtl/soc/minimig_openaars_top.v:729` | own PLL from the 50 MHz crystal: 100 / 400 / 400@90° / 200 MHz (`rtl/ddr3/ddr3_pll.v:13-16, 47-53`); vendored controller `ddr3_core` at `DDR_MHZ(100)` (`ddr3_top.v:267`), DLL-off (`lib/core_ddr3_controller/src_v/ddr3_core.sv:120`), CL 6 / CWL 6; PHY `ddr3_dfi_phy` with a read path oversampled off clk400, `TPHY_RDLAT(5)` / `RDSEL_INIT(11)` measured on the board and fixed at build time (`ddr3_top.v:~320-335`); BIST |
| Port        | `ddr3_top.v` header                                                         | native 128-bit request port: one 16-byte line per request, 16 byte enables, valid/accept, one `resp_valid` per request                                                                                                                                                                                                                                                                                                           |
| CDC         | `rtl/ddr3/ddr3_cdc.v`                                                       | toggle handshake between `clk_114` and the asynchronous 100 MHz; exactly one request in flight (`:167`)                                                                                                                                                                                                                                                                                                                          |
| Only client | `rtl/ddr3/ddr3_fastram.v`, instantiated at `minimig_virtual_top.v:~925`     | a second `cpu_cache_new` (28 address bits) with the line fill and the posted write turned into one 128-bit request; serves Zorro III board 3 only (`TG68K.vhd:919`), 256 MB at the base the OS assigns                                                                                                                                                                                                                           |

Nothing but the CPU touches the DDR3 today: no DMA, no RTG, no host port, no snoop
(`ddr3_fastram.v:~268-271`).

## 3. The core question: can a DDR3 path meet the chipset's demands?

### 3.1 What the chip bus needs

- **When the address is known.** Agnus presents the address after `clk7_en`; `sdram_ctrl`
  samples it at ph1 and issues ACTIVE (`sdram_ctrl.v:558-568`). There is no earlier point
  without changing Agnus.
- **When the data is consumed.** Denise latches bitplane data, 16 bits plus the 48 bits of
  `chip48`, on `clk7_en` (`rtl/minimig/denise_bitplanes.v:~157-176`); the m68k bridge latches
  likewise (`rtl/minimig/minimig_m68k_bridge.v:~249`). `clk7_en` falls just before ph1, so the
  deadline is the end of the same round, about ph15 **(inferred** from `sdram_ctrl.v:412` and
  the consumers; `findings/fastslot/results.md` puts the bridge's latch at phase 12, so the
  real deadline may be up to three phases earlier and must be measured in S0).
- **Budget:** ph1 to ph15 = 14 clocks of 8.815 ns = **123 ns**, for up to **64 bits** (AGA
  FMODE 3 bitplanes and sprites take all four words in one slot). The SDRAM delivers at
  ph9-ph12, so it has 3 to 6 clocks of slack today.
- **Writes:** the write data is taken at ph8 and ph10 (`sdram_ctrl.v:~668, ~722`).
- **How often.** `sdram_ctrl` will serve a chip access in every round. According to
  `findings/fastslot/results.md` the chip bus asks at most once per CCK (two rounds, 282 ns):
  Agnus owns one half, the CPU gets a slot only when that half was free, and never in
  consecutive CCKs. No bench asserts this; it becomes load-bearing below.
- **Bandwidth:** 8 bytes per CCK is 28 MB/s, 57 MB/s if every round were used
  (`memory-masters.md`). Bandwidth is not the problem; bounded latency is.
- **Coherency:** a chip-bus write must be visible to the next chip-bus read and to the CPU
  caches (the snoop).

### 3.2 What the DDR3 island delivers today

| Step                                            | Cost                                                                                                         | Source                                                         |
| ----------------------------------------------- | ------------------------------------------------------------------------------------------------------------ | -------------------------------------------------------------- |
| Request toggle into the island, 2 flops + state | 2-3 clk100, 20-30 ns                                                                                         | `ddr3_cdc.v:204, ~218-228`                                     |
| Idle -> ACTIVATE -> tRCD -> READ                | 1 + 2 clk100                                                                                                 | `ddr3_core.sv:~224-228`, `ddr3_dfi_seq.sv:82`                  |
| Read latency + PHY + 8 beats                    | about 9-10 clk100                                                                                            | `ddr3_top.v:265-266, 333` **(inferred)**                       |
| Ack toggle back, 2 flops + capture              | 3 `clk_114`, 26 ns                                                                                           | `ddr3_cdc.v:~165-190`                                          |
| **Unloaded total**                              | **about 190-250 ns**                                                                                         | matches `findings/ddr3/design.md`, "≈ 250 ns unloaded"         |
| Row open on another row of the bank             | + PRECHARGE + tRP, 3 clk100                                                                                  | `ddr3_core.sv:~221-224`; rows are left open, no auto-precharge |
| Command spacing after a write                   | up to 17 clk100 (`DDR_RW_NONSEQ_CYCLES` = 4 + 8 + 6)                                                         | `ddr3_dfi_seq.sv:85-88`                                        |
| Refresh due                                     | PRECHARGE all + 26 clk100 (tRFC coded as 260 ns), every 781 clk100 = 7.8 µs, taken whenever the core is idle | `ddr3_core.sv:99, ~207-212`, `ddr3_dfi_seq.sv:84`              |
| **Worst case**                                  | **about 0.55-0.7 µs (inferred)**                                                                             | sum of the above                                               |

Throughput through the one-request port is at best 16 bytes per ~200 ns, about 80 MB/s, for
all clients together. Chip DMA (28 MB/s) plus RTG at 1280x720 16 bpp (110 MB/s during active
video, `memory-masters.md`) plus the CPU do not fit even before latency is considered.

No measured latency exists in the tree. The closest number is from `sim/ddr3_cpu`: about
6.7 µs of simulated time per cache line, bound by the 68k program, not by the island
(`findings/ddr3/bringup.md`, "It has teeth" section).

Other properties that matter for "everything on it":

- The read capture is a fixed, hand-measured sample point (`ddr3_top.v:~320-335`). There is no
  training at start-up and no tracking. DLL-off tDQSCK is 1-10 ns over process, voltage and
  temperature (`findings/ap68040/ddr3-dll-off.md`).
- DLL-off is "targeted, but not guaranteed" by Micron (same document).
- Two unexplained faults: the intermittent boot Guru at DDR3 offset `$32E8` (open since
  2026-09-06, `bringup.md`), and a Guru #80000006 on the 256 MB image (commit `0f8372e4`).
- `doc/backlog.md:278` "DDR3-only fast RAM shows 10 MB" is diagnosed as a decode overlap, not
  a memory fault.

**Result: 123 ns needed, 250 ns typical, up to 700 ns worst, asynchronous and unbounded from
the chipset's point of view. The island as built cannot carry chip RAM.** The earlier
analysis said the same (`memory-masters.md`: chip "never" on a controller whose refresh
stalls are not deterministic; `design.md`, "Later stages": "needs the refresh-hiding scheduler
and a redesigned round").

### 3.3 What a round-synchronous DDR3 controller could deliver

Run the DDR3 clock at `clk_114` itself and schedule commands by phase, as `sdram_ctrl` does.
113.4375 MHz is tCK = 8.815 ns, inside the DLL-off limit of 8 ns. All of this is **inferred**
from datasheet figures quoted in `ddr3-dll-off.md` (tRCD/tRP 13.75 ns, RL = 5 in DLL-off,
CWL 6, tRFC 160 ns for 2 Gb, tWR 15 ns):

Chip read, 64 bits:

| Phase     | Event                                                   |
| --------- | ------------------------------------------------------- |
| ph1       | address sampled, slot decided                           |
| ph2       | ACTIVATE on the pins                                    |
| ph4       | READ (tRCD = 2 CK)                                      |
| ph9       | first beat (RL = 5), plus tDQSCK 1-10 ns                |
| ph11-ph12 | fourth beat: all 64 bits on the pins (2 CK of DDR data) |
| ph13-ph14 | captured, aligned, in `clk_114` registers               |
| ph15      | deadline (if the S0 measurement confirms it)            |

**Slack: about one clock (8.8 ns), against 3-6 clocks on the SDRAM today.** It shrinks to
nothing if tDQSCK sits at the top of its range or if the real deadline is ph12-ph13. A 16-bit
fetch (FMODE 0, copper, blitter, audio, disk) needs only the first beat and has about 3 clocks.

Running the DDR3 at `clk_114` / 2 (56.7 MHz), the easy clocking, does not work for chip RAM:
RL = 5 CK alone is 88 ns and the data ends around ph18.

Chip write: WRITE at ph8 at the latest, data at ph14-ph15 (CWL 6), tWR 2 CK, PRECHARGE at
ph17, tRP 2 CK, bank free at **ph19 = ph3 of the next round**. A chip access in the very next
round would have to activate the same bank at ph2. So either chip slots never use two
consecutive rounds (section 3.1, to be asserted), or chip writes are posted into a one-line
register with forwarding and written in a free round.

Refresh: tRFC = 160 ns = 19 CK, longer than a 16-phase round, every 7.8 µs (28 CCK); JEDEC
allows postponing up to 8. After a chip **read** the bank is free at about ph14-ph15, and 19 CK
later is ph1-ph2 of the round after next: a refresh fits between two chip reads that are one
CCK apart with zero to one clock to spare, and does not fit after a chip write. The scheduler
has to pick its moments (after reads, in idle rounds, in blanking) and prove that 8 postponed
refreshes are never exceeded under blitter-nasty plus full bitplane DMA. This is the
"refresh-hiding scheduler" `design.md` names. During a refresh nobody else gets the bus.

PHY at 113.4 MHz: the existing PHY needs a 4x bit clock (453.75 MHz), the same at 90°, and an
IDELAYCTRL reference of 190-210 MHz, all phase-locked to `clk_114`. A PLLE2 fed from `clk_114`
with x12 (VCO 1361.25 MHz), /3 = 453.75 MHz, /7 = 194.5 MHz would give them **(inferred;** VCO
range, the cascaded-PLL jitter, and the OSERDES/ISERDES rate of 907.5 Mb/s against the -2
speed grade limit must be checked in DS181 before S2). The alternative is to rework the PHY to
2x oversampling. Either way the sample point has to be re-found, and a start-up sweep that
picks the window centre by itself should replace the hand-set constant: with everything on the
DDR3 there is no machine left to run a BIST from if the window moves.

### 3.4 Could a chip-RAM cache, prefetch or line buffer bridge the gap instead?

No, not as a replacement for same-round access.

- **Full copy in block RAM:** chip RAM is 2 MB; the XC7A100T has 135 RAMB36, 4.86 Mbit, about
  607 KB in all, and the image already uses about 60 tiles (`doc/build-program-test.md:142`).
- **Prefetch per DMA channel:** bitplane, sprite, audio and disk pointers are sequential, so
  line buffers could be filled ahead of use. The blitter's addresses are computed per word,
  the copper jumps, and CPU chip cycles are arbitrary. Those three still need an answer in the
  round the address appears.
- **Coherency:** every prefetched line would have to be checked against every chip-bus write
  (blitter into a displayed bitmap, CPU into a copper list that runs a few lines later,
  self-modifying copper lists). That is a snoop on each buffer, plus an invalidate and
  re-fetch path that again needs bounded latency.
- **Stalling the chipset on a miss** breaks the cycle-exact DMA timing, the video timing into
  the scaler and the audio rate. Not an option.

A prefetch for display DMA could take load off a round-synchronous controller later (more free
rounds for refresh and for the CPU). It does not remove the need for that controller. Cost if
ever wanted: about 8-10 block RAMs and a snoop per channel **(inferred)**.

### 3.5 What works today only because there are two memories

| Today                                                                                                                         | With one DDR3                                                                                                                                                                                                                                                                        |
| ----------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| The CPU's 256 MB fast RAM (island) runs in parallel with chip DMA and RTG scan-out (SDRAM).                                   | One data bus. Peak is 16 bytes per 4 CK = 454 MB/s, but only with bursts interleaved across the 8 banks. A first design with two bursts per round gives 227 MB/s, the same total as the SDRAM alone today, so in RTG modes (110 MB/s) the CPU's fast RAM gets slower than it is now. |
| RTG scan-out owns SDRAM slot 2 while chip DMA owns slot 1; they never meet because of the bank rule (`sdram_ctrl.v:445-459`). | Same idea with DDR3 banks; the address map must put chip RAM, the frame buffer and fast RAM in different banks (the vendored core's row-bank-column mapping spreads lines over banks, `ddr3_core.sv:~163-170`).                                                                      |
| Refresh hides in slot 1 while slot 2 keeps running (`sdram_ctrl.v:571`).                                                      | DDR3 refresh stops everything for 19 CK. The RTG FIFO (`VideoStream`) must ride through it; its depth has to be checked.                                                                                                                                                             |
| Two `cpu_cache_new` instances, one per memory.                                                                                | One instance; one write buffer. Simpler, but Zorro III and Turbo chip traffic now evict each other.                                                                                                                                                                                  |
| The OSD host has its RAM on the SDRAM; a dead DDR3 costs only fast RAM, and the BIST image can diagnose it.                   | A dead or marginal DDR3 means no OSD firmware (it lives in RAM), no Kickstart, no picture. Only the 8 KB boot ROM and UART 1 are left to report it.                                                                                                                                  |
| Host uploads (Kickstart, HRTmon) go into SDRAM bank 0 with the lowest priority while the 68040 is held in reset.              | Same, through a host port on the new controller. No parallelism was used here; nothing is lost.                                                                                                                                                                                      |
| System reset release and the CPU/chipset enables come from `sdram_ctrl`.                                                      | They must come from a module of their own (stage S1).                                                                                                                                                                                                                                |
| The DDR3 faults show up as a Guru in programs using fast RAM.                                                                 | They show up as failed boots and corrupted chip RAM.                                                                                                                                                                                                                                 |

## 4. Stages on the way to "no SDRAM" (cheapest first)

These are not alternative end states. Each one is a point where the work can stop with a
working image if a gate fails.

| Stage                                                                   | What moves                                                                        | Risk                                                              | Rough effort | Worth having on its own?                            |
| ----------------------------------------------------------------------- | --------------------------------------------------------------------------------- | ----------------------------------------------------------------- | ------------ | --------------------------------------------------- |
| a. CPU-only regions (Zorro II without RTG, Zorro III board 1)           | decode in `TG68K.vhd` only; the island and `ddr3_fastram` as they are             | low; needs the open Gurus closed                                  | days         | yes: frees SDRAM slots for the chipset and RTG      |
| b. Streamed regions (RTG frame buffer, audio buffer) and the host's RAM | needs a multi-client DDR3 port with a bandwidth-guaranteed stream and a host port | medium                                                            | 1-2 weeks    | yes: this is the split `memory-masters.md` proposed |
| c. Chip bus (chip RAM, slow RAM, Kickstart, HRTmon)                     | needs the round-synchronous controller of section 3.3                             | **high: one clock of margin, refresh scheduling, PHY at 113 MHz** | 3-4 weeks    | no: only as the step before removing the SDRAM      |
| d. SDRAM removed                                                        | ports, constraints, clock output, build variant, docs                             | low once c is proven                                              | days         | this is the goal                                    |

Stages a and b on the *current* island would be throw-away work for the goal, because stage c
replaces the island's clocking and controller. The plan below therefore builds the new
controller first, with the SDRAM as a reference next to it, and moves the regions onto it
in the order a, b, c.

## 5. Plan for the goal (SDRAM removed)

Rules for every step: implementers work in their own worktree and branch; focused bench legs
while iterating, the full bench set once per stage; one full FPGA image per stage, not per
step; at most one Vivado on the machine; every test image is run from a **copy** of the hard
disk image or with the HDF unmounted; the board is left on the shipping image.

### S0. Measurements and paper checks (no RTL change in the build)

| #    | Step                                                                                                                                                                  | Files                                                                                   | Verified by                                                                             |
| ---- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------- |
| S0.1 | Assert the chip-slot rules: never two consecutive rounds with a chip access; where the read data is really latched (phase of the last consumer). Bench-only monitors. | `sim/chip32/chip32_tb.v`, `sim/sdram_coherency/sdram_coherency_tb.v`                    | the benches pass with the monitors on; the deadline phase is written into this document |
| S0.2 | The same two facts on the board: an ILA histogram of "chip slot in round N and N+1" and of the latch phase, over demos, a blitter test and an FMODE 3 screen.         | reuse the phase-histogram ILA flow (`tools/vivado/ila_phase_hist.tcl`, `phase_hist.py`) | histogram: zero consecutive slots, or a count that decides "posted chip write needed"   |
| S0.3 | Datasheet check of the 113.4 MHz clocking: PLLE2 VCO range, cascaded PLL from `clk_114`, OSERDES/ISERDES rate at -2, BUFG count.                                      | none (DS181, UG472)                                                                     | a table in `findings/ddr3/`                                                             |
| S0.4 | Phase-accurate schedule on paper: chip read, chip write, refresh after read, two interleaved client bursts, all with the Micron timing parameters.                    | new section in this file                                                                | reviewed; every tXX named with its margin in CK                                         |
| S0.5 | Close the two open DDR3 Gurus, or at least reproduce them with the capture `bringup.md` asks for (trigger on `ddr_ready`).                                            | existing ILA scripts                                                                    | the fault is explained; this is a precondition for S5, not for S1-S4                    |

Stop here if S0.1/S0.2 put the deadline at ph12 or earlier: the 64-bit read then misses by
design and only a faster-than-113 MHz DDR3 clock (not legal in DLL-off below tCK 8 ns: 125 MHz
is the ceiling and buys half a clock) or a DLL-on design with a calibrated PHY would help.

### S1. Take the round phase and the reset release out of `sdram_ctrl` (no behaviour change)

| #    | Step                                                                                                                                                                                 | Files                                                                                                             | Verified by                                                                                                              |
| ---- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ----------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------ |
| S1.1 | New `rtl/sdram/round_phase.v`: the phase counter (`sdram_ctrl.v:410-435`), the three enables (through `cpu_enable_cadence`), nothing else. `sdram_ctrl` takes the phase as an input. | `rtl/sdram/round_phase.v` (new), `rtl/sdram/sdram_ctrl.v`, `rtl/soc/minimig_virtual_top.v`, `rtl/sdram/sdram.qip` | `sim/sdram_timing`, `sim/sdram_coherency`, `sim/cpu_cache_sdram`, `sim/chip32` unchanged results; one `sim/ddr3_cpu` leg |
| S1.2 | `reset_out` becomes "all fitted memories ready" in `minimig_virtual_top.v` instead of the SDRAM's `init_done`. With the SDRAM fitted it is the same signal.                          | `rtl/soc/minimig_virtual_top.v`                                                                                   | same benches; board boot of the stage image                                                                              |

### S2. Gate A: the DDR3 PHY at 113.4375 MHz, phase-locked to `clk_114`

| #    | Step                                                                                                                                                                         | Files                                                                                                   | Verified by                                                                                                                                   |
| ---- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------- |
| S2.1 | Small out-of-context test project first (PLL + PHY + BIST only), per the "iterate small" rule.                                                                               | `rtl/ddr3/ddr3_pll.v` (input and divisors behind a parameter), `tools/vivado/` OOC script               | timing of the PHY clocks closes; utilisation                                                                                                  |
| S2.2 | Island on the new clocks; `ddr3_core` at `DDR_MHZ(113)`; `ddr3_cdc` stays (it works for related clocks too). The machine is otherwise unchanged: board 3 on DDR3 as today.   | `rtl/ddr3/ddr3_top.v`, `rtl/ddr3/ddr3_pll.v`, `fpga/openaars/aars_v5.0/xc7a100t/ddr3.xdc`, `clocks.xdc` | `sim/ddr3_island` (all skew legs), `sim/ddr3`, `sim/ddr3_full`                                                                                |
| S2.3 | Start-up read-window sweep in RTL: step `rdlat/rdsel` (the BIST already has the hooks, `ddr3_top.v:~60-66`), pick the centre, expose "calibration failed".                   | `rtl/ddr3/ddr3_bist.v` or a new `rtl/ddr3/ddr3_autotune.v`, `ddr3_top.v`                                | `sim/ddr3_island` with the three skew settings finds each centre; board: the chosen value matches a manual `tools/vivado/ddr3_bist.tcl` sweep |
| S2.4 | Board: BIST, all seven patterns over 256 MB, cold and after 30 minutes warm; window width in taps recorded. Then a normal boot with fast RAM = DDR3 and the usual RAM tests. | `tools/vivado/build_bist.tcl`, `ddr3_bist.tcl`                                                          | 0 errors; window at least as wide (in ns) as at 100 MHz                                                                                       |

**Gate A:** fail = no clean window at 113 MHz or a window that moves out when warm. Then
DDR3-only is off; the island goes back to 100 MHz. Pass = also a faster fast-RAM board for
the shipping image.

### S3. The round-synchronous controller

New module `rtl/ddr3/ddr3_round_ctrl.v` in the `clk_114` domain, replacing `ddr3_core` (the
vendored state machine has no notion of phases, leaves rows open and refreshes when it
likes). The PHY and, if it fits the schedule, `ddr3_dfi_seq` are reused. Its client ports are
**the same as `sdram_ctrl`'s** so that the top level can switch per client:

```
// chip bus        chipAddr[23:1] chipRW chip_dma chipU/L chipU2/L2 chipWR chipWR2 -> chipRD chip48
// CPU unit port   cpu_req cpu_we cpu_ir cpu_wadr[27:1] cpu_bs cpu_wdat -> cpu_rdat cpu_ack cpu_hit
// RTG stream      rtgAddr rtgce -> rtgfill rtgRd
// audio stream    audAddr audce -> audfill audRd
// host            hostAddr hostWR hostce hostwe hostbytesel -> hostRD hostena
// snoop           snoop_stb_out snoop_addr_out (+ the feed into its own cpu_cache_new)
// phase           from round_phase.v;  ready: init and calibration done
```

| #    | Step                                                                                                                                                                                                                                                                                                               | Files                                                                              | Verified by                                                                                                                                                                                                                 |
| ---- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ---------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| S3.1 | Init and mode registers (DLL-off, CL 6, CWL 6), refresh counter with postponing, one access slot: chip read/write at the phases of S0.4.                                                                                                                                                                           | `rtl/ddr3/ddr3_round_ctrl.v` (new)                                                 | new bench `sim/ddr3_round` (xsim, Micron model, as `sim/ddr3_island`): chip reads of 16 and 64 bits, **assertion on the delivery phase**, writes, read-after-write in the next allowed round, Micron model timing checks on |
| S3.2 | Refresh scheduling (after reads, idle rounds), with the worst-case chip pattern from S0.                                                                                                                                                                                                                           | same                                                                               | `sim/ddr3_round`: a DMA-saturated pattern for 100 ms of refresh intervals; assertion "never more than 8 postponed"                                                                                                          |
| S3.3 | Second and third client slots: CPU line fill and posted write (through `cpu_cache_new`, AW 28), RTG and audio streams, host. Bank-aware interleaving.                                                                                                                                                              | same; address map constants in one header                                          | `sim/ddr3_round`: the `sim/sdram_coherency` and `sim/chip32` stimulus retargeted (CPU and chip bus on the same chip-RAM words, snoop); RTG stream with a "never underruns at 110 MB/s" check; host read/write               |
| S3.4 | Address map inside the DDR3: the first 16 MB laid out exactly like the SDRAM's 26-bit space as the chipset, the CPU mangling (`TG68K.vhd:1220-1225`), the RTG mangling (`minimig_virtual_top.v:~534-537`) and the host mangling (`sdram_ctrl.v:287`) produce it; Zorro III RAM above. No firmware address changes. | `rtl/ddr3/ddr3_round_ctrl.v`                                                       | `sim/ddr3_round` address-alias test (as `sim/ddr3` test j)                                                                                                                                                                  |
| S3.5 | CPU-level proof.                                                                                                                                                                                                                                                                                                   | `sim/ddr3_cpu` gets a leg with the SDRAM-side model replaced by the new controller | the 68k program passes; legs one at a time, with `RUNTAG`                                                                                                                                                                   |

### S4. Gate B: shadow mode on the board (SDRAM still authoritative)

| #    | Step                                                                                                                                                                                                                                                                                                                                                                                                                          | Files                                                                                             | Verified by                                                                           |
| ---- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------- |
| S4.1 | Build parameter `DDR3_SHADOW=1`: `ddr3_round_ctrl` receives the same chip-bus requests as `sdram_ctrl`, in the same rounds; host writes into bank 0 are mirrored so both memories hold the same Kickstart. A comparator counts read mismatches, late deliveries (phase), and refresh postponements; counters on a VIO or the host's debug bridge. The DDR3 fast-RAM board is off in this image (the DDR3 has one controller). | `rtl/soc/minimig_virtual_top.v`, `rtl/soc/minimig_openaars_top.v`, `tools/vivado/build_ap040.tcl` | first in `sim/ddr3_round` with both controllers side by side                          |
| S4.2 | Board runs: Workbench, AGA demos with FMODE 3, blitter-heavy programs, floppy and hard disk activity, a CD audio track, 30 minutes warm.                                                                                                                                                                                                                                                                                      | -                                                                                                 | **all three counters zero**; any non-zero mismatch is captured with address and phase |

**Gate B:** fail = DDR3-only is off, or back to S0.4 with the measured failure. Pass = the
chip path is proven on real traffic without ever having risked a disk image.

### S5. Move the clients, one build parameter at a time

One generic `MEM_ON_DDR3` with a bit per client, so each move is one build and can be bisected.

| #    | Client                                                                                                                                                                                                        | Files                                                                                                                                                                                        | Verified by                                                                                                                                                                   |
| ---- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| S5.1 | CPU regions: Zorro II, Zorro III; `ddr3_fastram` and the island's CDC retire; one `cpu_cache_new`. Board layout: section 6, question 3.                                                                       | `rtl/soc/TG68K.vhd` (`sel_ram`/`sel_ddr`, one RAM port), `rtl/soc/minimig_virtual_top.v`, `rtl/minimig/minimig_autoconfig.v` and `minimig_autoconfig_rom.v` (sizes), `rtl/minimig/minimig.v` | `sim/autoconfig`, `sim/ddr3_cpu`, `sim/ram_seq`; board: RAM tests, cputest set                                                                                                |
| S5.2 | RTG and audio streams.                                                                                                                                                                                        | `rtl/soc/minimig_virtual_top.v`                                                                                                                                                              | `sim/ddr3_round` stream legs; board: RTG 1:1 and scaled, WavPlay, drive sounds, CD audio                                                                                      |
| S5.3 | Host RAM and uploads. The boot ROM gains a short RAM check before loading `RV32OSDB.BIN` and an error code on UART 1 and on the OSD text layer if calibration failed (the ROM is 8 KB: check the size first). | `rtl/host/host_bridge.vhd` wiring in `minimig_virtual_top.v`, `fw/ctrl_boot/boot.c`, regenerated `fw/ctrl_boot/OSDBoot_rv_ROM.vhd`                                                           | `sim/host_bridge`, `sim/rv_l1`, `sim/l3`; board: firmware loads, verify passes, OSD works with the 68040 in reset                                                             |
| S5.4 | Chip bus (chip RAM, slow RAM, Kickstart, HRTmon, Turbo modes, snoop). The SDRAM is now idle but still fitted.                                                                                                 | `rtl/soc/minimig_virtual_top.v`                                                                                                                                                              | `sim/chip32`, `sim/sdram_coherency` stimulus on the new controller, `sim/minimig_cpu`; board: the S4.2 list again, plus HRTmon, plus the demo set used for the chip-slot work |

### S6. Remove the SDRAM

| #    | Step                                                                                                                                                                                               | Files                                                                                                             | Verified by                                                                            |
| ---- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------- |
| S6.1 | Top level: drop `dr_*` (`minimig_openaars_top.v:122-132`), the `SDRAM_*` ports and the `sdram_ctrl` instance behind a `HAVE_SDRAM=0` generic; `clk_sdram` output unused.                           | `rtl/soc/minimig_openaars_top.v`, `rtl/soc/minimig_virtual_top.v`, `rtl/clock/amiga_clk.v`, `amiga_clk_xilinx.v`  | elaboration with both settings; `sim/minimig_cpu`                                      |
| S6.2 | Constraints: `sdram.xdc` out of the no-SDRAM build, the `clk_sd_114` lines in `clocks.xdc`, the SDRAM references in `cpu.xdc`, `cpu_r2.xdc`, `wizard.xdc`; `ddr3.xdc` loses the CDC exceptions.    | `fpga/openaars/aars_v5.0/xc7a100t/*.xdc`, `tools/vivado/build_ap040.tcl` (a `BOARD`/`SDRAM=0` switch)             | `report_exceptions` and `report_cdc` clean; timing met without the old SDRAM read path |
| S6.3 | Firmware: memory menu (the "Boards: DDR3 only" choice goes; Zorro III sizes), `ram_64meg`-style platform flags, version check between firmware and bitstream.                                      | `fw/ctrl/menu.c`, `fw/ctrl/config.c`, `fw/ctrl/minimig_cfg.h`, `rtl/minimig/userio.v`                             | `sim/osd_status`, firmware host tests under `fw/ctrl/test`; board                      |
| S6.4 | Docs: memory map and board table, build variants, backlog.                                                                                                                                         | `doc/hardware.md`, `doc/building.md`, `README.md`, `doc/backlog.md`, `findings/ddr3/design.md` (superseded notes) | mdformat                                                                               |
| S6.5 | Board: the same image on an IO board with the SDRAM fitted and on one without (or with the SDRAM pins left unconnected). Full regression list of S5.4, cold and warm, power cycles, 20 cold boots. | -                                                                                                                 | all pass                                                                               |

What S6 frees: 39 FPGA pins on the header, all LVTTL 3.3 V (`sdram.xdc:5-53`): 13 address,
16 data, 2 bank, 2 mask, CS, RAS, CAS, WE, CKE, clock. One MMCM output and its BUFG
(`clk_sd_114`, `clocks.xdc:9`). The SDRAM read path that is "one edge marginal at the slow
corner" (`sdram.xdc:~88-95`) and its multicycle exceptions. On the IO board: the SDRAM, its
decoupling, and a contiguous 16-bit bus plus 23 control lines for something else.

Other tops (mist, chameleon, de0, de10, virtual) keep `sdram_ctrl` and are not built; S1
touches a file they share, so the last tag that builds them should be named in the commit.

## 6. Open questions

1. **Is one clock of margin acceptable as a design basis**, given that DLL-off timing is not
   guaranteed by the vendor and tDQSCK moves with temperature? If not, the honest answer to
   "DDR3 only" is no for this DRAM mode, and the work stops after S0.
1. **Is there an IO board (or a planned one) without the SDRAM**, and should one image serve
   both, or is a separate `BOARD` variant fine? Should the shipping image for boards that do
   have the SDRAM stay on the two-memory design (it has more parallelism)?
1. **Zorro III layout on a 256 MB chip.** 16 MB go to the motherboard area (chip, slow, ROM,
   host, Zorro II). A Zorro III board is a power of two: one 128 MB board, or 128 + 64 + 32 MB
   as three boards?
1. **RTG with one memory:** is a slower CPU in fast RAM during RTG scan-out acceptable for a
   first version (two bursts per round), or is three-burst interleaving a requirement?
1. **Failure reporting:** if the DDR3 does not calibrate there is no OSD firmware. Is an error
   code on UART 1 plus a pattern on the LEDs enough, or should the boot ROM draw on the OSD
   text layer?
1. **The two open Gurus:** fix first (S0.5 before anything else), or let S2 (new clocking,
   start-up sweep) run first and see whether they survive?
1. **The 56.7 MHz CPU:** the clock enables stay on the 16-phase round, so nothing changes
   there by design; is there any planned change to the round (five enables, another CPU
   clock ratio) that the new controller should allow for?
1. **Freed pins:** is there a use in mind (a wider video bus to the ADV7511, for example)?
   It would decide whether the pins are simply left unassigned or reserved in the constraints.
1. **Turbo chip RAM and Turbo Kickstart** stay as modes (the CPU reads the same DDR3 lines
   through its unit port). Should they stay switchable, or become always-on once the chip
   bus and the CPU share one controller?
