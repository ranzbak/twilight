# G04 Denise and Lisa against real Amigas

Paul, 2026-12-31: "Also check other chips we have test suites for, to root out errors with the real amiga custom chip hardware."
The same way as `done/G01-agnus-suite.md`: vAmigaTS (`~/.cache/vamigats/src`, GPL-3.0, read by path, nothing of it into this repository, stays on this PC), our whole chipset in
simulation (`sim/kick`), UAE as the fast reference, and **the photos of real Amigas decide**.  Nothing in the RTL is changed: the result is a list for Paul, like G01's, each entry with its cause.

- `Denise/`: DIW 15, Misc 4, Modes 66, Registers 87, Sprites 130 programs.
- Compared: the picture (every pixel of a frame) and the collision registers.
- The picture must be right for ECS and AGA; a program with a photo of an A1200 counts most.

## Plan
1. `sim/denise_uae`: UAE (patched) writes its picture, the DMA record and the state of the chipset at the start of a frame; Agnus and Denise alone, without CPU, go on from that state
   and get the CPU's writes from UAE's record. So one program takes seconds, not minutes, and programs that count CPU clocks can be compared too. Checked against `sim/kick`.
2. All 302 programs, on an A1200 and on an A500+; dot by dot against UAE, and against vAmiga's own picture for ECS; then the photos.
3. Faults planted in copies of the Denise files, each must be seen.

## Progress
2026-12-31: bench works, the first programs show differences of one dot. Runs through the queue in the background.

## Result
