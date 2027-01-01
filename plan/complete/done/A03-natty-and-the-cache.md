# A03 Natty reads what the CPU has written, without a flush

Started 2026-12-31, on H01's branch (cc-h01), merged after it.

On a V4 the data cache writes through, so programs fill a buffer in Fast RAM and play it. On our core the data can still be in the cache (copyback), and Natty plays what was there before.
H01 has the door for it: the core answers `snd_ok` for the 64 bytes at `snd_ln` when `snd_req` asks, after it has pushed them, and marks the block (`EXT_SOUND`, switch `NATTY_COH` in `ap68080_minimig.sv`). Nothing in Natty uses it yet.

## Task
1. `natty_mem.v` asks before it reads a line of Fast RAM (DDR3 or SDRAM), and not for Chip RAM. No line may come too late because of it: the time that the answer takes at most is to be measured, with a push, a CPUSH and a picture going on.
2. The wiring, a switch `NATTY_COH` in the build; off: as before.
3. The proof: a program that fills a buffer in Fast RAM, plays it, and changes it while it plays, without a flush, on the whole machine (`sim/kick`), compared sample by sample; a planted fault (no asking) must be heard. 16 channels at once; the Bad Apple case: one stereo channel over many MB.
4. What it costs the CPU: `sim/kick` with and without, as in H01; LUTs with yosys, then an image.
5. `doc/natty.md`, "Fast RAM and the copyback cache".

Needs the core's gate with `EXT_SOUND=1`.

## Point 1, measured (2026-12-31, whole machine, core 59c18d3, 16 stereo channels at 60 kHz, all in the DDR3)
A line lasts 7,500 clocks; up to about 1,200 is harmless, Natty reads one line ahead.
| The CPU | `snd_req` to `snd_ok`, average | longest |
|-|-|-|
| copies in Fast RAM / stores only | 261 / 208 | 518 / 830 |
| CPUSHA with 64 KB changed (`CacheClearU`) | 371 | **197,026** (1.74 ms) |
| CPUSHL, line by line | 80 | 890 |
| a Chip RAM read during a BLTPRI blit | 1,403 | **634,701** (5.6 ms) |
| CPUSHP | 209 | 11,996 |
| a push for the 3D engine / an EAGA flip | 83 / 45 | 8,467 / 3,180 |

Decided: the core answers between two sets of a long push and while the CPU waits for the bus: **T089**, after H01, by its author; aim 750 clocks. H01 merges without it (`EXT_SOUND` off).
Natty gets a time limit as a net (it then reads without the answer); with T089 in, it must never strike in the tests.

## State, 2026-12-31 13:35
Handed in on cc-a03 (e5848973): the question, the wait for stores, the time limit; off = as before. `wait` and `fill` pass only with T089 in the core. The critic started. Its author also found the INTREQ fault of A01 (FFFF on the chipset's bus, channels 0-3): repaired on core-complete as 861f765b, image i4c.

## Critic, 2026-12-31 15:05
Merge allowed with `NATTY_COH=0`.  Before it is switched on, the author repairs:
1. the wait for stores to the SDRAM has no end while the CPU stores into the same 16 bytes without pause (11,950 clocks seen);
2. a channel that starts has no time limit (4.2 ms seen);
3. the verdict of `natty.sh fill` (every fault counts as found) and the false sentences in `doc/natty.md`.

Stays, documented: one `hurry` wire for all channels; 16 channels at 110 kHz beside a copying CPU read 1,656 of 4,249 lines without an answer.
Checked and right: 861f765b's repair (two whole chipsets compared clock by clock, 0 differences in 20,700 requests).  Two benches come along: `sim/natty/twin.sh`, `coh.sh`.

## T089 handed in, 2026-12-31 16:18 (core cc-t089 00b0c28, critic running)
The longest answers fell from 197,054 clocks (CPUSHA) to 214, 531,821 (blit with BLTPRI) to 810, the engine's jobs 9,222 to 608, STOP 1,402 to 11.  +61 LUTs with `EXT_SOUND=1` (yosys), the same core without.
`natty.sh fill`: LIMIT 1 and 4 wrong samples of 402,087 with natty.v as it is, 0 and 0 with one changed line there (`close`, line 147: a channel that asks in its own turn does not raise `hurry` in that turn); the author of A03 has it and decides, with `wait`, the planted faults and the unit benches.
Limits for `natty.sh wait`: 1,000 for step 16, 750 for the rest.

## Second round, 2026-12-31 16:40
The critic's findings are repaired on cc-a03: Natty asks for the 16 bytes that are kept open for the CPU's stores (`wr_push`; 28 clocks at most instead of 11,950), one reading waits 4,095 clocks at most, `hurry` no longer comes in a channel's own turn, `natty.sh` can say OK and tells faults from a healthy run.
With T089's core: `fill` 402,087 samples, 0 wrong, 0 unanswered; `wait` 810 clocks at most.  `NATTY_COH=1` only after T089 is merged.  The critic looks at the repairs.

## Merged 2026-12-31 (eef92bb4)

Critic, second round: no fault in rtl/; push.sh, 12 legs, about 270,000 stores, 0 errors, 9 of 9 planted faults.  `NATTY_COH=1` in an image after T089, and with `DDR3_POST=1` only with `nt_gone` in the `.wr_took` line (sent to H02's author).  Open remark: `judge` in sim/kick/natty.sh takes the LIMIT from the last ASK line before FILL; the order of the two depends on the build (only planted faults are judged by it).

**T089 after its critic (2026-12-31 19:40): not yet.**  The question waits for all stores in front of it, so beside heavy stores into Chip RAM the answer takes up to 1,594 clocks (16 channels, 60 kHz: up to two thirds of the lines unanswered); and a push for the units can go on for ever when questions come within about 12 clocks.  Both back with the author; `NATTY_COH=1` waits for it.
