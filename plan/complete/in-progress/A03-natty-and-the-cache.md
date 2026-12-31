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
