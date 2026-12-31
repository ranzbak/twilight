# S09 The Copper reaches $DFF000 to $DFF4FF, with 16-bit and 32-bit moves

Asked for by Paul, 2026-12-31.  **Paul's yes, 2026-12-31:** the design starts now; it is built after H01 is merged, and goes into an image only if it fits and meets timing. If not: back to Paul with the figures.  Needs G01 and G03 (done): it changes Agnus.

**Design: `../S09-design.md`** (2026-12-31).

## What Apollo's cards do
Source: ApolloKnowledgeBase, `core/saga-registers/colour-ports.md` ("Copper: 32-bit MOVE"; its rules are marked as told by the core's developer).
- Bit 4 of FMODE (`$DFF1FC`) switches it on. Off: the Copper reaches `$DFF000-1FF` only.
- On: a move reaches every register up to Arne's last, `$DFF4FF`.
- Bit 15 of the first word: a 32-bit move, three words: register, high word, low word. `$8380,$00FF,$0000` is the long `$00FF0000` to `$DFF380`.
Not in the source, to be decided in the design: what the danger bit (COPCON) does above `$1FF`; whether a skipped 32-bit move skips three words; how many slots the third word takes; what an address above `$4FF` does (nothing is the safe answer).

## Ours today
- `agnus_copper.v` uses bits 8 to 1 of the first word only: `$0400` ends up at `$DFF000`. The third word would be read as the next instruction.
- Only `$DFF1C0-1FC` reach EAGA (`eaga_tap.v`, which listens on the chipset's register bus). Honig (`$DFF2xx`), the colour ports (`$DFF3xx`) and Natty (`$DFF4xx`) take words from the CPU only.

## Parts
1. Design, with the open points above, and who wins when the CPU and the Copper write the same unit at once.
2. `agnus_copper.v`: bits 10 to 9, the three-word move, both only with FMODE bit 4. An address above `$1FF` must not show on the chipset's register bus: there it would be another register.
3. The way to EAGA's colour ports, Natty and Honig.
4. H01: a Copper write to Honig or to a sound address names nothing for the CPU's cache; same answer as for pictures (`eaga_all`), or a limit in the text.

## Proof
- **FMODE bit 4 off: clock for clock as before.** `sim/agnus_ab` with junk in bits 15 to 9 of the moves, `sim/agnus_uae`, all planted faults of G01 and G03.
- On: a list that writes one register in each of `$0xx` to `$4xx`, 16 and 32 bits, beside bitplanes, sprites and the blitter; a planted fault for each rule.
- Old programs that write junk into FMODE: look through the vAmigaTS programs and the demos we have for bit 4.
- Board: `EagaTest` gets a part with colour bars out of the Copper.

Size: with the colour ports 200 to 400 LUTs (estimate of 2026-12-24, not measured). Order: before V01 and D01.

**Paul, 2026-12-31, on Honig:** "If a programmer uses copper and Honig at the same time, they should be able to take that risk, so why block it in hardware?" So the Copper reaches Honig as well, as it reaches the blitter: a write at a wrong moment may spoil the picture, never hang the machine. Step 3 in the design.
**Paul, 2026-12-31, on the CPU's `$DFF380`:** "follow the appolo card": it works without FMODE bit 4.

## Built, step 1, first half (2026-12-31): the Copper to `$DFF7FE` with 32-bit moves, and `$DFF388`

`agnus_copper.v` (`saga`, `third`, `far`, state FETCH3), `eaga_tap.v` (`hi`, `pal_tgl`), `akiko.vhd` (the palette's write port waits for the CPU's word). Switch: `EAGA`, as for the other EAGA parts.
Size (yosys, LCs without wide multiplexers, `EAGA=1`, before and after): whole Agnus 1,073 to 1,110, tap 2 to 9, `akiko` 77 to 98: **+65 LUTs, +20 flip-flops** (the design said 59 and 20). No block RAM.

| What | Bench |
|---|---|
| Switch off: the same netlist; bit 4 off: the same Copper, tap and palette, for every program (proofs) | `sim/eaga/cop_same.sh`, `regs.sh same`, `regs.sh quiet` |
| Every rule of the design's section 1 beside a model, on every clock; bit 4 off beside the old Copper | `sim/agnus_ab/run.sh`, `mutants_s09.txt` (54 faults) |
| `$DFF388` by the Copper and a CPU that never pauses | `sim/eaga/regs.sh pal` |
| The whole machine, with a watch on the register and data bus in every cycle of every run | `sim/kick`, `copper.c` |

After the critic (same day): from the Copper's state to the chip RAM there are 17.6 ns, not 35. So the adder for the second word and the compare for "above `$1FF`" work a clock or more before the slot
(`fetched`, `high`): levels of logic from the Copper to `dbr` 7, `reg_address_out` 10, `address_out` 14 (before S09: 7, 9, 14; first version: 14, 15, 20). `pl_adr` in `minimig.v` does the same for the CPU's
`$DFF380`. Three flip-flops more, the same behaviour in every clock.

## Built, step 1, second half (2026-12-31): `$DFF380`, 24 bits for a colour of the chipset's

By the Copper with bit 4, and by the CPU always (AGA only). `eaga_tap.v` puts the two words together, a high half for each of the two writers; `denise.v` writes both its tables in the cycle of the low word,
whatever RDRAM, LOCT and the bank say; `minimig.v` lets the register bus rest while the CPU writes there, so COLOR00 and 01 are not touched. Switch: `EAGA`.
Size (as above): tap 9 to 27, `denise` 1,004 to 1,002, the address in `minimig.v` 6: **+22 LUTs, +16 flip-flops** (the design said 54 and 16). No block RAM.

| What | Bench |
|---|---|
| Switch off: the same netlist; no write to `$DFF380`: the same Denise and tap (proofs) | `sim/eaga/cop_same.sh`, `regs.sh quiet` |
| Both tables beside a model in every clock, Copper, CPU and registers in any order | `sim/eaga/regs.sh table` (15 faults) |
| The whole machine: 256 colours each way and both at the same time, the mirrors, ECS, OCS | `sim/kick`, `copper.c` stages 50 to 60 |
## Built, step 3 (2026-12-31): Honig by the Copper

`eaga_tap.v` (`hn_tgl`, `hn_hit`, beside its `a` and `d`), `honig_regs.v` (the Copper's word before the register that holds one write), `minimig_virtual_top.v` (`mg_cop`: a job of the Copper's drops no line of the
CPU's cache and makes the core write everything through). Switches: `EAGA` and `HONIG`. Nothing stops the Copper or a program that uses both at once; the rules for programs are in `doc/honig.md`, "The Copper".
Size (as above): tap 27 to 30, `honig_regs` 30 to 65, the top 1: **+39 LUTs, +5 flip-flops** (the design said 38 and 5). No block RAM.

| What | Bench |
|---|---|
| Switch off: the same netlist; no word for Honig (bit 4 off): the same `honig_regs`, `mg_cop` stays 0 (proofs) | `sim/eaga/cop_same.sh`, `regs.sh quiet` |
| The tap's words beside a model | `sim/eaga/regs.sh table` (5 faults more) |
| The whole unit beside a Copper without a rule: each word at the right clock, once, unchanged; none of the CPU's lost; idle in the end, and the next jobs right byte for byte | `sim/honig/run.sh w1` to `w4`, `mutants` (6 faults more) |
| The whole machine with the core's cache | `sim/kick`, `cophonig.c` (6 faults) |


## Built, step 2 (2026-12-31): Natty by the Copper

`eaga_tap.v` (`nt_hit`, `nt_a`, beside Honig's `hn_tgl`), `natty.v` (`x_*`: the Copper's word goes into the RAM before the CPU's, between the engine's turns and the memory's words, and does not wait for a DMA start).
Switches: `EAGA` and `NATTY`. The rules for programs are in `doc/natty.md`, "The Copper". With `NATTY_COH=1` a Copper's start has the same fence as the CPU's, as Natty asks before every line; without it the program flushes.
Size (as above): `natty` 445 to 453, tap 30 to 34: **+12 LUTs, +6 flip-flops** (the design said 55 and 7). No block RAM.

| What | Bench |
|---|---|
| Switch off: the same netlist; no word for Natty (bit 4 off): the same `natty.v` (proofs) | `sim/eaga/cop_same.sh`, `sim/natty/same.sh` |
| The tap's words beside a model | `sim/eaga/regs.sh table` (4 faults more) |
| The unit beside its model: words 64 clocks apart at any moment, with the CPU writing and starting channels; both writing INTENA2 and INTREQ2 in the same clock | `sim/natty/run.sh` legs 8 to 12 (8 faults) |
| The whole machine, down to the mixer | `sim/kick/natty.sh cop`, `COH=1` too (3 faults) |

## After the critic (2026-12-31), steps 2 and 3

- **A list could hold the CPU at Natty's registers**, without step 2 too: repaired by itself (`26eeda49`); a write waits only for a start of its own channel that the engine has not taken. `sim/natty/run.sh` 14, and the critic's 21 to 25.
  yosys counts `natty` at 501 LUTs with both, 453 with step 2 and the old wait, but 487 with no wait at all: most of the difference is the mapper's.
- Benches of the critic's: `sim/natty/run.sh` 13 (a word of the Copper's waits 26 clocks at most, 64 are there), `sim/honig/words.sh` (a proof that the register before Honig loses and changes no word), `sim/kick` `cophcrit.c`; fault `hxstay`.
- The random legs with the Copper (9 to 12) keep to PER 59 and more, the documented minimum: below it a sample behind a start may be a pass late, in the file before step 2's repair too.
- Honig: no fault in the RTL. Rules added to `doc/honig.md`: gaps between a list's jobs (`WaitBlit()`), slow stores after a word of the Copper's beside a picture in Fast RAM, half an address, the target by the Copper with the start by the CPU.
  Proposal for the second, not built, in `S09-design.md`, section 4.

## Built, step 4 (2026-12-31): the pointers by the Copper

`eaga_tap.v` (`pt_hit`, beside Honig's `hn_tgl`), `rtg_sprite.v` (`x_*`: the Copper's word goes in when the CPU writes no pointer in that clock, 2 clocks later at most). Switch: `EAGA`.
The rules for programs are in `../eaga.md`, section 2a. A write of the CPU's to the old pointer's image waits for nothing but holds the Copper's back: in the same clock neither pointer would be shown.
Size (as above): `rtg_sprite` 225 to 251, tap 34 to 35: **+27 LUTs, +3 flip-flops** (the design said 44 and 2). No block RAM.

| What | Bench |
|---|---|
| Switch off: the same netlist; no word for the pointers (bit 4 off): the same `rtg_sprite.v` (proofs) | `sim/eaga/cop_same.sh`, `regs.sh same`, `never`, `quiet` |
| The tap's words beside a model | `sim/eaga/regs.sh table` (2 faults more) |
| Image, colours and the pointer shown beside a model: the Copper alone, beside a CPU without a pause, and one word of each at every distance | `sim/eaga/regs.sh ptr`, `pal`, `random` (9 faults) |
| The whole machine: both pointers by a list, seen in the picture | `sim/kick`, `copper.c` stages 38 to 3a (2 faults) |

## Done (2026-12-31)

All four steps are merged after their critics and on the board in image i10a, which boots. No test of the Copper's new registers has run on the board yet.

| | LUTs (yosys) | Flip-flops |
|---|---|---|
| Step 1: the Copper, `$DFF388`, `$DFF380` | 65 + 22 | 23 + 16 |
| Step 2: Natty | 12 | 6 |
| Step 3: Honig | 39 | 5 |
| Step 4: the pointers | 27, with the last repair 34 | 3 |
| **Together** | **172** (design: 250) | **53** |

yosys counts about 48 more in `natty` since the repair of the CPU's wait (`26eeda49`, 18 by itself); most of that is the mapper's. In Vivado i10a has 87 LUTs more than i9a (50,421 against 50,334) with steps 2 to 4 **and** H02's part B;
15,605 slices (98.5 %), WNS +0.092.

Last repairs, not in i10a:
- A word of the Copper's to `$DFF3A0`, which is no register, brought the old pointer back (fault `q3a0`).
- `sim/eaga/cop_same.sh` makes the tree without S09 itself, out of git's history; `./cop_same.sh base <folder>` makes only that, for a machine without git.

Late samples with PER below 59 were seen up to PER 37, with the Copper and without.

Open, only on Paul's word: write-through that ends by itself after a word of the Copper's for Honig (`../S09-design.md`, section 4).  Not built: `EagaTest` with colour bars out of the Copper, the board test named above.
